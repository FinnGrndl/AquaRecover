import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../persistence/atomic_file_writer.dart';
import 'dive_log.dart';

/// Keeps the logbook as one JSON file in the app documents directory, like
/// the timeline project store. It refers to photos and videos; see
/// `DiveMediaVault`.
class DiveLogStore {
  DiveLogStore({Future<Directory> Function()? directory})
    : _directory = directory ?? _defaultDirectory;

  final Future<Directory> Function() _directory;

  static Future<Directory> _defaultDirectory() async {
    final base = await getApplicationDocumentsDirectory();
    return Directory(p.join(base.path, 'AquaRecover Logbook'));
  }

  Future<File> _file() async {
    final dir = await _directory();
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'logbook.aqlog.json'));
  }

  /// The saved log, or an empty one when nothing was saved yet. A damaged
  /// file is kept aside as `.damaged` instead of being overwritten later; a
  /// file that cannot be read right now throws and stays where it is.
  Future<DiveLog> load() async {
    await AtomicFileWriter.settled();
    final file = await _file();
    if (!await file.exists()) return const DiveLog();
    final text = await file.readAsBytes();
    try {
      final json = jsonDecode(utf8.decode(text));
      return DiveLog.fromJson((json as Map).cast<String, Object?>());
    } on Object {
      await file.rename('${file.path}.damaged');
      return const DiveLog();
    }
  }

  Future<void> save(DiveLog log) async {
    // Encoded before the first await, so the file holds the log as it was
    // when the save was asked for.
    final contents = const JsonEncoder.withIndent('  ').convert(log.toJson());
    await AtomicFileWriter.writeString('logbook', _file, contents);
  }
}
