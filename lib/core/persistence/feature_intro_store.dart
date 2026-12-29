import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'first_run_tutorial_store.dart';

/// Remembers which short feature explanations someone has already seen,
/// so each shows only the first time its screen opens.
abstract interface class FeatureIntroStore {
  Future<bool> isSeen(String id);

  Future<void> markSeen(String id);

  /// Shows every explanation again on its next opening.
  Future<void> resetAll();
}

/// Keeps one empty marker file per explanation next to the tour's marker.
/// Nothing leaves the device.
class FileFeatureIntroStore implements FeatureIntroStore {
  FileFeatureIntroStore({
    ApplicationSupportDirectoryProvider? directoryProvider,
  }) : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  final ApplicationSupportDirectoryProvider _directoryProvider;

  @override
  Future<bool> isSeen(String id) async => (await _marker(id)).exists();

  @override
  Future<void> markSeen(String id) async {
    final marker = await _marker(id);
    await marker.parent.create(recursive: true);
    await marker.writeAsString('seen\n', flush: true);
  }

  @override
  Future<void> resetAll() async {
    final folder = await _folder();
    if (!await folder.exists()) return;
    await for (final entry in folder.list()) {
      if (entry is File && p.basename(entry.path).startsWith('intro-')) {
        await entry.delete();
      }
    }
  }

  Future<Directory> _folder() async {
    final support = await _directoryProvider();
    return Directory(p.join(support.path, 'AquaRecover', 'Onboarding'));
  }

  Future<File> _marker(String id) async =>
      File(p.join((await _folder()).path, 'intro-$id.seen'));
}

/// Keeps the seen explanations in memory, for tests and previews.
class MemoryFeatureIntroStore implements FeatureIntroStore {
  final Set<String> seen = {};

  @override
  Future<bool> isSeen(String id) async => seen.contains(id);

  @override
  Future<void> markSeen(String id) async => seen.add(id);

  @override
  Future<void> resetAll() async => seen.clear();
}
