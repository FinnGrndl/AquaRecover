import 'dart:math' as math;

import 'package:xml/xml.dart';

import 'dive_log.dart';

/// Reads the dives of a Subsurface logbook (`.ssrf` or `.xml`), including
/// the older layout with the place written on the dive. Pure: no I/O.
///
/// Subsurface writes metric values with their unit, such as `18.4 m`, and
/// times as `mm:ss min`.
DiveLog parseSubsurface(XmlElement root) {
  final sites = <DiveSite>[];
  for (final site in root.findAllElements('site')) {
    final id = site.getAttribute('uuid')?.trim();
    if (id == null || id.isEmpty) continue;
    final position = _position(site.getAttribute('gps'));
    sites.add(
      DiveSite(
        id: id,
        name: site.getAttribute('name')?.trim() ?? '',
        latitude: position?.$1,
        longitude: position?.$2,
      ),
    );
  }
  final siteIds = {for (final s in sites) s.id};

  final dives = <Dive>[];
  for (final dive in root.findAllElements('dive')) {
    final start = DateTime.tryParse(
      '${_padded(dive.getAttribute('date'), '-')}T'
      '${_padded(dive.getAttribute('time') ?? '00:00:00', ':')}',
    );
    if (start == null) continue;

    var siteId = dive.getAttribute('divesiteid')?.trim();
    if (!siteIds.contains(siteId)) siteId = null;
    final location = _text(dive, 'location');
    if (siteId == null && location != null) {
      siteId = sites
          .where((s) => s.name.toLowerCase() == location.toLowerCase())
          .firstOrNull
          ?.id;
      if (siteId == null) {
        final position = _position(
          _text(dive, 'gps') ??
              dive.getElement('location')?.getAttribute('gps'),
        );
        siteId = 'location${sites.length}';
        sites.add(
          DiveSite(
            id: siteId,
            name: location,
            latitude: position?.$1,
            longitude: position?.$2,
          ),
        );
      }
    }

    // A dive logged by two computers keeps the profile of the first. Older
    // files put the samples right on the dive.
    final computer =
        dive
            .findElements('divecomputer')
            .where((c) => c.findElements('sample').isNotEmpty)
            .firstOrNull ??
        dive.getElement('divecomputer') ??
        dive;
    final samples = <DiveSample>[
      for (final sample in computer.findElements('sample'))
        if (_seconds(sample.getAttribute('time')) case final t?)
          DiveSample(
            seconds: t,
            depth: _number(sample.getAttribute('depth')),
            temperature: _number(sample.getAttribute('temp')),
          ),
    ]..sort((a, b) => a.seconds.compareTo(b.seconds));

    final depth = computer.getElement('depth') ?? dive.getElement('depth');
    final temperatures = [
      _number(dive.getElement('divetemperature')?.getAttribute('water')),
      _number(computer.getElement('temperature')?.getAttribute('water')),
      _number(dive.getElement('temperature')?.getAttribute('water')),
    ].nonNulls;
    final sampled = [for (final s in samples) ?s.temperature];
    final depths = [for (final s in samples) ?s.depth];
    // Consumption can only be worked out for one open-circuit cylinder, so
    // the details of a rebreather or several cylinders are left out.
    final cylinders = dive.findElements('cylinder').toList();
    final mode = computer.getAttribute('dctype') ?? 'OC';
    final cylinder = cylinders.length == 1 && mode == 'OC'
        ? cylinders.single
        : null;
    final weights = [
      for (final w in dive.findElements('weightsystem'))
        ?_number(w.getAttribute('weight')),
    ];
    final duration =
        _seconds(dive.getAttribute('duration')) ??
        (samples.isEmpty ? null : samples.last.seconds);

    dives.add(
      Dive(
        id: 'dive${dives.length}',
        number: int.tryParse(dive.getAttribute('number')?.trim() ?? '') ?? 0,
        start: start,
        siteId: siteId,
        maxDepth:
            _number(depth?.getAttribute('max')) ??
            (depths.isEmpty ? null : depths.reduce(math.max)),
        duration: duration == null ? null : Duration(seconds: duration.round()),
        waterTemperature:
            temperatures.firstOrNull ??
            (sampled.isEmpty ? null : sampled.reduce(math.min)),
        buddy: _text(dive, 'buddy') ?? '',
        notes: _text(dive, 'notes') ?? '',
        samples: samples,
        tankVolume: _number(cylinder?.getAttribute('size')),
        startPressure: _number(cylinder?.getAttribute('start')),
        endPressure: _number(cylinder?.getAttribute('end')),
        // Subsurface leaves out air.
        oxygenPercent: cylinder == null
            ? null
            : _number(cylinder.getAttribute('o2')) ?? 21,
        weight: weights.isEmpty ? null : weights.reduce((a, b) => a + b),
        rating: (int.tryParse(dive.getAttribute('rating') ?? '') ?? 0).clamp(
          0,
          Dive.maxRating,
        ),
      ),
    );
  }
  return DiveLog(sites: sites, dives: dives);
}

/// Pads the parts of dates and times such as `2014-4-1` and `9:05:00`.
String _padded(String? text, String separator) => (text ?? '')
    .trim()
    .split(separator)
    .map((part) => part.padLeft(2, '0'))
    .join(separator);

String? _text(XmlElement parent, String name) {
  final text = parent.getElement(name)?.innerText.trim();
  return text == null || text.isEmpty ? null : text;
}

final _leadingNumber = RegExp(r'^\s*(-?\d+(?:\.\d+)?)');

/// The number in front of a unit.
double? _number(String? text) =>
    double.tryParse(_leadingNumber.firstMatch(text ?? '')?.group(1) ?? '');

/// `45:30 min`, `1:05:00` or `45 min` in seconds.
double? _seconds(String? text) {
  final parts = text?.replaceAll('min', '').trim().split(':');
  final numbers = [for (final p in parts ?? <String>[]) double.tryParse(p)];
  return switch (numbers) {
    [final double m] => m * 60,
    [final double m, final double s] => m * 60 + s,
    [final double h, final double m, final double s] => h * 3600 + m * 60 + s,
    _ => null,
  };
}

(double, double)? _position(String? text) {
  final parts = (text ?? '').trim().split(RegExp(r'[\s,]+'));
  if (parts.length != 2) return null;
  final lat = double.tryParse(parts[0]);
  final lon = double.tryParse(parts[1]);
  if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
    return null;
  }
  return (lat, lon);
}
