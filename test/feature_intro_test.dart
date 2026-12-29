import 'dart:io';

import 'package:aqua_recover/core/logbook/dive_log.dart';
import 'package:aqua_recover/core/logbook/dive_log_store.dart';
import 'package:aqua_recover/core/persistence/feature_intro_store.dart';
import 'package:aqua_recover/core/timeline/timeline_project.dart';
import 'package:aqua_recover/features/logbook/logbook_page.dart';
import 'package:aqua_recover/features/onboarding/feature_intro.dart';
import 'package:aqua_recover/features/timeline/timeline_editor_page.dart';
import 'package:aqua_recover/l10n/app_localizations.dart';
import 'package:aqua_recover/l10n/app_localizations_de.dart';
import 'package:aqua_recover/l10n/app_localizations_en.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

/// The short explanations that show the first time the movie editor and
/// the logbook open.
void main() {
  final en = AppLocalizationsEn();
  final de = AppLocalizationsDe();

  testWidgets('the movie editor explains itself once', (tester) async {
    _window(tester, const Size(390, 844));
    final store = MemoryFeatureIntroStore();
    await tester.pumpWidget(
      _app(store, const TimelineEditorPage(project: _movie)),
    );
    await _settle(tester);

    expect(find.byKey(const Key('feature_intro_movieEditor')), findsOneWidget);
    expect(find.text(en.introMovieTitle), findsOneWidget);
    expect(find.text(en.introMovieTracksTitle), findsOneWidget);
    expect(store.seen, contains(FeatureIntro.movieEditor.id));

    await tester.tap(find.byKey(const Key('feature_intro_done')));
    await _settle(tester);
    expect(find.byKey(const Key('feature_intro_movieEditor')), findsNothing);

    // Opening the editor again shows nothing.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app(store, const TimelineEditorPage(project: _movie)),
    );
    await _settle(tester);
    expect(find.byKey(const Key('feature_intro_movieEditor')), findsNothing);
  });

  testWidgets('the logbook explains itself once', (tester) async {
    _window(tester, const Size(390, 844));
    final store = MemoryFeatureIntroStore();
    await tester.pumpWidget(_app(store, LogbookPage(store: _LogStore())));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('feature_intro_logbook')), findsOneWidget);
    expect(find.text(en.introLogbookSyncTitle), findsOneWidget);
    await tester.tap(find.byKey(const Key('feature_intro_done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feature_intro_logbook')), findsNothing);
  });

  testWidgets('screens without a store show no explanation', (tester) async {
    _window(tester, const Size(390, 844));
    await tester.pumpWidget(
      const CupertinoApp(home: TimelineEditorPage(project: _movie)),
    );
    await _settle(tester);
    expect(find.byKey(const Key('feature_intro_movieEditor')), findsNothing);
  });

  for (final intro in FeatureIntro.values) {
    for (final textScale in [1.0, 2.0]) {
      testWidgets('the ${intro.name} explanation fits an iPhone SE in German '
          'at text scale $textScale', (tester) async {
        _window(tester, const Size(320, 568), textScale: textScale);
        await tester.pumpWidget(
          CupertinoApp(
            locale: const Locale('de'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => CupertinoButton(
                onPressed: () => showFeatureIntro(context, intro),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.byKey(Key('feature_intro_${intro.name}')), findsOneWidget);
        expect(find.text(de.introGotIt), findsOneWidget);
        // The button stays in view while the points scroll.
        final button = tester.getRect(
          find.byKey(const Key('feature_intro_done')),
        );
        expect(button.bottom, lessThanOrEqualTo(568));
        expect(tester.takeException(), isNull);
      });
    }
  }

  test('the file store remembers and forgets explanations', () async {
    final dir = await Directory.systemTemp.createTemp('intro_test');
    addTearDown(() => dir.delete(recursive: true));
    final store = FileFeatureIntroStore(directoryProvider: () async => dir);

    expect(await store.isSeen('logbook-v1'), isFalse);
    await store.markSeen('logbook-v1');
    await store.markSeen('movie-editor-v1');
    expect(await store.isSeen('logbook-v1'), isTrue);

    await store.resetAll();
    expect(await store.isSeen('logbook-v1'), isFalse);
    expect(await store.isSeen('movie-editor-v1'), isFalse);
  });
}

const _movie = TimelineProject(
  id: 'p',
  clips: [
    TimelineClip(
      id: 'c',
      path: 'docs/assets/demo-underwater-source.jpg',
      kind: TimelineClipKind.image,
    ),
  ],
);

/// The movie editor keeps a ticker running, so it never fully settles.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _app(FeatureIntroStore store, Widget home) => CupertinoApp(
  builder: (context, child) => FeatureIntroScope(store: store, child: child!),
  home: home,
);

void _window(WidgetTester tester, Size size, {double textScale = 1}) {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

class _LogStore extends DiveLogStore {
  DiveLog log = DiveLog(
    dives: [Dive(id: 'd', number: 1, start: DateTime(2026, 5, 1))],
  );

  @override
  Future<DiveLog> load() async => log;

  @override
  Future<void> save(DiveLog log) async => this.log = log;
}
