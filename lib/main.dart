import 'package:flutter/cupertino.dart';

import 'core/legal/app_licenses.dart';
import 'core/persistence/feature_intro_store.dart';
import 'core/persistence/first_run_tutorial_store.dart';
import 'features/editor/editor_page.dart';
import 'features/editor/editor_tools.dart';
import 'features/onboarding/feature_intro.dart';
import 'features/onboarding/first_run_tutorial_gate.dart';
import 'l10n/app_localizations.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerAppLicenses();
  runApp(const AquaRecoverApp());
}

class AquaRecoverApp extends StatelessWidget {
  const AquaRecoverApp({
    super.key,
    this.initialPaths = const [],
    this.openPhotosOnStart = false,
    this.initialToolGroup,
    this.initialCompareMode,
    this.reviewExportOnStart = false,
    this.libraryOnStart = false,
    this.showTutorialOnLaunch = true,
    this.tutorialStore,
    this.featureIntroStore,
  });

  final List<String> initialPaths;
  final bool openPhotosOnStart;
  final EditorToolGroup? initialToolGroup;
  final EditorCompareMode? initialCompareMode;
  final bool reviewExportOnStart;
  final bool libraryOnStart;
  final bool showTutorialOnLaunch;
  final FirstRunTutorialStore? tutorialStore;

  /// Remembers the short explanations of the movie editor and the logbook.
  /// Without one they show on first opening, as in the shipped app.
  final FeatureIntroStore? featureIntroStore;

  static final _defaultIntroStore = FileFeatureIntroStore();

  @override
  Widget build(BuildContext context) {
    final intros = featureIntroStore ?? _defaultIntroStore;
    return CupertinoApp(
      debugShowCheckedModeBanner: false,
      title: 'AquaRecover',
      // Follows the device language: German or English, and English for
      // every other language.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: CupertinoThemeData(
        primaryColor: CupertinoColors.activeBlue,
        brightness: Brightness.light,
        scaffoldBackgroundColor: CupertinoColors.systemGroupedBackground,
        barBackgroundColor: CupertinoColors.systemBackground,
      ),
      // Above the navigator, so every pushed screen can find it.
      builder: (context, child) =>
          FeatureIntroScope(store: intros, child: child!),
      home: FirstRunTutorialGate(
        store: tutorialStore ?? FileFirstRunTutorialStore(),
        showOnLaunch:
            showTutorialOnLaunch &&
            initialPaths.isEmpty &&
            !openPhotosOnStart &&
            !reviewExportOnStart &&
            !libraryOnStart,
        builder: (context, showTutorial) => EditorPage(
          initialPaths: initialPaths,
          openPhotosOnStart: openPhotosOnStart,
          initialToolGroup: initialToolGroup,
          initialCompareMode: initialCompareMode,
          reviewExportOnStart: reviewExportOnStart,
          libraryOnStart: libraryOnStart,
          onShowTutorial: () {
            // Replaying the tour brings back the screens' explanations too.
            intros.resetAll().catchError((Object _) {});
            showTutorial();
          },
        ),
      ),
    );
  }
}
