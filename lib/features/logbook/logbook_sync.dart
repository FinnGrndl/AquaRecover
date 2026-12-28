import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/logbook/dive_log.dart';
import '../../core/logbook/dive_log_sync.dart';
import '../../core/logbook/sync_file.dart';
import '../../core/logbook/sync_settings.dart';
import 'logbook_controller.dart';

/// Keeps the logbook in step with a file in the person's own cloud storage:
/// when the logbook opens, shortly after a change, and on request.
class LogbookSync extends ChangeNotifier {
  LogbookSync(
    this._controller, {
    SyncFileAccess? access,
    SyncSettingsStore? settings,
    this.delay = const Duration(seconds: 3),
  }) : _access = access ?? const SyncFileAccess(),
       _store = settings ?? SyncSettingsStore();

  final LogbookController _controller;
  final SyncFileAccess _access;
  final SyncSettingsStore _store;

  /// How long to wait for further changes before writing.
  final Duration delay;

  SyncSettings? _settings;
  Object? _error;
  Future<void>? _running;
  Timer? _timer;
  bool _disposed = false;

  /// The log as it was at the end of the last sync.
  DiveLog? _synced;

  SyncFileRef? get file => _settings?.file;
  DateTime? get lastSync => _settings?.lastSync;
  bool get connected => _settings != null;
  bool get running => _running != null;

  /// Why the last sync failed, or `null`.
  Object? get error => _error;

  /// Call once the logbook is loaded.
  Future<void> start() async {
    _settings = await _store.load();
    if (_disposed) return;
    _controller.addListener(_onChange);
    notifyListeners();
    if (connected) await sync();
  }

  void _onChange() {
    if (!connected || identical(_controller.log, _synced)) return;
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(sync()));
  }

  /// Makes a new sync file. Returns false when cancelled.
  Future<bool> createFile() async =>
      _connect(await _access.create(encodeSyncFile(_controller.log)));

  /// Joins the file another device made. Returns false when cancelled.
  /// A file that is not a logbook is refused and not connected.
  Future<bool> openFile() async {
    final file = await _access.open();
    if (file == null) return false;
    try {
      decodeSyncFile(await _access.read(file));
    } on Object {
      await _access.forget(file);
      rethrow;
    }
    return _connect(file);
  }

  Future<bool> _connect(SyncFileRef? file) async {
    if (file == null) return false;
    _settings = SyncSettings(file: file);
    await _store.save(_settings);
    await sync();
    return true;
  }

  /// Stops syncing on this device. The logbook and the file both stay.
  Future<void> disconnect() async {
    _timer?.cancel();
    await _running;
    final file = _settings?.file;
    _settings = null;
    _error = null;
    _synced = null;
    await _store.save(null);
    if (file != null) await _access.forget(file);
    _notify();
  }

  /// Merges the file with the logbook and writes back what is new. Calls
  /// during a sync wait for that one. Errors end up in [error].
  Future<void> sync() => _running ??= _sync().whenComplete(() {
    _running = null;
    _notify();
    // Something changed while the file was being written.
    if (!_disposed && _error == null) _onChange();
  });

  Future<void> _sync() async {
    final settings = _settings;
    if (settings == null || _controller.loadFailed) return;
    _timer?.cancel();
    _error = null;
    _notify();
    try {
      final remote = decodeSyncFile(await _access.read(settings.file));
      // No await between reading the log and replacing it, so an edit made
      // meanwhile is never lost.
      final merged = syncDiveLogs(_controller.log, remote);
      // A logbook opened again since then owns the local file; it picks the
      // rest up from the sync file.
      if (!_disposed) {
        final saved = _controller.replaceFromSync(merged);
        _synced = _controller.log;
        await saved;
      }
      if (!sameSyncContent(merged, remote)) {
        await _access.write(settings.file, encodeSyncFile(merged));
      }
      _settings = SyncSettings(file: settings.file, lastSync: DateTime.now());
      await _store.save(_settings);
    } on Object catch (error) {
      _error = error;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    // Leaving the logbook right after an edit still writes it.
    final pending = _timer?.isActive ?? false;
    _timer?.cancel();
    _controller.removeListener(_onChange);
    if (pending) unawaited(sync());
    super.dispose();
  }
}
