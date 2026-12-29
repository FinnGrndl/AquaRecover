import 'dart:convert';
import 'dart:typed_data';

import 'package:aqua_recover/core/logbook/dive_log.dart';
import 'package:aqua_recover/features/logbook/dive_card.dart';
import 'package:aqua_recover/features/logbook/dive_card_page.dart';
import 'package:aqua_recover/features/logbook/logbook_media.dart';
import 'package:aqua_recover/l10n/app_localizations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

class _Media extends LogbookMedia {
  _Media(this.photo);

  final Uint8List? photo;
  (String, Uint8List, String)? saved;

  @override
  Future<Uint8List?> thumbnail(DiveMedia media) async => null;

  @override
  Future<Uint8List?> cardPhoto(DiveMedia media) async => photo;

  @override
  Future<bool> saveFile(
    String fileName,
    Uint8List bytes, {
    String mimeType = 'application/octet-stream',
  }) async {
    saved = (fileName, bytes, mimeType);
    return true;
  }
}

final _dive = Dive(
  id: 'd',
  number: 12,
  start: DateTime(2026, 5, 1, 10),
  maxDepth: 18.4,
  duration: const Duration(minutes: 45),
  buddy: 'Anna Meer',
  notes: 'Secret spot',
  samples: const [
    DiveSample(seconds: 0, depth: 0),
    DiveSample(seconds: 900, depth: 18.4),
    DiveSample(seconds: 2700, depth: 0),
  ],
  media: const [
    DiveMedia(path: '/a.jpg', isVideo: false),
    DiveMedia(path: '/b.mov', isVideo: true),
  ],
);
const _site = DiveSite(id: 's', name: 'Blue Hole', latitude: 28, longitude: 34);

Future<void> _pump(
  WidgetTester tester,
  Dive dive,
  _Media media, {
  double text = 1,
}) async {
  tester.view.physicalSize = const Size(390, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    CupertinoApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: DiveCardPage(dive: dive, site: _site, media: media),
    ),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('saves a 1080 × 1350 PNG, also when the card is scrolled away', (
    tester,
  ) async {
    final media = _Media(_pixel);
    await _pump(tester, _dive, media, text: 2);
    expect(tester.takeException(), isNull);
    final save = find.byKey(const Key('dive_card_save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(save);
      for (var i = 0; i < 100 && media.saved == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    final (name, bytes, type) = media.saved!;
    expect(name, 'aquarecover-2026-05-01-12.png');
    expect(type, 'image/png');
    final image = img.decodePng(bytes)!;
    expect((image.width, image.height), (1080, 1350));
  });

  testWidgets('shows the figures but nothing private', (tester) async {
    await _pump(tester, _dive, _Media(null));
    final card = find.byType(DiveCard);
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.textContaining(text));
    expect(inCard('Blue Hole'), findsOneWidget);
    expect(inCard('18.4 m'), findsOneWidget);
    expect(inCard('45 min'), findsOneWidget);
    expect(inCard('Anna'), findsNothing);
    expect(inCard('Secret'), findsNothing);
    expect(inCard('28'), findsNothing);
  });

  testWidgets('only photos can be chosen, and none is possible', (
    tester,
  ) async {
    await _pump(tester, _dive, _Media(_pixel));
    DiveCard card() => tester.widget(find.byType(DiveCard));
    expect(card().photo, isNotNull);
    expect(find.byKey(const Key('dive_card_photo_file:/b.mov')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('dive_card_photo_none')));
    await tester.tap(find.byKey(const Key('dive_card_photo_none')));
    await tester.pump();
    expect(card().photo, isNull);
  });

  testWidgets('a dive with only a start time still makes a card', (
    tester,
  ) async {
    await _pump(
      tester,
      Dive(id: 'x', number: 0, start: DateTime(2026, 5, 1)),
      _Media(null),
    );
    expect(tester.takeException(), isNull);
  });
}
