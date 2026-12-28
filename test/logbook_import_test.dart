import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aqua_recover/core/logbook/dive_log.dart';
import 'package:aqua_recover/core/logbook/dive_log_importer.dart';
import 'package:aqua_recover/core/logbook/dive_log_store.dart';
import 'package:aqua_recover/core/logbook/fit.dart';
import 'package:aqua_recover/features/logbook/logbook_media.dart';
import 'package:aqua_recover/features/logbook/logbook_page.dart';
import 'package:archive/archive.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

const _subsurface = '''
<divelog program='subsurface' version='3'>
<divesites>
<site uuid='5f3a1b2c' name='Hausriff' gps='28.572200 34.537200'></site>
</divesites>
<dives>
<trip date='2026-05-01' time='09:00:00' location='Dahab'>
<dive number='42' rating='4' visibility='3' divesiteid='5f3a1b2c' date='2026-05-01' time='10:00:00' duration='40:30 min'>
  <buddy>Anna, Ben</buddy>
  <notes>Schildkröte am Bogen.</notes>
  <cylinder size='12.0 l' workpressure='232.0 bar' description='12L' o2='32.0%' start='200.0 bar' end='60.0 bar' />
  <weightsystem weight='3.0 kg' description='belt' />
  <weightsystem weight='1.5 kg' description='trim' />
  <divecomputer model='Shearwater Perdix' deviceid='1' diveid='2'>
  <depth max='18.6 m' mean='11.2 m' />
  <temperature water='24.0 C' />
  <sample time='0:10 min' depth='1.5 m' temp='27.0 C' />
  <sample time='10:00 min' depth='18.4 m' temp='24.0 C' />
  <sample time='40:30 min' depth='0.0 m' />
  </divecomputer>
  <divecomputer model='Second' deviceid='3' diveid='4'>
  <sample time='0:10 min' depth='99.0 m' />
  </divecomputer>
</dive>
</trip>
<dive number='43' date='2026-5-2' time='9:05:00' duration='30:00 min'>
  <depth max='12.0 m' />
  <location>Blue Hole</location>
  <gps>28.5 34.5</gps>
  <cylinder size='10.0 l' />
</dive>
</dives>
</divelog>
''';

final _fit = File('test/fixtures/dive.fit').readAsBytesSync();
final _ssrf = utf8.encode(_subsurface);

class _Store extends DiveLogStore {
  DiveLog log = const DiveLog();

  @override
  Future<DiveLog> load() async => log;

  @override
  Future<void> save(DiveLog log) async => this.log = log;
}

class _Media extends LogbookMedia {
  const _Media(this.files);
  final List<Uint8List> files;

  @override
  Future<(DiveLog, int)?> pickLog() async => parseDiveLogs(files);
}

void main() {
  test('reads a Garmin dive with wall-clock time, tank and position', () {
    final log = parseDiveLog(_fit);
    final dive = log.dives.single;
    expect(dive.number, 42);
    // 08:00 UTC, on a watch three hours ahead.
    expect(dive.start, DateTime(2026, 5, 1, 11));
    expect(dive.maxDepth, 18.6);
    // The two minutes at the surface at the end do not count.
    expect(dive.duration, const Duration(minutes: 38));
    expect(dive.waterTemperature, 24);
    expect(dive.oxygenPercent, 32);
    expect(dive.startPressure, 203.5);
    expect(dive.endPressure, 61.25);
    expect(dive.samples, hasLength(7));
    expect(dive.samples[2].seconds, 600);
    expect(dive.samples[2].depth, 18.4);
    final site = log.site(dive.siteId)!;
    expect(site.latitude, closeTo(28.5722, 1e-5));
    expect(site.longitude, closeTo(34.5372, 1e-5));
  });

  test('a FIT file cut off anywhere never crashes', () {
    for (var length = 0; length < _fit.length; length++) {
      try {
        parseFitDives(Uint8List.sublistView(_fit, 0, length));
      } on FitFormatException {
        // Too short or damaged is fine to report.
      }
    }
  });

  test('damaged FIT bytes never crash', () {
    for (var i = 14; i < _fit.length; i++) {
      final damaged = Uint8List.fromList(_fit)..[i] ^= 0xff;
      try {
        parseFitDives(damaged);
      } on FitFormatException {
        // Reported.
      }
    }
  });

  test('reads a Subsurface log with sites, trips and older dives', () {
    final log = parseDiveLog(_ssrf);
    expect(log.dives, hasLength(2));
    final dive = log.dives.firstWhere((d) => d.number == 42);
    expect(dive.start, DateTime(2026, 5, 1, 10));
    expect(log.site(dive.siteId)?.name, 'Hausriff');
    expect(log.site(dive.siteId)?.latitude, 28.5722);
    expect(dive.duration, const Duration(minutes: 40, seconds: 30));
    expect(dive.maxDepth, 18.6);
    expect(dive.waterTemperature, 24);
    expect(dive.buddy, 'Anna, Ben');
    expect(dive.notes, 'Schildkröte am Bogen.');
    expect(dive.tankVolume, 12);
    expect(dive.oxygenPercent, 32);
    expect(dive.startPressure, 200);
    expect(dive.weight, 4.5);
    expect(dive.rating, 4);
    // Subsurface rates visibility in stars, not metres.
    expect(dive.visibility, isNull);
    expect(dive.samples.map((s) => s.depth), [1.5, 18.4, 0]);

    final old = log.dives.firstWhere((d) => d.number == 43);
    expect(old.start, DateTime(2026, 5, 2, 9, 5));
    expect(log.site(old.siteId)?.name, 'Blue Hole');
    expect(old.oxygenPercent, 21, reason: 'Subsurface leaves out air');
  });

  test('several cylinders and rebreathers leave the tank details out', () {
    for (final xml in [
      _subsurface.replaceFirst(
        '<weightsystem',
        "<cylinder size='7.0 l' /><weightsystem",
      ),
      _subsurface.replaceFirst("diveid='2'", "diveid='2' dctype='CCR'"),
    ]) {
      final dive = parseDiveLog(
        utf8.encode(xml),
      ).dives.firstWhere((d) => d.number == 42);
      expect(dive.tankVolume, isNull);
      expect(dive.startPressure, isNull);
    }
  });

  test('reads every log in a ZIP and ignores the rest', () {
    final archive = Archive()
      ..add(ArchiveFile.bytes('1234_ACTIVITY.fit', _fit))
      ..add(ArchiveFile.bytes('log/season.ssrf', _ssrf))
      ..add(ArchiveFile.bytes('readme.txt', utf8.encode('hello')));
    final log = parseDiveLog(ZipEncoder().encodeBytes(archive));
    expect(log.dives, hasLength(3));
  });

  test('a damaged file never stops the good ones', () {
    final zip = ZipEncoder().encodeBytes(
      Archive()..add(ArchiveFile.bytes('dive.fit', _fit)),
    );
    final bad = [
      for (var cut = 1; cut < zip.length; cut += 7)
        Uint8List.sublistView(zip, 0, cut),
      for (var at = 4; at < zip.length; at += 11)
        Uint8List.fromList(zip)..[at] ^= 0xff,
      for (var at = 4; at < _fit.length; at += 13)
        Uint8List.fromList(_fit)..[at] ^= 0xff,
    ];
    for (final bytes in bad) {
      final (log, _) = parseDiveLogs([bytes, _ssrf]);
      expect(log.dives.length, greaterThanOrEqualTo(2));
    }
  });

  test('a watch position joins the named site next to it', () {
    final named = DiveLog(
      sites: const [
        DiveSite(
          id: 's1',
          name: 'Hausriff',
          latitude: 28.5730,
          longitude: 34.5372,
        ),
      ],
    );
    final (log, _) = named.merge(parseDiveLog(_fit));
    expect(log.sites, hasLength(1));
    expect(log.dives.single.siteId, 's1');

    final (far, _) = const DiveLog(
      sites: [DiveSite(id: 's1', name: 'Far', latitude: 28.6, longitude: 34.5)],
    ).merge(parseDiveLog(_fit));
    expect(far.sites, hasLength(2));
  });

  test('other files are refused, and skipped beside good ones', () {
    for (final bytes in [
      Uint8List(0),
      utf8.encode('hello'),
      utf8.encode('<gpx></gpx>'),
      utf8.encode('<uddf></uddf>'),
      Uint8List.fromList([0x50, 0x4b, 3, 4, 0, 0, 0]),
    ]) {
      expect(() => parseDiveLog(bytes), throwsA(isA<DiveLogFormatException>()));
    }
    final (log, skipped) = parseDiveLogs([utf8.encode('hello'), _fit]);
    expect(log.dives, hasLength(1));
    expect(skipped, 1);
  });

  testWidgets('importing several files says what was added and skipped', (
    tester,
  ) async {
    final store = _Store();
    await tester.pumpWidget(
      CupertinoApp(
        home: LogbookPage(
          store: store,
          media: _Media([_fit, _ssrf, utf8.encode('hello')]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logbook_import')));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 new dives were added.'), findsOneWidget);
    expect(find.textContaining('1 file had no dives.'), findsOneWidget);
    expect(store.log.dives, hasLength(3));
  });

  testWidgets('a file without dives says which formats work', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: LogbookPage(
          store: _Store(),
          media: _Media([utf8.encode('hello')]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logbook_import')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Garmin FIT'), findsOneWidget);
  });
}
