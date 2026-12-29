import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../core/logbook/dive_export.dart';
import '../../core/logbook/dive_log.dart';
import '../../core/logbook/dive_log_importer.dart';
import '../../core/logbook/dive_log_store.dart';
import '../../core/logbook/sync_file.dart';
import '../../core/logbook/sync_settings.dart';
import '../../core/logbook/uddf.dart';
import '../../l10n/l10n.dart';
import '../../l10n/model_labels.dart';
import '../timeline/timeline_theme.dart';
import 'dive_edit_page.dart';
import 'dive_page.dart';
import 'dive_site_map.dart';
import 'dive_statistics_page.dart';
import 'logbook_controller.dart';
import 'logbook_media.dart';
import 'logbook_sync.dart';
import 'logbook_sync_page.dart';
import 'logbook_widgets.dart';
import '../../shared/widgets/app_dialog.dart';
import '../onboarding/feature_intro.dart';

/// The dive logbook: every dive as a list or its sites on a map. It lives
/// only on the device.
class LogbookPage extends StatefulWidget {
  const LogbookPage({
    super.key,
    this.store,
    this.media,
    this.mapBuilder,
    this.syncAccess,
    this.syncSettings,
    this.onEditMedia,
  });

  final DiveLogStore? store;
  final LogbookMedia? media;

  /// Replace the system file dialogs and their settings in tests.
  final SyncFileAccess? syncAccess;
  final SyncSettingsStore? syncSettings;

  /// Opens files in the photo editor and leaves the logbook. Without it the
  /// dives do not offer it.
  final ValueChanged<List<String>>? onEditMedia;

  /// Replaces the OpenStreetMap view, for tests without network.
  final DiveMapBuilder? mapBuilder;

  @override
  State<LogbookPage> createState() => _LogbookPageState();
}

enum _View { list, map }

class _LogbookPageState extends State<LogbookPage> {
  late final LogbookController _controller = LogbookController(
    store: widget.store,
  );
  late final LogbookMedia _media = widget.media ?? const LogbookMedia();
  late final LogbookSync _sync = LogbookSync(
    _controller,
    access: widget.syncAccess,
    settings: widget.syncSettings,
  );
  var _view = _View.list;

  /// The dive shown beside the list on wide screens.
  String? _selectedDiveId;

  final _search = TextEditingController();

  /// Whether the list has a detail column beside it.
  bool _split = false;

  /// From this width the list shows the selected dive beside it, as in
  /// Mail and Notes on iPad and Mac.
  static const splitWidth = 900.0;

  /// Below this width the title bar keeps only two buttons.
  static const compactWidth = 500.0;

  /// The number of dives from which the list can be searched.
  static const searchFrom = 6;

  List<Dive> get _dives => _controller.log.dives.length < searchFrom
      ? _controller.log.dives
      : _controller.log.search(_search.text);

  @override
  void initState() {
    super.initState();
    _controller.load().then((_) => _sync.start()).catchError((Object _) {});
    showFeatureIntroOnce(this, FeatureIntro.logbook);
  }

  @override
  void dispose() {
    _sync.dispose();
    _controller.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // On phones three round buttons beside the title crowd it, so the
    // statistics button moves next to the list and map switch.
    final compact = MediaQuery.sizeOf(context).width < compactWidth;
    final statistics = LogbookIconButton(
      key: const Key('logbook_statistics'),
      icon: CupertinoIcons.chart_bar,
      label: l10n.statistics,
      onPressed: _showStatistics,
    );
    return TimelineTheme(
      child: CupertinoPageScaffold(
        backgroundColor: TimelineColors.background,
        navigationBar: CupertinoNavigationBar(
          backgroundColor: TimelineColors.background,
          middle: Text(l10n.logbook),
          previousPageTitle: l10n.back,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact) ...[statistics, const SizedBox(width: 8)],
              LogbookIconButton(
                key: const Key('logbook_more'),
                icon: CupertinoIcons.ellipsis,
                label: l10n.importAndExport,
                onPressed: _showMore,
              ),
              const SizedBox(width: 8),
              LogbookIconButton(
                key: const Key('logbook_add'),
                icon: CupertinoIcons.add,
                label: l10n.addDive,
                onPressed: _addDive,
              ),
            ],
          ),
        ),
        child: SafeArea(
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              if (_controller.loading) {
                return const Center(child: CupertinoActivityIndicator());
              }
              if (_controller.log.dives.isEmpty) return _emptyState();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: CupertinoSlidingSegmentedControl<_View>(
                            groupValue: _view,
                            onValueChanged: (v) => setState(() => _view = v!),
                            children: {
                              _View.list: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Text(l10n.dives),
                              ),
                              _View.map: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Text(l10n.map),
                              ),
                            },
                          ),
                        ),
                        if (compact) ...[const SizedBox(width: 8), statistics],
                      ],
                    ),
                  ),
                  // A handful of dives is quicker to scan than to search.
                  if (_view == _View.list &&
                      _controller.log.dives.length >= searchFrom)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: CupertinoSearchTextField(
                        key: const Key('logbook_search'),
                        controller: _search,
                        placeholder: l10n.searchDives,
                        style: const TextStyle(color: TimelineColors.text),
                        onChanged: (_) => setState(() {}),
                        onSuffixTap: () => setState(_search.clear),
                      ),
                    ),
                  Expanded(
                    child: _view == _View.list
                        ? LayoutBuilder(builder: _listOrSplit)
                        : _map(context),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _emptyState() => Center(
    key: const Key('logbook_empty'),
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.book,
              color: TimelineColors.secondaryText,
              size: 48,
              semanticLabel: context.l10n.logbook,
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.noDivesYet,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: TimelineColors.text,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.noDivesYetBody,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: TimelineColors.secondaryText,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 24),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                LogbookActionButton(
                  key: const Key('logbook_import'),
                  icon: CupertinoIcons.arrow_down_doc,
                  label: context.l10n.importLog,
                  primary: true,
                  onPressed: _import,
                ),
                LogbookActionButton(
                  icon: CupertinoIcons.add,
                  label: context.l10n.addDive,
                  onPressed: _addDive,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _listOrSplit(BuildContext context, BoxConstraints constraints) {
    _split = constraints.maxWidth >= splitWidth;
    final dives = _dives;
    if (dives.isEmpty) return _noResults();
    if (!_split) return _list();
    final selected = dives.any((d) => d.id == _selectedDiveId)
        ? _selectedDiveId!
        : dives.first.id;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: math.min(420, constraints.maxWidth * .36),
          child: _list(selectedId: selected),
        ),
        Container(width: .5, color: TimelineColors.stroke),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: DivePage(
              key: ValueKey('dive_detail_$selected'),
              controller: _controller,
              diveId: selected,
              media: _media,
              onEditMedia: widget.onEditMedia,
              embedded: true,
            ),
          ),
        ),
      ],
    );
  }

  Widget _noResults() => Center(
    child: Text(
      context.l10n.noSearchResults,
      style: const TextStyle(color: TimelineColors.secondaryText, fontSize: 15),
    ),
  );

  Future<void> _showSync() => Navigator.of(context).push(
    CupertinoPageRoute<void>(
      builder: (_) =>
          LogbookSyncPage(controller: _controller, sync: _sync, media: _media),
    ),
  );

  void _showStatistics() => Navigator.of(context).push(
    CupertinoPageRoute<void>(
      builder: (_) => DiveStatisticsPage(log: _controller.log),
    ),
  );

  Widget _list({String? selectedId}) {
    final log = _controller.log;
    final dives = _dives;
    return ListView.separated(
      key: const Key('logbook_list'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: dives.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final dive = dives[i];
        final site = log.site(dive.siteId);
        final l10n = context.l10n;
        final stats = formatDiveStats(l10n, dive);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: CupertinoButton(
              key: Key('dive_${dive.id}'),
              padding: const EdgeInsets.all(14),
              minimumSize: const Size(44, 44),
              color: dive.id == selectedId
                  ? TimelineColors.accent.withValues(alpha: .28)
                  : TimelineColors.fill,
              borderRadius: BorderRadius.circular(14),
              onPressed: () => _openDive(dive),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          diveTitleIn(l10n, dive, site),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: TimelineColors.text,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            formatDiveDate(l10n, dive.start),
                            if (stats.isNotEmpty) stats,
                          ].join('\n'),
                          style: const TextStyle(
                            color: TimelineColors.secondaryText,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (dive.media.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Icon(
                      CupertinoIcons.photo_on_rectangle,
                      color: TimelineColors.secondaryText,
                      size: 18,
                      semanticLabel: l10n.linkedMediaCount(dive.media.length),
                    ),
                  ],
                  const SizedBox(width: 4),
                  const Icon(
                    CupertinoIcons.chevron_forward,
                    color: TimelineColors.secondaryText,
                    size: 16,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _map(BuildContext context) {
    final sites = [
      for (final site in _controller.log.sites)
        if (site.hasPosition && _controller.log.divesAt(site.id).isNotEmpty)
          site,
    ];
    if (sites.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            context.l10n.noSitePositions,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: TimelineColors.secondaryText,
              fontSize: 15,
            ),
          ),
        ),
      );
    }
    final builder = widget.mapBuilder ?? DiveSiteMap.builder;
    return builder(context, sites, _showSite);
  }

  void _showSite(DiveSite site) {
    final dives = _controller.log.divesAt(site.id);
    final l10n = context.l10n;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (popup) => CupertinoActionSheet(
        title: Text(site.name.isEmpty ? l10n.diveSite : site.name),
        message: Text(l10n.diveCount(dives.length)),
        actions: [
          for (final dive in dives)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.of(popup).pop();
                _openDive(dive);
              },
              child: Text(
                '${diveTitleIn(l10n, dive, null)} · '
                '${formatDiveDate(l10n, dive.start)}',
              ),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(popup).pop(),
          child: Text(l10n.cancel),
        ),
      ),
    );
  }

  void _openDive(Dive dive) {
    if (_split && _view == _View.list) {
      setState(() => _selectedDiveId = dive.id);
      return;
    }
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => DivePage(
          controller: _controller,
          diveId: dive.id,
          media: _media,
          onEditMedia: widget.onEditMedia,
        ),
      ),
    );
  }

  void _addDive() {
    final now = DateTime.now();
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => DiveEditPage(
          controller: _controller,
          dive: Dive(
            id: uniqueId('d', {for (final d in _controller.log.dives) d.id}),
            number: _controller.log.nextNumber,
            start: DateTime(now.year, now.month, now.day, now.hour),
          ),
        ),
      ),
    );
  }

  void _showMore() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (popup) {
        void run(Future<void> Function() action) {
          Navigator.of(popup).pop();
          action();
        }

        final hasDives = _controller.log.dives.isNotEmpty;
        final l10n = context.l10n;
        return CupertinoActionSheet(
          actions: [
            CupertinoActionSheetAction(
              onPressed: () => run(_import),
              child: Text(l10n.importLog),
            ),
            CupertinoActionSheetAction(
              onPressed: () => run(_showSync),
              child: Text(l10n.syncAndBackup),
            ),
            if (hasDives) ...[
              if (_media.hasPhotoLibrary)
                CupertinoActionSheetAction(
                  onPressed: () => run(_matchLibrary),
                  child: Text(l10n.linkPhotosByTime),
                ),
              CupertinoActionSheetAction(
                onPressed: () =>
                    run(() => _export('gpx', 'application/gpx+xml', writeGpx)),
                child: Text(l10n.exportGpx),
              ),
              CupertinoActionSheetAction(
                onPressed: () =>
                    run(() => _export('uddf', 'application/xml', writeUddf)),
                child: Text(l10n.exportUddf),
              ),
              CupertinoActionSheetAction(
                onPressed: () => run(
                  () =>
                      _export('geojson', 'application/geo+json', writeGeoJson),
                ),
                child: Text(l10n.exportGeoJson),
              ),
            ],
          ],
          cancelButton: CupertinoActionSheetAction(
            onPressed: () => Navigator.of(popup).pop(),
            child: Text(l10n.cancel),
          ),
        );
      },
    );
  }

  Future<void> _import() async {
    final l10n = context.l10n;
    try {
      final picked = await _media.pickLog();
      if (picked == null) return;
      final (log, skipped) = picked;
      final added = await _controller.importLog(log);
      await _alert(
        l10n.logImported,
        [
          l10n.logImportedBody(added),
          if (skipped > 0) l10n.logFilesSkipped(skipped),
        ].join('\n'),
      );
    } on DiveLogFormatException {
      await _alert(l10n.cannotImportFile, l10n.notADiveLog);
    } on Object catch (e) {
      await _alert(l10n.cannotImportFile, localizedErrorMessage(l10n, e));
    }
  }

  Future<void> _matchLibrary() async {
    final dives = _controller.log.dives.where((d) => d.duration != null);
    final l10n = context.l10n;
    if (dives.isEmpty) {
      await _alert(l10n.noDiveTimes, l10n.noDiveTimesBody);
      return;
    }
    try {
      final from = dives.last.start.subtract(const Duration(minutes: 2));
      final to = dives.first.end.add(const Duration(minutes: 2));
      final linked = await _controller.linkByTime(
        await _media.libraryCandidates(from, to),
      );
      await _alert(l10n.photosLinked, l10n.photosLinkedBody(linked));
    } on Object catch (e) {
      await _alert(l10n.cannotReadPhotoLibrary, localizedErrorMessage(l10n, e));
    }
  }

  Future<void> _export(
    String extension,
    String mimeType,
    String Function(DiveLog) write,
  ) async {
    final l10n = context.l10n;
    try {
      await _media.saveFile(
        'AquaRecover logbook.$extension',
        utf8.encode(write(_controller.log)),
        mimeType: mimeType,
      );
    } on Object catch (e) {
      await _alert(l10n.exportFailed, localizedErrorMessage(l10n, e));
    }
  }

  Future<void> _alert(String title, String message) async {
    if (!mounted) return;
    await showAppDialog<void>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(context.l10n.ok),
          ),
        ],
      ),
    );
  }
}
