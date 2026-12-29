import 'dart:math' as math;

import 'beat_detection.dart';
import 'timeline_project.dart';

/// How quickly the auto edit cuts.
enum AutoEditPace {
  /// About three seconds a shot.
  calm(3.0),

  /// About two seconds a shot.
  balanced(1.9),

  /// About one second a shot.
  fast(0.95);

  const AutoEditPace(this.targetSeconds);

  /// Shot length the edit aims for before snapping to whole beats.
  final double targetSeconds;
}

/// How long the auto edit runs.
enum AutoEditLength {
  /// Every photo and clip once, as long as the song lasts.
  media(null),
  seconds15(15),
  seconds30(30),
  seconds60(60),

  /// The whole song, repeating media when there are too few.
  song(null);

  const AutoEditLength(this.seconds);

  final double? seconds;
}

/// A photo or clip the auto edit can use.
class AutoEditMedia {
  const AutoEditMedia({required this.path, required this.kind, this.duration});

  final String path;
  final TimelineClipKind kind;

  /// Length of a video in seconds when known.
  final double? duration;

  bool get isVideo => kind == TimelineClipKind.video;
}

/// The song the edit is cut to.
class AutoEditSong {
  const AutoEditSong({required this.path, required this.name, this.duration});

  final String path;
  final String name;

  /// Length in seconds; the beat grid's length when unknown.
  final double? duration;
}

class AutoEditOptions {
  const AutoEditOptions({
    this.pace = AutoEditPace.balanced,
    this.length = AutoEditLength.media,
    this.introTitle = '',
    this.introSubtitle = '',
    this.aspect = TimelineAspect.landscape,
  });

  final AutoEditPace pace;
  final AutoEditLength length;

  /// First line of the intro title; no title when both lines are empty.
  final String introTitle;

  /// Second, smaller line of the intro title, such as the date.
  final String introSubtitle;
  final TimelineAspect aspect;
}

/// Measures a title for a canvas, as `measureTitle` in
/// `timeline_textures.dart` does; passed in so this file needs no `dart:ui`.
typedef AutoEditTitleMeasure =
    ({double width, double height}) Function(
      TitleSpec title,
      int canvasWidth,
      int canvasHeight,
    );

/// What [autoEditToBeat] made.
class AutoEditResult {
  const AutoEditResult({
    required this.project,
    required this.usedMedia,
    required this.skippedMedia,
  });

  final TimelineProject project;

  /// Media that made it into the movie, in order of first appearance.
  final List<String> usedMedia;

  /// Media left out because the song was too short for all of it.
  final List<String> skippedMedia;
}

/// One stretch of a photo or video that goes on one shot.
class _Piece {
  const _Piece(this.media, this.part, this.parts, this.pass);

  final AutoEditMedia media;

  /// Which of [parts] stretches of a video this is.
  final int part, parts;

  /// How many times the media list has been gone through before.
  final int pass;
}

/// Shortest shot the edit makes, in seconds.
const _minShotSeconds = 0.6;

/// Builds a movie that cuts on the beats of [grid]: a short intro with a
/// title over the first shot while the song gets going, then one shot per
/// group of beats, a longer final shot that ends on a bar, and the song on
/// the first audio track fading out with the picture.
///
/// The result is an ordinary project: every shot, the title, and the song
/// can be edited in the movie editor afterwards. Clips keep their sound in
/// the project but start muted.
AutoEditResult autoEditToBeat({
  required String id,
  required String name,
  required List<AutoEditMedia> media,
  required AutoEditSong song,
  required BeatGrid grid,
  AutoEditOptions options = const AutoEditOptions(),
  AutoEditTitleMeasure? measureTitle,
}) {
  final empty = TimelineProject(id: id, name: name, aspect: options.aspect);
  final usable = [
    for (final m in media)
      if (!m.isVideo || (m.duration ?? 0) > 0.2) m,
  ];
  if (usable.isEmpty || grid.beats.length < 2) {
    return AutoEditResult(
      project: empty,
      usedMedia: const [],
      skippedMedia: [for (final m in media) m.path],
    );
  }
  final beats = _extendedBeats(grid, song.duration ?? grid.duration);
  final bar = grid.beatsPerBar;
  final period = grid.period;

  // Intro: one or two bars before the music is fully there.
  final strong = grid.firstStrongDownbeat.clamp(0, beats.length - 1);
  final introBars = bar * period >= 2.4 ? 1 : 2;
  var startBeat = grid.barPhase.clamp(0, beats.length - 1);
  if (strong - startBeat > introBars * bar) {
    startBeat = strong - introBars * bar;
  }
  var introEnd = math.max(strong, startBeat + introBars * bar);
  introEnd = math.min(introEnd, beats.length - 1);
  final t0 = beats[startBeat];

  final ordered = _introFirst(usable, (beats[introEnd] - t0));

  final endLimit = switch (options.length.seconds) {
    final seconds? => _lastDownbeatBefore(
      beats,
      grid,
      t0 + seconds,
      after: introEnd,
    ),
    null => beats.length - 1,
  };
  final repeat =
      options.length == AutoEditLength.song || options.length.seconds != null;

  var beatsPerShot = _beatsPerShot(options.pace.targetSeconds, period);
  List<_Shot> shots;
  var pieces = _pieces(ordered, beatsPerShot * period, pass: 0);
  while (true) {
    shots = _layShots(
      pieces: pieces,
      more: repeat
          ? (pass) => _pieces(ordered, beatsPerShot * period, pass: pass)
          : null,
      beats: beats,
      grid: grid,
      introStart: startBeat,
      introEnd: introEnd,
      endLimit: endLimit,
      beatsPerShot: beatsPerShot,
    );
    final placed = shots.length;
    if (repeat || placed >= pieces.length) break;
    // The song ended first: cut faster, then leave media out evenly.
    if (beatsPerShot > 1 && (beatsPerShot ~/ 2) * period >= _minShotSeconds) {
      beatsPerShot ~/= 2;
      pieces = _pieces(ordered, beatsPerShot * period, pass: 0);
      continue;
    }
    pieces = _evenly(pieces, math.max(1, placed - 1));
    shots = _layShots(
      pieces: pieces,
      beats: beats,
      grid: grid,
      introStart: startBeat,
      introEnd: introEnd,
      endLimit: endLimit,
      beatsPerShot: beatsPerShot,
    );
    break;
  }

  final clips = <TimelineClip>[];
  var zoomIn = true;
  for (final (i, shot) in shots.indexed) {
    final seconds = beats[shot.to] - beats[shot.from];
    final last = i == shots.length - 1;
    final fadeIn = i == 0 ? math.min(0.6, seconds / 3) : 0.0;
    final fadeOut = last ? math.min(1.2, seconds / 2) : 0.0;
    final m = shot.piece.media;
    if (m.isVideo) {
      final (start, speed) = _videoRange(shot.piece, seconds);
      clips.add(
        TimelineClip(
          id: 'auto$i',
          path: m.path,
          kind: TimelineClipKind.video,
          sourceDuration: m.duration,
          sourceStart: start,
          sourceEnd: start + seconds * speed,
          speed: speed,
          muted: true,
          fadeIn: fadeIn,
          fadeOut: fadeOut,
        ),
      );
    } else {
      clips.add(
        TimelineClip(
          id: 'auto$i',
          path: m.path,
          kind: TimelineClipKind.image,
          stillSeconds: seconds,
          motion: zoomIn ? ClipMotion.zoomIn : ClipMotion.zoomOut,
          fadeIn: fadeIn,
          fadeOut: fadeOut,
        ),
      );
      zoomIn = !zoomIn;
    }
  }
  final total = shots.isEmpty ? 0.0 : beats[shots.last.to] - t0;

  final overlays = <TimelineOverlay>[];
  final measure = measureTitle ?? _roughMeasure;
  final draft = empty;
  final rawTitle = _introTitle(options);
  final title = rawTitle == null
      ? null
      : _fitTitle(
          rawTitle,
          measure,
          draft.outputSize.width,
          draft.outputSize.height,
        );
  if (title != null && shots.isNotEmpty) {
    final introSeconds = beats[shots.first.to] - t0;
    final size = measure(
      title,
      draft.outputSize.width,
      draft.outputSize.height,
    );
    overlays.add(
      TimelineOverlay(
        id: 'autoTitle',
        kind: OverlayKind.text,
        title: title,
        start: math.min(0.3, introSeconds / 4),
        stillSeconds: math.max(
          1.0,
          introSeconds - math.min(0.3, introSeconds / 4) - 0.2,
        ),
        widthFraction: (size.width / draft.outputSize.width)
            .clamp(
              TimelineOverlay.minWidthFraction,
              TimelineOverlay.maxWidthFraction,
            )
            .toDouble(),
        mediaAspect: size.width / math.max(1, size.height),
        animationIn: OverlayAnimation.slideUp,
        animationOut: OverlayAnimation.fade,
      ),
    );
  }

  final songEnd = song.duration ?? grid.duration;
  final audio = [
    if (total > 0)
      TimelineAudioClip(
        id: 'autoSong',
        path: song.path,
        name: song.name,
        role: AudioRole.music,
        sourceStart: t0,
        sourceEnd: math.min(songEnd, t0 + total),
        sourceDuration: song.duration,
        fadeIn: t0 > 0.05 ? 0.3 : 0,
        fadeOut: math.min(2.0, total / 4),
      ),
  ];

  final used = <String>{for (final s in shots) s.piece.media.path};
  final project = TimelineProject(
    id: id,
    name: name,
    aspect: options.aspect,
    // One of the lengths the export settings offer.
    transitionSeconds: 0.3,
    clips: clips,
    overlays: overlays,
    audioClips: audio,
    videoTracks: overlays.isEmpty ? const [] : const [TimelineTrack(id: 'v0')],
    audioTracks: audio.isEmpty ? const [] : const [TimelineTrack(id: 'a0')],
  );
  return AutoEditResult(
    project: project,
    usedMedia: [
      for (final m in ordered)
        if (used.contains(m.path)) m.path,
    ],
    skippedMedia: [
      for (final m in media)
        if (!used.contains(m.path)) m.path,
    ],
  );
}

class _Shot {
  const _Shot(this.piece, this.from, this.to);

  final _Piece piece;

  /// Beat indices the shot starts and ends on.
  final int from, to;
}

/// Lays [pieces] (and, when [more] is given, further passes over the
/// media) onto the beats from [introStart] until the media or the song run
/// out or [endLimit] is reached. The first shot is the intro and runs to
/// [introEnd]; quiet bars get shots twice as long; the last shot runs on to
/// the end of its bar.
List<_Shot> _layShots({
  required List<_Piece> pieces,
  List<_Piece> Function(int pass)? more,
  required List<double> beats,
  required BeatGrid grid,
  required int introStart,
  required int introEnd,
  required int endLimit,
  required int beatsPerShot,
}) {
  final shots = <_Shot>[];
  final queue = [...pieces];
  var pass = 0;
  var at = introStart;
  final typical = _typicalEnergy(grid);
  while (at < endLimit) {
    if (queue.isEmpty) {
      if (more == null) break;
      queue.addAll(more(++pass));
      if (queue.isEmpty) break;
    }
    final piece = queue.removeAt(0);
    var length = shots.isEmpty ? introEnd - introStart : beatsPerShot;
    if (shots.isNotEmpty && _quiet(grid, at, length, typical)) {
      length = math.min(
        length * 2,
        math.max(beatsPerShot, grid.beatsPerBar * 2),
      );
    }
    // A clip too short for the shot gets a shorter one.
    while (length > 1 && !_fits(piece, beats, at, length)) {
      length ~/= 2;
    }
    var to = math.min(at + length, endLimit);
    if (to <= at) break;
    // Leave no stub too short to cut to at the end.
    if (endLimit - to > 0 &&
        beats[endLimit] - beats[to] < _minShotSeconds &&
        _covers(piece, beats[endLimit] - beats[at])) {
      to = endLimit;
    }
    shots.add(_Shot(piece, at, to));
    at = to;
  }
  if (shots.isEmpty) return shots;
  // End on a bar: stretch the last shot to the next downbeat.
  final last = shots.removeLast();
  var end = last.to;
  while (end < endLimit &&
      !_isDownbeat(grid, end) &&
      _covers(last.piece, beats[end + 1] - beats[last.from])) {
    end++;
  }
  if (end == last.to &&
      last.to - last.from < grid.beatsPerBar &&
      end + grid.beatsPerBar <= endLimit &&
      more == null &&
      _covers(last.piece, beats[end + grid.beatsPerBar] - beats[last.from])) {
    // A final shot gets at least a bar so the movie can breathe out.
    end += grid.beatsPerBar;
  }
  shots.add(_Shot(last.piece, last.from, end));
  return shots;
}

bool _isDownbeat(BeatGrid grid, int index) =>
    index >= grid.barPhase && (index - grid.barPhase) % grid.beatsPerBar == 0;

/// Whether [piece] can fill [seconds] at the slowest speed.
bool _covers(_Piece piece, double seconds) =>
    !piece.media.isVideo ||
    piece.media.duration! >= seconds * TimelineSpeed.min - 1e-9;

bool _fits(_Piece piece, List<double> beats, int from, int length) {
  if (!piece.media.isVideo) return true;
  final end = math.min(beats.length - 1, from + length);
  final seconds = beats[end] - beats[from];
  final per = piece.media.duration! / piece.parts;
  return per / seconds >= 0.5 || length == 1;
}

double _typicalEnergy(BeatGrid grid) {
  if (grid.energy.isEmpty) return 0;
  final sorted = [...grid.energy]..sort();
  return sorted[(sorted.length * 0.6).floor()];
}

bool _quiet(BeatGrid grid, int from, int length, double typical) {
  if (grid.energy.length < from + length || typical <= 0) return false;
  var sum = 0.0;
  for (var i = from; i < from + length; i++) {
    sum += grid.energy[i];
  }
  return sum / length < typical * 0.45;
}

/// Beat times, continued at the found tempo to the end of the song so the
/// edit can use the last bars, too.
List<double> _extendedBeats(BeatGrid grid, double songSeconds) {
  final beats = [...grid.beats];
  final period = grid.period;
  while (beats.last + period <= songSeconds + 1e-6) {
    beats.add(beats.last + period);
  }
  return beats;
}

/// The last downbeat at or before [seconds], but after [after].
int _lastDownbeatBefore(
  List<double> beats,
  BeatGrid grid,
  double seconds, {
  required int after,
}) {
  var best = beats.length - 1;
  for (var i = beats.length - 1; i > after; i--) {
    if (beats[i] <= seconds + 0.05 && _isDownbeat(grid, i)) return i;
    best = i;
  }
  return math.min(best, beats.length - 1);
}

/// Beats per shot: a power of two whose length is closest to [target]
/// seconds, and never shorter than the shortest shot.
int _beatsPerShot(double target, double period) {
  var best = 1;
  var bestError = double.infinity;
  for (final n in const [1, 2, 4, 8]) {
    if (n * period < _minShotSeconds && n < 8) continue;
    final error = (math.log(n * period / target)).abs();
    if (error < bestError) {
      bestError = error;
      best = n;
    }
  }
  return best;
}

/// Pieces for one pass over [media]: one per photo, and one per
/// [shotSeconds]·2 of a video, up to three, so long clips show more than
/// their first moments.
List<_Piece> _pieces(
  List<AutoEditMedia> media,
  double shotSeconds, {
  required int pass,
}) {
  final pieces = <_Piece>[];
  for (final m in media) {
    final parts = m.isVideo
        ? (m.duration! / (shotSeconds * 2)).floor().clamp(1, 3)
        : 1;
    for (var part = 0; part < parts; part++) {
      pieces.add(_Piece(m, part, parts, pass));
    }
  }
  return pieces;
}

/// [count] of [pieces], evenly spread, first and last included.
List<_Piece> _evenly(List<_Piece> pieces, int count) {
  if (count >= pieces.length) return pieces;
  if (count <= 1) return [pieces.first];
  return [
    for (var i = 0; i < count; i++)
      pieces[(i * (pieces.length - 1) / (count - 1)).round()],
  ];
}

/// Puts first a photo, or a clip long enough for the intro, so the title
/// sits on a calm shot. The rest keep their order.
List<AutoEditMedia> _introFirst(List<AutoEditMedia> media, double seconds) {
  final index = media.indexWhere(
    (m) => !m.isVideo || m.duration! >= seconds * 0.5,
  );
  if (index <= 0) return media;
  return [media[index], ...media.take(index), ...media.skip(index + 1)];
}

/// Source start and speed for [seconds] of a video piece: the middle of
/// its part of the clip, slowed down (to half speed at most) when the part
/// is too short.
(double, double) _videoRange(_Piece piece, double seconds) {
  final duration = piece.media.duration!;
  final partLength = duration / piece.parts;
  var speed = (partLength / seconds).clamp(0.5, 1.0).toDouble();
  // A clip shorter than half the shot (a short shot stretched to the bar,
  // say) plays slower still rather than read past its end, which the
  // renderers cannot.
  if (seconds * speed > duration) {
    speed = math.max(TimelineSpeed.min, duration / seconds);
  }
  final span = math.min(seconds * speed, duration);
  // Later passes look at a different moment of the same part.
  final shift = (piece.pass * 0.37) % 1.0;
  final centre =
      partLength * piece.part + partLength * (0.5 + (shift - 0.5) * 0.5);
  final start = (centre - span / 2).clamp(0.0, math.max(0.0, duration - span));
  return (start.toDouble(), speed);
}

TitleSpec? _introTitle(AutoEditOptions options) {
  final title = options.introTitle.trim();
  final subtitle = options.introSubtitle.trim();
  if (title.isEmpty && subtitle.isEmpty) return null;
  if (title.isEmpty || subtitle.isEmpty) {
    return TitleSpec(
      text: title.isEmpty ? subtitle : title,
      style: TitleStyle.outline,
      fontScale: 0.09,
    );
  }
  return TitleSpec(
    text: '$title\n$subtitle',
    style: TitleStyle.diveStamp,
    fontScale: 0.085,
  );
}

/// [title] with its font made small enough that each line fits the frame
/// (9:16 is narrow), or at least each word, never broken mid-word.
TitleSpec _fitTitle(
  TitleSpec title,
  AutoEditTitleMeasure measure,
  int canvasWidth,
  int canvasHeight,
) {
  // Text width grows with the font; measured tiny, nothing wraps.
  const probe = 0.005;
  final room = canvasWidth * 0.86;
  double fitting(String text) {
    final width = measure(
      title.copyWith(text: text, fontScale: probe),
      canvasWidth,
      canvasHeight,
    ).width;
    return width <= 0 ? title.fontScale : probe * room / width;
  }

  // Whole lines if the font stays readable, else the longest words.
  final lines = fitting(title.text);
  if (lines >= title.fontScale) return title;
  if (lines >= title.fontScale * 0.6) return title.copyWith(fontScale: lines);
  String longestWord(String line) => line
      .split(RegExp(r'\s+'))
      .fold('', (a, b) => b.length > a.length ? b : a);
  final words = title.text.split('\n').map(longestWord).join('\n');
  return title.copyWith(
    fontScale: math.min(title.fontScale * 0.6, fitting(words)),
  );
}

/// A width estimate for when no text measurer is given (tests): about
/// 0.6 em per character on the longest line, plus padding.
({double width, double height}) _roughMeasure(
  TitleSpec title,
  int canvasWidth,
  int canvasHeight,
) {
  final lines = title.text.split('\n');
  final longest = lines.map((l) => l.length).fold(1, math.max);
  final em = title.fontScale * canvasHeight;
  return (
    width: longest * em * 0.6 + em,
    height: lines.length * em * 1.3 + em * 0.5,
  );
}
