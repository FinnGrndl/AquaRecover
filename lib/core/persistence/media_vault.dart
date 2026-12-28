import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Keeps copies of the media a saved document needs.
///
/// Pickers on phones hand over temporary files that the system deletes, and
/// a sandboxed Mac app may only read a chosen file until it quits. A document
/// that stored those paths would lose its photos and videos. The vault gives
/// each document a folder of its own, and documents store [reference]s
/// instead of paths, because iOS moves the app's folder with every update.
class MediaVault {
  MediaVault({
    Future<Directory> Function()? root,
    this.needsCopy = needsCopyOnThisPlatform,
    Future<List<Directory>> Function()? temporaryDirectories,
  }) : _root = root ?? _defaultRoot,
       _temporaryDirectories =
           temporaryDirectories ?? _defaultTemporaryDirectories;

  final Future<Directory> Function() _root;
  final Future<List<Directory>> Function() _temporaryDirectories;

  /// Whether a file outside the vault may disappear or become unreadable.
  final bool Function(String path) needsCopy;

  static const _scheme = 'vault:';

  static Future<Directory> _defaultRoot() async => Directory(
    p.join((await getApplicationSupportDirectory()).path, 'Project Media'),
  );

  static Future<List<Directory>> _defaultTemporaryDirectories() async => [
    Directory.systemTemp,
    await getTemporaryDirectory(),
  ];

  /// On phones every picked file is temporary. A sandboxed Mac app loses its
  /// permission. Elsewhere files stay readable where they are, and copying
  /// large videos would only waste space.
  static bool needsCopyOnThisPlatform(String path) =>
      Platform.isIOS ||
      Platform.isAndroid ||
      (Platform.isMacOS &&
          Platform.environment.containsKey('APP_SANDBOX_CONTAINER_ID')) ||
      p.isWithin(Directory.systemTemp.path, path);

  /// The folder of [document], which must be a safe file name.
  Future<Directory> folder(String document) async =>
      Directory(p.join((await _root()).path, document));

  /// Brings [paths] into the vault of [document] and returns the new path of
  /// each file that was; the others are fine where they are. Missing files
  /// are left out. With [move], temporary files are moved instead of copied,
  /// which is instant and does not need the space twice.
  Future<Map<String, String>> keep(
    String document,
    Iterable<String> paths, {
    bool move = false,
  }) async {
    final wanted = paths.toSet().where(needsCopy).toList();
    if (wanted.isEmpty) return const {};
    final dir = await folder(document);
    final temporary = move
        ? [for (final d in await _temporaryDirectories()) d.path]
        : const <String>[];
    final kept = <String, String>{};
    for (final path in wanted) {
      if (p.isWithin(dir.path, path)) continue;
      final source = File(path);
      if (!await source.exists()) continue;
      await dir.create(recursive: true);
      final target = await _freeName(dir, p.basename(path));
      if (temporary.any((t) => p.isWithin(t, path))) {
        try {
          await source.rename(target);
          kept[path] = target;
          continue;
        } on FileSystemException {
          // Another volume: copy below.
        }
      }
      final partial = '$target.part';
      try {
        await source.copy(partial);
        await File(partial).rename(target);
      } on Object {
        final rest = File(partial);
        if (await rest.exists()) await rest.delete();
        rethrow;
      }
      kept[path] = target;
    }
    return kept;
  }

  static Future<String> _freeName(Directory dir, String name) async {
    final stem = p.basenameWithoutExtension(name);
    final extension = p.extension(name);
    for (var i = 1; ; i++) {
      final path = p.join(dir.path, i == 1 ? name : '$stem $i$extension');
      if (!await File(path).exists()) return path;
    }
  }

  /// Whether [path] is a stored [reference] to a file in a vault.
  static bool isReference(String path) => path.startsWith(_scheme);

  /// What a document stores for [path]: a reference that survives a move of
  /// the app's folder for a file directly in [folder], else the path itself.
  static String reference(Directory folder, String path) =>
      p.equals(p.dirname(path), folder.path)
      ? '$_scheme${p.basename(path)}'
      : path;

  /// The path behind a stored [reference]. Paths that older versions saved
  /// in an iOS app folder that has moved since are pointed at the new one.
  static String resolve(Directory folder, String reference) {
    if (reference.startsWith(_scheme)) {
      final name = p.basename(reference.substring(_scheme.length));
      return p.join(folder.path, name);
    }
    final old = _container.firstMatch(reference);
    final current = _container.firstMatch(folder.path);
    if (old == null || current == null) return reference;
    return '${current.group(1)}/${old.group(2)}';
  }

  static final _container = RegExp(
    r'^(.*/Containers/Data/Application/[0-9A-Fa-f-]{36})/(.*)$',
  );

  /// Deletes the files of [document] that are not among [paths], such as
  /// those of clips removed since it was last opened.
  Future<void> prune(String document, Iterable<String> paths) async {
    final dir = await folder(document);
    if (!await dir.exists()) return;
    final used = {for (final path in paths) p.canonicalize(path)};
    await for (final file in dir.list()) {
      if (file is File && !used.contains(p.canonicalize(file.path))) {
        await file.delete();
      }
    }
  }

  /// Deletes everything kept for [document].
  Future<void> delete(String document) async {
    final dir = await folder(document);
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
