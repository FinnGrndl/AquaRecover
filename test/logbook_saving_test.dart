import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aqua_recover/core/logbook/dive_log.dart';
import 'package:aqua_recover/core/logbook/dive_log_importer.dart';
import 'package:aqua_recover/core/logbook/dive_log_store.dart';
import 'package:aqua_recover/core/logbook/media_matching.dart';
import 'package:aqua_recover/features/logbook/dive_edit_page.dart';
import 'package:aqua_recover/features/logbook/logbook_controller.dart';
import 'package:aqua_recover/features/logbook/logbook_media.dart';
import 'package:aqua_recover/features/logbook/logbook_page.dart';
import 'package:aqua_recover/l10n/app_localizations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:aqua_recover/core/photo/photo_library_service.dart';

class _MemoryStore extends DiveLogStore {
  _MemoryStore(this.log, {this.failLoad = false});
  DiveLog log;
  bool failLoad;

  @override
  Future<DiveLog> load() async =>
      failLoad ? throw const FileSystemException('busy') : log;

  @override
  Future<void> save(DiveLog log) async => this.log = log;
}

class _NoAccessMedia extends LogbookMedia {
  const _NoAccessMedia();

  @override
  bool get hasPhotoLibrary => true;

  @override
  Future<Uint8List?> thumbnail(DiveMedia media) async => null;

  @override
  Future<List<MediaCandidate>> libraryCandidates(
    DateTime from,
    DateTime to,
  ) async =>
      throw const PhotoLibraryPermissionException(PermissionState.denied);
}

const _reef = DiveSite(id: 's1', name: 'Reef', latitude: 28.5, longitude: 34.5);
const _wreck = DiveSite(id: 's2', name: 'Wreck', latitude: 27.8, longitude: 33);

Dive _dive({String? siteId = 's1'}) => Dive(
  id: 'd1',
  number: 1,
  start: DateTime(2026, 5, 1, 10),
  siteId: siteId,
  duration: const Duration(minutes: 41, seconds: 20),
  samples: const [
    DiveSample(seconds: 0, depth: 0),
    DiveSample(seconds: 600, depth: 20),
    DiveSample(seconds: 1200, depth: 20),
  ],
  media: [
    DiveMedia(
      path: '/a.jpg',
      isVideo: false,
      capturedAt: DateTime(2026, 5, 1, 10, 5),
      depth: 10,
    ),
  ],
);

Future<LogbookController> _controller(_MemoryStore store) async {
  final controller = LogbookController(store: store);
  await controller.load();
  return controller;
}

Future<void> _editDive(
  WidgetTester tester,
  LogbookController controller,
  Map<String, String> changes,
) async {
  tester.view.physicalSize = const Size(600, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final dive = controller.log.dives.single;
  await tester.pumpWidget(
    CupertinoApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: DiveEditPage(
        controller: controller,
        dive: dive,
        site: controller.log.site(dive.siteId),
      ),
    ),
  );
  const labels = ['number', 'site', 'lat', 'lon', 'depth', 'minutes'];
  for (final MapEntry(:key, :value) in changes.entries) {
    await tester.enterText(
      find.byType(CupertinoTextField).at(labels.indexOf(key)),
      value,
    );
  }
  await tester.tap(find.byKey(const Key('dive_save')));
  await tester.pumpAndSettle();
}

void main() {
  group('saving a dive', () {
    testWidgets('unchanged keeps seconds, position and depths', (tester) async {
      final store = _MemoryStore(
        DiveLog(sites: const [_reef], dives: [_dive()]),
      );
      await _editDive(tester, await _controller(store), {});

      final dive = store.log.dives.single;
      expect(dive.duration, const Duration(minutes: 41, seconds: 20));
      expect(dive.media.single.depth, 10);
      expect(store.log.sites.single.latitude, 28.5);
    });

    testWidgets('choosing a known site does not move it', (tester) async {
      final store = _MemoryStore(
        DiveLog(sites: const [_reef, _wreck], dives: [_dive()]),
      );
      await _editDive(tester, await _controller(store), {'site': 'wreck'});

      expect(store.log.dives.single.siteId, 's2');
      expect(store.log.site('s2')!.latitude, 27.8);
      expect(store.log.site('s1')!.latitude, 28.5);
    });

    testWidgets('a new dive without a position keeps the site where it is', (
      tester,
    ) async {
      final store = _MemoryStore(
        DiveLog(sites: const [_reef], dives: [_dive(siteId: null)]),
      );
      await _editDive(tester, await _controller(store), {'site': 'Reef'});

      expect(store.log.dives.single.siteId, 's1');
      expect(store.log.site('s1')!.hasPosition, isTrue);
    });

    testWidgets('an emptied position is removed', (tester) async {
      final store = _MemoryStore(
        DiveLog(sites: const [_reef], dives: [_dive()]),
      );
      await _editDive(tester, await _controller(store), {'lat': '', 'lon': ''});

      expect(store.log.site('s1')!.hasPosition, isFalse);
    });

    testWidgets('a position without a site name is kept', (tester) async {
      final store = _MemoryStore(DiveLog(dives: [_dive(siteId: null)]));
      await _editDive(tester, await _controller(store), {
        'lat': '1,5',
        'lon': '2',
      });

      final site = store.log.site(store.log.dives.single.siteId)!;
      expect((site.latitude, site.longitude), (1.5, 2));
    });

    test('a moved start reads the media depths again', () async {
      final store = _MemoryStore(
        DiveLog(sites: const [_reef], dives: [_dive()]),
      );
      final controller = await _controller(store);
      await controller.saveDive(
        _dive().copyWith(start: DateTime(2026, 5, 1, 9, 50)),
        siteName: 'Reef',
        positionEdited: false,
      );
      expect(store.log.dives.single.media.single.depth, 20);
    });
  });

  test('a log that could not be read is not overwritten', () async {
    final store = _MemoryStore(DiveLog(dives: [_dive()]), failLoad: true);
    final controller = LogbookController(store: store);
    await expectLater(controller.load(), throwsA(isA<FileSystemException>()));
    await expectLater(
      controller.deleteDive('d1'),
      throwsA(isA<FileSystemException>()),
    );
    expect(store.log.dives, hasLength(1));
  });

  test('saves in quick succession end with the newest log', () async {
    final dir = await Directory.systemTemp.createTemp('logbook_saves');
    addTearDown(() => dir.delete(recursive: true));
    DiveLogStore store() => DiveLogStore(directory: () async => dir);
    final first = store(), second = store();
    await Future.wait([
      for (var i = 1; i <= 20; i++)
        (i.isEven ? first : second).save(
          DiveLog(
            dives: [Dive(id: 'd', number: i, start: DateTime(2026))],
          ),
        ),
    ]);
    expect((await store().load()).dives.single.number, 20);
    expect(dir.listSync(), hasLength(1));
  });

  testWidgets('refused photo access is explained, not shown as no matches', (
    tester,
  ) async {
    await tester.pumpWidget(
      CupertinoApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LogbookPage(
          store: _MemoryStore(DiveLog(dives: [_dive()])),
          media: const _NoAccessMedia(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logbook_more')));
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('de'));
    await tester.tap(find.text(l10n.linkPhotosByTime));
    await tester.pumpAndSettle();
    expect(find.text(l10n.cannotReadPhotoLibrary), findsOneWidget);
    expect(find.text(l10n.photosAccessDenied), findsOneWidget);
  });

  test('reads log files in the encodings logbook programs write', () {
    const text = '<uddf>Tauchgänge</uddf>';
    expect(decodeLogText(utf8.encode(text)), text);
    expect(
      decodeLogText(
        Uint8List.fromList([0xef, 0xbb, 0xbf, ...utf8.encode(text)]),
      ),
      text,
    );
    expect(decodeLogText(latin1.encode(text)), text);
    expect(
      decodeLogText(
        Uint8List.fromList([
          0xff,
          0xfe,
          for (final unit in text.codeUnits) ...[unit & 0xff, unit >> 8],
        ]),
      ),
      text,
    );
  });
}
