import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'dive_log.dart';
import 'fit.dart';
import 'subsurface.dart';
import 'uddf.dart';

/// Thrown when a file holds no dive log this app can read.
class DiveLogFormatException implements Exception {
  const DiveLogFormatException();

  String get message =>
      'The file is not a dive log AquaRecover can read. UDDF, Subsurface and '
      'Garmin FIT files work.';

  @override
  String toString() => message;
}

/// Reads a dive log of any supported format: UDDF, Subsurface, Garmin FIT,
/// or a ZIP of them, as Garmin Connect exports. The content decides, not the
/// file name.
DiveLog parseDiveLog(Uint8List bytes) {
  final log = _parse(bytes, insideZip: false);
  if (log == null || log.dives.isEmpty) throw const DiveLogFormatException();
  return log;
}

/// Reads [files] into one log. Files without a readable dive are skipped and
/// counted, unless none can be read.
(DiveLog, int skipped) parseDiveLogs(Iterable<Uint8List> files) {
  var log = const DiveLog();
  var skipped = 0;
  for (final bytes in files) {
    try {
      (log, _) = log.merge(parseDiveLog(bytes));
    } on DiveLogFormatException {
      skipped++;
    }
  }
  if (log.dives.isEmpty) throw const DiveLogFormatException();
  return (log, skipped);
}

/// `null` when the format is unknown or the file is damaged. Parsers of
/// damaged files also throw errors such as [RangeError], and one bad file
/// must not stop the good ones.
DiveLog? _parse(Uint8List bytes, {required bool insideZip}) {
  try {
    return _parseContent(bytes, insideZip: insideZip);
  } on Object {
    return null;
  }
}

DiveLog? _parseContent(Uint8List bytes, {required bool insideZip}) {
  if (isFit(bytes)) {
    return parseFitDives(bytes);
  }
  if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
    return insideZip ? null : _parseZip(bytes);
  }
  final root = XmlDocument.parse(decodeLogText(bytes)).rootElement;
  return switch (root.localName) {
    'uddf' => parseUddfDocument(root),
    'divelog' || 'dives' => parseSubsurface(root),
    _ => null,
  };
}

/// Larger entries are not dive logs; skipping them keeps a crafted archive
/// from filling the memory.
const _maxEntryBytes = 64 * 1024 * 1024;
const _logExtensions = ['.fit', '.uddf', '.ssrf', '.xml'];

DiveLog _parseZip(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  var log = const DiveLog();
  for (final file in archive.files) {
    final name = file.name.toLowerCase();
    if (!file.isFile ||
        file.size > _maxEntryBytes ||
        !_logExtensions.any(name.endsWith)) {
      continue;
    }
    final Uint8List? content;
    try {
      content = file.readBytes();
    } on Object {
      continue;
    }
    if (content == null) continue;
    final parsed = _parse(content, insideZip: true);
    if (parsed != null) (log, _) = log.merge(parsed);
  }
  return log;
}

/// The text of a dive log file: UTF-8 with or without a byte order mark,
/// UTF-16 with one, else Latin-1, which older logbook programs write.
String decodeLogText(Uint8List bytes) {
  if (bytes.length >= 2) {
    final mark = bytes[0] << 8 | bytes[1];
    if (mark == 0xfeff || mark == 0xfffe) {
      final data = ByteData.sublistView(bytes);
      final endian = mark == 0xfeff ? Endian.big : Endian.little;
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2) data.getUint16(i, endian),
      ]);
    }
  }
  try {
    // The decoder drops a UTF-8 byte order mark itself.
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}
