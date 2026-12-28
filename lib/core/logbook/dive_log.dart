import 'dart:math' as math;

import '../timeline/timeline_json.dart';

/// One reading of a dive computer profile, [seconds] after the dive started.
class DiveSample {
  const DiveSample({required this.seconds, this.depth, this.temperature});

  final double seconds;

  /// Metres below the surface.
  final double? depth;

  /// Degrees Celsius.
  final double? temperature;

  Map<String, Object?> toJson() => {
    't': seconds,
    if (depth != null) 'd': depth,
    if (temperature != null) 'c': temperature,
  };

  factory DiveSample.fromJson(Map<String, Object?> json) => DiveSample(
    seconds: jsonDouble(json, 't', 0),
    depth: jsonOptionalDouble(json, 'd'),
    temperature: jsonOptionalDouble(json, 'c'),
  );
}

/// A photo or video linked to a dive: [assetId] names a photo-library asset
/// and [path] a file the user chose, or the copy `DiveMediaVault` keeps of it.
class DiveMedia {
  const DiveMedia({
    this.assetId,
    this.path,
    required this.isVideo,
    this.capturedAt,
    this.depth,
  }) : assert(assetId != null || path != null);

  final String? assetId;
  final String? path;
  final bool isVideo;
  final DateTime? capturedAt;

  /// Depth in metres at [capturedAt], when the dive has a profile.
  final double? depth;

  /// Identifies the medium across dives.
  String get key => assetId != null ? 'asset:$assetId' : 'file:$path';

  DiveMedia withPath(String path) => DiveMedia(
    path: path,
    isVideo: isVideo,
    capturedAt: capturedAt,
    depth: depth,
  );

  Map<String, Object?> toJson() => {
    if (assetId != null) 'assetId': assetId,
    if (path != null) 'path': path,
    'video': isVideo,
    if (capturedAt != null) 'capturedAt': capturedAt!.toIso8601String(),
    if (depth != null) 'depth': depth,
  };

  static DiveMedia? fromJson(Map<String, Object?> json) {
    final assetId = json['assetId'];
    final path = json['path'];
    if (assetId is! String && path is! String) return null;
    return DiveMedia(
      assetId: assetId is String ? assetId : null,
      path: path is String ? path : null,
      isVideo: json['video'] == true,
      capturedAt: _date(json['capturedAt']),
      depth: jsonOptionalDouble(json, 'depth'),
    );
  }
}

class DiveSite {
  const DiveSite({
    required this.id,
    required this.name,
    this.latitude,
    this.longitude,
    this.updatedAt,
  });

  final String id;
  final String name;
  final double? latitude;
  final double? longitude;

  /// When the site last changed on any device, in UTC.
  final DateTime? updatedAt;

  bool get hasPosition => latitude != null && longitude != null;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (latitude != null) 'lat': latitude,
    if (longitude != null) 'lon': longitude,
    if (updatedAt != null) 'updatedAt': updatedAt!.toUtc().toIso8601String(),
  };

  static DiveSite? fromJson(Map<String, Object?> json) {
    final id = json['id'];
    if (id is! String) return null;
    final name = json['name'];
    return DiveSite(
      id: id,
      name: name is String ? name : '',
      latitude: jsonOptionalDouble(json, 'lat'),
      longitude: jsonOptionalDouble(json, 'lon'),
      updatedAt: _date(json['updatedAt'])?.toUtc(),
    );
  }
}

class Dive {
  const Dive({
    required this.id,
    required this.number,
    required this.start,
    this.siteId,
    this.maxDepth,
    this.duration,
    this.waterTemperature,
    this.buddy = '',
    this.notes = '',
    this.samples = const [],
    this.media = const [],
    this.tankVolume,
    this.startPressure,
    this.endPressure,
    this.oxygenPercent,
    this.visibility,
    this.weight,
    this.rating = 0,
    this.sightings = const [],
    this.updatedAt,
  });

  static const maxRating = 5;

  final String id;
  final int number;

  /// Local wall-clock time of the descent, as dive computers and cameras
  /// record it.
  final DateTime start;
  final String? siteId;

  /// Metres.
  final double? maxDepth;
  final Duration? duration;

  /// Degrees Celsius.
  final double? waterTemperature;
  final String buddy;
  final String notes;
  final List<DiveSample> samples;
  final List<DiveMedia> media;

  /// Water volume of the cylinder in litres.
  final double? tankVolume;

  /// Cylinder pressure in bar before and after the dive.
  final double? startPressure, endPressure;

  /// Oxygen share of the breathing gas; `null` when not logged.
  final double? oxygenPercent;

  /// Horizontal visibility in metres.
  final double? visibility;

  /// Lead in kilograms.
  final double? weight;

  /// 1 to [maxRating] stars, or 0 without a rating.
  final int rating;

  /// Animals and other finds, as the diver wrote them.
  final List<String> sightings;

  /// When the entry last changed on any device, in UTC.
  final DateTime? updatedAt;

  DateTime get end => start.add(duration ?? Duration.zero);

  /// Mean depth in metres, weighted by time; `null` without a profile.
  double? get averageDepth {
    var area = 0.0;
    var span = 0.0;
    DiveSample? previous;
    for (final sample in samples) {
      if (sample.depth == null) continue;
      if (previous != null) {
        final seconds = sample.seconds - previous.seconds;
        area += seconds * (sample.depth! + previous.depth!) / 2;
        span += seconds;
      }
      previous = sample;
    }
    return span > 0 ? area / span : null;
  }

  /// Gas used at the surface, in litres per minute. Needs the cylinder, both
  /// pressures, the duration and a profile. Treats the gas as ideal, which
  /// is within a few percent up to 200 bar.
  double? get surfaceAirConsumption {
    final depth = averageDepth;
    final minutes = (duration?.inSeconds ?? 0) / 60;
    if (tankVolume == null ||
        startPressure == null ||
        endPressure == null ||
        depth == null ||
        minutes <= 0) {
      return null;
    }
    final litres = tankVolume! * (startPressure! - endPressure!);
    if (litres <= 0) return null;
    return litres / minutes / (1 + depth / 10);
  }

  Dive copyWith({
    String? id,
    int? number,
    DateTime? start,
    String? siteId,
    double? maxDepth,
    Duration? duration,
    double? waterTemperature,
    String? buddy,
    String? notes,
    List<DiveSample>? samples,
    List<DiveMedia>? media,
    double? tankVolume,
    double? startPressure,
    double? endPressure,
    double? oxygenPercent,
    double? visibility,
    double? weight,
    int? rating,
    List<String>? sightings,
    DateTime? updatedAt,
    bool clearSite = false,
  }) => Dive(
    id: id ?? this.id,
    number: number ?? this.number,
    start: start ?? this.start,
    siteId: clearSite ? null : siteId ?? this.siteId,
    maxDepth: maxDepth ?? this.maxDepth,
    duration: duration ?? this.duration,
    waterTemperature: waterTemperature ?? this.waterTemperature,
    buddy: buddy ?? this.buddy,
    notes: notes ?? this.notes,
    samples: samples ?? this.samples,
    media: media ?? this.media,
    tankVolume: tankVolume ?? this.tankVolume,
    startPressure: startPressure ?? this.startPressure,
    endPressure: endPressure ?? this.endPressure,
    oxygenPercent: oxygenPercent ?? this.oxygenPercent,
    visibility: visibility ?? this.visibility,
    weight: weight ?? this.weight,
    rating: rating ?? this.rating,
    sightings: sightings ?? this.sightings,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'number': number,
    'start': start.toIso8601String(),
    if (siteId != null) 'siteId': siteId,
    if (maxDepth != null) 'maxDepth': maxDepth,
    if (duration != null) 'durationSeconds': duration!.inSeconds,
    if (waterTemperature != null) 'waterTemperature': waterTemperature,
    if (buddy.isNotEmpty) 'buddy': buddy,
    if (notes.isNotEmpty) 'notes': notes,
    if (samples.isNotEmpty) 'samples': [for (final s in samples) s.toJson()],
    if (media.isNotEmpty) 'media': [for (final m in media) m.toJson()],
    'tankVolume': ?tankVolume,
    'startPressure': ?startPressure,
    'endPressure': ?endPressure,
    'oxygenPercent': ?oxygenPercent,
    'visibility': ?visibility,
    'weight': ?weight,
    if (rating > 0) 'rating': rating,
    if (sightings.isNotEmpty) 'sightings': sightings,
    if (updatedAt != null) 'updatedAt': updatedAt!.toUtc().toIso8601String(),
  };

  static Dive? fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final start = _date(json['start']);
    if (id is! String || start == null) return null;
    final seconds = json['durationSeconds'];
    final buddy = json['buddy'];
    final notes = json['notes'];
    final siteId = json['siteId'];
    return Dive(
      id: id,
      number: jsonInt(json, 'number', 0),
      start: start,
      siteId: siteId is String ? siteId : null,
      maxDepth: jsonOptionalDouble(json, 'maxDepth'),
      duration: seconds is num ? Duration(seconds: seconds.toInt()) : null,
      waterTemperature: jsonOptionalDouble(json, 'waterTemperature'),
      buddy: buddy is String ? buddy : '',
      notes: notes is String ? notes : '',
      samples: [
        for (final s in jsonMaps(json, 'samples')) DiveSample.fromJson(s),
      ],
      media: [for (final m in jsonMaps(json, 'media')) ?DiveMedia.fromJson(m)],
      tankVolume: jsonOptionalDouble(json, 'tankVolume'),
      startPressure: jsonOptionalDouble(json, 'startPressure'),
      endPressure: jsonOptionalDouble(json, 'endPressure'),
      oxygenPercent: jsonOptionalDouble(json, 'oxygenPercent'),
      visibility: jsonOptionalDouble(json, 'visibility'),
      weight: jsonOptionalDouble(json, 'weight'),
      rating: jsonInt(json, 'rating', 0).clamp(0, maxRating),
      sightings: [
        if (json['sightings'] case final List<Object?> names)
          for (final name in names)
            if (name is String && name.trim().isNotEmpty) name.trim(),
      ],
      updatedAt: _date(json['updatedAt'])?.toUtc(),
    );
  }
}

/// Every site and dive on the device.
class DiveLog {
  const DiveLog({
    this.sites = const [],
    this.dives = const [],
    this.deleted = const {},
  });

  final List<DiveSite> sites;

  /// Newest first.
  final List<Dive> dives;

  /// When each deleted dive was deleted, by id, so that a sync with another
  /// device does not bring it back.
  final Map<String, DateTime> deleted;

  DiveSite? site(String? id) {
    for (final site in sites) {
      if (site.id == id) return site;
    }
    return null;
  }

  List<Dive> divesAt(String siteId) => [
    for (final dive in dives)
      if (dive.siteId == siteId) dive,
  ];

  /// Dives whose number, site, buddy, notes or sightings contain every word
  /// of [query], in list order.
  List<Dive> search(String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return dives;
    return [
      for (final dive in dives)
        if ([
              '#${dive.number}',
              site(dive.siteId)?.name ?? '',
              dive.buddy,
              dive.notes,
              ...dive.sightings,
              '${dive.start.year}',
            ].join('\n').toLowerCase()
            case final text when words.every(text.contains))
          dive,
    ];
  }

  int get nextNumber =>
      dives.fold(0, (max, d) => d.number > max ? d.number : max) + 1;

  /// Adds or replaces [dive] (by id) and keeps the newest-first order.
  DiveLog withDive(Dive dive) => DiveLog(
    sites: sites,
    dives: _sorted([
      for (final d in dives)
        if (d.id != dive.id) d,
      dive,
    ]),
    deleted: {...deleted}..remove(dive.id),
  );

  DiveLog withoutDive(String id, {DateTime? at}) => DiveLog(
    sites: sites,
    dives: [
      for (final d in dives)
        if (d.id != id) d,
    ],
    deleted: {...deleted, id: (at ?? DateTime.now()).toUtc()},
  );

  DiveLog withSite(DiveSite site) => DiveLog(
    sites: [
      for (final s in sites)
        if (s.id != site.id) s,
      site,
    ],
    dives: dives,
    deleted: deleted,
  );

  /// Merges imported dives and sites. A dive that starts at the same minute
  /// as one already logged is skipped, so importing a log twice is harmless.
  /// Sites with the same name are reused, and a position without a name joins
  /// the nearest site within [_sameSiteMeters]. Returns the merged log and
  /// how many dives were new.
  /// [at] is noted as the time of the change.
  (DiveLog, int) merge(DiveLog imported, {DateTime? at}) {
    final siteIds = <String, String>{};
    final mergedSites = [...sites];
    for (final site in imported.sites) {
      final name = site.name.trim().toLowerCase();
      final existing = name.isEmpty
          ? _nearest(mergedSites, site)
          : mergedSites
                .where((s) => s.name.trim().toLowerCase() == name)
                .firstOrNull;
      if (existing != null) {
        siteIds[site.id] = existing.id;
        if (!existing.hasPosition && site.hasPosition) {
          mergedSites[mergedSites.indexOf(existing)] = DiveSite(
            id: existing.id,
            name: existing.name,
            latitude: site.latitude,
            longitude: site.longitude,
            updatedAt: at,
          );
        }
      } else {
        final id = uniqueId('s', {for (final s in mergedSites) s.id});
        siteIds[site.id] = id;
        mergedSites.add(
          DiveSite(
            id: id,
            name: site.name,
            latitude: site.latitude,
            longitude: site.longitude,
            updatedAt: at,
          ),
        );
      }
    }
    // Programs round the start differently, so a minute's distance decides and
    // not the minute on the clock.
    final starts = <int, List<DateTime>>{};
    void know(DateTime t) => (starts[_minute(t)] ??= []).add(t);
    bool known(DateTime t) => [
      for (var i = -1; i <= 1; i++) ...?starts[_minute(t) + i],
    ].any((other) => t.difference(other).inSeconds.abs() < 60);
    dives.map((d) => d.start).forEach(know);
    final ids = {for (final d in dives) d.id};
    final added = <Dive>[];
    for (final dive in imported.dives) {
      if (known(dive.start)) continue;
      know(dive.start);
      final id = uniqueId('d', ids);
      ids.add(id);
      added.add(
        dive.copyWith(
          id: id,
          siteId: siteIds[dive.siteId],
          clearSite: siteIds[dive.siteId] == null,
          updatedAt: at,
        ),
      );
    }
    return (
      DiveLog(
        sites: mergedSites,
        dives: _sorted([...dives, ...added]),
        deleted: deleted,
      ),
      added.length,
    );
  }

  Map<String, Object?> toJson() => {
    'version': 1,
    'sites': [for (final s in sites) s.toJson()],
    'dives': [for (final d in dives) d.toJson()],
    if (deleted.isNotEmpty)
      'deleted': {
        for (final MapEntry(:key, :value) in deleted.entries)
          key: value.toUtc().toIso8601String(),
      },
  };

  factory DiveLog.fromJson(Map<String, Object?> json) => DiveLog(
    sites: [for (final s in jsonMaps(json, 'sites')) ?DiveSite.fromJson(s)],
    dives: _sorted([
      for (final d in jsonMaps(json, 'dives')) ?Dive.fromJson(d),
    ]),
    deleted: {
      for (final MapEntry(:key, :value)
          in (jsonMap(json, 'deleted') ?? const {}).entries)
        key: ?_date(value)?.toUtc(),
    },
  );

  static List<Dive> _sorted(List<Dive> dives) =>
      dives..sort((a, b) => b.start.compareTo(a.start));

  /// Boats anchor and watches find their first fix within this distance.
  static const _sameSiteMeters = 200.0;

  static DiveSite? _nearest(List<DiveSite> sites, DiveSite to) {
    if (!to.hasPosition) return null;
    DiveSite? nearest;
    var best = _sameSiteMeters;
    for (final site in sites) {
      if (!site.hasPosition) continue;
      final meters = _meters(site, to);
      if (meters <= best) {
        best = meters;
        nearest = site;
      }
    }
    return nearest;
  }

  /// Distance on a flat map around the sites, exact enough for a few hundred
  /// metres.
  static double _meters(DiveSite a, DiveSite b) {
    const perDegree = 111320.0;
    final y = (a.latitude! - b.latitude!) * perDegree;
    final x =
        (a.longitude! - b.longitude!) *
        perDegree *
        math.cos(a.latitude! * math.pi / 180);
    return math.sqrt(x * x + y * y);
  }

  static int _minute(DateTime t) => t.millisecondsSinceEpoch ~/ 60000;
}

int _idCounter = 0;

/// A short id with [prefix] that is not in [taken].
String uniqueId(String prefix, Set<String> taken) {
  while (true) {
    final id =
        '$prefix${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
        '${(_idCounter++).toRadixString(36)}';
    if (!taken.contains(id)) return id;
  }
}

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
