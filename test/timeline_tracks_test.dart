import 'package:aqua_recover/core/timeline/timeline_project.dart';
import 'package:aqua_recover/features/timeline/timeline_controller.dart';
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
      await tester.pump();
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
}
