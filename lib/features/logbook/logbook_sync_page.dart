import 'package:flutter/cupertino.dart';

import '../../core/logbook/dive_log_sync.dart';
import '../../core/logbook/sync_file.dart';
import '../../l10n/l10n.dart';
import '../../l10n/model_labels.dart';
import '../../shared/widgets/app_dialog.dart';
import '../timeline/timeline_theme.dart';
import 'logbook_controller.dart';
import 'logbook_media.dart';
import 'logbook_sync.dart';
import 'logbook_widgets.dart';

/// Connects the logbook to a file in the person's own cloud storage, and
/// makes and restores backups.
class LogbookSyncPage extends StatefulWidget {
  const LogbookSyncPage({
    super.key,
    required this.controller,
    required this.sync,
    required this.media,
  });

  final LogbookController controller;
  final LogbookSync sync;
  final LogbookMedia media;

  @override
  State<LogbookSyncPage> createState() => _LogbookSyncPageState();
}

class _LogbookSyncPageState extends State<LogbookSyncPage> {
  var _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TimelineTheme(
      child: CupertinoPageScaffold(
        backgroundColor: TimelineColors.background,
        navigationBar: CupertinoNavigationBar(
          backgroundColor: TimelineColors.background,
          previousPageTitle: l10n.logbook,
          middle: Text(l10n.syncAndBackup),
        ),
        child: SafeArea(
          child: ListenableBuilder(
            listenable: widget.sync,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LogbookHeading(l10n.sync),
                        if (widget.sync.connected)
                          ..._connected(l10n)
                        else
                          ..._setUp(l10n),
                        LogbookHeading(l10n.backup),
                        _body(l10n.backupBody),
                        _buttons([
                          LogbookActionButton(
                            key: const Key('backup_create'),
                            icon: CupertinoIcons.arrow_down_doc,
                            label: l10n.createBackup,
                            onPressed:
                                _busy || widget.controller.log.dives.isEmpty
                                ? null
                                : _createBackup,
                          ),
                          LogbookActionButton(
                            key: const Key('backup_restore'),
                            icon: CupertinoIcons.arrow_counterclockwise,
                            label: l10n.restoreBackup,
                            onPressed: _busy ? null : _restoreBackup,
                          ),
                        ]),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _setUp(AppLocalizations l10n) => [
    _body(l10n.syncIntro),
    _buttons([
      LogbookActionButton(
        key: const Key('sync_create'),
        icon: CupertinoIcons.cloud_upload,
        label: l10n.syncCreateFile,
        primary: true,
        onPressed: _busy ? null : () => _run(widget.sync.createFile),
      ),
      LogbookActionButton(
        key: const Key('sync_open'),
        icon: CupertinoIcons.cloud_download,
        label: l10n.syncOpenFile,
        onPressed: _busy ? null : () => _run(widget.sync.openFile),
      ),
    ]),
    const SizedBox(height: 12),
    _body(l10n.syncPrivacy),
  ];

  List<Widget> _connected(AppLocalizations l10n) {
    final sync = widget.sync;
    final error = sync.error;
    return [
      LogbookSection([
        LogbookField(l10n.syncFile, sync.file!.name),
        LogbookField(
          l10n.lastSync,
          sync.running
              ? l10n.syncing
              : sync.lastSync == null
              ? '–'
              : formatDiveDate(l10n, sync.lastSync!.toLocal()),
        ),
      ]),
      if (error != null) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(
            syncErrorMessage(l10n, error),
            key: const Key('sync_error'),
            style: const TextStyle(color: TimelineColors.danger, fontSize: 15),
          ),
        ),
      ],
      if (error case SyncFormatException(newerVersion: false)) ...[
        const SizedBox(height: 12),
        _buttons([
          LogbookActionButton(
            key: const Key('sync_rewrite'),
            icon: CupertinoIcons.wrench,
            label: l10n.syncRewrite,
            onPressed: _busy || sync.running ? null : _rewrite,
          ),
        ]),
      ],
      const SizedBox(height: 12),
      _buttons([
        LogbookActionButton(
          key: const Key('sync_now'),
          icon: CupertinoIcons.arrow_2_circlepath,
          label: l10n.syncNow,
          primary: true,
          onPressed: _busy || sync.running ? null : sync.sync,
        ),
        LogbookActionButton(
          key: const Key('sync_disconnect'),
          icon: CupertinoIcons.xmark_circle,
          label: l10n.syncDisconnect,
          onPressed: _busy ? null : _disconnect,
        ),
      ]),
      const SizedBox(height: 12),
      _body(l10n.syncMediaNote),
    ];
  }

  Widget _body(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: const TextStyle(
        color: TimelineColors.secondaryText,
        fontSize: 15,
        height: 1.35,
      ),
    ),
  );

  Widget _buttons(List<Widget> children) =>
      Wrap(spacing: 12, runSpacing: 12, children: children);

  Future<void> _run(Future<Object?> Function() action) async {
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      await action();
    } on Object catch (e) {
      await _alert(l10n.somethingWentWrong, syncErrorMessage(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rewrite() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: Text(context.l10n.syncRewriteTitle),
        content: Text(context.l10n.syncRewriteBody),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.cancel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(context.l10n.syncRewrite),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _run(widget.sync.rewriteFile);
  }

  Future<void> _disconnect() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: Text(context.l10n.syncDisconnectTitle),
        content: Text(context.l10n.syncDisconnectBody),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.cancel),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(context.l10n.syncDisconnect),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _run(widget.sync.disconnect);
  }

  Future<void> _createBackup() => _run(() async {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    await widget.media.saveFile(
      'AquaRecover ${now.year}-${two(now.month)}-${two(now.day)}'
      '.${SyncFileAccess.extension}',
      encodeSyncFile(widget.controller.log),
    );
    return null;
  });

  Future<void> _restoreBackup() => _run(() async {
    final l10n = context.l10n;
    final bytes = await widget.media.pickBackup();
    if (bytes == null) return null;
    final count = await widget.controller.restore(decodeSyncFile(bytes));
    await _alert(l10n.backupRestored, l10n.backupRestoredBody(count));
    return null;
  });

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

/// What went wrong with a sync or backup file, in the app language.
String syncErrorMessage(AppLocalizations l10n, Object error) => switch (error) {
  SyncFormatException(newerVersion: true) => l10n.syncNewerVersion,
  SyncFormatException() => l10n.syncNotALogbook,
  SyncFileUnavailable(:final details) => [
    l10n.syncUnavailable,
    ?details,
  ].join('\n'),
  _ => localizedErrorMessage(l10n, error),
};
