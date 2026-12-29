import 'dart:async';

import 'package:aqua_recover/core/media/media_inspection_service.dart';
import 'package:aqua_recover/core/models/export_options.dart';
import 'package:aqua_recover/core/models/lut_profile.dart';
import 'package:aqua_recover/core/models/media_kind.dart';
import 'package:aqua_recover/core/models/media_metadata.dart';
import 'package:aqua_recover/core/models/raw_video_descriptor.dart';
import 'package:aqua_recover/core/models/restoration_settings.dart';
import 'package:aqua_recover/core/models/video_edit_settings.dart';
import 'package:aqua_recover/core/models/video_trim_input.dart';
import 'package:aqua_recover/core/processing/video_restoration_service.dart';
import 'package:aqua_recover/features/editor/editor_page.dart';
import 'package:aqua_recover/features/editor/editor_tools.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records the trims it is asked to export; each export waits for [finish].
class _FakeVideoService extends VideoRestorationService {
  final trims = <String, VideoEditSettings>{};
  Completer<String>? _running;

  @override
  bool get isAvailable => true;

  @override
  bool get canCancel => true;

  @override
  Future<String> restoreVideo(
    String inputPath,
    RestorationSettings settings, {
    RawVideoDescriptor? rawDescriptor,
    VideoEditSettings trim = const VideoEditSettings(),
    ExportOptions exportOptions = const ExportOptions(),
    LutProfile lutProfile = LutProfile.none,
  }) {
    trims[inputPath] = trim;
    return (_running = Completer<String>()).future;
  }

  void fail() => _running!.completeError(StateError('codec missing'));

  @override
  void cancelAll() => _running!.completeError(const VideoExportCancelled());
}

class _VideoInspection extends MediaInspectionService {
  const _VideoInspection();

  @override
  Future<MediaMetadata> inspect(String path) async => MediaMetadata(
    path: path,
    fileName: path.split('/').last,
    kind: MediaKind.video,
    fileSizeBytes: 4,
  );
}

Future<void> _pumpEditor(
  WidgetTester tester,
  _FakeVideoService service,
  List<String> paths, {
  bool export = false,
}) async {
  tester.view.physicalSize = const Size(430, 1400);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = .7;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    CupertinoApp(
      home: EditorPage(
        initialPaths: paths,
        initialToolGroup: EditorToolGroup.video,
        reviewExportOnStart: export,
        inspectionService: const _VideoInspection(),
        videoService: service,
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a trim belongs to one video of the queue', (tester) async {
    final service = _FakeVideoService();
    await _pumpEditor(tester, service, ['/m/a.mov', '/m/b.mov']);

    await tester.ensureVisible(find.byType(CupertinoSwitch).first);
    await tester.tap(find.byType(CupertinoSwitch).first);
    await tester.pump();
    final fields = find.byType(CupertinoTextField);
    await tester.enterText(fields.at(0), '1,5');
    await tester.enterText(fields.at(1), '0:04');
    await tester.pump();

    await tester.tap(find.byKey(const Key('editor_next_item')));
    await _settle(tester);
    expect(
      tester.widget<CupertinoSwitch>(find.byType(CupertinoSwitch).first).value,
      isFalse,
    );
    expect(
      tester.widget<CupertinoTextField>(fields.at(0)).controller!.text,
      '0',
    );

    await tester.tap(find.byKey(const Key('editor_previous_item')));
    await _settle(tester);
    expect(
      tester.widget<CupertinoTextField>(fields.at(0)).controller!.text,
      '1,5',
    );

    await tester.tap(find.byKey(const Key('editor_review_export')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('export_commit')));
    await _settle(tester);
    expect(service.trims['/m/a.mov']!.startSeconds, 1.5);
    expect(service.trims['/m/a.mov']!.endSeconds, 4);
    service.fail();
    await _settle(tester);
    expect(service.trims['/m/b.mov']!.hasTrim, isFalse);
    service.fail();
    await _settle(tester);
  });

  testWidgets('an export can be cancelled and leaves the video waiting', (
    tester,
  ) async {
    final service = _FakeVideoService();
    await _pumpEditor(tester, service, ['/m/a.mov'], export: true);
    await tester.tap(find.byKey(const Key('export_commit')));
    await _settle(tester);

    expect(find.text('Cancel'), findsWidgets);
    await tester.tap(find.text('Cancel').first);
    await _settle(tester);

    expect(find.byType(CupertinoAlertDialog), findsNothing);
    expect(find.textContaining('Failed'), findsNothing);
    expect(find.text('Cancel'), findsNothing);
    // It can be exported again straight away.
    service.trims.clear();
    await tester.tap(find.byKey(const Key('export_commit')));
    await _settle(tester);
    expect(service.trims, hasLength(1));
    service.fail();
    await _settle(tester);
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
  });

  test('reads trim times as people type them', () {
    expect(VideoTrimInput.parseSeconds('12.5'), 12.5);
    expect(VideoTrimInput.parseSeconds(' 12,5 '), 12.5);
    expect(VideoTrimInput.parseSeconds('1:30'), 90);
    expect(VideoTrimInput.parseSeconds('1:02:03,5'), 3723.5);
    for (final bad in ['', 'abc', '1:75', '1.5:10', '1:2:3:4', '1:-2']) {
      expect(VideoTrimInput.parseSeconds(bad), isNull, reason: bad);
    }
    expect(const VideoTrimInput().validSettings, isNull);
    expect(
      const VideoTrimInput(
        enabled: true,
        startText: '5',
        endText: '2',
      ).validSettings,
      isNull,
    );
  });
}
