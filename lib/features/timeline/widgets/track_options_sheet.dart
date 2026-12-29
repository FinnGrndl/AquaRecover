import 'package:flutter/cupertino.dart';

import '../../../core/timeline/timeline_project.dart';
import '../../../l10n/l10n.dart';
import '../timeline_controller.dart';
import '../timeline_theme.dart';

/// The name the editor shows for track [lane]: its own name, or "Video
/// track 2", "Overlay track 1", "Audio track 3", counting the tracks of the
/// same sort from the main track out.
String trackLabel(
  BuildContext context,
  TrackKind kind,
  int lane,
  TimelineTrack track, [
  List<TimelineTrack> tracks = const [],
]) {
  if (track.name.isNotEmpty) return track.name;
  var n = 1;
  for (var i = 0; i < lane && i < tracks.length; i++) {
    if (tracks[i].fullFrame == track.fullFrame) n++;
  }
  if (tracks.isEmpty) n = lane + 1;
  return switch (kind) {
    TrackKind.video when track.fullFrame => context.l10n.videoTrackN(n),
    TrackKind.video => context.l10n.overlayLayerN(n),
    TrackKind.audio => context.l10n.audioLaneN(n),
  };
}

/// Asks which sort of video track to add: `true` for a video track whose
/// clips fill the frame, `false` for an overlay track, `null` when
/// cancelled.
Future<bool?> chooseVideoTrackKind(BuildContext context) {
  final l10n = context.l10n;
  return showCupertinoModalPopup<bool>(
    context: context,
    builder: (sheetContext) => TimelineTheme(
      child: CupertinoActionSheet(
        title: Text(l10n.trackAddTitle),
        actions: [
          CupertinoActionSheetAction(
            key: const Key('track_add_video'),
            onPressed: () => Navigator.of(sheetContext).pop(true),
            child: _row(CupertinoIcons.film, l10n.trackAddVideo),
          ),
          CupertinoActionSheetAction(
            key: const Key('track_add_overlay'),
            onPressed: () => Navigator.of(sheetContext).pop(false),
            child: _row(CupertinoIcons.square_on_square, l10n.trackAddOverlay),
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

Widget _row(IconData icon, String label) => Row(
  mainAxisAlignment: MainAxisAlignment.center,
  children: [
    Icon(icon, size: 20),
    const SizedBox(width: 10),
    Flexible(child: Text(label)),
  ],
);

/// CapCut's track menu: add media here, add tracks above or below, mute,
/// hide, lock, volume, rename, move, delete.
Future<void> showTrackOptions(
  BuildContext context,
  TimelineController controller,
  TrackKind kind,
  int lane, {
  ValueChanged<int>? onAddMedia,
  ValueChanged<int>? onAddTitle,
  ValueChanged<int>? onAddAudio,
}) {
  final l10n = context.l10n;
  final track = controller.trackAt(kind, lane);
  final count = controller.tracksOf(kind).length;
  final name = trackLabel(
    context,
    kind,
    lane,
    track,
    controller.tracksOf(kind),
  );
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
    child: _row(icon, label),
  );
  // Lane numbers grow away from the main track: above a video track is the
  // next lane, above an audio track the one before.
  final above = video ? lane + 1 : lane;
  final below = video ? lane : lane + 1;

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
          if (video && !track.locked && onAddMedia != null)
            action(
              'add_media',
              CupertinoIcons.photo_on_rectangle,
              l10n.trackAddMediaHere,
              () => onAddMedia(lane),
            ),
          if (video && !track.locked && onAddTitle != null)
            action(
              'add_title',
              CupertinoIcons.textformat,
              l10n.trackAddTitleHere,
              () => onAddTitle(lane),
            ),
          if (!video && !track.locked && onAddAudio != null)
            action(
              'add_audio',
              CupertinoIcons.music_note,
              l10n.trackAddAudioHere,
              () => onAddAudio(lane),
            ),
          if (video) ...[
            action(
              'video_above',
              CupertinoIcons.film,
              l10n.trackAddVideoAbove,
              () => controller.insertTrack(kind, above, fullFrame: true),
            ),
            action(
              'video_below',
              CupertinoIcons.film,
              l10n.trackAddVideoBelow,
              () => controller.insertTrack(kind, below, fullFrame: true),
            ),
            action(
              'overlay_above',
              CupertinoIcons.square_on_square,
              l10n.trackAddOverlayAbove,
              () => controller.insertTrack(kind, above),
            ),
            action(
              'overlay_below',
              CupertinoIcons.square_on_square,
              l10n.trackAddOverlayBelow,
              () => controller.insertTrack(kind, below),
            ),
          ] else ...[
            action(
              'audio_above',
              CupertinoIcons.music_note_2,
              l10n.trackAddAudioAbove,
              () => controller.insertTrack(kind, above),
            ),
            action(
              'audio_below',
              CupertinoIcons.music_note_2,
              l10n.trackAddAudioBelow,
              () => controller.insertTrack(kind, below),
            ),
          ],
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
    TrackKind.video when track.fullFrame => CupertinoIcons.film,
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
