import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/logbook/dive_log.dart';
import '../../core/logbook/dive_log_importer.dart';
import '../../core/logbook/dive_media_vault.dart';
import '../../core/logbook/media_matching.dart';
import '../../core/logbook/sync_file.dart';
import '../../core/media/capture_metadata.dart';
import '../../core/media/media_classifier.dart';
import '../../core/models/media_kind.dart';
import '../../core/photo/photo_library_service.dart';
import '../timeline/timeline_media_picker.dart';

/// Finds, previews and resolves the photos and videos a dive links to.
/// Widget tests replace it with a fake.
class LogbookMedia {
  const LogbookMedia();

  /// Whether this platform has a photo library to search.
  bool get hasPhotoLibrary =>
      Platform.isIOS || Platform.isMacOS || Platform.isAndroid;

  /// Photos and videos the person picks as files, with their capture time
  /// from EXIF or the video header where the file has one, else the file's
  /// modification time.
  Future<List<MediaCandidate>> pickFiles() async {
    final paths = await pickTimelineMedia();
    final candidates = <MediaCandidate>[];
    for (final path in paths) {
      final MediaKind kind;
      try {
        kind = MediaClassifier.classify(path);
      } on UnsupportedError {
        continue;
      }
      candidates.add(
        MediaCandidate(
          path: path,
          isVideo: kind.isVideo,
          capturedAt: await _captureTime(path),
        ),
      );
    }
    return candidates;
  }

  /// Library photos and videos created between [from] and [to]. Asks for
  /// photo-library access and throws a [PhotoLibraryPermissionException]
  /// without it, so a refusal does not look like "nothing found".
  Future<List<MediaCandidate>> libraryCandidates(
    DateTime from,
    DateTime to,
  ) async {
    final permission = await const PhotoLibraryService().requestPermission();
    if (!permission.hasAccess) {
      throw PhotoLibraryPermissionException(permission);
    }
    final filter = FilterOptionGroup(
      createTimeCond: DateTimeCond(min: from, max: to),
    );
    final candidates = <MediaCandidate>[];
    for (var page = 0; ; page++) {
      final assets = await PhotoManager.getAssetListPaged(
        page: page,
        pageCount: 200,
        filterOption: filter,
      );
      for (final asset in assets) {
        candidates.add(
          MediaCandidate(
            assetId: asset.id,
            isVideo: asset.type == AssetType.video,
            capturedAt: asset.createDateTime,
          ),
        );
      }
      if (assets.length < 200) break;
    }
    return candidates;
  }

  /// [media] with files that would not last, such as a phone picker's
  /// temporary ones, moved into the app's own storage.
  Future<List<DiveMedia>> keep(List<DiveMedia> media) =>
      DiveMediaVault().keep(media);

  static Future<File> _file(DiveMedia media) async =>
      File(await DiveMediaVault().resolve(media.path!));

  Future<Uint8List?> thumbnail(DiveMedia media) async {
    try {
      if (media.assetId != null) {
        final asset = await AssetEntity.fromId(media.assetId!);
        return asset?.thumbnailDataWithSize(const ThumbnailSize(240, 240));
      }
      if (media.isVideo) return null;
      final file = await _file(media);
      return await file.exists() ? await file.readAsBytes() : null;
    } on Object {
      return null;
    }
  }

  /// [media]'s photo, large enough to fill a shared dive card.
  Future<Uint8List?> cardPhoto(DiveMedia media) async {
    try {
      if (media.assetId != null) {
        final asset = await AssetEntity.fromId(media.assetId!);
        return await asset?.thumbnailDataWithSize(
          const ThumbnailSize(2160, 2160),
          quality: 95,
        );
      }
      final file = await _file(media);
      return await file.exists() ? await file.readAsBytes() : null;
    } on Object {
      return null;
    }
  }

  /// A local file for [media], downloading an iCloud original if needed.
  Future<String?> filePath(DiveMedia media) async {
    if (media.path != null) {
      final file = await _file(media);
      return await file.exists() ? file.path : null;
    }
    try {
      final asset = await AssetEntity.fromId(media.assetId!);
      if (asset == null) return null;
      return await const PhotoLibraryService().localFilePathFor(asset);
    } on Object {
      return null;
    }
  }

  /// Saves [bytes] where the person chooses. Returns false when cancelled.
  Future<bool> saveFile(
    String fileName,
    Uint8List bytes, {
    String mimeType = 'application/octet-stream',
  }) async {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType,
    );
    return uri != null;
  }

  /// Lets the person choose a backup file. `null` when cancelled.
  Future<Uint8List?> pickBackup() async {
    final phone = Platform.isAndroid || Platform.isIOS;
    final file = await FilePicker.pickFile(
      type: phone ? FileType.any : FileType.custom,
      allowedExtensions: phone ? null : const [SyncFileAccess.extension],
    );
    final path = file?.path;
    return path == null ? null : File(path).readAsBytes();
  }

  /// Lets the person choose dive log files and reads them. Returns the dives
  /// and how many files had none, or `null` when cancelled.
  Future<(DiveLog, int skipped)?> pickLog() async {
    // Phones know no file type for most of these endings and would grey the
    // files out, so everything can be chosen there and the content decides.
    final phone = Platform.isAndroid || Platform.isIOS;
    final files = await FilePicker.pickFiles(
      type: phone ? FileType.any : FileType.custom,
      allowedExtensions: phone
          ? null
          : const ['uddf', 'xml', 'ssrf', 'fit', 'zip'],
    );
    final paths = [for (final file in files) ?file.path];
    if (paths.isEmpty) return null;
    // A season of dives has a few hundred thousand readings.
    return Isolate.run(
      () => parseDiveLogs([
        for (final path in paths) File(path).readAsBytesSync(),
      ]),
    );
  }
}

Future<DateTime> _captureTime(String path) async =>
    await CaptureMetadata.captureDateForFile(path) ??
    await File(path).lastModified();
