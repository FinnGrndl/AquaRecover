// Real iPhone sizes, pixel ratios, and safe areas: track controls must be
// on screen and usable, not only present in the tree.
import 'package:aqua_recover/core/timeline/timeline_project.dart';
import 'package:aqua_recover/features/timeline/timeline_editor_page.dart';
import 'package:aqua_recover/features/timeline/widgets/timeline_viewer.dart';
import 'package:flutter/cupertino.dart';
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

const _photo = TimelineClip(
  id: 'a',
  path: '/m/a.jpg',
  kind: TimelineClipKind.image,
  stillSeconds: 5,
);
const _photo2 = TimelineClip(
  id: 'b',
  path: '/m/b.jpg',
  kind: TimelineClipKind.image,
  stillSeconds: 5,
);

void _device(WidgetTester t, Size s, {double top = 59, double bottom = 34}) {
  t.view.devicePixelRatio = 3;
  t.view.physicalSize = s * 3;
  t.view.padding = FakeViewPadding(top: top * 3, bottom: bottom * 3);
  t.view.viewPadding = FakeViewPadding(top: top * 3, bottom: bottom * 3);
  addTearDown(t.view.reset);
}

TimelineProject _p(WidgetTester t) =>
    t.widget<TimelineViewer>(find.byType(TimelineViewer)).project;

Future<void> _hitTap(WidgetTester t, Finder f, String what) async {
  final h = f.hitTestable();
  expect(h, findsOneWidget, reason: what);
  await t.tap(h);
  await _settle(t);
}

void main() {
  for (final (name, size, top, bottom) in [
    ('iPhone 15', const Size(393, 852), 59.0, 34.0),
    ('iPhone SE', const Size(375, 667), 20.0, 0.0),
    ('iPhone 15 Pro Max', const Size(430, 932), 59.0, 34.0),
  ]) {
    testWidgets('$name with safe areas: tracks, track menu, magnet, drag up', (
      t,
    ) async {
      _device(t, size, top: top, bottom: bottom);
      await t.pumpWidget(
        CupertinoApp(
          home: TimelineEditorPage(
            project: const TimelineProject(id: 'x', clips: [_photo, _photo2]),
            today: DateTime(2026, 12, 29),
            overlayProbe: (_) async => (aspect: 16 / 9, duration: null),
          ),
        ),
      );
      await _settle(t);
      for (var i = 0; i < 3; i++) {
        await _hitTap(
          t,
          find.byKey(const Key('timeline_add_video_track')),
          'add video #$i',
        );
        await _hitTap(
          t,
          find.byKey(Key(i.isEven ? 'track_add_video' : 'track_add_overlay')),
          'sheet',
        );
      }
      expect(_p(t).videoTracks, hasLength(3));
      for (var i = 0; i < 2; i++) {
        await _hitTap(
          t,
          find.byKey(const Key('timeline_add_audio_track')),
          'add audio #$i',
        );
      }
      expect(_p(t).audioTracks, hasLength(2));
      await _hitTap(
        t,
        find.byKey(const Key('timeline_track_video_0')),
        'header v0',
      );
      await _hitTap(
        t,
        find.byKey(const Key('track_action_video_below')),
        'below',
      );
      expect(_p(t).videoTracks, hasLength(4));
      // The menu also opens on the lane itself: a tap or a long press on
      // empty room in it, on screen.
      for (final longPress in [false, true]) {
        // The iPhone SE scrolls the strip to its last lane.
        await t.ensureVisible(find.byKey(const Key('timeline_band_audio_1')));
        await _settle(t);
        final lane = t.getRect(find.byKey(const Key('timeline_band_audio_1')));
        final screen = t.view.physicalSize / t.view.devicePixelRatio;
        final at = Offset(
          (lane.left + 60).clamp(0, screen.width - 8),
          lane.center.dy,
        );
        if (longPress) {
          await t.longPressAt(at);
        } else {
          await t.tapAt(at);
        }
        await _settle(t);
        expect(
          find.byKey(const Key('track_action_audio_below')),
          findsOneWidget,
          reason: 'menu on the lane, longPress=$longPress',
        );
        Navigator.of(
          t.element(find.byKey(const Key('track_action_audio_below'))),
        ).pop();
        await _settle(t);
      }
      final semantics = t.ensureSemantics();
      final magnet = t.getSemantics(find.bySemanticsLabel('Magnet'));
      final data = magnet.getSemanticsData();
      // VoiceOver reads it as an enabled button it can press.
      expect(data.flagsCollection.isEnabled, Tristate.isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      semantics.dispose();
      await _hitTap(t, find.byKey(const Key('timeline_magnet')), 'magnet');
      // Long press main clip b and drag onto video track lane 1.
      final clip = t.getRect(find.byKey(const Key('timeline_clip_a')));
      final band = find.byKey(const Key('timeline_band_video_1'));
      final target = t.getRect(band);
      final g = await t.startGesture(clip.center);
      await t.pump(const Duration(milliseconds: 600));
      for (var i = 1; i <= 10; i++) {
        await g.moveTo(
          Offset.lerp(
            clip.center,
            Offset(clip.center.dx, target.center.dy),
            i / 10,
          )!,
        );
        await t.pump();
      }
      await g.up();
      await _settle(t);
      expect(_p(t).clips.map((c) => c.id), ['b']);
      expect(_p(t).overlays.single.lane, 1);
      expect(_p(t).magnetic, isTrue);
    });
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
}
