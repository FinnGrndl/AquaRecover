import 'dive_log.dart';

/// Totals and records over a whole [DiveLog]. Dives without a value are left
/// out of the figure that needs it.
class DiveStatistics {
  const DiveStatistics._({
    required this.diveCount,
    required this.siteCount,
    required this.totalTime,
    required this.deepest,
    required this.longest,
    required this.coldest,
    required this.averageMaxDepth,
    required this.averageConsumption,
    required this.divesPerYear,
    required this.sightings,
    required this.topSites,
  });

  factory DiveStatistics.of(DiveLog log) {
    final dives = log.dives;

    /// The dive with the highest [value]; the earliest one wins a tie.
    Dive? highest(num? Function(Dive) value) {
      Dive? best;
      for (final dive in dives.reversed) {
        final v = value(dive);
        if (v == null) continue;
        if (best == null || v > value(best)!) best = dive;
      }
      return best;
    }

    double? mean(Iterable<double> values) =>
        values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;

    final perYear = <int, int>{};
    if (dives.isNotEmpty) {
      // Years without a dive stay visible as a gap.
      for (var y = dives.last.start.year; y <= dives.first.start.year; y++) {
        perYear[y] = 0;
      }
    }
    final perSite = <String, int>{};
    final species = <String, ({String name, int count})>{};
    for (final dive in dives) {
      perYear[dive.start.year] = perYear[dive.start.year]! + 1;
      final site = dive.siteId;
      if (site != null && log.site(site) != null) {
        perSite[site] = (perSite[site] ?? 0) + 1;
      }
      for (final key in {for (final s in dive.sightings) s.toLowerCase()}) {
        final name = dive.sightings.firstWhere((s) => s.toLowerCase() == key);
        final seen = species[key];
        species[key] = (
          name: seen?.name ?? name,
          count: (seen?.count ?? 0) + 1,
        );
      }
    }

    return DiveStatistics._(
      diveCount: dives.length,
      siteCount: perSite.length,
      totalTime: dives.fold(
        Duration.zero,
        (sum, d) => sum + (d.duration ?? Duration.zero),
      ),
      deepest: highest((d) => d.maxDepth),
      longest: highest((d) => d.duration?.inSeconds),
      coldest: highest(
        (d) => d.waterTemperature == null ? null : -d.waterTemperature!,
      ),
      averageMaxDepth: mean([for (final d in dives) ?d.maxDepth]),
      averageConsumption: mean([
        for (final d in dives) ?d.surfaceAirConsumption,
      ]),
      divesPerYear: perYear,
      sightings: species.values.toList()
        ..sort((a, b) {
          final byCount = b.count.compareTo(a.count);
          return byCount != 0
              ? byCount
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        }),
      topSites:
          [
            for (final MapEntry(:key, :value) in perSite.entries)
              (site: log.site(key)!, count: value),
          ]..sort((a, b) {
            final byCount = b.count.compareTo(a.count);
            return byCount != 0 ? byCount : a.site.name.compareTo(b.site.name);
          }),
    );
  }

  final int diveCount;

  /// Sites with at least one dive.
  final int siteCount;
  final Duration totalTime;
  final Dive? deepest, longest, coldest;
  final double? averageMaxDepth;

  /// Mean surface consumption in litres per minute.
  final double? averageConsumption;

  /// Every year from the first to the last dive, in order.
  final Map<int, int> divesPerYear;

  /// Each animal once, with the number of dives it was seen on.
  final List<({String name, int count})> sightings;
  final List<({DiveSite site, int count})> topSites;
}
