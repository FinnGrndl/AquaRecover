import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/media/media_classifier.dart';
import '../../core/models/media_kind.dart';
import '../../core/timeline/auto_edit.dart';
import '../../core/timeline/beat_detection.dart';
import '../../core/timeline/song_samples.dart';
import '../../core/timeline/timeline_project.dart';
import '../../core/timeline/timeline_project_store.dart';
import '../../core/timeline/timeline_textures.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/app_dialog.dart';
import 'timeline_media_picker.dart';
import 'timeline_theme.dart';

/// The steps of "Cut to music" that touch files, so widget tests can run
/// the flow without pickers, players, or decoders.
class AutoEditServices {
  const AutoEditServices({
    this.pickMedia = pickTimelineMedia,
    this.pickSong = pickTimelineAudio,
    this.videoDuration = probeVideoDuration,
    this.songDuration = probeAudioDuration,
    this.songSamples,
    this.analyse = analyseSongSamples,
  });

  final Future<List<String>> Function() pickMedia;
  final Future<List<String>> Function() pickSong;
  final Future<double?> Function(String path) videoDuration;
  final Future<double?> Function(String path) songDuration;

  /// Defaults to [SongSampleReader.read].
  final Future<Float32List?> Function(String path)? songSamples;
  final Future<BeatGrid> Function(Float32List samples, double? duration)
  analyse;
}

/// Runs [BeatDetector] in a background isolate, so the UI keeps moving
/// while a long song is analysed.
Future<BeatGrid> analyseSongSamples(
  Float32List samples,
  double? duration,
) async {
  final grid = await compute(_analyse, samples);
  return grid;
}

BeatGrid _analyse(Float32List samples) => const BeatDetector().analyse(samples);

/// "Cut to music": pick photos and clips, then a song, choose pace and
/// length, and get a movie cut to the beat with a short intro, saved and
/// ready to edit. Returns `null` when the user cancels or nothing usable
/// was picked. Everything runs on the device.
Future<TimelineProject?> makeMovieToMusic(
  BuildContext context, {
  required TimelineProjectStore store,
  required String id,
  required String name,
  AutoEditServices services = const AutoEditServices(),
}) async {
  final l10n = context.l10n;
  final picked = await _pick(services.pickMedia);
  if (picked.isEmpty || !context.mounted) return null;
  // iOS cannot present the file picker while the photo picker is still
  // closing: the song picker would never appear and its call never return.
  // A tap in between makes sure the first one has gone.
  final next = await showAppDialog<bool>(
    context: context,
    builder: (dialogContext) => CupertinoAlertDialog(
      key: const Key('auto_edit_song_step'),
      title: Text(l10n.autoEditSongStep),
      content: Text(l10n.autoEditSongStepBody(picked.length)),
      actions: [
        CupertinoDialogAction(
          key: const Key('auto_edit_song_step_cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(dialogContext.l10n.cancel),
        ),
        CupertinoDialogAction(
          key: const Key('auto_edit_choose_song'),
          isDefaultAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(dialogContext.l10n.autoEditChooseSong),
        ),
      ],
    ),
  );
  if (next != true || !context.mounted) return null;
  final songs = await _pick(services.pickSong);
  if (songs.isEmpty || !context.mounted) return null;

  final options = await showCupertinoModalPopup<AutoEditOptions>(
    context: context,
    builder: (_) => TimelineTheme(
      child: AutoEditOptionsSheet(
        mediaCount: picked.length,
        songName: p.basenameWithoutExtension(songs.first),
        defaultTitle: name,
      ),
    ),
  );
  if (options == null || !context.mounted) return null;

  final progress = _showProgress(context, l10n.autoEditAnalysing);
  try {
    final kept = await store
        .keepMedia(id, [...picked, songs.first], move: true)
        .catchError((Object _) => <String, String>{});
    String keep(String path) => kept[path] ?? path;

    final media = <AutoEditMedia>[];
    for (final path in picked.map(keep)) {
      final MediaKind kind;
      try {
        kind = MediaClassifier.classify(path);
      } on UnsupportedError {
        continue;
      }
      if (kind == MediaKind.rawVideo) continue;
      media.add(
        AutoEditMedia(
          path: path,
          kind: kind.isVideo ? TimelineClipKind.video : TimelineClipKind.image,
          duration: kind.isVideo ? await services.videoDuration(path) : null,
        ),
      );
    }
    final songPath = keep(songs.first);
    final songSeconds = await services.songDuration(songPath);
    final samples = await (services.songSamples ?? SongSampleReader().read)(
      songPath,
    );
    final grid = samples == null || samples.length < BeatDetector.sampleRate
        ? BeatGrid.steady(bpm: 120, duration: songSeconds ?? 60)
        : await services.analyse(samples, songSeconds);

    final result = autoEditToBeat(
      id: id,
      name: name,
      media: media,
      song: AutoEditSong(
        path: songPath,
        name: p.basenameWithoutExtension(songs.first),
        duration: songSeconds ?? grid.duration,
      ),
      grid: grid,
      options: options,
      measureTitle: (title, width, height) {
        final size = measureTitle(
          title,
          canvasWidth: width,
          canvasHeight: height,
        );
        return (width: size.width, height: size.height);
      },
    );
    await store.save(result.project).catchError((Object _) {});
    progress.close();
    if (!context.mounted) return null;

    if (result.project.clips.isEmpty) {
      await _alert(context, l10n.autoEditFailed, l10n.autoEditNoMedia);
      return null;
    }
    if (grid.estimated) {
      await _alert(context, l10n.autoEditNoBeat, l10n.autoEditNoBeatBody);
    } else if (result.skippedMedia.isNotEmpty &&
        options.length == AutoEditLength.media) {
      await _alert(
        context,
        l10n.autoEditSkipped,
        l10n.autoEditSkippedBody(result.skippedMedia.length),
      );
    }
    return result.project;
  } on Object catch (error) {
    progress.close();
    if (context.mounted) {
      await _alert(context, l10n.autoEditFailed, '$error');
    }
    return null;
  }
}

/// [pick], with a picker that fails (one already open, say) counted as
/// cancelled rather than left as an unhandled error.
Future<List<String>> _pick(Future<List<String>> Function() pick) async {
  try {
    return await pick();
  } on Object catch (error) {
    debugPrint('Cut to music: picker failed: $error');
    return const [];
  }
}

Future<void> _alert(BuildContext context, String title, String body) =>
    showAppDialog<void>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.l10n.ok),
          ),
        ],
      ),
    );

/// A spinner with [label] that stays until [close] is called.
({void Function() close}) _showProgress(BuildContext context, String label) {
  final navigator = Navigator.of(context);
  var open = true;
  unawaited(
    showCupertinoDialog<void>(
      context: context,
      builder: (_) => PopScope(
        canPop: false,
        child: CupertinoAlertDialog(
          key: const Key('auto_edit_progress'),
          content: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CupertinoActivityIndicator(radius: 14),
                const SizedBox(height: 14),
                Text(label),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() => open = false),
  );
  return (
    close: () {
      if (open) {
        open = false;
        navigator.pop();
      }
    },
  );
}

/// Pace, length, format, and intro title for "Cut to music".
class AutoEditOptionsSheet extends StatefulWidget {
  const AutoEditOptionsSheet({
    super.key,
    required this.mediaCount,
    required this.songName,
    required this.defaultTitle,
  });

  final int mediaCount;
  final String songName;
  final String defaultTitle;

  @override
  State<AutoEditOptionsSheet> createState() => _AutoEditOptionsSheetState();
}

class _AutoEditOptionsSheetState extends State<AutoEditOptionsSheet> {
  late final _title = TextEditingController(text: widget.defaultTitle);
  final _subtitle = TextEditingController();
  var _pace = AutoEditPace.balanced;
  var _length = AutoEditLength.media;
  var _aspect = TimelineAspect.landscape;

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    super.dispose();
  }

  void _create() => Navigator.of(context).pop(
    AutoEditOptions(
      pace: _pace,
      length: _length,
      aspect: _aspect,
      introTitle: _title.text,
      introSubtitle: _subtitle.text,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    Widget segmented<T extends Object>(
      String key,
      T value,
      Map<T, String> labels,
      ValueChanged<T> onChanged,
    ) => CupertinoSlidingSegmentedControl<T>(
      key: Key('auto_edit_$key'),
      groupValue: value,
      backgroundColor: TimelineColors.fill,
      thumbColor: const Color(0xff3a3a3c),
      children: {
        for (final entry in labels.entries)
          entry.key: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            // Five equal segments on a phone: a long label ("Alle Medien")
            // shrinks a little rather than being cut off.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                entry.value,
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  color: TimelineColors.text,
                  fontSize: 13,
                ),
              ),
            ),
          ),
      },
      onValueChanged: (v) {
        if (v != null) setState(() => onChanged(v));
      },
    );

    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          color: TimelineColors.secondaryText,
          fontSize: 13,
        ),
      ),
    );

    Widget field(String key, TextEditingController controller, String hint) =>
        CupertinoTextField(
          key: Key('auto_edit_$key'),
          controller: controller,
          placeholder: hint,
          style: const TextStyle(color: TimelineColors.text),
          placeholderStyle: const TextStyle(
            color: TimelineColors.secondaryText,
          ),
          decoration: BoxDecoration(
            color: TimelineColors.fill,
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        );

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xff1c1c1e),
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.autoEditTitle,
                      style: const TextStyle(
                        color: TimelineColors.text,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          CupertinoIcons.music_note_2,
                          size: 15,
                          color: TimelineColors.secondaryText,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${widget.songName} · '
                            '${l10n.autoEditMediaCount(widget.mediaCount)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: TimelineColors.secondaryText,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    label(l10n.autoEditIntroTitle),
                    field('title', _title, l10n.autoEditIntroTitle),
                    const SizedBox(height: 8),
                    field('subtitle', _subtitle, l10n.autoEditIntroSubtitle),
                    label(l10n.autoEditPace),
                    segmented('pace', _pace, {
                      AutoEditPace.calm: l10n.autoEditPaceCalm,
                      AutoEditPace.balanced: l10n.autoEditPaceBalanced,
                      AutoEditPace.fast: l10n.autoEditPaceFast,
                    }, (v) => _pace = v),
                    label(l10n.autoEditLength),
                    segmented('length', _length, {
                      AutoEditLength.media: l10n.autoEditLengthMedia,
                      AutoEditLength.seconds15: l10n.autoEditLengthSeconds(15),
                      AutoEditLength.seconds30: l10n.autoEditLengthSeconds(30),
                      AutoEditLength.seconds60: l10n.autoEditLengthSeconds(60),
                      AutoEditLength.song: l10n.autoEditLengthSong,
                    }, (v) => _length = v),
                    label(l10n.exportFrame),
                    segmented('aspect', _aspect, {
                      for (final aspect in TimelineAspect.values)
                        aspect: '${aspect.widthRatio}:${aspect.heightRatio}',
                    }, (v) => _aspect = v),
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: CupertinoButton(
                            key: const Key('auto_edit_cancel'),
                            color: TimelineColors.fill,
                            borderRadius: BorderRadius.circular(99),
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(
                              l10n.cancel,
                              style: const TextStyle(
                                color: TimelineColors.text,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: CupertinoButton(
                            key: const Key('auto_edit_create'),
                            color: CupertinoColors.activeBlue,
                            borderRadius: BorderRadius.circular(99),
                            onPressed: _create,
                            child: Text(
                              l10n.autoEditCreate,
                              style: const TextStyle(
                                color: CupertinoColors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
