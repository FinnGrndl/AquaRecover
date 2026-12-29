import 'dart:async';
import 'dart:io';

/// Replaces whole files so that a crash never leaves half of one behind.
///
/// Work under the same key runs one after the other, in the order it was
/// asked for, even when it comes from different store instances. Without
/// that, two saves in quick succession would share the temporary file and
/// the older one could win.
abstract final class AtomicFileWriter {
  static final Map<String, Future<void>> _pending = {};

  /// Writes [contents] to the file [resolve] returns, after all earlier work
  /// under [key].
  static Future<void> writeString(
    String key,
    Future<File> Function() resolve,
    String contents,
  ) => run(key, () async => replace(await resolve(), contents));

  /// Replaces [file] in one step. Call it inside [run].
  static Future<void> replace(File file, String contents) async {
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(contents, flush: true);
    await temp.rename(file.path);
  }

  /// Runs [action], such as a delete, in turn with the writes under [key].
  static Future<void> run(String key, Future<void> Function() action) {
    final previous = _pending[key];
    // A failed write is reported to its own caller only.
    final next = previous == null
        ? action()
        : previous.catchError((Object _) {}).then((_) => action());
    _pending[key] = next;
    return next.whenComplete(() {
      if (identical(_pending[key], next)) _pending.remove(key);
    });
  }

  /// Completes when all work asked for so far has ended, well or not.
  static Future<void> settled() async {
    await Future.wait([
      for (final work in _pending.values.toList())
        work.catchError((Object _) {}),
    ]);
  }
}
