import 'dart:math' as math;
import 'dart:typed_data';

import 'dive_log.dart';

/// Thrown when a file is not a readable FIT activity.
class FitFormatException implements Exception {
  const FitFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads the dives in a Garmin FIT activity, as Descent watches record them
/// and Garmin Connect exports them. Pure: no I/O. Returns an empty log for
/// an activity that is not a dive.
DiveLog parseFitDives(Uint8List bytes) {
  final messages = _decode(bytes);
  Iterable<_Message> of(int number) =>
      messages.where((m) => m.number == number);

  // FIT times are UTC. The activity message also has the watch's wall-clock
  // time, which is what a logbook and most cameras use.
  Duration? offset;
  for (final activity in of(_activity)) {
    final utc = activity.integer(_timestamp);
    final local = activity.integer(5);
    if (utc != null && local != null) offset = Duration(seconds: local - utc);
  }
  DateTime wallClock(int seconds) {
    final utc = _epoch.add(Duration(seconds: seconds));
    if (offset == null) return utc.toLocal();
    final t = utc.add(offset);
    return DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second);
  }

  final summaries = of(_diveSummary).toList();
  final records = of(
    _record,
  ).where((m) => m.integer(_timestamp) != null).toList();
  final gas = of(
    _diveGas,
  ).where((m) => (m.integer(2) ?? 1) == 1 && m.integer(1) != null).firstOrNull;
  // Several tanks cannot be one start and end pressure.
  final tanks = of(_tankSummary).toList();
  final tank = tanks.length == 1 ? tanks.single : null;

  final sites = <DiveSite>[];
  final dives = <Dive>[];
  final sessions = of(_session).toList();
  for (final session in sessions) {
    final begin = session.integer(2);
    if (begin == null) continue;
    final elapsed = session.scaled(7, 1000);
    final end = elapsed == null ? null : begin + elapsed.ceil();
    final profile = [
      for (final r in records)
        if (r.integer(_timestamp)! case final t
            when t >= begin && (end == null || t <= end))
          DiveSample(
            seconds: (t - begin).toDouble(),
            depth: r.scaled(92, 1000),
            temperature: r.integer(13)?.toDouble(),
          ),
    ]..sort((a, b) => a.seconds.compareTo(b.seconds));

    // The summary of this session names it; older files only have one. With
    // several sessions it would turn a swim beside the dive into a dive.
    final summary =
        summaries
            .where(
              (m) =>
                  m.integer(0) == _session &&
                  m.integer(1) == session.integer(_messageIndex),
            )
            .firstOrNull ??
        (sessions.length == 1 ? summaries.firstOrNull : null);
    final isDive =
        session.integer(5) == _divingSport ||
        summary != null ||
        profile.any((s) => s.depth != null);
    if (!isDive) continue;

    final depths = [for (final s in profile) ?s.depth];
    final temperatures = [for (final s in profile) ?s.temperature];
    // The watch keeps recording at the surface, so the dive ends with the
    // last reading below it.
    final underWater = profile.where((s) => (s.depth ?? 0) > .5).lastOrNull;
    final seconds = underWater?.seconds ?? summary?.scaled(11, 1000) ?? elapsed;

    String? siteId;
    final position =
        _position(session, 3, 4) ??
        records.map((r) => _position(r, 0, 1)).nonNulls.firstOrNull;
    if (position != null) {
      siteId = 'site${sites.length + 1}';
      sites.add(
        DiveSite(
          id: siteId,
          name: '',
          latitude: position.$1,
          longitude: position.$2,
        ),
      );
    }

    dives.add(
      Dive(
        id: 'fit${dives.length + 1}',
        number: summary?.integer(10) ?? session.integer(156) ?? 0,
        start: wallClock(begin),
        siteId: siteId,
        maxDepth:
            summary?.scaled(3, 1000) ??
            session.scaled(141, 1000) ??
            (depths.isEmpty ? null : depths.reduce(math.max)),
        duration: seconds == null ? null : Duration(seconds: seconds.round()),
        waterTemperature: temperatures.isEmpty
            ? session.integer(150)?.toDouble()
            : temperatures.reduce(math.min),
        oxygenPercent: gas?.integer(1)?.toDouble(),
        startPressure: tank?.scaled(1, 100),
        endPressure: tank?.scaled(2, 100),
        samples: profile
            .where((s) => s.depth != null || s.temperature != null)
            .toList(),
      ),
    );
  }
  return DiveLog(sites: sites, dives: dives);
}

/// Whether [bytes] start like a FIT file.
bool isFit(Uint8List bytes) =>
    bytes.length >= 12 && String.fromCharCodes(bytes, 8, 12) == '.FIT';

/// FIT counts seconds from here.
final _epoch = DateTime.utc(1989, 12, 31);

const _session = 18;
const _record = 20;
const _activity = 34;
const _diveGas = 259;
const _diveSummary = 268;
const _tankSummary = 323;
const _timestamp = 253;
const _messageIndex = 254;
const _divingSport = 53;

(double, double)? _position(_Message m, int latitude, int longitude) {
  final lat = m.integer(latitude);
  final lon = m.integer(longitude);
  if (lat == null || lon == null || (lat == 0 && lon == 0)) return null;
  // Semicircles: 2^31 is 180 degrees.
  const degrees = 180 / 2147483648;
  double round(double v) => (v * 1e6).roundToDouble() / 1e6;
  return (round(lat * degrees), round(lon * degrees));
}

/// A data message with its valid integer fields by field number.
class _Message {
  const _Message(this.number, this._fields);

  final int number;
  final Map<int, int> _fields;

  int? integer(int field) => _fields[field];

  double? scaled(int field, int scale) {
    final value = _fields[field];
    return value == null ? null : value / scale;
  }
}

class _Definition {
  const _Definition(this.number, this.endian, this.fields, this.skip);

  final int number;
  final Endian endian;
  final List<({int number, int size, int type})> fields;

  /// Bytes of developer fields after the standard ones.
  final int skip;
}

/// Decodes every data message. Only integers are kept: no field the logbook
/// reads is text or floating point. A file cut off in the middle, as after an
/// empty battery, gives the messages up to there.
List<_Message> _decode(Uint8List bytes) {
  if (!isFit(bytes)) {
    throw const FitFormatException('The file is not a FIT activity.');
  }
  final data = ByteData.sublistView(bytes);
  final messages = <_Message>[];
  var offset = 0;
  // Files can be chained one after the other.
  while (offset + 12 <= bytes.length && isFit(bytes.sublist(offset))) {
    final header = bytes[offset];
    final size = data.getUint32(offset + 4, Endian.little);
    final start = offset + header;
    final end = math.min(start + size, bytes.length);
    if (header < 12 || start > bytes.length) break;
    try {
      _decodeRecords(data, start, end, messages);
    } on RangeError {
      break;
    }
    offset = start + size + 2;
  }
  return messages;
}

void _decodeRecords(
  ByteData data,
  int start,
  int end,
  List<_Message> messages,
) {
  final definitions = <int, _Definition>{};
  int? lastTimestamp;
  var at = start;
  while (at < end) {
    final header = data.getUint8(at++);
    final compressed = header & 0x80 != 0;
    final local = compressed ? (header >> 5) & 3 : header & 0x0f;
    if (!compressed && header & 0x40 != 0) {
      final endian = data.getUint8(at + 1) == 0 ? Endian.little : Endian.big;
      final number = data.getUint16(at + 2, endian);
      final count = data.getUint8(at + 4);
      at += 5;
      final fields = [
        for (var i = 0; i < count; i++)
          (
            number: data.getUint8(at + i * 3),
            size: data.getUint8(at + i * 3 + 1),
            type: data.getUint8(at + i * 3 + 2),
          ),
      ];
      at += count * 3;
      var skip = 0;
      if (header & 0x20 != 0) {
        final developer = data.getUint8(at++);
        for (var i = 0; i < developer; i++) {
          skip += data.getUint8(at + i * 3 + 1);
        }
        at += developer * 3;
      }
      definitions[local] = _Definition(number, endian, fields, skip);
      continue;
    }
    final definition = definitions[local];
    if (definition == null) {
      throw const FitFormatException('The FIT file is damaged.');
    }
    final length =
        definition.fields.fold(0, (sum, f) => sum + f.size) + definition.skip;
    if (at + length > end) return;
    final values = <int, int>{};
    for (final field in definition.fields) {
      final value = _integer(data, at, field.size, field.type, definition);
      if (value != null) values[field.number] = value;
      at += field.size;
    }
    at += definition.skip;
    if (compressed && lastTimestamp != null) {
      final low = header & 0x1f;
      var time = (lastTimestamp & ~0x1f) | low;
      if (time < lastTimestamp) time += 0x20;
      values[_timestamp] = time;
    }
    lastTimestamp = values[_timestamp] ?? lastTimestamp;
    messages.add(_Message(definition.number, values));
  }
}

/// The value of an integer field, or `null` for text, floats, arrays, and
/// the "invalid" marker each type reserves for a missing value.
int? _integer(ByteData data, int at, int size, int type, _Definition d) {
  final (int value, int width, int invalid) = switch (type & 0x1f) {
    0 || 2 || 13 => (data.getUint8(at), 1, 0xff),
    1 => (data.getInt8(at), 1, 0x7f),
    3 when size >= 2 => (data.getInt16(at, d.endian), 2, 0x7fff),
    4 when size >= 2 => (data.getUint16(at, d.endian), 2, 0xffff),
    5 when size >= 4 => (data.getInt32(at, d.endian), 4, 0x7fffffff),
    6 when size >= 4 => (data.getUint32(at, d.endian), 4, 0xffffffff),
    10 => (data.getUint8(at), 1, 0),
    11 when size >= 2 => (data.getUint16(at, d.endian), 2, 0),
    12 when size >= 4 => (data.getUint32(at, d.endian), 4, 0),
    _ => (0, -1, 0),
  };
  return width == size && value != invalid ? value : null;
}
