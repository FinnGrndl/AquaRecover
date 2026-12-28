import 'video_edit_settings.dart';

/// The trim fields of one queued video exactly as typed, so switching between
/// queue items keeps half-finished input.
class VideoTrimInput {
  const VideoTrimInput({
    this.enabled = false,
    this.startText = '0',
    this.endText = '',
  });

  final bool enabled;
  final String startText;
  final String endText;

  VideoTrimInput copyWith({
    bool? enabled,
    String? startText,
    String? endText,
  }) => VideoTrimInput(
    enabled: enabled ?? this.enabled,
    startText: startText ?? this.startText,
    endText: endText ?? this.endText,
  );

  /// The start in seconds, or `null` when the text is not a time. An empty
  /// field means the beginning of the video.
  double? get startSeconds =>
      startText.trim().isEmpty ? 0 : parseSeconds(startText);

  bool get hasEnd => endText.trim().isNotEmpty;

  /// The end in seconds, or `null` when there is none or it is not a time.
  double? get endSeconds => parseSeconds(endText);

  /// The trim as export settings, or `null` when it is switched off or does
  /// not describe a valid range.
  VideoEditSettings? get validSettings {
    final start = startSeconds;
    if (!enabled || start == null || (hasEnd && endSeconds == null)) {
      return null;
    }
    final settings = VideoEditSettings(
      enabled: true,
      startSeconds: start,
      endSeconds: endSeconds,
    );
    try {
      settings.validate();
    } on FormatException {
      return null;
    }
    return settings;
  }

  /// Reads "12.5", the German "12,5", and clock times such as "1:30".
  static double? parseSeconds(String text) {
    final parts = text.trim().replaceAll(',', '.').split(':');
    if (parts.length > 3) return null;
    var seconds = 0.0;
    for (final (index, part) in parts.indexed) {
      final value = double.tryParse(part);
      if (value == null || !value.isFinite) return null;
      // Only the last part may be fractional or, alone, 60 or more.
      if (index > 0 && (value < 0 || value >= 60)) return null;
      if (index < parts.length - 1 && value != value.truncateToDouble()) {
        return null;
      }
      seconds = seconds * 60 + value;
    }
    return seconds;
  }
}
