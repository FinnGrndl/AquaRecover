import 'package:aqua_recover/core/logbook/dive_log.dart';
import 'package:aqua_recover/core/logbook/dive_log_store.dart';
import 'package:aqua_recover/core/logbook/dive_statistics.dart';
import 'package:aqua_recover/core/logbook/uddf.dart';
import 'package:aqua_recover/features/logbook/dive_profile_chart.dart';
import 'package:aqua_recover/features/logbook/logbook_page.dart';
import 'package:aqua_recover/l10n/app_localizations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store extends DiveLogStore {
  _Store(this.log);
  DiveLog log;

  @override
  Future<DiveLog> load() async => log;

  @override
  Future<void> save(DiveLog log) async => this.log = log;
}

/// 20 m for 40 minutes with straight descents and ascents of 10 minutes.
final _dive = Dive(
  id: 'd1',
  number: 7,
  start: DateTime(2026, 5, 1, 10),
  siteId: 's1',
  maxDepth: 20,
  duration: const Duration(minutes: 60),
  waterTemperature: 24,
  tankVolume: 12,
  startPressure: 200,
  endPressure: 50,
  oxygenPercent: 32,
  visibility: 15,
  weight: 4.5,
  rating: 4,
  sightings: const ['Turtle', 'Octopus'],
  samples: const [
    DiveSample(seconds: 0, depth: 0, temperature: 26),
    DiveSample(seconds: 600, depth: 20, temperature: 24),
    DiveSample(seconds: 3000, depth: 20, temperature: 24),
    DiveSample(seconds: 3600, depth: 0, temperature: 26),
  ],
  media: [
    DiveMedia(
      assetId: 'a',
      isVideo: false,
      capturedAt: DateTime(2026, 5, 1, 10, 20),
      depth: 20,
    ),
  ],
);

DiveLog _log([int extra = 0]) => DiveLog(
  sites: const [
    DiveSite(id: 's1', name: 'Blue Hole'),
    DiveSite(id: 's2', name: 'House reef'),
  ],
  dives: [
    for (var i = extra; i > 0; i--)
      Dive(
        id: 'x$i',
        number: 7 + i,
        start: DateTime(2028, 1, i),
        siteId: 's2',
        maxDepth: 10.0 + i,
        duration: const Duration(minutes: 45),
        sightings: const ['turtle'],
      ),
    _dive,
  ],
);

Widget _app(_Store store, {Locale locale = const Locale('en')}) => CupertinoApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: LogbookPage(store: store),
);

void _window(WidgetTester tester, Size size, [double textScale = 1]) {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  test('average depth is weighted by time, not by sample', () {
    // 10 min at a mean of 10 m, 40 min at 20 m, 10 min at 10 m.
    expect(_dive.averageDepth, closeTo(1000 / 60, 1e-9));
  });

  test('surface consumption uses the cylinder, time and mean pressure', () {
    // 1800 l over 60 min is 30 l/min at 2.67 bar.
    expect(_dive.surfaceAirConsumption, closeTo(30 / (1 + 1000 / 600), 1e-9));
    expect(
      Dive(id: 'a', number: 1, start: DateTime(2026)).surfaceAirConsumption,
      isNull,
    );
  });

  test('every detail survives JSON and UDDF', () {
    final json = Dive.fromJson(_dive.toJson())!;
    expect(json.toJson(), _dive.toJson());

    final dive = parseUddf(writeUddf(_log())).dives.single;
    expect(dive.tankVolume, closeTo(12, 1e-9));
    expect(dive.startPressure, closeTo(200, 1e-9));
    expect(dive.endPressure, closeTo(50, 1e-9));
    expect(dive.oxygenPercent, closeTo(32, 1e-9));
    expect(dive.visibility, 15);
    expect(dive.weight, 4.5);
    expect(dive.rating, 4);
    expect(dive.sightings, ['Turtle', 'Octopus']);
  });

  test('importing a log keeps the details', () {
    final (log, added) = const DiveLog().merge(_log());
    expect(added, 1);
    expect(log.dives.single.tankVolume, 12);
    expect(log.dives.single.sightings, hasLength(2));
    expect(log.site(log.dives.single.siteId)?.name, 'Blue Hole');
  });

  test('statistics count dives, sites, years and animals', () {
    final stats = DiveStatistics.of(_log(3));
    expect(stats.diveCount, 4);
    expect(stats.siteCount, 2);
    expect(stats.totalTime, const Duration(minutes: 60 + 3 * 45));
    expect(stats.deepest?.id, 'd1');
    expect(stats.coldest?.id, 'd1');
    // The year without a dive is kept.
    expect(stats.divesPerYear, {2026: 1, 2027: 0, 2028: 3});
    expect(stats.sightings.first.count, 4, reason: 'case does not matter');
    expect(stats.topSites.first.site.name, 'House reef');
    expect(DiveStatistics.of(const DiveLog()).diveCount, 0);
  });

  test('search needs every word and looks at all text', () {
    final log = _log(3);
    expect(log.search('  '), hasLength(4));
    expect(log.search('blue octopus').single.id, 'd1');
    expect(log.search('TURTLE'), hasLength(4));
    expect(log.search('#7').single.id, 'd1');
    expect(log.search('blue whale'), isEmpty);
  });

  test('the profile reads between samples and not beyond them', () {
    final reading = DiveProfileChart.readingAt(_dive, 300);
    expect(reading.depth, 10);
    expect(reading.temperature, 25);
    expect(DiveProfileChart.readingAt(_dive, 4000).depth, isNull);
  });

  for (final (size, scale) in [
    (const Size(320, 568), 1.0),
    (const Size(390, 844), 2.0),
    (const Size(1200, 800), 1.0),
  ]) {
    testWidgets('dive page, statistics and editor at $size x$scale', (
      tester,
    ) async {
      _window(tester, size, scale);
      await tester.pumpWidget(
        _app(_Store(_log(0)), locale: const Locale('de')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('#7 Blue Hole').first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('dive_profile_plot')),
        120,
        scrollable: find
            .ancestor(
              of: find.text('Nitrox 32', skipOffstage: false),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Max. 20,0 m'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('dive_edit')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      if (size.width < 900) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('logbook_statistics')));
      await tester.pumpAndSettle();
      expect(find.text('Zeit unter Wasser'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('touching the profile reads out depth and temperature', (
    tester,
  ) async {
    _window(tester, const Size(400, 800));
    await tester.pumpWidget(CupertinoApp(home: DiveProfileChart(dive: _dive)));
    final plot = find.byKey(const Key('dive_profile_plot'));
    await tester.tapAt(tester.getCenter(plot) + const Offset(22, 0));
    await tester.pump();
    final text = tester
        .widget<Text>(find.byKey(const Key('dive_profile_reading')))
        .data!;
    expect(text, contains('20.0 m'));
    expect(text, contains('24.0 °C'));
  });

  testWidgets('editing changes and clears details', (tester) async {
    _window(tester, const Size(500, 2400));
    final store = _Store(_log());
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#7 Blue Hole'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dive_edit')));
    await tester.pumpAndSettle();
    Finder field(String text) => find.widgetWithText(CupertinoTextField, text);
    await tester.enterText(field('Turtle, Octopus'), 'Manta; Turtle,, ');
    await tester.enterText(field('4.5'), '');
    await tester.tap(find.byKey(const Key('dive_rating_4')));
    await tester.tap(find.byKey(const Key('dive_save')));
    await tester.pumpAndSettle();
    final dive = store.log.dives.single;
    expect(dive.sightings, ['Manta', 'Turtle']);
    expect(dive.weight, isNull);
    expect(dive.rating, 0);
    expect(dive.tankVolume, 12);
    expect(dive.samples, hasLength(4));
    expect(dive.media, hasLength(1));
  });

  testWidgets('search filters a longer list', (tester) async {
    _window(tester, const Size(400, 900));
    await tester.pumpWidget(_app(_Store(_log(6))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('logbook_search')), 'octopus');
    await tester.pumpAndSettle();
    expect(find.text('#7 Blue Hole'), findsOneWidget);
    expect(find.text('#8 House reef'), findsNothing);
    await tester.enterText(find.byKey(const Key('logbook_search')), 'whale');
    await tester.pumpAndSettle();
    expect(find.text('No matching dives'), findsOneWidget);
  });
}
