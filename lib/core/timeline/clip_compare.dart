import 'timeline_json.dart';

/// How a main clip shows its unedited original next to the restored picture.
enum ClipCompareMode {
  none,

  /// The original first, then it dissolves into the restored picture.
  reveal,

  /// A divider sweeps across and uncovers the restored picture.
  wipe,

  /// The original on the left half, the restored picture on the right.
  split,
}

/// The before/after comparison of a main clip.
class ClipCompare {
  const ClipCompare({
    this.mode = ClipCompareMode.none,
    this.mediaAspect = 16 / 9,
    this.beforeLabel = '',
    this.afterLabel = '',
  });

  static const none = ClipCompare();

  final ClipCompareMode mode;

  /// Width / height of the clip's media, which places the original exactly
  /// over the restored picture.
  final double mediaAspect;

  /// Captions in the user's language; empty shows none.
  final String beforeLabel, afterLabel;

  bool get isEnabled => mode != ClipCompareMode.none;

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'mediaAspect': mediaAspect,
    'beforeLabel': beforeLabel,
    'afterLabel': afterLabel,
  };

  factory ClipCompare.fromJson(Object? json) {
    if (json is! Map) return none;
    final map = json.cast<String, Object?>();
    final aspect = jsonDouble(map, 'mediaAspect', 16 / 9);
    final before = map['beforeLabel'], after = map['afterLabel'];
    return ClipCompare(
      mode: enumByName(
        ClipCompareMode.values,
        map['mode'],
        ClipCompareMode.none,
      ),
      mediaAspect: aspect.isFinite ? aspect.clamp(0.01, 100.0).toDouble() : 1,
      beforeLabel: before is String ? before : '',
      afterLabel: after is String ? after : '',
    );
  }
}
