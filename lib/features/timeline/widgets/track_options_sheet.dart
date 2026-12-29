import 'package:flutter/cupertino.dart';

import '../../../core/timeline/timeline_project.dart';
import '../../../l10n/l10n.dart';
import '../timeline_controller.dart';
import '../timeline_theme.dart';

/// The name the editor shows for track [lane]: its own name, or "Video
/// track 2" and the like.
String trackLabel(
  BuildContext context,
  TrackKind kind,
  int lane,
  TimelineTrack track,
) {
  if (track.name.isNotEmpty) return track.name;
  return switch (kind) {
    TrackKind.video => context.l10n.overlayLayerN(lane + 1),
    TrackKind.audio => context.l10n.audioLaneN(lane + 1),
  };
}

/// CapCut's track menu: mute, hide, lock, volume, rename, move, delete.
Future<void> showTrackOptions(
  BuildContext context,
  TimelineController controller,
  TrackKind kind,
  int lane,
) {
  final l10n = context.l10n;
  final track = controller.trackAt(kind, lane);
  final count = controller.tracksOf(kind).length;
  final name = trackLabel(context, kind, lane, track);
  final video = kind == TrackKind.video;
  // Video tracks count up from the main track, so "up" is the next lane;
  // audio tracks count down from it.
  final upDelta = video ? 1 : -1;
  final canUp = lane + upDelta >= 0 && lane + upDelta < count;
  final canDown = lane - upDelta >= 0 && lane - upDelta < count;

  Widget action(
    String key,
    IconData icon,
    String label,
    VoidCallback onPressed, {
    bool destructive = false,
  }) => CupertinoActionSheetAction(
    key: Key('track_action_$key'),
    isDestructiveAction: destructive,
    onPressed: () {
      Navigator.of(context).pop();
      onPressed();
    },
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Flexible(child: Text(label)),
      ],
    ),
  );

  return showCupertinoModalPopup<void>(
    context: context,
    builder: (sheetContext) => TimelineTheme(
      child: CupertinoActionSheet(
        title: Text(name),
        message: Text(
          [
            switch (controller.itemCountOn(kind, lane)) {
              0 => l10n.trackEmpty,
              final n => l10n.trackItemCount(n),
            },
            if (track.muted) l10n.trackStateMuted,
            if (track.hidden) l10n.trackStateHidden,
            if (track.locked) l10n.trackStateLocked,
          ].join(' · '),
        ),
        actions: [
          action(
            'mute',
            track.muted
                ? CupertinoIcons.speaker_2_fill
                : CupertinoIcons.speaker_slash_fill,
            track.muted ? l10n.trackUnmute : l10n.trackMute,
            () => controller.toggleTrackMuted(kind, lane),
          ),
          if (video)
            action(
              'hide',
              track.hidden ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
              track.hidden ? l10n.trackShow : l10n.trackHide,
              () => controller.toggleTrackHidden(kind, lane),
            ),
          action(
            'lock',
            track.locked ? CupertinoIcons.lock_open : CupertinoIcons.lock,
            track.locked ? l10n.trackUnlock : l10n.trackLock,
            () => controller.toggleTrackLocked(kind, lane),
          ),
          action(
            'volume',
            CupertinoIcons.slider_horizontal_3,
            l10n.trackVolume,
            () => _showVolume(context, controller, kind, lane, name),
          ),
          action(
            'rename',
            CupertinoIcons.pencil,
            l10n.trackRenameTitle,
            () => _showRename(context, controller, kind, lane, track.name),
          ),
          if (canUp)
            action(
              'up',
              CupertinoIcons.arrow_up,
              l10n.trackMoveUp,
              () => controller.moveTrack(kind, lane, upDelta),
            ),
          if (canDown)
            action(
              'down',
              CupertinoIcons.arrow_down,
              l10n.trackMoveDown,
              () => controller.moveTrack(kind, lane, -upDelta),
            ),
          action(
            'delete',
            CupertinoIcons.delete,
            l10n.trackDelete,
            () => _confirmDelete(context, controller, kind, lane, name),
            destructive: true,
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(sheetContext).pop(),
          child: Text(l10n.cancel),
        ),
      ),
    ),
  );
}

Future<void> _confirmDelete(
  BuildContext context,
  TimelineController controller,
  TrackKind kind,
  int lane,
  String name,
) async {
  final count = controller.itemCountOn(kind, lane);
  if (count == 0) {
    controller.deleteTrack(kind, lane);
    return;
  }
  final l10n = context.l10n;
  final confirmed = await showCupertinoDialog<bool>(
    context: context,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: Text(l10n.trackDelete),
      content: Text(l10n.trackDeleteConfirm(name, count)),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.cancel),
        ),
        CupertinoDialogAction(
          key: const Key('track_delete_confirm'),
          isDestructiveAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.delete),
        ),
      ],
    ),
  );
  if (confirmed == true) controller.deleteTrack(kind, lane);
}

Future<void> _showRename(
  BuildContext context,
  TimelineController controller,
  TrackKind kind,
  int lane,
  String current,
) async {
  final l10n = context.l10n;
  final field = TextEditingController(text: current);
  final name = await showCupertinoDialog<String>(
    context: context,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: Text(l10n.trackRenameTitle),
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: CupertinoTextField(
          key: const Key('track_rename_field'),
          controller: field,
          autofocus: true,
          placeholder: trackLabel(
            context,
            kind,
            lane,
            const TimelineTrack(id: ''),
          ),
          maxLength: 40,
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.cancel),
        ),
        CupertinoDialogAction(
          key: const Key('track_rename_save'),
          isDefaultAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(field.text),
          child: Text(l10n.save),
        ),
      ],
    ),
  );
  field.dispose();
  if (name != null) controller.renameTrack(kind, lane, name);
}

Future<void> _showVolume(
  BuildContext context,
  TimelineController controller,
  TrackKind kind,
  int lane,
  String name,
) {
  final l10n = context.l10n;
  controller.beginGesture();
  return showCupertinoDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: Text(l10n.trackVolume),
      content: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final volume = controller.trackAt(kind, lane).volume;
          return Column(
            children: [
              const SizedBox(height: 8),
              Text(name),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(CupertinoIcons.speaker_1_fill, size: 16),
                  Expanded(
                    child: CupertinoSlider(
                      key: const Key('track_volume_slider'),
                      value: volume,
                      onChanged: (v) =>
                          controller.setTrackVolume(kind, lane, v),
                    ),
                  ),
                  const Icon(CupertinoIcons.speaker_3_fill, size: 16),
                ],
              ),
              Text(
                '${(volume * 100).round()} %',
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          );
        },
      ),
      actions: [
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.done),
        ),
      ],
    ),
  ).whenComplete(controller.endGesture);
}

/// The symbol a track header shows: its state when it has one, else its
/// kind.
IconData trackIcon(TrackKind kind, TimelineTrack track) {
  if (track.locked) return CupertinoIcons.lock_fill;
  if (track.hidden) return CupertinoIcons.eye_slash_fill;
  if (track.muted) return CupertinoIcons.speaker_slash_fill;
  return switch (kind) {
    TrackKind.video => CupertinoIcons.square_on_square,
    TrackKind.audio => CupertinoIcons.music_note,
  };
}

/// Colour of a track header's symbol: white when the track is switched to
/// something other than normal.
Color trackIconColor(TimelineTrack track) =>
    track.locked || track.hidden || track.muted
    ? TimelineColors.text
    : TimelineColors.secondaryText;
