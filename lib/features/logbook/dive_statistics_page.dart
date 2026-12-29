import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../core/logbook/dive_log.dart';
import '../../core/logbook/dive_statistics.dart';
import '../../l10n/l10n.dart';
import '../timeline/timeline_theme.dart';
import 'dive_profile_chart.dart';
import 'logbook_widgets.dart';

/// Totals, records, dives per year, top sites and every animal seen.
class DiveStatisticsPage extends StatelessWidget {
  const DiveStatisticsPage({super.key, required this.log});

  final DiveLog log;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stats = DiveStatistics.of(log);
    String record(Dive dive, String value) =>
        '$value\n${diveTitleIn(l10n, dive, log.site(dive.siteId))}';
    return TimelineTheme(
      child: CupertinoPageScaffold(
        backgroundColor: TimelineColors.background,
        navigationBar: CupertinoNavigationBar(
          backgroundColor: TimelineColors.background,
          previousPageTitle: l10n.logbook,
          middle: Text(l10n.statistics),
        ),
        child: SafeArea(
          child: ListView(
            key: const Key('dive_statistics'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _tiles([
                        (l10n.dives, '${stats.diveCount}'),
                        (l10n.diveTimeTotal, _hours(l10n, stats.totalTime)),
                        (l10n.diveSites, '${stats.siteCount}'),
                        if (stats.averageMaxDepth != null)
                          (
                            l10n.averageMaxDepth,
                            l10n.depthValue(stats.averageMaxDepth!),
                          ),
                        if (stats.averageConsumption != null)
                          (
                            l10n.gasConsumption,
                            l10n.litersPerMinute(
                              l10n.decimal(stats.averageConsumption!),
                            ),
                          ),
                      ]),
                      if (stats.divesPerYear.length > 1) ...[
                        LogbookHeading(l10n.divesPerYear),
                        _YearBars(stats.divesPerYear),
                      ],
                      if (stats.deepest != null ||
                          stats.longest != null ||
                          stats.coldest != null) ...[
                        LogbookHeading(l10n.records),
                        LogbookSection([
                          if (stats.deepest case final d?)
                            LogbookField(
                              l10n.deepestDive,
                              record(d, l10n.depthValue(d.maxDepth!)),
                            ),
                          if (stats.longest case final d?)
                            LogbookField(
                              l10n.longestDive,
                              record(
                                d,
                                l10n.minutesValue(d.duration!.inMinutes),
                              ),
                            ),
                          if (stats.coldest case final d?)
                            LogbookField(
                              l10n.coldestDive,
                              record(
                                d,
                                l10n.temperatureValue(d.waterTemperature!),
                              ),
                            ),
                        ]),
                      ],
                      if (stats.topSites.isNotEmpty) ...[
                        LogbookHeading(l10n.mostDivedSites),
                        LogbookSection([
                          for (final s in stats.topSites.take(5))
                            LogbookField(
                              s.site.name.isEmpty ? l10n.diveSite : s.site.name,
                              l10n.diveCount(s.count),
                            ),
                        ]),
                      ],
                      if (stats.sightings.isNotEmpty) ...[
                        LogbookHeading(
                          l10n.speciesSeen(stats.sightings.length),
                        ),
                        LogbookSection([
                          for (final s in stats.sightings)
                            LogbookField(s.name, l10n.diveCount(s.count)),
                        ]),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _hours(AppLocalizations l10n, Duration time) =>
      l10n.hoursMinutes(time.inHours, time.inMinutes % 60);

  Widget _tiles(List<(String, String)> tiles) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 10.0;
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = (constraints.maxWidth / (150 * math.max(1, scale)))
          .floor()
          .clamp(1, 5);
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final (label, value) in tiles)
            SizedBox(
              width: width.floorToDouble(),
              child: MergeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: TimelineColors.fill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: TimelineColors.stroke),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(
                            color: TimelineColors.secondaryText,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          value,
                          style: const TextStyle(
                            color: TimelineColors.text,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// One column per year with its count above; scrolls when a long logbook
/// does not fit, newest year first in view.
class _YearBars extends StatelessWidget {
  const _YearBars(this.years);

  final Map<int, int> years;

  @override
  Widget build(BuildContext context) {
    final most = math.max(1, years.values.reduce(math.max));
    final slot = 44 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    const style = TextStyle(
      color: TimelineColors.secondaryText,
      fontSize: 12,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final MapEntry(key: year, value: count) in years.entries)
                Semantics(
                  label: '$year, ${context.l10n.diveCount(count)}',
                  excludeSemantics: true,
                  child: SizedBox(
                    width: slot,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$count', style: style),
                        const SizedBox(height: 4),
                        Container(
                          width: 24,
                          height: math.max(1, 110 * count / most),
                          decoration: BoxDecoration(
                            color: count == 0
                                ? TimelineColors.stroke
                                : depthColor,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text('$year', style: style),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
