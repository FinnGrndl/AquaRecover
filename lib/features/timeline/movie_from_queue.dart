import '../../core/models/media_edit_state.dart';
import '../../core/models/media_job.dart';
import '../../core/models/media_kind.dart';
import '../../core/models/video_edit_settings.dart';
import '../../core/timeline/timeline_project.dart';

/// Turns the editor queue into a movie: one clip per item in queue order,
/// each keeping the grade, look, and trim it was given in the editor. RAW video
/// descriptors are skipped because the timeline renderers cannot decode them.
TimelineProject movieFromQueue(
  List<MediaJob> jobs, {
  required Map<String, MediaEditState> editStates,
  required Map<String, Duration> videoDurations,
  Map<String, VideoEditSettings> trims = const {},
  required String id,
  String name = 'Dive movie',
}) {
  final clips = <TimelineClip>[];
  for (final job in jobs) {
    if (job.kind == MediaKind.rawVideo) continue;
    final state = editStates[job.id] ?? const MediaEditState();
    final duration = videoDurations[job.id];
    final seconds = duration == null || duration <= Duration.zero
        ? null
        : duration.inMicroseconds / 1e6;
    final (start, end) = job.kind.isVideo
        ? _trimmedRange(trims[job.id], seconds)
        : (0.0, null);
    clips.add(
      TimelineClip(
        id: 'q${clips.length}-${job.id}',
        path: job.inputPath,
        kind: job.kind.isVideo
            ? TimelineClipKind.video
            : TimelineClipKind.image,
        sourceDuration: seconds,
        sourceStart: start,
        sourceEnd: end,
        grade: state.settings,
        look: state.lutProfile,
        transition: clips.isEmpty
            ? ClipTransition.cut
            : ClipTransition.crossfade,
      ),
    );
  }
  return TimelineProject(id: id, name: name, clips: clips);
}

/// The part of a video of [length] seconds that [trim] keeps. A trim the
/// timeline cannot hold (past the end, or shorter than the shortest clip)
/// keeps the whole video.
(double, double?) _trimmedRange(VideoEditSettings? trim, double? length) {
  if (trim == null || !trim.hasTrim) return (0, length);
  final start = trim.startSeconds;
  var end = trim.endSeconds ?? length;
  if (end != null && length != null && end > length) end = length;
  if (end != null ? end - start < TimelineClip.minSeconds : start > 0) {
    return (0, length);
  }
  return (start, end);
}
