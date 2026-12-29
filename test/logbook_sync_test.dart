import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:aqua_recover/core/logbook/dive_log.dart';
import 'package:aqua_recover/core/logbook/dive_log_store.dart';
import 'package:aqua_recover/core/logbook/dive_log_sync.dart';
import 'package:aqua_recover/core/logbook/sync_file.dart';
import 'package:aqua_recover/core/logbook/sync_settings.dart';
import 'package:aqua_recover/features/logbook/logbook_controller.dart';
import 'package:aqua_recover/features/logbook/logbook_media.dart';
import 'package:aqua_recover/features/logbook/logbook_page.dart';
import 'package:aqua_recover/features/logbook/logbook_sync.dart';
import 'package:aqua_recover/l10n/app_localizations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store extends DiveLogStore {
  _Store([this.log = const DiveLog()]);
  DiveLog log;
  int saves = 0;

  @override
  Future<DiveLog> load() async => log;

  @override
  Future<void> save(DiveLog log) async {
    saves++;
    this.log = log;
  }
}

/// One file in a cloud folder that several devices see.
class _Cloud extends SyncFileAccess {
  _Cloud();
  Uint8List? bytes;
  int writes = 0;
  bool offline = false;
  Future<void> Function()? whileReading;

  static const _file = SyncFileRef(token: 't', name: 'Logbook.aqsync');

  @override
  Future<SyncFileRef?> create(Uint8List bytes) async {
    this.bytes = bytes;
    return _file;
  }

  @override
  Future<SyncFileRef?> open() async => _file;

  @override
  Future<Uint8List> read(SyncFileRef file) async {
    if (offline) throw const SyncFileUnavailable();
    final result = bytes!;
    await whileReading?.call();
    return result;
  }

  @override
  Future<void> write(SyncFileRef file, Uint8List bytes) async {
    writes++;
    this.bytes = bytes;
  }

  @override
  Future<void> forget(SyncFileRef file) async {}
}

class _Settings extends SyncSettingsStore {
  SyncSettings? value;

  @override
  Future<SyncSettings?> load() async => value;

  @override
  Future<void> save(SyncSettings? settings) async => value = settings;
}

class _Media extends LogbookMedia {
  _Media();
  Uint8List? backup;

  @override
  Future<bool> saveFile(
    String fileName,
    Uint8List bytes, {
    String mimeType = '',
  }) async {
    backup = bytes;
    return true;
  }

  @override
  Future<Uint8List?> pickBackup() async => backup;
}

DateTime _at(int minute) => DateTime.utc(2026, 6, 1, 0, minute);

Dive _dive(
  String id, {
  int day = 1,
  String notes = '',
  int? changed,
  List<DiveMedia> media = const [],
  String? siteId,
}) => Dive(
  id: id,
  number: day,
  start: DateTime(2026, 5, day, 10),
  maxDepth: 18,
  duration: const Duration(minutes: 40),
  notes: notes,
  media: media,
  siteId: siteId,
  updatedAt: changed == null ? null : _at(changed),
);

String _json(DiveLog log) => jsonEncode(
  DiveLog(
    sites: [...log.sites]..sort((a, b) => a.id.compareTo(b.id)),
    dives: [for (final d in log.dives) d.copyWith(media: const [])]
      ..sort((a, b) => a.id.compareTo(b.id)),
    deleted: Map.fromEntries(
      log.deleted.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    ),
  ).toJson(),
);

/// A device with its own store on [cloud].
class _Device {
  _Device(this.cloud, [DiveLog log = const DiveLog()]) : store = _Store(log) {
    controller = LogbookController(store: store);
    sync = LogbookSync(
      controller,
      access: cloud,
      settings: _Settings(),
      delay: Duration.zero,
    );
  }

  final _Cloud cloud;
  final _Store store;
  late final LogbookController controller;
  late final LogbookSync sync;

  Future<void> start() async {
    await controller.load();
    await sync.start();
  }

  Set<String> get ids => {for (final d in controller.log.dives) d.id};
}

void main() {
  group('merge', () {
    test('the later change wins in both directions', () {
      final a = DiveLog(dives: [_dive('d1', notes: 'old', changed: 1)]);
      final b = DiveLog(dives: [_dive('d1', notes: 'new', changed: 2)]);
      expect(syncDiveLogs(a, b).dives.single.notes, 'new');
      expect(syncDiveLogs(b, a).dives.single.notes, 'new');
    });

    test('a deletion stays, unless the dive was changed later', () {
      final deleted = DiveLog(deleted: {'d1': _at(5)});
      final before = DiveLog(dives: [_dive('d1', changed: 4)]);
      final after = DiveLog(dives: [_dive('d1', changed: 6)]);
      final never = DiveLog(dives: [_dive('d1')]);
      expect(syncDiveLogs(deleted, before).dives, isEmpty);
      expect(syncDiveLogs(before, deleted).dives, isEmpty);
      expect(syncDiveLogs(never, deleted).dives, isEmpty);
      expect(syncDiveLogs(deleted, after).dives, hasLength(1));
      expect(syncDiveLogs(deleted, after).deleted, isEmpty);
    });

    test('photo links stay on their device', () {
      const photo = DiveMedia(assetId: 'a', isVideo: false);
      final phone = DiveLog(
        dives: [
          _dive('d1', changed: 1, media: const [photo]),
        ],
      );
      final file = decodeSyncFile(encodeSyncFile(phone));
      expect(file.dives.single.media, isEmpty);
      final changed = DiveLog(dives: [_dive('d1', notes: 'x', changed: 2)]);
      final merged = syncDiveLogs(phone, changed).dives.single;
      expect(merged.notes, 'x');
      expect(merged.media, hasLength(1));
    });

    test('a site of the same name becomes one with its position', () {
      final a = DiveLog(
        sites: const [DiveSite(id: 's9', name: 'Blue Hole')],
        dives: [_dive('d1', siteId: 's9')],
      );
      final b = DiveLog(
        sites: const [
          DiveSite(id: 's1', name: 'blue hole', latitude: 1, longitude: 2),
        ],
        dives: [_dive('d2', day: 2, siteId: 's1')],
      );
      final merged = syncDiveLogs(a, b);
      expect(merged.sites.single.id, 's1');
      expect(merged.sites.single.latitude, 1);
      expect(merged.divesAt('s1'), hasLength(2));
      expect(_json(syncDiveLogs(b, a)), _json(merged));
    });

    test('the same dive imported on two devices stays once', () {
      final a = DiveLog(dives: [_dive('d1', changed: 1)]);
      final b = DiveLog(dives: [_dive('d2', changed: 2, notes: 'x')]);
      final merged = syncDiveLogs(a, b);
      expect(merged.dives.single.id, 'd1');
      expect(merged.dives.single.notes, 'x');
      expect(_json(syncDiveLogs(b, a)), _json(merged));
      // The device that still has the dropped one settles on the same log.
      expect(_json(syncDiveLogs(b, merged)), _json(merged));
    });

    test('joined imports keep what each device wrote', () {
      final a = DiveLog(
        dives: [
          _dive(
            'a',
            changed: 1,
            notes: 'Turtle',
          ).copyWith(buddy: 'Anna', rating: 4, sightings: ['Turtle']),
        ],
      );
      final b = DiveLog(
        dives: [
          _dive(
            'b',
            changed: 2,
            notes: 'Cold',
          ).copyWith(weight: 6, sightings: ['Octopus']),
        ],
      );
      final file = syncDiveLogs(a, b);
      expect(_json(syncDiveLogs(b, a)), _json(file));
      final dive = file.dives.single;
      expect(dive.notes, allOf(contains('Turtle'), contains('Cold')));
      expect((dive.buddy, dive.rating, dive.weight), ('Anna', 4, 6));
      expect(dive.sightings, unorderedEquals(['Turtle', 'Octopus']));
      // Neither device brings its half back.
      expect(_json(syncDiveLogs(a, file)), _json(file));
      expect(_json(syncDiveLogs(b, file)), _json(file));
    });

    test('joined imports without a time keep their notes on every device', () {
      for (final time in [null, 3]) {
        for (final notesOnA in [true, false]) {
          for (final aFirst in [true, false]) {
            var a = DiveLog(
              dives: [_dive('a', changed: time, notes: notesOnA ? 'n' : '')],
            );
            var b = DiveLog(
              dives: [_dive('b', changed: time, notes: notesOnA ? '' : 'n')],
            );
            var file = const DiveLog();
            for (var i = 0; i < 6; i++) {
              if (i.isEven == aFirst) {
                file = a = syncDiveLogs(a, file);
              } else {
                file = b = syncDiveLogs(b, file);
              }
            }
            expect(_json(a), _json(b));
            expect(a.dives.single.notes, 'n');
          }
        }
      }
    });

    test('photos follow when another device joined the dives', () {
      const photo = DiveMedia(assetId: 'p', isVideo: false);
      final a = DiveLog(dives: [_dive('a', changed: 1)]);
      final b = DiveLog(
        dives: [
          _dive('b', changed: 2, media: const [photo]),
        ],
      );
      // The other device sees both first; its file drops 'b'.
      final file = decodeSyncFile(
        encodeSyncFile(syncDiveLogs(a, decodeSyncFile(encodeSyncFile(b)))),
      );
      final merged = syncDiveLogs(b, file);
      expect(merged.dives.single.id, 'a');
      expect(merged.dives.single.media.single.assetId, 'p');
      // It stays there with the next sync, once.
      expect(syncDiveLogs(merged, file).dives.single.media, hasLength(1));
    });

    test('a renamed site keeps its name and its position', () {
      final a = DiveLog(
        sites: [
          DiveSite(
            id: 's',
            name: 'Reef',
            latitude: 1,
            longitude: 2,
            updatedAt: _at(1),
          ),
        ],
      );
      final b = DiveLog(
        sites: [DiveSite(id: 's', name: 'House reef', updatedAt: _at(2))],
      );
      for (final log in [syncDiveLogs(a, b), syncDiveLogs(b, a)]) {
        final site = log.sites.single;
        expect((site.name, site.latitude), ('House reef', 1.0));
      }
    });

    test('two dives at the same minute on one device are both kept', () {
      final log = DiveLog(dives: [_dive('d1'), _dive('d2')]);
      expect(syncDiveLogs(log, const DiveLog()).dives, hasLength(2));
      expect(syncDiveLogs(const DiveLog(), log).dives, hasLength(2));
      expect(syncDiveLogs(log, log).dives, hasLength(2));
    });

    test('devices agree whatever the order, and syncing again is a no-op', () {
      final random = Random(7);
      DiveLog randomLog() {
        final ids = [
          for (var i = 0; i < 6; i++)
            if (random.nextBool()) i,
        ];
        return DiveLog(
          sites: [
            for (var i = 0; i < 3; i++)
              if (random.nextBool())
                DiveSite(
                  id: 's${random.nextInt(4)}$i',
                  name: 'Site $i',
                  latitude: random.nextBool() ? i.toDouble() : null,
                  longitude: 1,
                  updatedAt: _at(random.nextInt(4)),
                ),
          ],
          dives: [
            for (final i in ids)
              _dive(
                'd$i',
                day: i + 1,
                notes: 'n${random.nextInt(3)}',
                changed: random.nextInt(6),
              ),
          ],
          deleted: {
            for (var i = 0; i < 6; i++)
              if (!ids.contains(i) && random.nextBool())
                'd$i': _at(random.nextInt(6)),
          },
        );
      }

      for (var round = 0; round < 500; round++) {
        final (a, b, c) = (randomLog(), randomLog(), randomLog());
        final ab = syncDiveLogs(a, b);
        expect(_json(syncDiveLogs(b, a)), _json(ab));
        expect(_json(syncDiveLogs(ab, b)), _json(ab));
        // The dives do not depend on who syncs first. A site's position can,
        // when its latest version has none, but all devices end up the same.
        String dives(DiveLog log) =>
            jsonEncode([for (final d in log.dives) d.toJson()]);
        expect(
          dives(syncDiveLogs(ab, c)),
          dives(syncDiveLogs(a, syncDiveLogs(b, c))),
        );
        final devices = [a, b, c];
        var file = const DiveLog();
        for (var i = 0; i < 6; i++) {
          final merged = syncDiveLogs(devices[i % 3], file);
          devices[i % 3] = file = merged;
        }
        expect({for (final d in devices) _json(d)}, {_json(file)});
      }
    });
  });

  group('file', () {
    test('round-trips and accepts an empty file', () {
      final log = DiveLog(
        sites: const [DiveSite(id: 's1', name: 'Riff')],
        dives: [_dive('d1', notes: 'Schildkröte', changed: 3, siteId: 's1')],
        deleted: {'d2': _at(1)},
      );
      expect(_json(decodeSyncFile(encodeSyncFile(log))), _json(log));
      expect(sameSyncContent(decodeSyncFile(encodeSyncFile(log)), log), isTrue);
      expect(decodeSyncFile(Uint8List(0)).dives, isEmpty);
    });

    test('refuses other, damaged and newer files', () {
      Uint8List packed(Object json) =>
          Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(json))));
      final good = encodeSyncFile(DiveLog(dives: [_dive('d1')]));
      for (final bytes in [
        utf8.encode('hello'),
        packed({'dives': <Object>[]}),
        packed([1]),
        Uint8List.sublistView(good, 0, good.length ~/ 2),
      ]) {
        expect(
          () => decodeSyncFile(bytes),
          throwsA(
            isA<SyncFormatException>().having(
              (e) => e.newerVersion,
              'newerVersion',
              isFalse,
            ),
          ),
        );
      }
      expect(
        () => decodeSyncFile(
          packed({'format': 'aquarecover-logbook', 'version': 2}),
        ),
        throwsA(
          isA<SyncFormatException>().having(
            (e) => e.newerVersion,
            'newerVersion',
            isTrue,
          ),
        ),
      );
    });

    test('a restore brings back deleted dives and keeps later edits', () {
      final backup = DiveLog(
        dives: [
          _dive('d1', notes: 'old', changed: 1),
          _dive('d2', day: 2, changed: 1),
        ],
      );
      final now = DiveLog(
        dives: [_dive('d1', notes: 'new', changed: 5)],
        deleted: {'d2': _at(6)},
      );
      final (log, count) = restoreDiveLog(now, backup, _at(10));
      expect(count, 1);
      expect(log.dives.firstWhere((d) => d.id == 'd1').notes, 'new');
      expect(log.deleted, isEmpty);
      // It also comes back on a device that still knows the deletion.
      expect(syncDiveLogs(now, log).dives, hasLength(2));
    });
  });

  test('a backup from before the join does not undo later edits', () {
    final backup = DiveLog(dives: [_dive('b', notes: 'old', changed: 1)]);
    final now = DiveLog(
      dives: [_dive('a', notes: 'new', changed: 5)],
      deleted: {'b': _at(1)},
    );
    final (log, count) = restoreDiveLog(now, backup, _at(10));
    expect(count, 0);
    expect(log.dives.single.notes, 'new');
  });

  group('between devices', () {
    test('changes and deletions travel both ways', () async {
      final cloud = _Cloud();
      final phone = _Device(cloud, DiveLog(dives: [_dive('d1')]));
      final mac = _Device(cloud, DiveLog(dives: [_dive('d2', day: 2)]));
      await phone.start();
      await mac.start();
      expect(phone.sync.connected, isFalse);

      expect(await phone.sync.createFile(), isTrue);
      expect(await mac.sync.openFile(), isTrue);
      expect(mac.ids, {'d1', 'd2'});
      await phone.sync.sync();
      expect(phone.ids, {'d1', 'd2'});

      await phone.controller.deleteDive('d1');
      await phone.sync.sync();
      await mac.sync.sync();
      expect(mac.ids, {'d2'});
      expect(phone.sync.error, isNull);
      expect(phone.sync.lastSync, isNotNull);
    });

    test('nothing is written when nothing changed', () async {
      final cloud = _Cloud();
      final phone = _Device(cloud, DiveLog(dives: [_dive('d1')]));
      await phone.start();
      await phone.sync.createFile();
      final (writes, saves) = (cloud.writes, phone.store.saves);
      await phone.sync.sync();
      await pumpEventQueue();
      expect(cloud.writes, writes);
      expect(phone.store.saves, saves);
      expect(phone.sync.running, isFalse);
    });

    test('an edit during a sync is kept and sent afterwards', () async {
      final cloud = _Cloud();
      final phone = _Device(cloud, DiveLog(dives: [_dive('d1')]));
      await phone.start();
      await phone.sync.createFile();
      cloud.whileReading = () async {
        cloud.whileReading = null;
        await phone.controller.saveDive(_dive('d3', day: 3), siteName: '');
      };
      await phone.sync.sync();
      await pumpEventQueue();
      expect(phone.ids, {'d1', 'd3'});
      expect(decodeSyncFile(cloud.bytes!).dives, hasLength(2));
    });

    test(
      'a long logbook merges in the background without losing edits',
      () async {
        final samples = [
          for (var i = 0; i < 25000; i++)
            DiveSample(seconds: i.toDouble(), depth: i % 30),
        ];
        final cloud = _Cloud();
        final a = _Device(
          cloud,
          DiveLog(dives: [_dive('d1', changed: 1).copyWith(samples: samples)]),
        );
        final b = _Device(
          cloud,
          DiveLog(dives: [_dive('d2', day: 2, changed: 1)]),
        );
        await a.start();
        await a.sync.createFile();
        await b.start();
        final joined = b.sync.openFile();
        // Edits while the merge runs elsewhere.
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          await b.controller.updateDive(_dive('e$i', day: 10 + i));
        }
        await joined;
        await b.sync.sync();
        expect(b.sync.error, isNull);
        expect(b.ids, {'d1', 'd2', 'e0', 'e1', 'e2', 'e3', 'e4'});
        expect(b.controller.dive('d1')!.samples, hasLength(25000));
        expect(decodeSyncFile(cloud.bytes!).dives, hasLength(7));
      },
    );

    test('offline keeps the logbook and says so', () async {
      final cloud = _Cloud();
      final phone = _Device(cloud, DiveLog(dives: [_dive('d1')]));
      await phone.start();
      await phone.sync.createFile();
      cloud.offline = true;
      await phone.sync.sync();
      expect(phone.sync.error, isA<SyncFileUnavailable>());
      expect(phone.ids, {'d1'});
      cloud.offline = false;
      await phone.sync.sync();
      expect(phone.sync.error, isNull);
    });

    test('a damaged file is never overwritten', () async {
      final cloud = _Cloud();
      final phone = _Device(cloud, DiveLog(dives: [_dive('d1')]));
      await phone.start();
      await phone.sync.createFile();
      final damaged = cloud.bytes = utf8.encode('broken');
      await phone.controller.saveDive(_dive('d2', day: 2), siteName: '');
      await phone.sync.sync();
      expect(phone.sync.error, isA<SyncFormatException>());
      expect(cloud.bytes, same(damaged));

      final mac = _Device(cloud);
      await mac.start();
      await expectLater(
        mac.sync.openFile(),
        throwsA(isA<SyncFormatException>()),
      );
      expect(mac.sync.connected, isFalse);
    });

    test('a damaged file can be written again', () async {
      final cloud = _Cloud();
      final phone = _Device(cloud, DiveLog(dives: [_dive('d1')]));
      final mac = _Device(cloud, DiveLog(dives: [_dive('d2', day: 2)]));
      await phone.start();
      await mac.start();
      await phone.sync.createFile();
      await mac.sync.openFile();
      cloud.bytes = utf8.encode('broken');
      await phone.sync.sync();
      await phone.sync.rewriteFile();
      expect(phone.sync.error, isNull);
      await mac.sync.sync();
      expect(decodeSyncFile(cloud.bytes!).dives, hasLength(2));
      // A file that works again is not replaced.
      final phone2 = _Device(cloud, DiveLog(dives: [_dive('d3', day: 3)]));
      await phone2.start();
      await phone2.sync.openFile();
      await phone2.sync.rewriteFile();
      expect(decodeSyncFile(cloud.bytes!).dives, hasLength(3));
    });

    test('leaving the logbook right after an edit still writes it', () async {
      final cloud = _Cloud();
      final phone = _Device(cloud, DiveLog(dives: [_dive('d1')]));
      await phone.start();
      await phone.sync.createFile();
      await phone.controller.saveDive(_dive('d2', day: 2), siteName: '');
      final saves = phone.store.saves;
      phone.sync.dispose();
      phone.controller.dispose();
      await pumpEventQueue();
      expect(decodeSyncFile(cloud.bytes!).dives, hasLength(2));
      expect(phone.store.saves, saves);
    });
  });

  test('settings survive a restart and are cleared', () async {
    final dir = await Directory.systemTemp.createTemp('sync');
    addTearDown(() => dir.delete(recursive: true));
    SyncSettingsStore store() => SyncSettingsStore(directory: () async => dir);
    expect(await store().load(), isNull);
    await store().save(
      SyncSettings(
        file: const SyncFileRef(token: 'abc', name: 'x.aqsync'),
        lastSync: _at(1),
      ),
    );
    final loaded = (await store().load())!;
    expect(loaded.file.token, 'abc');
    expect(loaded.lastSync, _at(1));
    await store().save(null);
    expect(await store().load(), isNull);
  });

  test('the channel passes tokens and bytes and maps errors', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('aqua_recover/sync_file');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'create' => {'token': 'tok', 'name': 'a.aqsync'},
        'open' => null,
        'read' => Uint8List.fromList([1, 2]),
        _ => throw PlatformException(code: 'SYNC_FILE', message: 'gone'),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const access = SyncFileAccess(native: true);
    final file = (await access.create(Uint8List(3)))!;
    expect(file.token, 'tok');
    expect(await access.open(), isNull);
    expect(await access.read(file), [1, 2]);
    expect((calls.last.arguments as Map)['token'], 'tok');
    await expectLater(
      access.write(file, Uint8List(1)),
      throwsA(isA<SyncFileUnavailable>()),
    );
    await access.forget(file);
  });

  test('without a channel the file is replaced in one step', () async {
    final dir = await Directory.systemTemp.createTemp('sync');
    addTearDown(() => dir.delete(recursive: true));
    const access = SyncFileAccess(native: false);
    final ref = SyncFileRef(token: '${dir.path}/a.aqsync', name: 'a.aqsync');
    await expectLater(access.read(ref), throwsA(isA<SyncFileUnavailable>()));
    await access.write(ref, Uint8List.fromList([1, 2, 3]));
    await access.write(ref, Uint8List.fromList([4]));
    expect(await access.read(ref), [4]);
    expect(dir.listSync(), hasLength(1));
  });

  for (final (size, scale) in [
    (const Size(320, 568), 1.0),
    (const Size(390, 844), 2.0),
  ]) {
    testWidgets('connect, back up and restore in German at $size x$scale', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final cloud = _Cloud();
      final store = _Store(DiveLog(dives: [_dive('d1')]));
      final media = _Media();
      await tester.pumpWidget(
        CupertinoApp(
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LogbookPage(
            store: store,
            media: media,
            syncAccess: cloud,
            syncSettings: _Settings(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('logbook_more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sync und Sicherung'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      Future<void> tap(String key) async {
        await tester.scrollUntilVisible(
          find.byKey(Key(key)),
          80,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      await tap('backup_create');
      store.log = const DiveLog();
      await tap('backup_restore');
      expect(find.text('Sicherung wiederhergestellt'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(Scrollable).last, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tap('sync_create');
      expect(cloud.bytes, isNotNull);
      expect(find.text('Logbook.aqsync'), findsOneWidget);
      cloud.bytes = utf8.encode('broken');
      await tap('sync_now');
      await tap('sync_rewrite');
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.widgetWithText(CupertinoDialogAction, 'Datei neu schreiben'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sync_error')), findsNothing);
      expect(decodeSyncFile(cloud.bytes!).dives, hasLength(1));
      cloud.offline = true;
      await tap('sync_now');
      expect(find.byKey(const Key('sync_error')), findsOneWidget);
      await tap('sync_disconnect');
      await tester.tap(
        find.widgetWithText(CupertinoDialogAction, 'Sync beenden'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sync_error')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
