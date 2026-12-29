import 'package:aqua_recover/core/timeline/timeline_project.dart';
import 'package:aqua_recover/features/timeline/timeline_controller.dart';
import 'package:aqua_recover/features/timeline/timeline_editor_page.dart';
import 'package:aqua_recover/features/timeline/widgets/timeline_strip.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

const _photo = TimelineClip(
  id: 'a',
  path: '/m/a.jpg',
  kind: TimelineClipKind.image,
  stillSeconds: 10,
);

TimelineOverlay _overlay(String id, {int lane = 0, double start = 0}) =>
    TimelineOverlay(
      id: id,
      kind: OverlayKind.image,
      path: '/m/$id.jpg',
      lane: lane,
      start: start,
    );

TimelineAudioClip _sound(String id, {int lane = 0}) => TimelineAudioClip(
  id: id,
  path: '/m/$id.m4a',
  lane: lane,
  sourceDuration: 4,
);

TimelineController _controller({
  List<TimelineOverlay> overlays = const [],
  List<TimelineAudioClip> audio = const [],
}) {
  final controller = TimelineController(
    TimelineProject(
      id: 't',
      clips: const [_photo],
      overlays: overlays,
      audioClips: audio,
    ),
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('controller', () {
    test('a project gets one track per lane in use', () {
      final c = _controller(
        overlays: [_overlay('o'), _overlay('p', lane: 3)],
        audio: [_sound('m')],
      );
      expect(c.project.videoTracks, hasLength(2));
      expect(c.project.audioTracks, hasLength(1));
      expect(c.overlayById('p')!.lane, 1);
    });

    test('added tracks stay empty and undo removes them', () {
      final c = _controller();
      expect(c.addTrack(TrackKind.video), 0);
      expect(c.addTrack(TrackKind.video), 1);
      expect(c.addTrack(TrackKind.audio), 0);
      expect(c.project.videoTracks, hasLength(2));
      expect(c.project.audioTracks, hasLength(1));
      c.undo();
      expect(c.project.audioTracks, isEmpty);
    });

    test('items vanish with their last item only on unpinned tracks', () {
      final c = _controller(overlays: [_overlay('o')]);
      c.select('o');
      c.deleteSelected();
      expect(c.project.videoTracks, isEmpty);

      final d = _controller(overlays: [_overlay('o')]);
      d.renameTrack(TrackKind.video, 0, '  B-roll ');
      expect(d.project.videoTracks.single.name, 'B-roll');
      d.select('o');
      d.deleteSelected();
      expect(d.project.videoTracks.single.name, 'B-roll');
    });

    test('a new item lands on an empty added track', () {
      final c = _controller();
      c.addTrack(TrackKind.audio);
      c.addAudio(path: '/m/song.m4a', sourceDuration: 20);
      expect(c.project.audioTracks, hasLength(1));
      expect(c.project.audioClips.single.lane, 0);
    });

    test('locked tracks refuse selection and new items', () {
      final c = _controller(overlays: [_overlay('o')]);
      c.select('o');
      expect(c.selectedOverlay?.id, 'o');
      c.toggleTrackLocked(TrackKind.video, 0);
      expect(c.selection.isNone, isTrue);
      c.select('o');
      expect(c.selection.isNone, isTrue);
      expect(c.isLocked('o'), isTrue);
      c.addOverlay(path: '/m/new.jpg', kind: OverlayKind.image);
      final added = c.project.overlays.firstWhere((o) => o.id != 'o');
      expect(added.lane, 1);
      expect(c.project.videoTracks, hasLength(2));
    });

    test('moving a track swaps its items and settings', () {
      final c = _controller(
        overlays: [_overlay('low'), _overlay('high', lane: 1)],
      );
      c.toggleTrackHidden(TrackKind.video, 0);
      expect(c.moveTrack(TrackKind.video, 0, 1), isTrue);
      expect(c.overlayById('low')!.lane, 1);
      expect(c.overlayById('high')!.lane, 0);
      expect(c.project.videoTracks[1].hidden, isTrue);
      expect(c.project.videoTracks[0].hidden, isFalse);
      expect(c.moveTrack(TrackKind.video, 1, 1), isFalse);
    });

    test('deleting a track removes its items and closes the gap', () {
      final c = _controller(
        overlays: [
          _overlay('a'),
          _overlay('b', lane: 1),
          _overlay('c', lane: 2),
        ],
      );
      c.deleteTrack(TrackKind.video, 1);
      expect(c.overlayById('b'), isNull);
      expect(c.overlayById('c')!.lane, 1);
      expect(c.project.videoTracks, hasLength(2));
    });

    test('track volume and mute reach the render plan', () {
      final c = _controller(audio: [_sound('m')]);
      c.setTrackVolume(TrackKind.audio, 0, 0.5);
      expect(c.plan.audio.single.volume, closeTo(0.5, 1e-9));
      c.toggleTrackMuted(TrackKind.audio, 0);
      expect(c.plan.audio, isEmpty);
    });
  });

  group('strip', () {
    Future<void> pump(WidgetTester tester, TimelineController c) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        CupertinoApp(
          home: Align(
            alignment: Alignment.bottomCenter,
            child: TimelineStrip(controller: c),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('track buttons add empty tracks with headers', (tester) async {
      final c = _controller();
      await pump(tester, c);
      await tester.tap(find.byKey(const Key('timeline_add_video_track')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('track_add_video')));
      await tester.pumpAndSettle();
      expect(c.project.videoTracks.single.fullFrame, isTrue);
      await tester.tap(find.byKey(const Key('timeline_add_audio_track')));
      await tester.pump();
      expect(c.project.videoTracks, hasLength(1));
      expect(c.project.audioTracks, hasLength(1));
      expect(find.byKey(const Key('timeline_track_video_0')), findsOneWidget);
      expect(find.byKey(const Key('timeline_track_audio_0')), findsOneWidget);
    });

    testWidgets('the track menu hides, locks, and deletes', (tester) async {
      final c = _controller(overlays: [_overlay('o')]);
      await pump(tester, c);
      Future<void> choose(String action) async {
        await tester.tap(find.byKey(const Key('timeline_track_video_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('track_action_$action')));
        await tester.pumpAndSettle();
      }

      await choose('hide');
      expect(c.project.videoTracks.single.hidden, isTrue);
      expect(c.plan.layers.where((l) => l.id == 'o'), isEmpty);
      await choose('lock');
      expect(c.project.videoTracks.single.locked, isTrue);
      await tester.tap(find.byKey(const Key('timeline_overlay_o')));
      await tester.pump();
      expect(c.selection.isNone, isTrue);
      await choose('delete');
      await tester.tap(find.byKey(const Key('track_delete_confirm')));
      await tester.pumpAndSettle();
      expect(c.project.overlays, isEmpty);
      expect(c.project.videoTracks, isEmpty);
    });

    testWidgets('renaming a track shows the name in its menu', (tester) async {
      final c = _controller(audio: [_sound('m')]);
      await pump(tester, c);
      await tester.tap(find.byKey(const Key('timeline_track_audio_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('track_action_rename')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('track_rename_field')),
        'Voiceover',
      );
      await tester.tap(find.byKey(const Key('track_rename_save')));
      await tester.pumpAndSettle();
      expect(c.project.audioTracks.single.name, 'Voiceover');
      expect(c.project.audioTracks.single.pinned, isTrue);
    });
  });

  group('video tracks, context menu, and magnet', () {
    test('media placed on a video track fills the frame', () {
      final c = _controller();
      final lane = c.addTrack(TrackKind.video, fullFrame: true);
      final id = c.addOverlay(
        path: '/m/wide.mov',
        kind: OverlayKind.video,
        mediaAspect: 16 / 9,
        sourceDuration: 4,
        lane: lane,
      );
      final o = c.overlayById(id)!;
      expect(o.lane, lane);
      expect(o.widthFraction, closeTo(1, 1e-9));
      final tall = c.addOverlay(
        path: '/m/tall.jpg',
        kind: OverlayKind.image,
        mediaAspect: 9 / 16,
        lane: lane,
      );
      final t = c.overlayById(tall)!;
      // Busy at the playhead, so it goes right after the video.
      expect(t.start, closeTo(o.end, 1e-9));
      expect(t.widthFraction, closeTo((9 / 16) / (16 / 9), 1e-9));
    });

    test('overlays added without a track skip full-frame video tracks', () {
      final c = _controller();
      c.addTrack(TrackKind.video, fullFrame: true);
      final id = c.addOverlay(path: '/m/o.jpg', kind: OverlayKind.image);
      expect(c.overlayById(id)!.lane, 1);
      expect(c.project.videoTracks[1].fullFrame, isFalse);
    });

    test('inserting a track below shifts the tracks above', () {
      final c = _controller(overlays: [_overlay('a'), _overlay('b', lane: 1)]);
      expect(c.insertTrack(TrackKind.video, 1, fullFrame: true), 1);
      expect(c.overlayById('a')!.lane, 0);
      expect(c.overlayById('b')!.lane, 2);
      expect(c.project.videoTracks[1].fullFrame, isTrue);
    });

    test('a main clip moves to a video track and back', () {
      final c = TimelineController(
        const TimelineProject(
          id: 'm',
          clips: [
            _photo,
            TimelineClip(
              id: 'v',
              path: '/m/v.mov',
              kind: TimelineClipKind.video,
              sourceStart: 1,
              sourceEnd: 5,
              sourceDuration: 9,
              volume: .5,
            ),
          ],
        ),
      );
      addTearDown(c.dispose);
      final id = c.moveClipToTrack('v', 0, 2, mediaAspect: 16 / 9)!;
      expect(c.project.clips.map((x) => x.id), ['a']);
      final o = c.overlayById(id)!;
      expect(
        (o.kind, o.start, o.sourceStart, o.sourceEnd, o.volume),
        (OverlayKind.video, 2, 1, 5, .5),
      );
      expect(c.project.videoTracks.single.fullFrame, isTrue);
      expect(o.widthFraction, closeTo(1, 1e-9));
      // The last main clip cannot leave.
      expect(c.canMoveClipToTrack('a'), isFalse);

      c.moveOverlayToMain(id, 0);
      expect(c.project.clips.map((x) => x.id), ['v', 'a']);
      expect(c.project.overlays, isEmpty);
      expect(c.project.clips.first.sourceEnd, 5);
      c.undo();
      expect(c.project.clips.map((x) => x.id), ['a']);
    });

    test('titles cannot join the main track', () {
      final c = _controller();
      final id = c.addTitle(text: 'Hi');
      expect(c.canMoveToMain(id), isFalse);
    });

    test('the magnet closes gaps on every track and undoes', () {
      final c = _controller(
        overlays: [
          _overlay('a', start: 1),
          _overlay('b', start: 6),
          _overlay('c', lane: 1, start: 2),
        ],
        audio: [
          TimelineAudioClip(
            id: 's1',
            path: '/m/1.m4a',
            sourceDuration: 2,
            start: 0.5,
          ),
          TimelineAudioClip(
            id: 's2',
            path: '/m/2.m4a',
            sourceDuration: 2,
            start: 5,
          ),
        ],
      );
      c.toggleMagnet();
      expect(c.magnetic, isTrue);
      expect(c.overlayById('a')!.start, 1);
      expect(c.overlayById('b')!.start, closeTo(4, 1e-9));
      expect(c.overlayById('c')!.start, 2);
      expect(c.audioById('s2')!.start, closeTo(2.5, 1e-9));
      // Deleting the first item pulls the next one to its place? No: the
      // first item on a track keeps its own start.
      c.select('a');
      c.deleteSelected();
      expect(c.overlayById('b')!.start, closeTo(4, 1e-9));
      c.undo();
      c.undo();
      expect(c.magnetic, isFalse);
      expect(c.overlayById('b')!.start, 6);
    });

    test('with the magnet, a dropped item joins the row on its track', () {
      final c = _controller(overlays: [_overlay('a'), _overlay('b', start: 3)]);
      c.toggleMagnet();
      // Drop b in the middle of a: it stays on lane 0 and goes after a.
      c.beginGesture();
      c.moveItem('b', start: 1, resolveConflicts: false);
      c.endGesture();
      c.moveItem('b');
      expect(c.overlayById('b')!.lane, 0);
      expect(c.overlayById('b')!.start, closeTo(3, 1e-9));
    });

    test('magnet and full-frame tracks survive saving', () {
      final c = _controller(overlays: [_overlay('a')]);
      c.toggleMagnet();
      c.insertTrack(TrackKind.video, 0, fullFrame: true);
      final restored = TimelineProject.fromJson(c.project.toJson());
      expect(restored.magnetic, isTrue);
      expect(restored.videoTracks.first.fullFrame, isTrue);
    });
  });

  group('strip v2', () {
    testWidgets('many tracks scroll instead of hiding the headers', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = _controller(
        overlays: [for (var i = 0; i < 6; i++) _overlay('o$i', lane: i)],
      );
      await tester.pumpWidget(
        CupertinoApp(
          home: Align(
            alignment: Alignment.bottomCenter,
            child: TimelineStrip(controller: c, viewportHeight: 240),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(TimelineStrip)).height,
        closeTo(240, 1e-9),
      );
      expect(find.byKey(const Key('timeline_strip_vertical')), findsOneWidget);
      expect(find.byKey(const Key('timeline_track_video_5')), findsOneWidget);
    });

    testWidgets('a tap beside the items opens the track menu', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = _controller(audio: [_sound('m')]);
      final zoom = TimelineZoom(20);
      addTearDown(zoom.dispose);
      await tester.pumpWidget(
        CupertinoApp(
          home: Align(
            alignment: Alignment.bottomCenter,
            child: TimelineStrip(controller: c, zoom: zoom),
          ),
        ),
      );
      final band = find.byKey(const Key('timeline_band_audio_0'));
      final rect = tester.getRect(band);
      // Past the 4 s sound.
      await tester.tapAt(Offset(rect.left + 4.5 * 20 + 20, rect.center.dy));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('track_action_audio_below')));
      await tester.pumpAndSettle();
      expect(c.project.audioTracks, hasLength(2));
      expect(c.audioById('m')!.lane, 0);
    });
  });

  testWidgets('a main clip dragged up lands on a video track and back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = TimelineController(
      const TimelineProject(
        id: 'd',
        clips: [
          TimelineClip(id: 'a', path: '/m/a.jpg', kind: TimelineClipKind.image),
          TimelineClip(id: 'b', path: '/m/b.jpg', kind: TimelineClipKind.image),
        ],
        videoTracks: [TimelineTrack(id: 'v', pinned: true, fullFrame: true)],
      ),
    );
    addTearDown(c.dispose);
    final zoom = TimelineZoom(40);
    addTearDown(zoom.dispose);
    await tester.pumpWidget(
      CupertinoApp(
        home: Align(
          alignment: Alignment.bottomCenter,
          child: TimelineStrip(controller: c, zoom: zoom),
        ),
      ),
    );
    final band = tester.getRect(find.byKey(const Key('timeline_band_video_0')));
    final clip = tester.getRect(find.byKey(const Key('timeline_clip_a')));
    final gesture = await tester.startGesture(clip.center);
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 1; i <= 8; i++) {
      await gesture.moveTo(
        Offset(
          clip.center.dx,
          clip.center.dy + (band.center.dy - clip.center.dy) * i / 8,
        ),
      );
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(c.project.clips.map((x) => x.id), ['b']);
    final moved = c.overlayById('a')!;
    expect(moved.lane, 0);
    expect(moved.widthFraction, closeTo(1, 1e-9));

    // Select it and drag it back down onto the main track.
    await tester.pumpAndSettle();
    final item = tester.getRect(find.byKey(const Key('timeline_overlay_a')));
    final main = tester.getRect(find.byKey(const Key('timeline_clip_b')));
    final from = item.center;
    final back = await tester.startGesture(from);
    for (var i = 1; i <= 8; i++) {
      await back.moveTo(
        Offset(main.left + 4, from.dy + (main.center.dy - from.dy) * i / 8),
      );
      await tester.pump();
    }
    await back.up();
    await tester.pumpAndSettle();
    expect(c.project.overlays, isEmpty);
    expect(c.project.clips.map((x) => x.id), ['a', 'b']);
  });

  testWidgets('the iPhone editor keeps track headers with many tracks', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      CupertinoApp(
        home: TimelineEditorPage(
          project: TimelineProject(
            id: 'many',
            clips: const [_photo],
            overlays: [for (var i = 0; i < 9; i++) _overlay('o$i', lane: i)],
            audioClips: [for (var i = 0; i < 5; i++) _sound('s$i', lane: i)],
          ),
          today: DateTime(2026, 12, 29),
        ),
      ),
    );
    await tester.pump();
    // Not the thin overview: headers and the add buttons are there.
    expect(find.byKey(const Key('timeline_add_video_track')), findsOneWidget);
    expect(find.byKey(const Key('timeline_track_audio_4')), findsOneWidget);
    expect(find.byKey(const Key('timeline_strip_vertical')), findsOneWidget);
    expect(find.byKey(const Key('timeline_magnet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('timeline_magnet')));
    await tester.pump();
  });

  test('a last clip moved up stays inside the shorter movie', () {
    final c = TimelineController(
      const TimelineProject(
        id: 'end',
        clips: [
          TimelineClip(
            id: 'a',
            path: '/m/a.jpg',
            kind: TimelineClipKind.image,
            stillSeconds: 5,
          ),
          TimelineClip(
            id: 'b',
            path: '/m/b.jpg',
            kind: TimelineClipKind.image,
            stillSeconds: 5,
          ),
        ],
      ),
    );
    addTearDown(c.dispose);
    // Dropped where it was, at 5 s, past the end of the 5 s main track.
    c.moveClipToTrack('b', 0, 5);
    expect(c.overlayById('b')!.start, 0);
    expect(c.plan.layers.map((l) => l.id), contains('b'));
    // Dragging items past the end keeps a moment of them in the movie.
    c.moveItem('b', start: 20);
    expect(c.overlayById('b')!.start, closeTo(4.5, 1e-9));
  });
}
