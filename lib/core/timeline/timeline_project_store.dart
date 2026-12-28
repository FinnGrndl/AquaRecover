import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../persistence/atomic_file_writer.dart';
import '../persistence/media_vault.dart';
import 'timeline_project.dart';

/// Saves timelines as small JSON files in the app documents directory. The
/// media they need is kept in a [MediaVault] where the original file might
/// disappear; everywhere else projects reference it by path.
class TimelineProjectStore {
  TimelineProjectStore({
    Future<Directory> Function()? directory,
    MediaVault? vault,
  }) : _directory = directory ?? _defaultDirectory,
       _vault =
           vault ??
           (directory == null
               ? MediaVault()
               : MediaVault(
                   root: () async =>
                       Directory(p.join((await directory()).path, 'Media')),
                 ));

  final Future<Directory> Function() _directory;
  final MediaVault _vault;

  static Future<Directory> _defaultDirectory() async {
    final base = await getApplicationDocumentsDirectory();
    return Directory(p.join(base.path, 'AquaRecover Timelines'));
  }

  static final _safeId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  static void _checkId(String id) {
    if (!_safeId.hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'is not a safe project id');
    }
  }

  static String _key(String id) => 'timeline:$id';

  Future<File> _fileFor(String id) async {
    _checkId(id);
    final dir = await _directory();
    await dir.create(recursive: true);
    return File(p.join(dir.path, '$id.aqtimeline.json'));
  }

  Future<void> save(TimelineProject project) =>
      AtomicFileWriter.run(_key(project.id), () async {
        final file = await _fileFor(project.id);
        final media = await _vault.folder(project.id);
        final stored = project.mapPaths(
          (path) => MediaVault.reference(media, path),
        );
        await AtomicFileWriter.replace(
          file,
          const JsonEncoder.withIndent('  ').convert(stored.toJson()),
        );
      });

  Future<TimelineProject?> load(String id) async {
    await AtomicFileWriter.settled();
    final file = await _fileFor(id);
    if (!await file.exists()) return null;
    return _read(file);
  }

  Future<TimelineProject> _read(File file) async {
    final json = jsonDecode(await file.readAsString());
    final project = TimelineProject.fromJson(
      (json as Map).cast<String, Object?>(),
    );
    _checkId(project.id);
    final media = await _vault.folder(project.id);
    return project.mapPaths((path) => MediaVault.resolve(media, path));
  }

  /// Saved projects, most recently changed first, including saves still in
  /// progress. Unreadable files are skipped rather than failing the list.
  Future<List<TimelineProject>> list() async {
    await AtomicFileWriter.settled();
    final dir = await _directory();
    if (!await dir.exists()) return const [];
    final files = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.aqtimeline.json'))
        .cast<File>()
        .toList();
    final stamped = <(DateTime, TimelineProject)>[];
    for (final file in files) {
      try {
        stamped.add((await file.lastModified(), await _read(file)));
      } on Object {
        continue;
      }
    }
    stamped.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, project) in stamped) project];
  }

  /// Deletes the project and the media kept for it.
  Future<void> delete(String id) => AtomicFileWriter.run(_key(id), () async {
    final file = await _fileFor(id);
    if (await file.exists()) await file.delete();
    await _vault.delete(id);
  });

  /// Makes sure the files at [paths] outlive the app's next start; see
  /// [MediaVault.keep]. Returns the new path of each file that moved.
  Future<Map<String, String>> keepMedia(
    String id,
    Iterable<String> paths, {
    bool move = false,
  }) async {
    _checkId(id);
    return _vault.keep(id, paths, move: move);
  }

  /// The files [project] needs that no longer exist.
  Future<List<String>> missingMedia(TimelineProject project) async => [
    for (final path in project.mediaPaths)
      if (!await File(path).exists()) path,
  ];

  /// Deletes kept media [project] no longer uses.
  Future<void> pruneMedia(TimelineProject project) async {
    _checkId(project.id);
    await _vault.prune(project.id, project.mediaPaths);
  }
}
