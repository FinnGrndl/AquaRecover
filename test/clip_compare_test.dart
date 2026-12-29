import 'dart:io';

import 'package:aqua_recover/core/timeline/timeline_project.dart';
import 'package:aqua_recover/core/timeline/timeline_render_plan.dart';
import 'package:aqua_recover/core/timeline/timeline_render_service.dart';
import 'package:aqua_recover/core/timeline/timeline_textures.dart';
import 'package:aqua_recover/core/processing/ffmpeg_video_backend.dart';
import 'package:aqua_recover/features/timeline/timeline_editor_page.dart';
import 'package:aqua_recover/features/timeline/widgets/timeline_viewer.dart';
import 'package:aqua_recover/l10n/l10n.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

TimelineClip _video(
  String id,
  ClipCompareMode mode, {
  double aspect = 16 / 9,
  List<ClipEffect> effects = const [],
  ClipTransition transition = ClipTransition.cut,
}) => TimelineClip(
  id: id,
  path: '/m/$id.mov',
  kind: TimelineClipKind.video,
  sourceStart: 2,
  sourceEnd: 12,
  sourceDuration: 60,
  transition: transition,
  effects: effects,
  compare: ClipCompare(
    mode: mode,
    mediaAspect: aspect,
    beforeLabel: 'Vorher',
    afterLabel: 'Nachher',
  ),
);

class _FfmpegService extends TimelineRenderService {
  _FfmpegService({super.textures});

  @override
  TimelineRenderBackend get backend => TimelineRenderBackend.ffmpeg;
}

TimelineRenderPlan _plan(List<TimelineClip> clips) =>
    TimelineCompiler.compile(TimelineProject(id: 'p', clips: clips));

PlanLayer _layer(TimelineRenderPlan plan, String id) =>
    plan.layers.singleWhere((layer) => layer.id == id);

void main() {
  test('the original lies exactly on the clip and keeps its colours', () {
    final layer = _layer(
      _plan([_video('v', ClipCompareMode.split, aspect: 4 / 3)]),
      'v.before',
    );
    final key = layer.keys.single;
    expect((key.x, key.y, key.w, key.h), (240, 0, 1440, 1080));
    expect(layer.grade, isNull);
    expect(layer.look, isNull);
    expect((layer.sourceStart, layer.sourceDuration), (2, 10));
    expect(TimelineRenderPlan.evaluateEdge(layer, 3), 960);
  });

  test('a moving clip carries its original along', () {
    final plan = _plan([
      _video(
        'v',
        ClipCompareMode.split,
        aspect: 4 / 3,
        effects: [ClipEffect(EffectType.drift, intensity: 1)],
      ),
    ]);
    final clip = plan.clips.single;
    final layer = _layer(plan, 'v.before');
    expect(clip.fit, PlanFit.cover);
    for (final t in [0.0, 4.0, 9.9]) {
      final motion = TimelineRenderPlan.evaluateClip(clip, t);
      final key = TimelineRenderPlan.evaluateLayer(layer, t);
      expect(key.w, closeTo(1920 * motion.scale, 0.01));
      expect(key.h, closeTo(1440 * motion.scale, 0.01));
      expect(key.x + key.w / 2, closeTo(960 + motion.x, 0.01));
    }
  });

  test('a wipe uncovers the picture from right to left, then ends', () {
    final plan = _plan([_video('v', ClipCompareMode.wipe)]);
    final layer = _layer(plan, 'v.before');
    expect(TimelineRenderPlan.evaluateEdge(layer, 0), 1920);
    expect(TimelineRenderPlan.evaluateEdge(layer, 2.5), closeTo(960, 1));
    expect(TimelineRenderPlan.evaluateEdge(layer, 4), 0);
    expect(layer.duration, 4);
    final divider = _layer(plan, 'v.divider');
    expect((divider.start, divider.end), (1, 4));
    // The captions hand over as the divider passes them.
    final before = _layer(plan, 'v.beforeLabel');
    final after = _layer(plan, 'v.afterLabel');
    expect(before.end, lessThanOrEqualTo(4));
    expect(after.start, greaterThan(1));
    expect(after.end, 10);
  });

  test('a reveal dissolves the original away', () {
    final layer = _layer(
      _plan([_video('v', ClipCompareMode.reveal)]),
      'v.before',
    );
    expect(layer.edge, isEmpty);
    expect(TimelineRenderPlan.evaluateLayer(layer, 1).opacity, 1);
    expect(TimelineRenderPlan.evaluateLayer(layer, 2.8).opacity, 0);
  });

  test('the original crossfades together with its clip', () {
    final plan = _plan([
      _video('a', ClipCompareMode.split),
      _video('b', ClipCompareMode.split, transition: ClipTransition.crossfade),
    ]);
    final a = _layer(plan, 'a.before'), b = _layer(plan, 'b.before');
    expect(TimelineRenderPlan.evaluateLayer(a, 10).opacity, 0);
    expect(TimelineRenderPlan.evaluateLayer(b, 0).opacity, 0);
    expect(TimelineRenderPlan.evaluateLayer(b, 1).opacity, 1);
  });

  test('survives saving; a cut clip compares once', () {
    final clip = _video('v', ClipCompareMode.wipe, aspect: 1.5);
    final restored = TimelineClip.fromJson(clip.toJson());
    expect(restored.toJson(), clip.toJson());
    expect(restored.compare.mediaAspect, 1.5);
    final (left, right) = clip.splitAt(5, newId: 'w')!;
    expect(left.compare.mode, ClipCompareMode.wipe);
    expect(right.compare.isEnabled, isFalse);
    expect(
      ClipCompare.fromJson({'mode': 'x', 'mediaAspect': 'y'}).isEnabled,
      isFalse,
    );
  });

  test('native renderers get the edge', () {
    final layers =
        TimelineRenderService.planArguments(
              _plan([_video('v', ClipCompareMode.split)]),
              outputPath: '/o.mp4',
              generatedPaths: {
                'v.beforeLabel': '/b.png',
                'v.afterLabel': '/a.png',
              },
            )['layers']!
            as List;
    expect((layers.first as Map)['edge'], [
      {'t': 0.0, 'x': 960.0},
    ]);
  });

  final ffmpeg = FfmpegVideoBackend.locate();
  test(
    'an exported wipe shows the original left of the divider only',
    () async {
      final dir = await Directory.systemTemp.createTemp('compare');
      addTearDown(() => dir.delete(recursive: true));
      final source = '${dir.path}/in.mp4';
      final made = await Process.run(ffmpeg!, [
        '-f', 'lavfi', '-i', 'color=c=0x146478:s=320x180:r=30:d=4', //
        '-pix_fmt', 'yuv420p', source,
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      final service = _FfmpegService(
        textures: GeneratedTextureCache(directory: () async => dir),
      );
      final out = await service.render(
        TimelineProject(
          id: 'p',
          quality: TimelineQuality.hd,
          clips: [
            TimelineClip(
              id: 'v',
              path: source,
              kind: TimelineClipKind.video,
              sourceDuration: 4,
              sourceEnd: 4,
              compare: const ClipCompare(
                mode: ClipCompareMode.wipe,
                beforeLabel: 'Vorher',
                afterLabel: 'Nachher',
              ),
            ),
          ],
        ),
        outputPath: '${dir.path}/out.mp4',
      );
      // One row below the captions, at [t] seconds.
      Future<List<int>> row(double t) async {
        final result = await Process.run(ffmpeg, [
          '-v', 'error', '-ss', '$t', '-i', out, '-frames:v', '1', //
          '-vf', 'crop=1280:2:0:500', '-f', 'rawvideo', '-pix_fmt', 'rgb24',
          '-',
        ], stdoutEncoding: null);
        return result.stdout as List<int>;
      }

      List<int> at(List<int> row, int x) => row.sublist(x * 3, x * 3 + 3);
      bool original(List<int> c) =>
          (c[0] - 0x14).abs() < 8 &&
          (c[1] - 0x64).abs() < 8 &&
          (c[2] - 0x78).abs() < 8;

      final start = await row(0.2);
      expect(original(at(start, 20)), isTrue, reason: '${at(start, 20)}');
      expect(original(at(start, 1260)), isTrue);
      // The sweep runs from 0.8 s to 3 s: half way at 1.9 s.
      final middle = await row(1.9);
      expect(original(at(middle, 600)), isTrue);
      expect(original(at(middle, 680)), isFalse);
      expect(at(middle, 640).reduce((a, b) => a < b ? a : b), greaterThan(200));
      final end = await row(3.5);
      expect(original(at(end, 20)), isFalse);
      expect(original(at(end, 1260)), isFalse);
    },
    skip: ffmpeg == null ? 'needs ffmpeg' : false,
  );

  testWidgets('switching on the comparison measures the clip', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    double? aspect;
    await tester.pumpWidget(
      CupertinoApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: TimelineEditorPage(
          project: const TimelineProject(
            id: 'p',
            clips: [
              TimelineClip(
                id: 'a',
                path: '/m/a.jpg',
                kind: TimelineClipKind.image,
              ),
            ],
          ),
          aspectProbe: (_) async => aspect,
        ),
      ),
    );
    await tester.pump();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 300));
    }

    TimelineViewer viewer() => tester.widget(find.byType(TimelineViewer));

    await tap(find.byKey(const Key('timeline_tool_edit')));
    await tap(find.byKey(const Key('timeline_tool_compare')));
    // An unreadable file is explained, not compared.
    await tap(find.text('Geteilt'));
    expect(find.text('Vergleich nicht möglich'), findsOneWidget);
    await tap(find.byType(CupertinoDialogAction));
    await tester.pump(const Duration(milliseconds: 500));

    aspect = 1.5;
    await tap(find.text('Geteilt'));
    final compare = viewer().project.clips.single.compare;
    expect(compare.mode, ClipCompareMode.split);
    expect(compare.mediaAspect, 1.5);
    expect((compare.beforeLabel, compare.afterLabel), ('Vorher', 'Nachher'));
    expect(find.byKey(const ValueKey('preview-edge-a.before')), findsOneWidget);

    await tap(find.byKey(const Key('timeline_compare_labels')));
    expect(viewer().project.clips.single.compare.beforeLabel, isEmpty);
    await tap(find.text('Aus'));
    expect(viewer().project.clips.single.compare.isEnabled, isFalse);
  });
}
