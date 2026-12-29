import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';

import '../../core/persistence/feature_intro_store.dart';
import '../../l10n/l10n.dart';

/// The screens that explain themselves briefly the first time they open.
enum FeatureIntro {
  movieEditor('movie-editor-v1'),
  logbook('logbook-v1');

  const FeatureIntro(this.id);

  /// Names the marker; a new version shows the explanation once more.
  final String id;
}

/// Makes a [FeatureIntroStore] available below it. Screens without one
/// above them, as in most widget tests, show no explanation.
class FeatureIntroScope extends InheritedWidget {
  const FeatureIntroScope({
    super.key,
    required this.store,
    required super.child,
  });

  final FeatureIntroStore store;

  static FeatureIntroStore? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FeatureIntroScope>()?.store;

  @override
  bool updateShouldNotify(FeatureIntroScope oldWidget) =>
      store != oldWidget.store;
}

/// Shows [intro] once, after the screen's first frame, unless it was seen.
/// Call it from `initState`.
void showFeatureIntroOnce(State state, FeatureIntro intro) {
  final store = FeatureIntroScope.maybeOf(state.context);
  if (store == null) return;
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    bool seen;
    try {
      seen = await store.isSeen(intro.id);
    } on Object {
      return;
    }
    if (seen || !state.mounted) return;
    // Marked before it shows, so leaving the screen at once does not bring
    // it back every time.
    try {
      await store.markSeen(intro.id);
    } on Object {
      // A failed marker write must never block the screen.
    }
    if (!state.mounted) return;
    unawaited(showFeatureIntro(state.context, intro));
  });
}

Future<void> showFeatureIntro(BuildContext context, FeatureIntro intro) {
  return showCupertinoModalPopup<void>(
    context: context,
    barrierColor: CupertinoColors.black.withValues(alpha: .46),
    filter: ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5),
    builder: (_) => FeatureIntroSheet(intro: intro),
  );
}

class _Point {
  const _Point(this.icon, this.title, this.body);

  final IconData icon;
  final String title;
  final String body;
}

class FeatureIntroSheet extends StatelessWidget {
  const FeatureIntroSheet({super.key, required this.intro});

  final FeatureIntro intro;

  String _title(AppLocalizations l10n) => switch (intro) {
    FeatureIntro.movieEditor => l10n.introMovieTitle,
    FeatureIntro.logbook => l10n.introLogbookTitle,
  };

  List<_Point> _points(AppLocalizations l10n) => switch (intro) {
    FeatureIntro.movieEditor => [
      _Point(
        CupertinoIcons.arrow_left_right,
        l10n.introMovieTimelineTitle,
        l10n.introMovieTimelineBody,
      ),
      _Point(
        CupertinoIcons.scissors,
        l10n.introMovieClipsTitle,
        l10n.introMovieClipsBody,
      ),
      _Point(
        CupertinoIcons.square_stack_3d_up,
        l10n.introMovieTracksTitle,
        l10n.introMovieTracksBody,
      ),
      _Point(
        CupertinoIcons.sparkles,
        l10n.introMovieEffectsTitle,
        l10n.introMovieEffectsBody,
      ),
      _Point(
        CupertinoIcons.square_arrow_up,
        l10n.introMovieExportTitle,
        l10n.introMovieExportBody,
      ),
    ],
    FeatureIntro.logbook => [
      _Point(
        CupertinoIcons.tray_arrow_down,
        l10n.introLogbookImportTitle,
        l10n.introLogbookImportBody,
      ),
      _Point(
        CupertinoIcons.map,
        l10n.introLogbookMapTitle,
        l10n.introLogbookMapBody,
      ),
      _Point(
        CupertinoIcons.photo_on_rectangle,
        l10n.introLogbookMediaTitle,
        l10n.introLogbookMediaBody,
      ),
      _Point(
        CupertinoIcons.arrow_2_circlepath,
        l10n.introLogbookSyncTitle,
        l10n.introLogbookSyncBody,
      ),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final media = MediaQuery.of(context);
    final regularWidth = media.size.width >= 600;
    final margin = regularWidth ? 28.0 : 12.0;
    final radius = BorderRadius.circular(regularWidth ? 30 : 28);
    final highContrast = MediaQuery.highContrastOf(context);
    final points = _points(l10n);
    return SafeArea(
      minimum: EdgeInsets.symmetric(
        horizontal: margin,
        vertical: regularWidth ? 20 : 8,
      ),
      child: Align(
        alignment: regularWidth ? Alignment.center : Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.min(520, media.size.width - margin * 2),
          ),
          child: ClipRRect(
            key: Key('feature_intro_${intro.name}'),
            borderRadius: radius,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(
                    0xff171a1f,
                  ).withValues(alpha: highContrast ? .99 : .95),
                  borderRadius: radius,
                  border: Border.all(
                    color: CupertinoColors.white.withValues(
                      alpha: highContrast ? .32 : .18,
                    ),
                  ),
                ),
                child: CupertinoTheme(
                  data: CupertinoTheme.of(context).copyWith(
                    brightness: Brightness.dark,
                    primaryColor: CupertinoColors.activeBlue,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(22, 24, 22, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  _title(l10n),
                                  style: const TextStyle(
                                    color: CupertinoColors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -.3,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 18),
                              for (final point in points) ...[
                                _PointRow(point: point),
                                const SizedBox(height: 16),
                              ],
                              Text(
                                l10n.introReplayHint,
                                style: TextStyle(
                                  color: CupertinoColors.white.withValues(
                                    alpha: .6,
                                  ),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
                        child: CupertinoButton.filled(
                          key: const Key('feature_intro_done'),
                          borderRadius: BorderRadius.circular(14),
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(
                            l10n.introGotIt,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PointRow extends StatelessWidget {
  const _PointRow({required this.point});

  final _Point point;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: CupertinoColors.activeBlue.withValues(alpha: .2),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(point.icon, size: 20, color: CupertinoColors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  point.title,
                  style: const TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  point.body,
                  style: TextStyle(
                    color: CupertinoColors.white.withValues(alpha: .78),
                    fontSize: 14,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
