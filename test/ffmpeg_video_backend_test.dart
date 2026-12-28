import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aqua_recover/core/models/export_options.dart';
import 'package:aqua_recover/core/models/video_edit_settings.dart';
import 'package:aqua_recover/core/processing/ffmpeg_video_backend.dart';
import 'package:aqua_recover/core/processing/video_cube_track.dart';
import 'package:aqua_recover/core/processing/video_lut_baker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses the duration from the ffmpeg banner', () {
    expect(
      FfmpegVideoBackend.parseDuration(
        '  Duration: 00:01:02.50, start: 0.000000, bitrate: 1200 kb/s',
      ),
      62.5,
    );
    expect(FfmpegVideoBackend.parseDuration('no banner'), isNull);
  });

  test('export arguments apply the baked cube and keep paths out of the '
      'filter graph', () {
    final args = FfmpegVideoBackend.exportArguments(
      inputPath: r'C:\Dives\clip:1.mp4',
      outputPath: r'C:\Out\clip.mp4',
      trim: const VideoEditSettings(
        enabled: true,
        startSeconds: 2,
        endSeconds: 5,
      ),
      exportOptions: const ExportOptions(keepAudio: false),
    );
    expect(
      args,
      containsAllInOrder(['-ss', '2', '-i', r'C:\Dives\clip:1.mp4']),
    );
    expect(
      args[args.indexOf('-vf') + 1],
      startsWith('lut3d=file=restore.cube:interp=tetrahedral,'),
    );
    expect(args, contains('-an'));
    expect(args, containsAllInOrder(['-t', '3', '-movflags']));
    expect(args.last, r'C:\Out\clip.mp4');
  });

  final ffmpeg = FfmpegVideoBackend.locate();

  test(
    'an export keeps colours, takes odd sizes, and survives odd metadata',
    () async {
      final dir = await Directory.systemTemp.createTemp('ffmpeg_export');
      addTearDown(() => dir.delete(recursive: true));
      final input = '${dir.path}/in.mkv', output = '${dir.path}/out.mp4';
      Future<List<int>> run(List<String> args) async {
        final result = await Process.run(ffmpeg!, [
          '-v',
          'error',
          '-y',
          ...args,
        ], stdoutEncoding: null);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        return result.stdout as List<int>;
      }

      await run([
        '-f', 'lavfi', '-i', 'color=0xC04030:s=321x181:d=0.3:r=10', //
        '-c:v', 'ffv1', '-pix_fmt', 'gbrp', input,
      ]);
      // A tag in Latin-1, which is not valid UTF-8.
      final bytes = await File(input).readAsBytes();
      final tagged = latin1.encode(
        latin1.decode(bytes).replaceAll('Lavf', 'L\xe4vf'),
      );
      await File(input).writeAsBytes(tagged);

      const size = 2;
      final cube = ColorCube(
        size,
        Uint8List.fromList([
          for (var b = 0; b < size; b++)
            for (var g = 0; g < size; g++)
              for (var r = 0; r < size; r++) ...[r * 255, g * 255, b * 255],
        ]),
      );
      await FfmpegVideoBackend(ffmpeg!).export(
        inputPath: input,
        outputPath: output,
        track: ColorCubeTrack.steady(cube),
        duration: 0.3,
        trim: const VideoEditSettings(),
        exportOptions: const ExportOptions(),
        onStarted: (_) {},
      );
      // Read the way players do: as BT.709.
      final rgb = await run([
        '-i', output, '-frames:v', '1', //
        '-vf', 'scale=in_color_matrix=bt709:in_range=tv,format=rgb24', //
        '-f', 'rawvideo', '-',
      ]);
      expect(rgb, hasLength(320 * 180 * 3));
      const middle = (90 * 320 + 160) * 3;
      expect(rgb[middle], closeTo(0xC0, 4));
      expect(rgb[middle + 1], closeTo(0x40, 4));
      expect(rgb[middle + 2], closeTo(0x30, 4));
    },
    skip: ffmpeg == null ? 'needs ffmpeg' : false,
  );

  test('a changing correction is read as a second video', () {
    final args = FfmpegVideoBackend.exportArguments(
      inputPath: 'in.mp4',
      outputPath: 'out.mp4',
      trim: const VideoEditSettings(),
      exportOptions: const ExportOptions(),
      followSeconds: 60.5,
    );
    expect(args, isNot(contains('-vf')));
    expect(args, containsAllInOrder(['-framerate', '121000/60500']));
    expect(args, containsAllInOrder(['-map', '[restored]', '-map', '0:a?']));
    expect(
      args[args.indexOf('-filter_complex') + 1],
      allOf(contains('haldclut'), contains(FfmpegVideoBackend.outputFilter)),
    );
    expect(FfmpegVideoBackend.streamLength(60.5), 121);
    expect(FfmpegVideoBackend.streamLength(3600), 480);
  });

  test(
    'a changing correction fades across the clip and keeps every frame',
    () async {
      final dir = await Directory.systemTemp.createTemp('ffmpeg_follow');
      addTearDown(() => dir.delete(recursive: true));
      final input = '${dir.path}/in.mkv', output = '${dir.path}/out.mp4';
      final made = await Process.run(ffmpeg!, [
        '-v', 'error', '-y', '-f', 'lavfi', //
        '-i', 'color=0x646464:s=64x48:d=4:r=10', '-c:v', 'ffv1', input,
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');

      // Red goes from off to unchanged, so the picture shows the time.
      const size = FfmpegVideoBackend.streamCubeSize;
      ColorCube cube(int red) => ColorCube(
        size,
        Uint8List.fromList([
          for (var b = 0; b < size; b++)
            for (var g = 0; g < size; g++)
              for (var r = 0; r < size; r++) ...[
                r * red ~/ (size - 1),
                g * 255 ~/ (size - 1),
                b * 255 ~/ (size - 1),
              ],
        ]),
      );
      await FfmpegVideoBackend(ffmpeg).export(
        inputPath: input,
        outputPath: output,
        track: ColorCubeTrack([0, 4], [cube(0), cube(255)]),
        duration: 4,
        trim: const VideoEditSettings(),
        exportOptions: const ExportOptions(),
        onStarted: (_) {},
      );
      final shown = await Process.run(ffmpeg, [
        '-v', 'error', '-i', output, //
        '-vf', 'scale=1:1:in_color_matrix=bt709:in_range=tv,format=rgb24', //
        '-f', 'rawvideo', '-',
      ], stdoutEncoding: null);
      final rgb = shown.stdout as List<int>;
      expect(rgb, hasLength(40 * 3));
      expect(rgb[0], lessThan(14));
      expect(rgb[20 * 3], closeTo(50, 9));
      expect(rgb[39 * 3], closeTo(97, 7));
      expect(rgb[20 * 3 + 1], closeTo(100, 4));
      expect(rgb[20 * 3 + 2], closeTo(100, 4));
    },
    skip: ffmpeg == null ? 'needs ffmpeg' : false,
  );

  test('redacts full paths from logs', () {
    final log = FfmpegVideoBackend.redactLog(
      '/Users/me/in.mp4: error\nwriting /tmp/out.mp4',
      '/Users/me/in.mp4',
      '/tmp/out.mp4',
    );
    expect(log, 'in.mp4: error writing out.mp4');
  });
}
