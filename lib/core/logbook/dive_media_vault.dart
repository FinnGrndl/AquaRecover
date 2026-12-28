import 'dart:io';

import 'package:path/path.dart' as p;

import '../persistence/media_vault.dart';
import 'dive_log.dart';

/// Keeps the files linked to dives readable; see [MediaVault]. Photos from
/// the library are linked by their id and need no copy.
class DiveMediaVault {
  DiveMediaVault({MediaVault? vault}) : _vault = vault ?? MediaVault();

  final MediaVault _vault;

  static const _document = 'logbook';

  /// [media] with the path of every file that would not last replaced by a
  /// reference to a copy.
  Future<List<DiveMedia>> keep(List<DiveMedia> media) async {
    final kept = await _vault.keep(_document, [
      for (final m in media) ?m.path,
    ], move: true);
    if (kept.isEmpty) return media;
    final folder = await _vault.folder(_document);
    return [
      for (final m in media)
        kept[m.path] == null
            ? m
            : m.withPath(MediaVault.reference(folder, kept[m.path]!)),
    ];
  }

  /// Where the file behind a stored [path] is now.
  Future<String> resolve(String path) async =>
      MediaVault.resolve(await _vault.folder(_document), path);

  /// Deletes the copies [before] linked to and [after] does not. Only ever
  /// touches the vault, never a file that belongs to the person.
  Future<void> dropUnused(DiveLog before, DiveLog after) async {
    Set<String> paths(DiveLog log) => {
      for (final d in log.dives)
        for (final m in d.media) ?m.path,
    };
    final gone = paths(before)
      ..removeAll(paths(after))
      ..removeWhere((path) => !MediaVault.isReference(path));
    if (gone.isEmpty) return;
    final folder = await _vault.folder(_document);
    for (final path in gone) {
      final file = File(MediaVault.resolve(folder, path));
      if (await file.exists()) await file.delete();
    }
  }

  /// Whether [a] and [b] are the same picked file, although a phone's picker
  /// hands it over under another temporary path each time.
  static bool sameFile(DiveMedia a, DiveMedia b) =>
      a.path != null &&
      b.path != null &&
      a.capturedAt == b.capturedAt &&
      p.basename(a.path!.replaceFirst('vault:', '')) == p.basename(b.path!);
}
