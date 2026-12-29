import 'timeline_json.dart';

/// What a track above or below the main track holds.
enum TrackKind {
  /// Videos, photos, and titles drawn over the main track.
  video,

  /// Music, voiceovers, sounds, and extracted audio.
  audio,
}

/// One extra track of the editor, as CapCut lists them beside the timeline:
/// a name and switches that apply to every item on it. Items refer to their
/// track by index (their `lane`), so [TimelineProject.videoTracks] and
/// [TimelineProject.audioTracks] are ordered bottom to top and top to bottom
/// respectively, exactly as the lanes are.
class TimelineTrack {
  const TimelineTrack({
    required this.id,
    this.name = '',
    this.muted = false,
    this.hidden = false,
    this.locked = false,
    this.volume = 1,
    this.pinned = false,
    this.fullFrame = false,
  });

  final String id;

  /// User-given name; empty shows "Video track 2" and the like.
  final String name;

  /// Silences every item's sound on the track.
  final bool muted;

  /// Leaves the track's pictures out of the preview and the export. Only
  /// video tracks can be hidden.
  final bool hidden;

  /// Keeps items on the track from being selected, moved, or trimmed.
  final bool locked;

  /// Track level, 0…1, multiplied with each item's own volume.
  final double volume;

  /// A track the user made or changed stays when it is empty; others
  /// disappear with their last item, as before tracks could be managed.
  final bool pinned;

  /// A video track whose new items fill the frame, like a second main
  /// track; otherwise an overlay track whose items start as a smaller
  /// picture in the picture. Audio tracks ignore it.
  final bool fullFrame;

  /// Gain the track applies to its items' sound.
  double get gain => muted ? 0 : volume.clamp(0.0, 1.0).toDouble();

  /// Whether the track differs from a new one in anything but its id.
  bool get isDefault =>
      name.isEmpty &&
      !muted &&
      !hidden &&
      !locked &&
      volume == 1 &&
      !pinned &&
      !fullFrame;

  TimelineTrack copyWith({
    String? id,
    String? name,
    bool? muted,
    bool? hidden,
    bool? locked,
    double? volume,
    bool? pinned,
    bool? fullFrame,
  }) => TimelineTrack(
    id: id ?? this.id,
    name: name ?? this.name,
    muted: muted ?? this.muted,
    hidden: hidden ?? this.hidden,
    locked: locked ?? this.locked,
    volume: volume ?? this.volume,
    pinned: pinned ?? this.pinned,
    fullFrame: fullFrame ?? this.fullFrame,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'muted': muted,
    'hidden': hidden,
    'locked': locked,
    'volume': volume,
    'pinned': pinned,
    'fullFrame': fullFrame,
  };

  factory TimelineTrack.fromJson(Map<String, Object?> json, {String? id}) =>
      TimelineTrack(
        id: json['id'] as String? ?? id ?? '',
        name: json['name'] as String? ?? '',
        muted: json['muted'] == true,
        hidden: json['hidden'] == true,
        locked: json['locked'] == true,
        volume: jsonDouble(json, 'volume', 1).clamp(0.0, 1.0).toDouble(),
        pinned: json['pinned'] == true,
        fullFrame: json['fullFrame'] == true,
      );

  @override
  bool operator ==(Object other) =>
      other is TimelineTrack &&
      other.id == id &&
      other.name == name &&
      other.muted == muted &&
      other.hidden == hidden &&
      other.locked == locked &&
      other.volume == volume &&
      other.pinned == pinned &&
      other.fullFrame == fullFrame;

  @override
  int get hashCode =>
      Object.hash(id, name, muted, hidden, locked, volume, pinned, fullFrame);
}

/// Keeps a list of tracks and the lanes of the items on them in step.
///
/// Every lane an item uses gets a track: lanes beyond either end of [tracks]
/// (a drag past the last track, or below the first) become new tracks in
/// lane order. Then empty tracks that are not [TimelineTrack.pinned] are
/// dropped. [lanes] maps each old lane to its new index.
({List<TimelineTrack> tracks, Map<int, int> lanes, bool changed})
reconcileTracks(
  List<TimelineTrack> tracks,
  Iterable<int> usedLanes, {
  required String Function() newId,
}) {
  final used = usedLanes.toSet();
  final keys = <int>{
    for (var i = 0; i < tracks.length; i++) i,
    ...used,
  }.toList()..sort();
  final kept = <TimelineTrack>[];
  final lanes = <int, int>{};
  for (final key in keys) {
    final inRange = key >= 0 && key < tracks.length;
    final track = inRange ? tracks[key] : TimelineTrack(id: newId());
    if (!used.contains(key) && !track.pinned) continue;
    lanes[key] = kept.length;
    kept.add(track);
  }
  var changed = kept.length != tracks.length;
  for (final entry in lanes.entries) {
    if (entry.key != entry.value) changed = true;
  }
  return (tracks: changed ? kept : tracks, lanes: lanes, changed: changed);
}
