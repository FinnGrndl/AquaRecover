import 'package:aqua_recover/core/timeline/auto_edit.dart';
import 'package:aqua_recover/core/timeline/beat_detection.dart';
import 'package:aqua_recover/core/timeline/timeline_project.dart';
import 'package:aqua_recover/core/timeline/timeline_render_plan.dart';
import 'package:aqua_recover/core/timeline/timeline_textures.dart';
import 'package:flutter_test/flutter_test.dart';

BeatGrid grid({
  double bpm = 120,
  double seconds = 60,
  double offset = 0.2,
  int barPhase = 0,
  List<double>? energy,
}) {
  final period = 60 / bpm;
  final beats = [for (var t = offset; t < seconds; t += period) t];
  return BeatGrid(
    bpm: bpm,
    beats: beats,
    duration: seconds,
    barPhase: barPhase,
    energy: energy ?? [for (final _ in beats) 1.0],
  );
}

List<AutoEditMedia> media(int photos, {List<double> videos = const []}) => [
  for (var i = 0; i < photos; i++)
    AutoEditMedia(path: '/m/photo$i.jpg', kind: TimelineClipKind.image),
  for (final (i, d) in videos.indexed)
    AutoEditMedia(
      path: '/m/clip$i.mov',
      kind: TimelineClipKind.video,
      duration: d,
    ),
];

const song = AutoEditSong(path: '/m/song.m4a', name: 'Song', duration: 60);

/// Timeline time of every beat, counted from where the song starts.
List<double> beatTimes(BeatGrid g, double start) => [
  for (final b in g.beats)
    if (b >= start - 1e-9) b - start,
];

void expectCutsOnBeats(TimelineProject project, BeatGrid g) {
  final start = project.audioClips.single.sourceStart;
  final times = beatTimes(g, start);
  for (final entry in project.layout.entries) {
    final onBeat = times.any((t) => (t - entry.start).abs() < 1e-6);
    expect(onBeat, isTrue, reason: 'cut at ${entry.start}');
    expect(entry.overlapIn, 0);
  }
  final end = project.duration;
  expect(times.any((t) => (t - end).abs() < 1e-6), isTrue);
}

void main() {
  test('cuts every shot on a beat and uses every photo once', () {
    final g = grid();
    final result = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: media(8),
      song: song,
      grid: g,
      options: const AutoEditOptions(
        introTitle: 'Blue Hole',
        introSubtitle: 'Dahab',
      ),
    );
    final project = result.project;
    expect(project.clips, hasLength(8));
    expect(result.skippedMedia, isEmpty);
    expectCutsOnBeats(project, g);
    // Balanced pace at 120 BPM: four beats, two seconds a shot.
    expect(project.clips[3].duration, closeTo(2, 1e-6));
    // The intro is a bar or two and carries the title.
    expect(project.clips.first.duration, greaterThanOrEqualTo(2));
    final title = project.overlays.single;
    expect(title.kind, OverlayKind.text);
    expect(title.title!.text, 'Blue Hole\nDahab');
    expect(title.end, lessThanOrEqualTo(project.clips.first.duration));
    // The song starts on the first downbeat and ends with the picture.
    final music = project.audioClips.single;
    expect(music.sourceStart, closeTo(0.2, 1e-9));
    expect(music.start, 0);
    expect(music.duration, closeTo(project.duration, 1e-6));
    expect(music.fadeOut, greaterThan(0));
    expect(project.clips.last.fadeOut, greaterThan(0));
    // Ends on a bar.
    final beatsIn = ((project.duration) / g.period).round();
    expect(beatsIn % 4, 0);
  });

  test('shows a long clip more than once and mutes clips', () {
    final g = grid();
    final project = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: media(1, videos: [20]),
      song: song,
      grid: g,
    ).project;
    final videoShots = project.clips.where((c) => c.isVideo).toList();
    expect(videoShots.length, 3);
    expect(videoShots.every((c) => c.muted), isTrue);
    final starts = videoShots.map((c) => c.sourceStart).toList();
    expect(starts.toSet(), hasLength(3));
    for (final c in videoShots) {
      expect(c.sourceEnd!, lessThanOrEqualTo(20 + 1e-9));
    }
    expectCutsOnBeats(project, g);
  });

  test('slows a short clip instead of drifting off the beat', () {
    final g = grid();
    final project = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: media(1, videos: [1.5]),
      song: song,
      grid: g,
    ).project;
    final clip = project.clips.firstWhere((c) => c.isVideo);
    expect(clip.speed, lessThan(1));
    expect(clip.speed, greaterThanOrEqualTo(0.5));
    expectCutsOnBeats(project, g);
  });

  test('leaves media out evenly when the song is too short', () {
    final g = grid(seconds: 12);
    final result = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: media(30),
      song: const AutoEditSong(path: '/m/s.m4a', name: 's', duration: 12),
      grid: g,
    );
    expect(result.skippedMedia, isNotEmpty);
    expect(result.usedMedia.first, '/m/photo0.jpg');
    expect(result.project.duration, lessThanOrEqualTo(12));
    expectCutsOnBeats(result.project, g);
  });

  test('fills a fixed length by repeating media', () {
    final g = grid();
    final project = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: media(3),
      song: song,
      grid: g,
      options: const AutoEditOptions(length: AutoEditLength.seconds30),
    ).project;
    expect(project.duration, lessThanOrEqualTo(30));
    expect(project.duration, greaterThan(26));
    expect(project.clips.length, greaterThan(3));
    expectCutsOnBeats(project, g);
  });

  test('cuts faster on fast pace and slower in quiet bars', () {
    final g = grid(
      energy: [for (var i = 0; i < 120; i++) i >= 40 && i < 56 ? 0.1 : 1.0],
    );
    final project = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: media(40),
      song: song,
      grid: g,
      options: const AutoEditOptions(pace: AutoEditPace.fast),
    ).project;
    final durations = project.clips.skip(1).map((c) => c.duration).toList();
    expect(durations.where((d) => (d - 1).abs() < 1e-6), isNotEmpty);
    expect(durations.where((d) => d > 1.5), isNotEmpty);
    expectCutsOnBeats(project, g);
  });

  test('puts a photo under the intro title', () {
    final project = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: [
        const AutoEditMedia(
          path: '/m/short.mov',
          kind: TimelineClipKind.video,
          duration: 0.8,
        ),
        ...media(2),
      ],
      song: song,
      grid: grid(),
      options: const AutoEditOptions(introTitle: 'Hi'),
    ).project;
    expect(project.clips.first.isVideo, isFalse);
    expect(project.overlays.single.title!.style, TitleStyle.outline);
  });

  test('makes a project that saves, loads, and compiles', () {
    final project = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: media(4, videos: [10]),
      song: song,
      grid: grid(),
      options: const AutoEditOptions(introTitle: 'A', introSubtitle: 'B'),
    ).project;
    final loaded = TimelineProject.fromJson(project.toJson());
    expect(loaded.clips.length, project.clips.length);
    expect(loaded.overlays.single.lane, 0);
    expect(loaded.audioClips.single.lane, 0);
    expect(loaded.videoTracks, hasLength(1));
    expect(loaded.audioTracks, hasLength(1));
    final plan = TimelineCompiler.compile(loaded);
    expect(plan.duration, closeTo(project.duration, 1e-6));
  });

  test('returns an empty movie without usable media', () {
    final result = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: const [],
      song: song,
      grid: grid(),
    );
    expect(result.project.clips, isEmpty);
    expect(result.project.audioClips, isEmpty);
  });

  test('very short clips play slower instead of past their end', () {
    for (final (bpm, videos, length) in [
      (120.0, [0.8, 0.8, 0.8], AutoEditLength.media),
      (140.0, [2.0, 0.3], AutoEditLength.media),
      (70.0, [1.0, 0.5, 3.0], AutoEditLength.song),
    ]) {
      final g = grid(bpm: bpm);
      final project = autoEditToBeat(
        id: 'p',
        name: 'Dive',
        media: media(0, videos: videos),
        song: song,
        grid: g,
        options: AutoEditOptions(pace: AutoEditPace.calm, length: length),
      ).project;
      for (final c in project.clips) {
        expect(c.sourceEnd!, lessThanOrEqualTo(c.sourceDuration! + 1e-9));
      }
      expectCutsOnBeats(project, g);
    }
  });

  test('a 9:16 intro title shrinks so no word breaks', () {
    ({double width, double height}) measure(TitleSpec t, int w, int h) {
      final size = measureTitle(t, canvasWidth: w, canvasHeight: h);
      return (width: size.width, height: size.height);
    }

    final project = autoEditToBeat(
      id: 'p',
      name: 'Dive',
      media: media(4),
      song: song,
      grid: grid(),
      measureTitle: measure,
      options: const AutoEditOptions(
        introTitle: 'Tauchgang, 29. Dez.',
        aspect: TimelineAspect.portrait,
      ),
    ).project;
    final title = project.overlays.single.title!;
    final size = project.outputSize;
    final word = measure(
      title.copyWith(text: 'Tauchgang,'),
      size.width,
      size.height,
    );
    final line = measure(title.copyWith(text: 'T'), size.width, size.height);
    // One line high: the word did not wrap.
    expect(word.height, closeTo(line.height, 1e-6));
    expect(word.width, lessThanOrEqualTo(size.width * 0.9));
  });
}
