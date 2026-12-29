import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../persistence/atomic_file_writer.dart';
import 'sync_file.dart';

/// The connected sync file of this device and when it was last in step.
class SyncSettings {
  const SyncSettings({required this.file, this.lastSync});

  final SyncFileRef file;
  final DateTime? lastSync;
}

/// Keeps [SyncSettings] in the app support directory, apart from the logbook:
/// access to a file is granted to one device and must not travel.
class SyncSettingsStore {
  SyncSettingsStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  Future<File> _file() async {
    final dir = await _directory();
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'logbook_sync.json'));
  }

  Future<SyncSettings?> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString()) as Map;
      return SyncSettings(
        file: SyncFileRef(
          token: json['token'] as String,
          name: json['name'] as String,
        ),
        lastSync: DateTime.tryParse(json['lastSync'] as String? ?? ''),
      );
    } on Object {
      // Without readable settings the device is simply not connected.
      return null;
    }
  }

  Future<void> save(SyncSettings? settings) async {
    if (settings == null) {
      await AtomicFileWriter.run('logbook_sync', () async {
        final file = await _file();
        if (await file.exists()) await file.delete();
      });
      return;
    }
    await AtomicFileWriter.writeString(
      'logbook_sync',
      _file,
      jsonEncode({
        'token': settings.file.token,
        'name': settings.file.name,
        if (settings.lastSync != null)
          'lastSync': settings.lastSync!.toUtc().toIso8601String(),
      }),
    );
  }
}
