import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class OutputPaths {
  static final _unsafeStemCharacters = RegExp(r'[^A-Za-z0-9._ -]+');
  static final _emptyStemCharacters = RegExp(r'[._ -]');
  static final _edgeStemCharacters = RegExp(r'^[._ -]+|[._ -]+$');
  static final _safeExtensionPattern = RegExp(r'^[a-z0-9]{1,8}$');

  static Future<Directory> outputDirectory() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'AquaRecover Exports'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<String> forImage(
    String inputPath, {
    String extension = 'jpg',
    bool temporary = false,
    bool beforeAfter = false,
  }) {
    return _forMedia(
      inputPath,
      extension: extension,
      suffix: beforeAfter ? 'aqua_before_after' : 'aqua',
      temporary: temporary,
    );
  }

  static Future<String> forVideo(
    String inputPath, {
    String extension = 'mp4',
    bool temporary = false,
  }) {
    return _forMedia(
      inputPath,
      extension: extension,
      suffix: 'aqua',
      temporary: temporary,
    );
  }

  static Future<String> forIntermediatePng(
    String inputPath, {
    String label = 'raw_decode',
  }) async {
    final dir = await intermediateDirectory();
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
      RegExp(r'[:.]'),
      '-',
    );
    final stem = _safeStem(inputPath);
    return p.join(dir.path, '${stem}_${label}_$stamp.png');
  }

  static Future<Directory> intermediateDirectory() async {
    final base = await getTemporaryDirectory();
    final dir = Directory(p.join(base.path, 'AquaRecover Intermediates'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<String> _forMedia(
    String inputPath, {
    required String extension,
    required String suffix,
    required bool temporary,
  }) async {
    final dir = temporary
        ? await intermediateDirectory()
        : await outputDirectory();
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
      RegExp(r'[:.]'),
      '-',
    );
    final stem = _safeStem(inputPath);
    final safeExtension = _safeExtension(extension);
    return p.join(dir.path, '${stem}_${suffix}_$stamp.$safeExtension');
  }

  /// [name] as a file name without extension: every script's letters stay,
  /// characters some file system forbids go, and long names are cut.
  static String fileStem(String name, {String fallback = 'AquaRecover movie'}) {
    final clean = name
        .replaceAll(RegExp(r'[\x00-\x1f\x7f<>:"/\\|?*]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (clean.isEmpty) return fallback;
    // File systems count 255 bytes, and a letter takes up to four.
    final short = String.fromCharCodes(clean.runes.take(50)).trimRight();
    return short;
  }

  static String _safeStem(String inputPath) {
    final rawStem = p.basenameWithoutExtension(inputPath).trim();
    final sanitized = rawStem.replaceAll(_unsafeStemCharacters, '_').trim();
    final compact = sanitized
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(_edgeStemCharacters, '');
    final nonEmpty = compact.replaceAll(_emptyStemCharacters, '').isEmpty
        ? 'media'
        : compact;
    return nonEmpty.length > 80 ? nonEmpty.substring(0, 80) : nonEmpty;
  }

  static String _safeExtension(String extension) {
    final sanitized = extension.toLowerCase().replaceFirst(RegExp(r'^\.+'), '');
    if (!_safeExtensionPattern.hasMatch(sanitized)) {
      throw FormatException('Unsafe output extension: $extension');
    }
    return sanitized;
  }
}
