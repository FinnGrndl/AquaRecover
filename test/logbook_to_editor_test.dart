import 'dart:typed_data';

import 'package:aqua_recover/core/logbook/dive_log.dart';
import 'package:aqua_recover/core/logbook/dive_log_store.dart';
import 'package:aqua_recover/core/media/media_inspection_service.dart';
import 'package:aqua_recover/core/models/media_kind.dart';
import 'package:aqua_recover/core/models/media_metadata.dart';
import 'package:aqua_recover/features/editor/editor_page.dart';
import 'package:aqua_recover/features/logbook/logbook_media.dart';
import 'package:aqua_recover/features/logbook/logbook_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store extends DiveLogStore {
  @override
  Future<DiveLog> load() async => DiveLog(
    dives: [
      Dive(
        id: 'd',
        number: 1,
        start: DateTime(2026, 5, 1, 10),
        media: const [
          DiveMedia(path: '/a.mov', isVideo: true),
          DiveMedia(path: '/gone.jpg', isVideo: false),
          DiveMedia(path: '/b.mov', isVideo: true),
        ],
      ),
    ],
  );

  @override
  Future<void> save(DiveLog log) async {}
}

class _Media extends LogbookMedia {
  const _Media();

  @override
  Future<Uint8List?> thumbnail(DiveMedia media) async => null;

  @override
  Future<String?> filePath(DiveMedia media) async =>
      media.path == '/gone.jpg' ? null : media.path;
}

class _Inspection extends MediaInspectionService {
  const _Inspection();

  @override
  Future<MediaMetadata> inspect(String path) async => MediaMetadata(
    path: path,
    fileName: path.substring(1),
    kind: MediaKind.video,
    fileSizeBytes: 1,
    width: 1920,
    height: 1080,
    duration: const Duration(seconds: 5),
  );
}

void main() {
  testWidgets('a dive offers its files to the editor', (tester) async {
    List<String>? edited;
    await tester.pumpWidget(
      CupertinoApp(
        home: LogbookPage(
          store: _Store(),
          media: const _Media(),
          onEditMedia: (paths) => edited = paths,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The test window is wide, so the dive opens beside the list.
    if (find.byKey(const Key('dive_edit_media')).evaluate().isEmpty) {
      await tester.tap(find.text('Dive 1').first);
      await tester.pumpAndSettle();
    }
    final button = find.byKey(const Key('dive_edit_media'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(edited, ['/a.mov', '/b.mov']);
  });

  testWidgets('the logbook closes and the files open in the editor', (
    tester,
  ) async {
    await tester.pumpWidget(
      const CupertinoApp(home: EditorPage(inspectionService: _Inspection())),
    );
    await tester.tap(find.byKey(const Key('start_logbook')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    tester.widget<LogbookPage>(find.byType(LogbookPage)).onEditMedia!([
      '/a.mov',
      '/b.mov',
    ]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(LogbookPage), findsNothing);
    expect(find.byKey(const Key('start_logbook')), findsNothing);
    expect(find.textContaining('a.mov'), findsWidgets);
  });
}
