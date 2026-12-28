import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// A file the person chose in their own cloud storage, and what the system
/// needs to open it again after a restart.
class SyncFileRef {
  const SyncFileRef({required this.token, required this.name});

  /// A security-scoped bookmark on Apple systems, a document URI on Android,
  /// and a path elsewhere.
  final String token;
  final String name;
}

/// Thrown when the chosen file cannot be reached, for example because it was
/// deleted, or its cloud app was signed out.
class SyncFileUnavailable implements Exception {
  const SyncFileUnavailable([this.details]);
  final String? details;

  @override
  String toString() =>
      'The sync file cannot be reached.${details == null ? '' : ' $details'}';
}

/// Opens, reads and writes one file through the system's file dialogs. The
/// folder may belong to iCloud Drive, Google Drive, OneDrive, Dropbox or any
/// other provider; that app moves the file between devices, so AquaRecover
/// needs no account and no network access for it.
class SyncFileAccess {
  const SyncFileAccess({
    MethodChannel channel = const MethodChannel('aqua_recover/sync_file'),
    bool? native,
  }) : _channel = channel,
       _native = native;

  static const extension = 'aqsync';
  static const defaultName = 'AquaRecover Logbook.$extension';

  final MethodChannel _channel;
  final bool? _native;

  bool get _usesChannel =>
      _native ?? (Platform.isIOS || Platform.isMacOS || Platform.isAndroid);

  /// Asks where to put a new file with [bytes]. `null` when cancelled.
  Future<SyncFileRef?> create(Uint8List bytes) async {
    if (_usesChannel) {
      return _ref(
        await _invoke<Map<Object?, Object?>>('create', {
          'name': defaultName,
          'bytes': bytes,
        }),
      );
    }
    final uri = await FilePicker.saveFile(
      fileName: defaultName,
      bytes: bytes,
      mimeType: 'application/octet-stream',
    );
    if (uri == null) return null;
    final path = uri.isScheme('file') ? uri.toFilePath() : uri.toString();
    return SyncFileRef(token: path, name: p.basename(path));
  }

  /// Asks for a file another device made. `null` when cancelled.
  Future<SyncFileRef?> open() async {
    if (_usesChannel) {
      return _ref(await _invoke<Map<Object?, Object?>>('open'));
    }
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const [extension],
    );
    final path = file?.path;
    return path == null
        ? null
        : SyncFileRef(token: path, name: p.basename(path));
  }

  Future<Uint8List> read(SyncFileRef file) async {
    if (_usesChannel) {
      return await _invoke<Uint8List>('read', {'token': file.token}) ??
          Uint8List(0);
    }
    try {
      return await File(file.token).readAsBytes();
    } on FileSystemException catch (e) {
      throw SyncFileUnavailable(e.message);
    }
  }

  Future<void> write(SyncFileRef file, Uint8List bytes) async {
    if (_usesChannel) {
      await _invoke<void>('write', {'token': file.token, 'bytes': bytes});
      return;
    }
    try {
      // Beside the file and then renamed, so the cloud app never uploads
      // half of it.
      final temp = File('${file.token}.tmp');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.token);
    } on FileSystemException catch (e) {
      throw SyncFileUnavailable(e.message);
    }
  }

  /// Gives up the lasting access to [file]. The file itself stays.
  Future<void> forget(SyncFileRef file) async {
    if (!_usesChannel) return;
    try {
      await _invoke<void>('forget', {'token': file.token});
    } on SyncFileUnavailable {
      // Already gone.
    }
  }

  static SyncFileRef? _ref(Map<Object?, Object?>? map) => map == null
      ? null
      : SyncFileRef(
          token: map['token']! as String,
          name: map['name'] as String? ?? defaultName,
        );

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw SyncFileUnavailable(e.message);
    } on MissingPluginException {
      throw const SyncFileUnavailable();
    }
  }
}
