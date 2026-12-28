import 'dart:io';

import 'package:aqua_recover/core/models/lut_profile.dart';
import 'package:aqua_recover/core/persistence/media_vault.dart';
import 'package:aqua_recover/core/processing/ffmpeg_video_backend.dart';
import 'package:aqua_recover/core/timeline/timeline_project.dart';
import 'package:aqua_recover/core/timeline/timeline_project_store.dart';
import 'package:aqua_recover/core/timeline/timeline_render_plan.dart';
import 'package:aqua_recover/core/utils/output_paths.dart';
import 'package:aqua_recover/features/timeline/timeline_controller.dart';
import 'package:aqua_recover/features/timeline/timeline_projects_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _oldApp =
    '/var/mobile/Containers/Data/Application/11111111-1111-1111-1111-111111111111';
const _newApp =
    '/var/mobile/Containers/Data/Application/22222222-2222-2222-2222-222222222222';

TimelineClip _clip(String id, String path) =>
    TimelineClip(id: id, path: path, kind: TimelineClipKind.image);

void main() {
  late Directory dir;
  late Directory picker;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('movie_media');
    picker = await Directory(p.join(dir.path, 'tmp')).create();
  });
  tearDown(() => dir.delete(recursive: true));

  Future<String> pick(String name, [String text = 'photo']) async {
    final file = File(p.join(picker.path, name));
    await file.writeAsString(text);
    return file.path;
  }

  TimelineProjectStore store([String app = 'app']) => TimelineProjectStore(
    directory: () async => Directory(p.join(dir.path, app, 'Documents')),
    vault: MediaVault(
      root: () async => Directory(p.join(dir.path, app, 'Support')),
      needsCopy: (path) => true,
      temporaryDirectories: () async => [picker],
    ),
  );

  group('kept media', () {
    test('survives an app update that moves the app folder', () async {
      final photo = await pick('reef.jpg');
      final sound = await pick('waves.m4a');
      final cube = await pick('blue.cube');
      final kept = await store().keepMedia('m1', [photo, sound, cube]);
      await store().save(
        TimelineProject(
          id: 'm1',
          clips: [
            _clip('a', photo).copyWith(look: LutProfile.customCube(cube)),
          ],
          overlays: [
            TimelineOverlay(
              id: 'o',
              kind: OverlayKind.image,
              path: photo,
              start: 0,
            ),
          ],
          audioClips: [TimelineAudioClip(id: 's', path: sound)],
        ).mapPaths((path) => kept[path]!),
      );
      await picker.delete(recursive: true);
      await Directory(
        p.join(dir.path, 'app'),
      ).rename(p.join(dir.path, 'updated'));

      final loaded = (await store('updated').load('m1'))!;
      expect(loaded.mediaPaths, hasLength(3));
      expect(await store('updated').missingMedia(loaded), isEmpty);
      expect(p.basename(loaded.clips.single.path), 'reef.jpg');
      expect(await File(loaded.clips.single.look.path!).exists(), isTrue);
    });

    test('moves picker files and copies files in use elsewhere', () async {
      final a = await pick('a.jpg');
      final moved = await store().keepMedia('m1', [a], move: true);
      expect(await File(a).exists(), isFalse);
      expect(await File(moved[a]!).readAsString(), 'photo');

      final b = await pick('b.jpg');
      await store().keepMedia('m1', [b]);
      expect(await File(b).exists(), isTrue);
    });

    test('never replaces a kept file of the same name', () async {
      final first = await pick('IMG_1.jpg', 'one');
      final one = await store().keepMedia('m1', [first], move: true);
      final second = await pick('IMG_1.jpg', 'two');
      final two = await store().keepMedia('m1', [second], move: true);
      expect(await File(one[first]!).readAsString(), 'one');
      expect(await File(two[second]!).readAsString(), 'two');
      // Kept files are not copied again.
      expect(await store().keepMedia('m1', two.values), isEmpty);
    });

    test('goes when no clip needs it and with the movie', () async {
      final s = store();
      final a = await pick('a.jpg'), b = await pick('b.jpg');
      final kept = await s.keepMedia('m1', [a, b]);
      final project = TimelineProject(id: 'm1', clips: [_clip('a', kept[a]!)]);
      await s.save(project);
      await s.pruneMedia(project);
      expect(await File(kept[a]!).exists(), isTrue);
      expect(await File(kept[b]!).exists(), isFalse);

      await s.delete('m1');
      expect(await File(kept[a]!).exists(), isFalse);
      expect(await s.list(), isEmpty);
    });

    test('reads paths older versions saved in a moved iOS app folder', () {
      final folder = Directory('$_newApp/Library/Application Support/x/m1');
      expect(
        MediaVault.resolve(folder, '$_oldApp/Documents/a.jpg'),
        '$_newApp/Documents/a.jpg',
      );
      expect(MediaVault.resolve(folder, '/Users/me/a.jpg'), '/Users/me/a.jpg');
      // A stored name cannot point outside the movie's folder.
      expect(
        MediaVault.resolve(folder, 'vault:../../secret'),
        '${folder.path}/secret',
      );
    });
  });

  test('the newest of many saves wins and is what the list shows', () async {
    final s = store();
    for (var i = 1; i <= 20; i++) {
      // Not awaited, like autosave and leaving the editor.
      s.save(TimelineProject(id: 'm1', name: 'v$i')).ignore();
    }
    expect((await s.list()).single.name, 'v20');
  });

  test('replacing paths keeps selection and undo', () {
    final c = TimelineController(
      TimelineProject(id: 'm1', clips: [_clip('a', '/tmp/a.jpg')]),
    );
    addTearDown(c.dispose);
    c.select('a');
    c.updateClip('a', (clip) => clip.copyWith(stillSeconds: 5));
    c.replacePaths({'/tmp/a.jpg': '/kept/a.jpg'});
    expect(c.selectedClip!.path, '/kept/a.jpg');
    c.undo();
    expect(c.project.clips.single.path, '/kept/a.jpg');
    expect(c.project.clips.single.stillSeconds, 3);
    expect(c.canUndo, isFalse);
  });

  test('audio extracted from a slowed clip stays in sync', () {
    final c = TimelineController(
      const TimelineProject(
        id: 'm1',
        clips: [
          TimelineClip(
            id: 'v',
            path: '/m/v.mov',
            kind: TimelineClipKind.video,
            sourceStart: 2,
            sourceEnd: 6,
            sourceDuration: 10,
            speed: .5,
          ),
        ],
      ),
    );
    addTearDown(c.dispose);
    c.select('v');
    c.extractAudio();
    final item = c.project.audioClips.single;
    expect(item.duration, 8);
    final segment = TimelineCompiler.compile(c.project).audio.single;
    expect(
      (segment.speed, segment.sourceDuration, segment.duration),
      (.5, 4, 8),
    );
    final (first, second) = item.splitAt(2, newId: 'n')!;
    expect(first.sourceEnd, 3);
    expect((second.sourceStart, second.start, second.duration), (3, 2, 6));
    expect(TimelineAudioClip.fromJson(item.toJson()).speed, .5);
  });

  testWidgets('leaving right after an edit keeps it', (tester) async {
    final s = _SlowStore();
    await tester.pumpWidget(CupertinoApp(home: TimelineProjectsPage(store: s)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reef'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reef').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField), 'Wreck');
    await tester.tap(find.text('Rename'));
    // Less than the autosave delay.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('timeline_back')));
    await tester.pumpAndSettle();
    expect(find.text('Wreck'), findsOneWidget);
    expect(find.text('Reef'), findsNothing);
  });

  test('movie files keep letters and lose what file systems forbid', () {
    expect(OutputPaths.fileStem('März: Tauchgang/7?'), 'März Tauchgang 7');
    expect(OutputPaths.fileStem(' ../..'), 'AquaRecover movie');
    expect(OutputPaths.fileStem('潜' * 200).runes, hasLength(50));
  });

  test('reads the shape of a video from the ffmpeg banner', () {
    const video =
        'Stream #0:0[0x1](und): Video: hevc (Main) (hvc1 / 0x31637668), '
        'yuv420p(tv, bt709), 1920x1080 [SAR 1:1 DAR 16:9], 8000 kb/s';
    expect(FfmpegVideoBackend.parseAspect(video), 16 / 9);
    expect(
      FfmpegVideoBackend.parseAspect(
        '$video\n  displaymatrix: rotation of -90.00 degrees',
      ),
      9 / 16,
    );
    expect(FfmpegVideoBackend.parseAspect('Audio: aac'), isNull);
  });
}

/// Keeps its projects in memory; a save counts from the moment it is asked
/// for, as with the real store.
class _SlowStore extends TimelineProjectStore {
  final projects = {'m1': const TimelineProject(id: 'm1', name: 'Reef')};

  @override
  Future<void> save(TimelineProject project) async =>
      projects[project.id] = project;

  @override
  Future<List<TimelineProject>> list() async => projects.values.toList();
}
