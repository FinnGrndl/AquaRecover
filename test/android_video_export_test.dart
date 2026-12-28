import 'package:aqua_recover/core/models/export_options.dart';
import 'package:aqua_recover/core/models/lut_profile.dart';
import 'package:aqua_recover/core/models/restoration_settings.dart';
import 'package:aqua_recover/core/models/video_edit_settings.dart';
import 'package:aqua_recover/core/processing/video_restoration_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Map<String, MethodCall>> export(
    double clipSeconds,
    VideoEditSettings trim,
  ) async {
    const channel = MethodChannel('aqua_recover/video');
    final calls = <String, MethodCall>{};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls[call.method] = call;
      final arguments = call.arguments as Map;
      switch (call.method) {
        case 'videoDuration':
          return clipSeconds;
        case 'sampleFrames':
          final frame = img.Image(width: 16, height: 12)
            ..clear(img.ColorRgb8(40, 120, 150));
          return [
            for (var i = 0; i < (arguments['times'] as List).length; i++)
              // The first frame is unreadable.
              if (i == 0) Uint8List(0) else img.encodePng(frame),
          ];
        case 'exportWithLut':
          return arguments['outputPath'];
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final output = await VideoRestorationService().exportWithMedia3(
      'in.mp4',
      'out.mp4',
      const RestorationSettings(),
      trim: trim,
      exportOptions: const ExportOptions(),
      lutProfile: LutProfile.none,
      checkNotCancelled: () {},
    );
    expect(output, 'out.mp4');
    return calls;
  }

  test('a short clip gets one colour table', () async {
    final calls = await export(10, const VideoEditSettings());
    expect(calls['sampleFrames']!.arguments['times'], [1, 3, 5, 7, 9]);
    final sent = calls['exportWithLut']!.arguments as Map;
    expect(sent['luts'], hasLength(1));
    expect(sent['lutTimes'], [0]);
    expect((sent['luts'] as List).single, hasLength(33 * 33 * 33));
    expect(sent, isNot(contains('startSeconds')));
  });

  test('a long clip gets tables timed from the start of the trim', () async {
    final calls = await export(
      300,
      const VideoEditSettings(
        enabled: true,
        startSeconds: 100,
        endSeconds: 148,
      ),
    );
    final times = calls['sampleFrames']!.arguments['times'] as List;
    expect(times, hasLength(12));
    expect(times.first, 102);
    expect(times.last, 146);
    final sent = calls['exportWithLut']!.arguments as Map;
    expect(sent['luts'], hasLength(12));
    expect((sent['lutTimes'] as List).first, 2);
    expect(sent['startSeconds'], 100);
  });
}
