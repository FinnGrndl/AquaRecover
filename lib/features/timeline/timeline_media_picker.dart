import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../core/media/media_classifier.dart';
import '../../core/models/media_kind.dart';
import '../../core/processing/ffmpeg_video_backend.dart';

/// Lets the user pick photos and clips for a movie. On phones this is the
/// system photo picker, which needs no library permission; on desktops it is
/// a file dialog limited to supported formats.
Future<List<String>> pickTimelineMedia() async {
  final mobile = Platform.isIOS || Platform.isAndroid;
  final files = await _orNone(
    () => FilePicker.pickFiles(
      type: mobile ? FileType.media : FileType.custom,
      allowedExtensions: mobile
          ? null
          : [
              ...MediaClassifier.imageExtensions,
              ...MediaClassifier.rawPhotoExtensions,
              ...MediaClassifier.videoExtensions,
            ],
    ),
  );
  return files.map((f) => f.path).whereType<String>().toList();
}

/// [pick]'s files, or none when the platform refuses the picker (one is
/// still open or closing), so the caller treats it as cancelled instead of
/// failing.
Future<List<PlatformFile>> _orNone(
  Future<Iterable<PlatformFile>?> Function() pick,
) async {
  try {
    return [...?await pick()];
  } on PlatformException {
    return const [];
  }
}

/// Windows has no platform video player here, but exports with ffmpeg, which
/// can read the file as well. Without this every clip would fall back to the
/// default length.
Future<({double? duration, double? aspect, bool hasAudio})?> _probeWithFfmpeg(
  String path,
) async {
  if (!Platform.isWindows) return null;
  final ffmpeg = FfmpegVideoBackend.locate();
  if (ffmpeg == null) return null;
  try {
    return await FfmpegVideoBackend(ffmpeg).probe(path);
  } on Object {
    return null;
  }
}

/// Reads a video's length with the platform player, or returns null for
/// photos and unreadable files.
Future<double?> probeVideoDuration(String path) async {
  final MediaKind kind;
  try {
    kind = MediaClassifier.classify(path);
  } on UnsupportedError {
    return null;
  }
  if (kind != MediaKind.video) return null;
  final player = VideoPlayerController.file(File(path));
  try {
    await player.initialize().timeout(const Duration(seconds: 8));
    final seconds = player.value.duration.inMicroseconds / 1e6;
    return seconds > 0 ? seconds : null;
  } on Object {
    return (await _probeWithFfmpeg(path))?.duration;
  } finally {
    unawaited(player.dispose());
  }
}

/// Lets the user pick a song or sound for the movie's audio lanes.
Future<List<String>> pickTimelineAudio() async {
  final files = await _orNone(
    () => FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'm4a', 'aac', 'wav', 'aif', 'aiff'],
    ),
  );
  return files.map((f) => f.path).whereType<String>().toList();
}

/// What the editor needs to know about a picture-in-picture item before it
/// goes on the canvas.
typedef OverlayMediaInfo = ({double aspect, double? duration});

/// Reads a photo's or clip's shape (width / height) and a clip's length.
/// Unreadable files fall back to 16:9 so the overlay still appears.
Future<OverlayMediaInfo> probeOverlayMedia(String path) async {
  final info = await _probeMedia(path);
  return (aspect: info.aspect ?? 16 / 9, duration: info.duration);
}

/// A photo's or clip's width / height as shown, or `null` when the file
/// cannot be read.
Future<double?> probeMediaAspect(String path) async =>
    (await _probeMedia(path)).aspect;

Future<({double? aspect, double? duration})> _probeMedia(String path) async {
  final MediaKind kind;
  try {
    kind = MediaClassifier.classify(path);
  } on UnsupportedError {
    return (aspect: null, duration: null);
  }
  if (kind == MediaKind.video) {
    final player = VideoPlayerController.file(File(path));
    try {
      await player.initialize().timeout(const Duration(seconds: 8));
      final size = player.value.size;
      final seconds = player.value.duration.inMicroseconds / 1e6;
      return (
        aspect: size.width > 0 && size.height > 0
            ? size.width / size.height
            : null,
        duration: seconds > 0 ? seconds : null,
      );
    } on Object {
      final probe = await _probeWithFfmpeg(path);
      return (aspect: probe?.aspect, duration: probe?.duration);
    } finally {
      unawaited(player.dispose());
    }
  }
  try {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final aspect = descriptor.height > 0
        ? descriptor.width / descriptor.height
        : null;
    descriptor.dispose();
    buffer.dispose();
    return (aspect: aspect, duration: null);
  } on Object {
    return (aspect: null, duration: null);
  }
}

/// Reads a sound file's length with the platform player.
Future<double?> probeAudioDuration(String path) async {
  final player = VideoPlayerController.file(File(path));
  try {
    await player.initialize().timeout(const Duration(seconds: 8));
    final seconds = player.value.duration.inMicroseconds / 1e6;
    return seconds > 0 ? seconds : null;
  } on Object {
    return (await _probeWithFfmpeg(path))?.duration;
  } finally {
    unawaited(player.dispose());
  }
}
