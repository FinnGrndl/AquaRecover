import 'dart:math' as math;

import 'dive_log.dart';

/// A photo or video that might belong to a dive.
class MediaCandidate {
  const MediaCandidate({
    this.assetId,
    this.path,
    required this.isVideo,
    required this.capturedAt,
  });

  final String? assetId;
  final String? path;
  final bool isVideo;
  final DateTime capturedAt;
}

/// Depth in metres [at] a moment of [dive], interpolated between profile
/// samples. `null` when the dive has no depth profile or [at] lies outside
/// it.
double? depthAt(Dive dive, DateTime at) {
  final samples = [
    for (final s in dive.samples)
      if (s.depth != null) s,
  ];
  if (samples.isEmpty) return null;
  final t = at.difference(dive.start).inMilliseconds / 1000;
  if (t < samples.first.seconds || t > samples.last.seconds) return null;
  for (var i = 1; i < samples.length; i++) {
    final a = samples[i - 1];
    final b = samples[i];
    if (t > b.seconds) continue;
    final span = b.seconds - a.seconds;
    if (span <= 0) return b.depth;
    final f = (t - a.seconds) / span;
    return a.depth! + (b.depth! - a.depth!) * f;
  }
  return samples.last.depth;
}

/// What the dive computer of [dive] measured while a clip was filmed that
/// began [at] a moment and runs for [seconds]: depth and the latest known
/// temperature, by clip time. A photo ([seconds] 0) has one reading. At most
/// [maxCount] evenly spaced readings; those outside the profile are left out.
List<({double seconds, double depth, double? temperature})> readingsDuring(
  Dive dive,
  DateTime at, {
  double seconds = 0,
  int maxCount = 600,
}) {
  final temperatures = [
    for (final s in dive.samples)
      if (s.temperature != null) s,
  ];
  final offset = at.difference(dive.start).inMilliseconds / 1000;
  final step = math.max(1.0, seconds / maxCount);
  final readings = <({double seconds, double depth, double? temperature})>[];
  var next = 0;
  for (var i = 0; i * step <= seconds && i < maxCount; i++) {
    final t = i * step;
    final depth = depthAt(
      dive,
      at.add(Duration(milliseconds: (t * 1000).round())),
    );
    if (depth == null) continue;
    while (next < temperatures.length &&
        temperatures[next].seconds <= offset + t) {
      next++;
    }
    readings.add((
      seconds: t,
      depth: depth,
      temperature: next > 0
          ? temperatures[next - 1].temperature
          : temperatures.firstOrNull?.temperature ?? dive.waterTemperature,
    ));
  }
  return readings;
}

/// [dive] with the depth of its media read from its profile again, for when
/// its start time changed. Without a depth profile nothing changes.
Dive withMediaDepths(Dive dive) {
  if (dive.media.isEmpty || !dive.samples.any((s) => s.depth != null)) {
    return dive;
  }
  return dive.copyWith(
    media: [
      for (final m in dive.media)
        m.capturedAt == null
            ? m
            : DiveMedia(
                assetId: m.assetId,
                path: m.path,
                isVideo: m.isVideo,
                capturedAt: m.capturedAt,
                depth: depthAt(dive, m.capturedAt!),
              ),
    ],
  );
}

/// Links each candidate to the dive it was captured during, within [margin]
/// before descent and after surfacing. Media already on a dive is not
/// added twice. Returns the updated dives (only those that changed) and how
/// many links were made.
(List<Dive>, int) matchMediaToDives(
  List<Dive> dives,
  Iterable<MediaCandidate> candidates, {
  Duration margin = const Duration(minutes: 2),
}) {
  final updated = <String, Dive>{};
  var linked = 0;
  for (final candidate in candidates) {
    for (final original in dives) {
      final dive = updated[original.id] ?? original;
      if (dive.duration == null) continue;
      final from = dive.start.subtract(margin);
      final to = dive.end.add(margin);
      final at = candidate.capturedAt;
      if (at.isBefore(from) || at.isAfter(to)) continue;
      final media = DiveMedia(
        assetId: candidate.assetId,
        path: candidate.path,
        isVideo: candidate.isVideo,
        capturedAt: at,
        depth: depthAt(dive, at),
      );
      if (dive.media.any((m) => m.key == media.key)) break;
      updated[dive.id] = dive.copyWith(media: [...dive.media, media]);
      linked++;
      break;
    }
  }
  return (updated.values.toList(), linked);
}
