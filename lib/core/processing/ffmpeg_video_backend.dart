import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../models/export_options.dart';
import '../models/lut_profile.dart';
import '../models/restoration_settings.dart';
import '../models/video_edit_settings.dart';
import 'video_cube_track.dart';
import 'video_lut_baker.dart';

/// Video export through a locally installed `ffmpeg`, used on Windows.
///
/// Colour work happens in a baked [ColorCubeTrack], the same tables Android
/// renders, so both platforms match the still renderer on flat regions. No
/// FFmpeg binary is bundled.
class FfmpegVideoBackend {
  const FfmpegVideoBackend(this.ffmpeg);

  final String ffmpeg;

  /// Decodes ffmpeg's log. File names and tags in it can carry any bytes, so
  /// a strict decoder would fail a good export over a comment field.
  static const logCodec = Utf8Codec(allowMalformed: true);

  /// H.264 in 4:2:0 needs even sides; an odd one loses its last pixel row.
  static const evenSizeFilter = 'crop=trunc(iw/2)*2:trunc(ih/2)*2:0:0';

  /// Ends the filter graph after the colour table: without an explicit matrix ffmpeg converts RGB with BT.601, which players
  /// then read as BT.709 and show shifted colours.
  static const outputFilter =
      '$evenSizeFilter,'
      'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p';

  /// Tags the file with the matrix [outputFilter] used.
  static const outputColorArguments = [
    '-colorspace',
    'bt709',
    '-color_primaries',
    'bt709',
    '-color_trc',
    'bt709',
    '-color_range',
    'tv',
  ];

  static String? _cachedPath;
  static bool _searched = false;

  /// Finds `ffmpeg` in common install locations and on `PATH`. The result is
  /// cached for the life of the process.
  static String? locate() {
    if (_searched) return _cachedPath;
    _searched = true;
    return _cachedPath = _search();
  }

  static String? _search() {
    final env = Platform.environment;
    final candidates = <String>[
      if (Platform.isWindows) ...[
        if (env['LOCALAPPDATA'] case final local?)
          p.join(local, 'Microsoft', 'WinGet', 'Links', 'ffmpeg.exe'),
        if (env['USERPROFILE'] case final home?)
          p.join(home, 'scoop', 'shims', 'ffmpeg.exe'),
        r'C:\ProgramData\chocolatey\bin\ffmpeg.exe',
        if (env['ProgramFiles'] case final programs?)
          p.join(programs, 'ffmpeg', 'bin', 'ffmpeg.exe'),
        r'C:\ffmpeg\bin\ffmpeg.exe',
      ] else ...[
        '/opt/homebrew/bin/ffmpeg',
        '/usr/local/bin/ffmpeg',
        '/usr/bin/ffmpeg',
      ],
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    try {
      final result = Platform.isWindows
          ? Process.runSync('where', const ['ffmpeg'])
          : Process.runSync('/usr/bin/which', const ['ffmpeg']);
      if (result.exitCode == 0) {
        final path = (result.stdout as String).trim().split(RegExp(r'\r?\n'));
        if (path.first.isNotEmpty && File(path.first).existsSync()) {
          return path.first;
        }
      }
    } on Object {
      return null;
    }
    return null;
  }

  /// Reads the container duration from ffmpeg's input banner.
  Future<double?> durationSeconds(String inputPath) async =>
      (await probe(inputPath)).duration;

  /// Duration, shape (width / height as shown), and whether the file has an
  /// audio stream, from ffmpeg's input banner. Works without `ffprobe`, which
  /// many Windows installs lack.
  Future<({double? duration, double? aspect, bool hasAudio})> probe(
    String inputPath,
  ) async {
    final result = await Process.run(
      ffmpeg,
      ['-hide_banner', '-nostdin', '-i', inputPath],
      stdoutEncoding: logCodec,
      stderrEncoding: logCodec,
    );
    final banner = result.stderr as String;
    return (
      duration: parseDuration(banner),
      aspect: parseAspect(banner),
      hasAudio: RegExp(r'Stream #\d+:\d+.*: Audio:').hasMatch(banner),
    );
  }

  /// One downscaled PNG of a still image (any format ffmpeg decodes).
  Future<Uint8List> stillFrame(
    String imagePath, {
    int maxDimension = VideoLutBaker.sampleMaxDimension,
  }) async {
    final result = await Process.run(ffmpeg, [
      '-hide_banner',
      '-nostdin',
      '-loglevel',
      'error',
      '-i',
      imagePath,
      '-frames:v',
      '1',
      '-vf',
      'scale=$maxDimension:$maxDimension:force_original_aspect_ratio=decrease',
      '-f',
      'image2pipe',
      '-c:v',
      'png',
      '-',
    ], stdoutEncoding: null);
    final bytes = result.stdout as List<int>;
    if (result.exitCode != 0 || bytes.isEmpty) {
      throw StateError('FFmpeg could not decode ${p.basename(imagePath)}.');
    }
    return Uint8List.fromList(bytes);
  }

  /// Width / height of the first video stream, upright for clips a phone
  /// recorded sideways.
  static double? parseAspect(String banner) {
    final stream = RegExp(
      r'Video:.*?\b(\d{2,5})x(\d{2,5})\b',
    ).firstMatch(banner);
    if (stream == null) return null;
    final width = int.parse(stream.group(1)!);
    final height = int.parse(stream.group(2)!);
    final turn = RegExp(r'rotation of (-?\d+)').firstMatch(banner);
    final sideways = turn != null && int.parse(turn.group(1)!) % 180 != 0;
    return sideways ? height / width : width / height;
  }

  static double? parseDuration(String banner) {
    final match = RegExp(
      r'Duration:\s*(\d+):(\d{2}):(\d{2}(?:\.\d+)?)',
    ).firstMatch(banner);
    if (match == null) return null;
    return int.parse(match.group(1)!) * 3600 +
        int.parse(match.group(2)!) * 60 +
        double.parse(match.group(3)!);
  }

  /// PNG frames from the middle of [count] equal slices of the trimmed range.
  Future<List<Uint8List>> sampleFrames(
    String inputPath, {
    VideoEditSettings trim = const VideoEditSettings(),
    int count = 5,
    int maxDimension = VideoLutBaker.sampleMaxDimension,
  }) async {
    final range = trim.rangeWithin(await durationSeconds(inputPath) ?? 0);
    final frames = await framesAt(inputPath, [
      for (var i = 0; i < count; i++)
        range.start + range.duration * (2 * i + 1) / (2 * count),
    ], maxDimension: maxDimension);
    final readable = frames.nonNulls.toList();
    if (readable.isEmpty) {
      throw StateError('FFmpeg could not read any frame from the video.');
    }
    return readable;
  }

  /// One PNG per entry of [times], in seconds of the source file, or null
  /// where no frame could be read. [beforeEach] may throw to stop early.
  Future<List<Uint8List?>> framesAt(
    String inputPath,
    List<double> times, {
    int maxDimension = VideoLutBaker.sampleMaxDimension,
    void Function()? beforeEach,
  }) async {
    final frames = <Uint8List?>[];
    for (final time in times) {
      beforeEach?.call();
      final result = await Process.run(ffmpeg, [
        '-hide_banner',
        '-nostdin',
        '-loglevel',
        'error',
        '-ss',
        time.toStringAsFixed(3),
        '-i',
        inputPath,
        '-frames:v',
        '1',
        '-vf',
        'scale=$maxDimension:$maxDimension:force_original_aspect_ratio=decrease',
        '-f',
        'image2pipe',
        '-c:v',
        'png',
        '-',
      ], stdoutEncoding: null);
      final bytes = result.stdout as List<int>;
      frames.add(
        result.exitCode == 0 && bytes.isNotEmpty
            ? Uint8List.fromList(bytes)
            : null,
      );
    }
    return frames;
  }

  /// Measures the exported range and bakes its correction, which follows the
  /// light in long clips. [checkNotCancelled] may throw to stop early.
  Future<({ColorCubeTrack track, double duration})> bakeTrack(
    String inputPath,
    RestorationSettings settings, {
    VideoEditSettings trim = const VideoEditSettings(),
    LutProfile lutProfile = LutProfile.none,
    void Function()? checkNotCancelled,
  }) async {
    final range = trim.rangeWithin(await durationSeconds(inputPath) ?? 0);
    final sampling = VideoSceneSampling.forDuration(range.duration);
    final frames = await framesAt(
      inputPath,
      [for (final time in sampling.times) range.start + time],
      maxDimension: sampling.frameDimension,
      beforeEach: checkNotCancelled,
    );
    checkNotCancelled?.call();
    if (frames.nonNulls.isEmpty) {
      throw StateError('FFmpeg could not read any frame from the video.');
    }
    final track = await ColorCubeTrack.bake(
      frames,
      sampling,
      settings,
      lutProfile: lutProfile,
      size: sampling.followsLight ? streamCubeSize : VideoLutBaker.defaultSize,
    );
    return (track: track, duration: range.duration);
  }

  /// Lattice size for [writeCubeStream]; `haldclut` needs a square number.
  static const streamCubeSize = 36;

  /// How many tables describe [duration] seconds. Two per second keep each
  /// step far below what the eye can see; the cap bounds the temporary file
  /// at about 67 MB.
  static int streamLength(double duration) =>
      (duration * 2).ceil().clamp(1, 480);

  /// Writes [track] as raw RGB pictures, one Hald table per step, so `ffmpeg`
  /// can read the changing correction as a second video.
  static Future<void> writeCubeStream(
    ColorCubeTrack track,
    double duration,
    String path,
  ) async {
    final count = streamLength(duration);
    final sink = File(path).openWrite();
    for (var i = 0; i < count; i++) {
      // A Hald picture lists the lattice in `.cube` order, row by row.
      sink.add(track.at(duration * (i + .5) / count).rgb);
      if (i % 32 == 31) await sink.flush();
    }
    await sink.close();
  }

  /// Arguments for the export, relative to a working directory that holds
  /// `restore.cube`, so the filter graph never needs path escaping. With
  /// [followSeconds], the length of the exported range, it holds the stream
  /// `restore.rgb` from [writeCubeStream] instead.
  static List<String> exportArguments({
    required String inputPath,
    required String outputPath,
    required VideoEditSettings trim,
    required ExportOptions exportOptions,
    double? followSeconds,
  }) => [
    '-hide_banner',
    '-nostdin',
    '-y',
    ...trim.toFfmpegInputPrefixArgs(),
    '-i',
    inputPath,
    if (followSeconds != null) ...[
      '-f',
      'rawvideo',
      '-pixel_format',
      'rgb24',
      '-video_size',
      '216x216',
      '-framerate',
      '${streamLength(followSeconds) * 1000}/${(followSeconds * 1000).round()}',
      '-i',
      'restore.rgb',
      '-filter_complex',
      '[0:v:0][1:v:0]haldclut=interp=tetrahedral,$outputFilter[restored]',
      '-map',
      '[restored]',
    ] else ...[
      '-map',
      '0:v:0',
      '-vf',
      'lut3d=file=restore.cube:interp=tetrahedral,$outputFilter',
    ],
    if (exportOptions.keepAudio) ...['-map', '0:a?'],
    if (exportOptions.stripMetadata) ...['-map_metadata', '-1'],
    '-c:v',
    'libx264',
    '-preset',
    'medium',
    '-crf',
    '18',
    ...outputColorArguments,
    if (exportOptions.keepAudio) ...['-c:a', 'aac', '-b:a', '192k'] else '-an',
    ...trim.toFfmpegOutputArgs(),
    '-movflags',
    '+faststart',
    outputPath,
  ];

  Future<void> export({
    required String inputPath,
    required String outputPath,
    required ColorCubeTrack track,
    required double duration,
    required VideoEditSettings trim,
    required ExportOptions exportOptions,
    required void Function(Process process) onStarted,
  }) async {
    final workDir = await Directory.systemTemp.createTemp('aquarecover_lut');
    try {
      final follows = !track.isSteady && duration > 0;
      if (follows) {
        await writeCubeStream(
          track,
          duration,
          p.join(workDir.path, 'restore.rgb'),
        );
      } else {
        await track.cubes.first.writeCube(p.join(workDir.path, 'restore.cube'));
      }
      final process = await Process.start(
        ffmpeg,
        exportArguments(
          inputPath: p.absolute(inputPath),
          outputPath: p.absolute(outputPath),
          trim: trim,
          exportOptions: exportOptions,
          followSeconds: follows ? duration : null,
        ),
        workingDirectory: workDir.path,
      );
      onStarted(process);
      final stdout = process.stdout.drain<void>();
      final stderr = process.stderr.transform(logCodec.decoder).join();
      final exitCode = await process.exitCode;
      await stdout;
      if (exitCode != 0) {
        throw StateError(
          'Video restoration failed with FFmpeg exit $exitCode. '
          '${redactLog(await stderr, inputPath, outputPath)}',
        );
      }
    } finally {
      await workDir.delete(recursive: true);
    }
  }

  static String redactLog(String log, String inputPath, String outputPath) {
    final redacted = log
        .replaceAll(inputPath, p.basename(inputPath))
        .replaceAll(outputPath, p.basename(outputPath))
        .replaceAll(RegExp(r'[\r\n]+'), ' ')
        .trim();
    if (redacted.isEmpty) return 'No FFmpeg log was returned.';
    return redacted.length > 2000
        ? '${redacted.substring(redacted.length - 2000)}...'
        : redacted;
  }
}
