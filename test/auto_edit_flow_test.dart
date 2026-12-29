import 'package:aqua_recover/core/timeline/auto_edit.dart';
import 'package:aqua_recover/features/timeline/widgets/timeline_panels.dart';
import 'package:aqua_recover/features/timeline/timeline_controller.dart';
import 'package:aqua_recover/core/timeline/beat_detection.dart';
import 'package:aqua_recover/core/timeline/timeline_project.dart';
import 'package:aqua_recover/core/timeline/timeline_project_store.dart';
import 'package:aqua_recover/features/timeline/auto_edit_flow.dart';
import 'package:aqua_recover/features/timeline/timeline_editor_page.dart';
import 'package:aqua_recover/features/timeline/timeline_projects_page.dart';
import 'package:aqua_recover/l10n/app_localizations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore extends TimelineProjectStore {
  final projects = <String, TimelineProject>{};

  @override
  Future<void> save(TimelineProject project) {
    projects[project.id] = project;
    return Future.value();
  }

  @override
  Future<List<TimelineProject>> list() =>
      SynchronousFuture(projects.values.toList());

  @override
  Future<void> delete(String id) {
    projects.remove(id);
    return Future.value();
  }

  @override
  Future<Map<String, String>> keepMedia(
    String id,
    Iterable<String> paths, {
    bool move = false,
  }) async => {for (final path in paths) path: '/kept$path'};
}

AutoEditServices _services({
  List<String> media = const ['/m/a.jpg', '/m/b.jpg', '/m/clip.mov'],
  List<String> song = const ['/m/song.m4a'],
  bool readable = true,
}) => AutoEditServices(
  pickMedia: () async => media,
  pickSong: () async => song,
  videoDuration: (path) async => path.endsWith('.mov') ? 12 : null,
  songDuration: (_) async => 40,
  songSamples: (_) async =>
      readable ? Float32List(BeatDetector.sampleRate * 40) : null,
  analyse: (_, _) async => BeatGrid(
    bpm: 120,
    duration: 40,
    beats: [for (var t = 0.1; t < 40; t += 0.5) t],
  ),
);

Future<void> _pumpPage(
  WidgetTester tester,
  _MemoryStore store,
  AutoEditServices services, {
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    CupertinoApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: TimelineProjectsPage(store: store, autoEditServices: services),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('cut to music makes an editable movie on the beat', (
    tester,
  ) async {
    final store = _MemoryStore();
    await _pumpPage(tester, store, _services());
    expect(find.text('Cut to music'), findsOneWidget);

    await tester.tap(find.byKey(const Key('timeline_auto_edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auto_edit_choose_song')));
    await tester.pumpAndSettle();
    expect(find.text('Movie to the beat'), findsOneWidget);
    expect(find.textContaining('song · 3 photos and clips'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('auto_edit_title')),
      'Blue Hole',
    );
    await tester.enterText(
      find.byKey(const Key('auto_edit_subtitle')),
      'Dahab',
    );
    await tester.tap(find.text('9:16'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auto_edit_create')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(TimelineEditorPage), findsOneWidget);
    final project = store.projects.values.single;
    expect(project.aspect, TimelineAspect.portrait);
    expect(project.clips.length, greaterThanOrEqualTo(3));
    expect(project.clips.every((c) => c.path.startsWith('/kept/m/')), isTrue);
    expect(project.overlays.single.title!.text, 'Blue Hole\nDahab');
    final song = project.audioClips.single;
    expect(song.path, '/kept/m/song.m4a');
    expect(song.sourceStart, closeTo(0.1, 1e-9));
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelling the options creates nothing', (tester) async {
    final store = _MemoryStore();
    await _pumpPage(tester, store, _services());
    await tester.tap(find.byKey(const Key('timeline_auto_edit_empty')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auto_edit_choose_song')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auto_edit_cancel')));
    await tester.pumpAndSettle();
    expect(store.projects, isEmpty);
    expect(find.byType(TimelineEditorPage), findsNothing);
  });

  testWidgets('cancelling the song picker creates nothing', (tester) async {
    final store = _MemoryStore();
    await _pumpPage(tester, store, _services(song: const []));
    await tester.tap(find.byKey(const Key('timeline_auto_edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auto_edit_choose_song')));
    await tester.pumpAndSettle();
    expect(find.text('Movie to the beat'), findsNothing);
    expect(store.projects, isEmpty);
  });

  testWidgets('says so when the song cannot be read', (tester) async {
    final store = _MemoryStore();
    await _pumpPage(
      tester,
      store,
      _services(readable: false),
      locale: const Locale('de'),
    );
    expect(find.text('Zur Musik schneiden'), findsOneWidget);
    await tester.tap(find.byKey(const Key('timeline_auto_edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auto_edit_choose_song')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auto_edit_create')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Kein Takt erkannt'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TimelineEditorPage), findsOneWidget);
    final project = store.projects.values.single;
    expect(project.audioClips.single.sourceStart, 0);
  });

  testWidgets('asks for the song only after a tap, so iOS can close the '
      'photo picker first', (tester) async {
    final store = _MemoryStore();
    var songAsked = false;
    final base = _services();
    await _pumpPage(
      tester,
      store,
      AutoEditServices(
        pickMedia: base.pickMedia,
        pickSong: () async {
          songAsked = true;
          return const ['/m/song.m4a'];
        },
        videoDuration: base.videoDuration,
        songDuration: base.songDuration,
        songSamples: base.songSamples,
        analyse: base.analyse,
      ),
    );
    await tester.tap(find.byKey(const Key('timeline_auto_edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('auto_edit_song_step')), findsOneWidget);
    expect(find.textContaining('3 photos and clips are ready'), findsOneWidget);
    expect(songAsked, isFalse);
    await tester.tap(find.byKey(const Key('auto_edit_song_step_cancel')));
    await tester.pumpAndSettle();
    expect(songAsked, isFalse);
    expect(store.projects, isEmpty);
  });

  testWidgets('a picker that fails counts as cancelled', (tester) async {
    final store = _MemoryStore();
    final base = _services();
    await _pumpPage(
      tester,
      store,
      AutoEditServices(
        pickMedia: () async =>
            throw Exception('multiple_request, Cancelled by a second request'),
        pickSong: base.pickSong,
      ),
    );
    await tester.tap(find.byKey(const Key('timeline_auto_edit')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('auto_edit_song_step')), findsNothing);
    // The button still works afterwards.
    expect(
      find.byKey(const Key('timeline_auto_edit')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('export settings open on a cut to music and odd values', (
    tester,
  ) async {
    for (final project in [
      autoEditToBeat(
        id: 'p',
        name: 'Dive',
        media: const [
          AutoEditMedia(path: '/m/a.jpg', kind: TimelineClipKind.image),
        ],
        song: const AutoEditSong(path: '/m/s.m4a', name: 's', duration: 20),
        grid: BeatGrid(
          bpm: 120,
          duration: 20,
          beats: [for (var t = 0.0; t < 20; t += 0.5) t],
        ),
      ).project,
      // Values no segment offers, from older or hand-made projects.
      const TimelineProject(
        id: 'odd',
        frameRate: 25,
        transitionSeconds: 0.4,
        clips: [
          TimelineClip(id: 'a', path: '/m/a.jpg', kind: TimelineClipKind.image),
        ],
      ),
    ]) {
      final controller = TimelineController(project);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        CupertinoApp(
          home: CupertinoPageScaffold(
            child: DeliverPanel(
              controller: controller,
              rendering: false,
              progress: 0,
              outputPath: null,
              onRender: () {},
              onCancel: () {},
              onSaveToPhotos: null,
              onOpenLibrary: () {},
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });
}
