import 'dart:io';

import 'package:aqua_recover/core/logbook/dive_log.dart';
import 'package:aqua_recover/core/logbook/dive_log_store.dart';
import 'package:aqua_recover/core/logbook/dive_media_vault.dart';
import 'package:aqua_recover/core/persistence/media_vault.dart';
import 'package:aqua_recover/features/logbook/logbook_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late Directory picker;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dive_media');
    picker = await Directory(p.join(dir.path, 'tmp')).create();
  });
  tearDown(() => dir.delete(recursive: true));

  DiveMediaVault vault([String app = 'app', bool copies = true]) =>
      DiveMediaVault(
        vault: MediaVault(
          root: () async => Directory(p.join(dir.path, app)),
          needsCopy: (_) => copies,
          temporaryDirectories: () async => [picker],
        ),
      );

  Future<DiveMedia> pick(String name) async {
    final file = File(p.join(picker.path, name));
    await file.writeAsString(name);
    return DiveMedia(
      path: file.path,
      isVideo: false,
      capturedAt: DateTime(2026, 5, 1, 10),
      depth: 12,
    );
  }

  Dive dive(String id, List<DiveMedia> media) =>
      Dive(id: id, number: 1, start: DateTime(2026, 5, 1, 10), media: media);

  Future<LogbookController> controller() async {
    final c = LogbookController(
      store: DiveLogStore(
        directory: () async => Directory(p.join(dir.path, 'log')),
      ),
      vault: vault(),
    );
    await c.load();
    return c;
  }

  test('a picked photo survives the picker and a moved app folder', () async {
    final photo = await pick('reef.jpg');
    const asset = DiveMedia(assetId: 'a', isVideo: false);
    final kept = await vault().keep([photo, asset]);
    expect(kept.first.path, isNot(photo.path));
    expect(kept.first.depth, 12);
    expect(kept.first.capturedAt, photo.capturedAt);
    expect(kept.last.assetId, 'a');
    await picker.delete(recursive: true);
    await Directory(p.join(dir.path, 'app')).rename(p.join(dir.path, 'new'));
    final path = await vault('new').resolve(kept.first.path!);
    expect(await File(path).readAsString(), 'reef.jpg');
  });

  test('a file that stays readable is linked where it is', () async {
    final photo = await pick('reef.jpg');
    final kept = await vault('app', false).keep([photo]);
    expect(kept.single.path, photo.path);
    expect(await vault().resolve(photo.path!), photo.path);
  });

  test('the same photo picked twice is recognised', () async {
    final photo = await pick('reef.jpg');
    final kept = (await vault().keep([photo])).single;
    expect(DiveMediaVault.sameFile(kept, await pick('reef.jpg')), isTrue);
    expect(DiveMediaVault.sameFile(kept, await pick('wreck.jpg')), isFalse);
  });

  test('copies go when nothing links to them, other files never', () async {
    final own = File(p.join(dir.path, 'own.jpg'));
    await own.writeAsString('mine');
    final kept = await vault().keep([await pick('a.jpg'), await pick('b.jpg')]);
    final c = await controller();
    await c.updateDive(
      dive('d1', [...kept, DiveMedia(path: own.path, isVideo: false)]),
    );
    await c.updateDive(dive('d2', [kept.last]));
    final a = File(await vault().resolve(kept.first.path!));
    final b = File(await vault().resolve(kept.last.path!));

    await c.updateDive(c.dive('d1')!.copyWith(notes: 'x'));
    expect((a.existsSync(), b.existsSync()), (true, true));
    await c.deleteDive('d1');
    expect((a.existsSync(), b.existsSync()), (false, true));
    await c.deleteDive('d2');
    expect(b.existsSync(), isFalse);
    expect(own.existsSync(), isTrue);
  });
}
