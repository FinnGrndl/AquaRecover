import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aqua_recover/core/models/export_options.dart';
import 'package:aqua_recover/core/models/video_edit_settings.dart';
import 'package:aqua_recover/core/processing/ffmpeg_video_backend.dart';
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
        cube: cube,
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

  test('redacts full paths from logs', () {
    final log = FfmpegVideoBackend.redactLog(
      '/Users/me/in.mp4: error\nwriting /tmp/out.mp4',
      '/Users/me/in.mp4',
      '/tmp/out.mp4',
    );
    expect(log, 'in.mp4: error writing out.mp4');
  });
}
