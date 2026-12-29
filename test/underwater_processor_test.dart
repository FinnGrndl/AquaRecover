import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:aqua_recover/core/app_version.dart';
import 'package:aqua_recover/core/media/media_inspection_service.dart';
import 'package:aqua_recover/core/media/media_classifier.dart';
import 'package:aqua_recover/core/models/export_options.dart';
import 'package:aqua_recover/core/models/image_transform_settings.dart';
import 'package:aqua_recover/core/models/lut_profile.dart';
import 'package:aqua_recover/core/models/media_edit_state.dart';
import 'package:aqua_recover/core/models/media_job.dart';
import 'package:aqua_recover/core/models/media_kind.dart';
import 'package:aqua_recover/core/models/media_metadata.dart';
import 'package:aqua_recover/core/models/raw_video_descriptor.dart';
import 'package:aqua_recover/core/models/restoration_settings.dart';
import 'package:aqua_recover/core/persistence/export_library_service.dart';
import 'package:aqua_recover/core/persistence/folder_export_service.dart';
import 'package:aqua_recover/core/processing/image_restoration_service.dart';
import 'package:aqua_recover/core/processing/image_transform_service.dart';
import 'package:aqua_recover/core/processing/video_restoration_service.dart';
import 'package:aqua_recover/core/processing/underwater_processor.dart';
import 'package:aqua_recover/core/photo/photo_library_service.dart';
import 'package:aqua_recover/core/workflow/editor_workflow.dart';
import 'package:aqua_recover/core/utils/bounded_concurrency.dart';
import 'package:aqua_recover/features/editor/editor_page.dart';
import 'package:aqua_recover/features/editor/editor_tools.dart';
import 'package:aqua_recover/features/editor/widgets/app_license_page.dart';
import 'package:aqua_recover/features/editor/widgets/batch_edit_copy_sheet.dart';
import 'package:aqua_recover/features/editor/widgets/crop_browser.dart';
import 'package:aqua_recover/features/editor/widgets/adjustment_browser.dart';
import 'package:aqua_recover/features/editor/widgets/editor_bottom_panel.dart';
import 'package:aqua_recover/features/editor/widgets/editor_preview_stage.dart';
import 'package:aqua_recover/features/editor/widgets/editor_tool_rail.dart';
import 'package:aqua_recover/features/editor/widgets/exported_photo_preview.dart';
import 'package:aqua_recover/features/editor/widgets/gpu_preview_filter.dart';
import 'package:aqua_recover/features/editor/widgets/image_transform_preview.dart';
import 'package:aqua_recover/features/editor/widgets/preset_browser.dart';
import 'package:aqua_recover/features/editor/widgets/precision_wheel.dart';
import 'package:aqua_recover/features/editor/widgets/queue_overview_sheet.dart';
import 'package:aqua_recover/features/editor/widgets/restored_image_preview.dart';
import 'package:aqua_recover/features/editor/widgets/video_frame_preview_tile.dart';
import 'package:aqua_recover/features/editor/widgets/video_preview_tile.dart';
import 'package:aqua_recover/features/library/export_library_page.dart';
import 'package:aqua_recover/l10n/app_localizations_en.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  final localReferencePairIndices = _referencePairIndices();

  test('red channel is recovered for blue-green cast images', () {
    final source = img.Image(width: 12, height: 12, numChannels: 4);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgba(x, y, 24, 145, 188, 255);
      }
    }

    final output = const UnderwaterProcessor().restoreImage(
      source,
      const RestorationSettings(),
    );
    final before = source.getPixel(4, 4);
    final after = output.getPixel(4, 4);

    expect(after.r, greaterThan(before.r));
    expect(after.a, before.a);
  });

  test('auto recovery avoids red wash on open-water color casts', () {
    final source = img.Image(width: 12, height: 12, numChannels: 4);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgba(x, y, 20, 128, 188, 255);
      }
    }

    final output = const UnderwaterProcessor().restoreImage(
      source,
      RestorationPreset.auto.settings,
    );
    final before = source.getPixel(4, 4);
    final after = output.getPixel(4, 4);

    expect(after.r, greaterThan(before.r));
    expect(after.r, lessThan(after.b));
    expect(after.r, lessThan(after.g * 1.15));
  });

  test('media edit values copy only to requested queue targets', () {
    const source = MediaEditState(
      settings: RestorationSettings(contrast: 1.31, saturation: 1.22),
      transform: ImageTransformSettings(
        aspectRatio: CropAspectRatio.square,
        quarterTurns: 1,
      ),
      lutProfile: LutProfile.coralWarm,
    );
    const originalTarget = MediaEditState();
    const untouched = MediaEditState(
      settings: RestorationSettings(contrast: .91),
    );
    final original = <String, MediaEditState>{
      'source': source,
      'target': originalTarget,
      'untouched': untouched,
    };

    final copied = copyMediaEditStateToTargets(
      states: original,
      sourceId: 'source',
      targetIds: const ['target'],
    );

    expect(copied['target']!.settings.contrast, 1.31);
    expect(copied['target']!.transform.aspectRatio, CropAspectRatio.square);
    expect(copied['target']!.transform.normalizedQuarterTurns, 1);
    expect(copied['target']!.lutProfile.kind, LutKind.coralWarm);
    expect(copied['untouched']!.settings.contrast, .91);
    expect(original['target']!.settings.contrast, 1.02);
  });

  test('None preset leaves pixels unchanged', () {
    final source = img.Image(width: 4, height: 4, numChannels: 4);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgba(x, y, 18 + x, 120 + y, 210 - x, 255);
      }
    }

    final output = const UnderwaterProcessor().restoreImage(
      source,
      RestorationPreset.none.settings,
    );
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        final before = source.getPixel(x, y);
        final after = output.getPixel(x, y);
        expect(
          (after.r, after.g, after.b, after.a),
          (before.r, before.g, before.b, before.a),
        );
      }
    }
  });

  test('image crop settings produce normalized crops and pixel transforms', () {
    const square = ImageTransformSettings(aspectRatio: CropAspectRatio.square);
    final rect = square.normalizedCropRect(2);
    expect(rect.left, closeTo(.25, .0001));
    expect(rect.top, 0);
    expect(rect.width, closeTo(.5, .0001));
    expect(rect.height, 1);

    final source = img.Image(width: 8, height: 4, numChannels: 4);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgba(x, y, x * 20, y * 30, 0, 255);
      }
    }
    final cropped = const ImageTransformService().apply(source, square);
    expect(cropped.width, 4);
    expect(cropped.height, 4);
    expect(cropped.getPixel(0, 0).r, source.getPixel(2, 0).r);

    final rotated = const ImageTransformService().apply(
      source,
      const ImageTransformSettings(quarterTurns: 1),
    );
    expect(rotated.width, 4);
    expect(rotated.height, 8);
  });

  test('freeform crop and straightening preserve a filled output', () {
    const settings = ImageTransformSettings(
      aspectRatio: CropAspectRatio.freeform,
      customAspectRatio: 1.5,
      straightenDegrees: 18,
    );
    expect(settings.outputAspectRatio(2), 1.5);
    expect(settings.straightenCoverageScale(2), greaterThan(1.35));

    final source = img.Image(width: 180, height: 100, numChannels: 4)
      ..clear(img.ColorRgba8(20, 120, 180, 255));
    final output = const ImageTransformService().apply(source, settings);
    expect(output.width / output.height, closeTo(1.5, .03));
    for (final point in [
      (0, 0),
      (output.width - 1, 0),
      (0, output.height - 1),
      (output.width - 1, output.height - 1),
    ]) {
      expect(output.getPixel(point.$1, point.$2).a, greaterThan(0));
    }
    for (var x = 0; x < output.width; x++) {
      expect(output.getPixel(x, 0).a, greaterThan(0));
      expect(output.getPixel(x, output.height - 1).a, greaterThan(0));
    }
    for (var y = 0; y < output.height; y++) {
      expect(output.getPixel(0, y).a, greaterThan(0));
      expect(output.getPixel(output.width - 1, y).a, greaterThan(0));
    }

    final restored = ImageTransformSettings.fromJson(settings.toJson());
    expect(restored.aspectRatio, CropAspectRatio.freeform);
    expect(restored.customAspectRatio, 1.5);
    expect(restored.straightenDegrees, 18);
  });

  test('normalized crop rectangles round-trip through crop settings', () {
    const settings = ImageTransformSettings(
      aspectRatio: CropAspectRatio.freeform,
    );
    const requested = NormalizedCropRect(
      left: .1,
      top: .2,
      width: .6,
      height: .6,
    );

    final updated = settings.withNormalizedCropRect(requested, 4 / 3);
    final resolved = updated.normalizedCropRect(4 / 3);

    expect(updated.customAspectRatio, closeTo(4 / 3, .0001));
    expect(updated.zoom, closeTo(5 / 3, .0001));
    expect(resolved.left, closeTo(requested.left, .0001));
    expect(resolved.top, closeTo(requested.top, .0001));
    expect(resolved.width, closeTo(requested.width, .0001));
    expect(resolved.height, closeTo(requested.height, .0001));
  });

  test('freeform crop keeps narrow user-defined rectangles', () {
    const settings = ImageTransformSettings(
      aspectRatio: CropAspectRatio.freeform,
    );
    const requested = NormalizedCropRect(
      left: 0,
      top: .45,
      width: 1,
      height: .1,
    );

    final updated = settings.withNormalizedCropRect(requested, 4 / 3);
    final resolved = updated.normalizedCropRect(4 / 3);

    expect(updated.customAspectRatio, closeTo(40 / 3, .001));
    expect(resolved.left, closeTo(requested.left, .0001));
    expect(resolved.top, closeTo(requested.top, .0001));
    expect(resolved.width, closeTo(requested.width, .0001));
    expect(resolved.height, closeTo(requested.height, .0001));
  });

  test('straightened offset crop exports a filled frame', () {
    final source = img.Image(width: 240, height: 160, numChannels: 4)
      ..clear(img.ColorRgba8(25, 115, 190, 255));
    const settings = ImageTransformSettings(
      aspectRatio: CropAspectRatio.square,
      zoom: 2.4,
      offsetX: .8,
      offsetY: -.7,
      quarterTurns: 1,
      straightenDegrees: 21,
      flipHorizontal: true,
    );

    final output = const ImageTransformService().apply(source, settings);

    expect(output.width / output.height, closeTo(1, .03));
    for (final point in [
      (0, 0),
      (output.width - 1, 0),
      (0, output.height - 1),
      (output.width - 1, output.height - 1),
    ]) {
      expect(output.getPixel(point.$1, point.$2).a, greaterThan(0));
    }
  });

  test('pixel export honors crop offsets across the oriented source', () {
    final source = img.Image(width: 12, height: 6, numChannels: 4);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgba(x, y, x * 10, y * 20, 0, 255);
      }
    }
    const settings = ImageTransformSettings(
      aspectRatio: CropAspectRatio.square,
      zoom: 2,
      offsetX: -1,
      offsetY: 1,
    );

    final output = const ImageTransformService().apply(source, settings);

    expect(output.width, 3);
    expect(output.height, 3);
    expect(output.getPixel(0, 0).r, source.getPixel(0, 3).r);
    expect(output.getPixel(0, 0).g, source.getPixel(0, 3).g);
  });

  test('preset strength preserves later manual offsets', () {
    final full = RestorationPreset.deep.settings;
    final manual = full.copyWith(contrast: full.contrast + .12);
    final half = manual.withPresetStrength(.5);
    final halfBase = RestorationPreset.deep.settingsAtStrength(.5);

    expect(half.preset, RestorationPreset.deep);
    expect(half.presetStrength, .5);
    expect(half.recovery, closeTo(full.recovery * .5, .0001));
    expect(half.contrast, closeTo(halfBase.contrast + .12, .0001));
  });

  test(
    'auto recovery moves reference pairs toward provided after images',
    () async {
      final processor = const UnderwaterProcessor();
      var relativeDeltaSum = 0.0;
      for (final i in localReferencePairIndices) {
        final before = img.decodeImage(
          await File('test/img/before$i.webp').readAsBytes(),
        );
        final target = img.decodeImage(
          await File('test/img/after$i.webp').readAsBytes(),
        );
        expect(before, isNotNull);
        expect(target, isNotNull);

        final resizedBefore = img.copyResize(
          before!,
          width: 240,
          interpolation: img.Interpolation.linear,
        );
        final resizedTarget = img.copyResize(
          target!,
          width: resizedBefore.width,
          height: resizedBefore.height,
          interpolation: img.Interpolation.linear,
        );
        final restored = processor.restoreImage(
          resizedBefore.clone(),
          RestorationPreset.auto.settings,
        );

        final beforeDelta = _meanAbsDelta(resizedBefore, resizedTarget);
        final restoredDelta = _meanAbsDelta(restored, resizedTarget);
        relativeDeltaSum += restoredDelta / beforeDelta;
        expect(
          restoredDelta,
          lessThan(beforeDelta * 0.65),
          reason: 'reference pair $i should move closer to the target after',
        );
      }
      expect(
        relativeDeltaSum / localReferencePairIndices.length,
        lessThan(0.38),
        reason: 'auto recovery should stay close across the complete set',
      );
    },
    skip: localReferencePairIndices.isEmpty
        ? 'Private local reference images are not installed.'
        : false,
  );

  test('video auto filter uses conservative red lift', () {
    final filter = RestorationPreset.auto.settings.ffmpegFilter;

    expect(filter, contains('colorbalance=rs=0.0496'));
    expect(filter, contains('bs=-0.0180'));
  });

  test('HEIC photos use platform decoding', () {
    expect(
      MediaClassifier.requiresPlatformImageDecode('/tmp/dive.HEIC'),
      isTrue,
    );
    expect(
      MediaClassifier.requiresPlatformImageDecode('/tmp/dive.jpg'),
      isFalse,
    );
  });

  test('iPad imports use the in-app PhotoKit browser', () {
    expect(
      PhotoLibraryService.useSystemPicker(isIOS: true, isIPad: false),
      isTrue,
    );
    expect(
      PhotoLibraryService.useSystemPicker(isIOS: true, isIPad: true),
      isFalse,
    );
    expect(
      PhotoLibraryService.useSystemPicker(isIOS: false, isIPad: false),
      isFalse,
    );
  });

  test('Photos assets resolve concurrently with a bounded limit', () async {
    var active = 0;
    var peak = 0;
    final resolved = await mapWithConcurrencyLimit<int, int>(
      [1, 2, 3, 4, 5, 6, 7],
      maxConcurrent: 3,
      operation: (value) async {
        active++;
        if (active > peak) peak = active;
        await Future<void>.delayed(const Duration(milliseconds: 2));
        active--;
        return value * 2;
      },
    );

    expect(resolved, [2, 4, 6, 8, 10, 12, 14]);
    expect(peak, 3);
  });

  test('raw video descriptor rejects unsafe dimensions', () {
    expect(
      () => const RawVideoDescriptor(
        width: 20000,
        height: 20000,
        frameRate: 30,
        pixelFormat: 'yuv420p',
      ).validateForProcessing(),
      throwsFormatException,
    );
  });

  test('raw video descriptor rejects unsupported pixel format', () {
    expect(
      () => const RawVideoDescriptor(
        width: 1920,
        height: 1080,
        frameRate: 30,
        pixelFormat: 'evil;rm -rf',
      ).validateForProcessing(),
      throwsFormatException,
    );
  });

  test('video backends cover iOS, macOS, Android, and Windows with ffmpeg', () {
    for (final os in ['ios', 'macos']) {
      expect(
        VideoRestorationService.isBackendSupportedForOperatingSystem(os),
        isTrue,
      );
      expect(
        VideoRestorationService.isBackendAvailableForOperatingSystem(os),
        isTrue,
      );
    }
    expect(
      VideoRestorationService.backendFor('android'),
      VideoBackend.androidMedia3,
    );
    expect(VideoRestorationService.backendFor('windows'), VideoBackend.none);
    expect(
      VideoRestorationService.backendFor('windows', ffmpegAvailable: true),
      VideoBackend.ffmpegLut,
    );
    expect(VideoRestorationService.backendFor('linux'), VideoBackend.none);
    expect(
      VideoRestorationService.outputFormatFor(
        VideoBackend.androidMedia3,
        VideoOutputFormat.mov,
      ),
      VideoOutputFormat.mp4,
    );
    expect(
      VideoRestorationService.backendUnavailableReason,
      isNot(contains('/Users/')),
    );
  });

  test(
    'image restoration service restores bytes on a background path',
    () async {
      final source = img.Image(width: 8, height: 8, numChannels: 4);
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          source.setPixelRgba(x, y, 20, 128, 188, 255);
        }
      }

      final restoredBytes = await const ImageRestorationService().restoreBytes(
        Uint8List.fromList(img.encodeJpg(source, quality: 95)),
        RestorationPreset.auto.settings,
      );
      final restored = img.decodeImage(restoredBytes);

      expect(restored, isNotNull);
      expect(restored!.width, source.width);
      expect(restored.height, source.height);
      expect(restored.getPixel(4, 4).r, greaterThan(source.getPixel(4, 4).r));
    },
  );

  test(
    'export preset quality does not change the color restoration preset',
    () {
      final settings = RestorationPreset.deep.settings.copyWith(
        jpegQuality: ExportPreset.social.jpegQuality,
      );

      expect(settings.preset, RestorationPreset.deep);
      expect(settings.jpegQuality, ExportPreset.social.jpegQuality);
    },
  );

  test('export options preserve independent local and Photos destinations', () {
    const localOnly = ExportOptions();
    final photosOnly = localOnly.copyWith(
      keepLocalCopy: false,
      saveToPhotoLibrary: true,
    );

    expect(localOnly.keepLocalCopy, isTrue);
    expect(localOnly.saveToPhotoLibrary, isFalse);
    expect(photosOnly.keepLocalCopy, isFalse);
    expect(photosOnly.saveToPhotoLibrary, isTrue);
    expect(photosOnly.toJson()['keepLocalCopy'], isFalse);
    expect(photosOnly.toJson()['saveToPhotoLibrary'], isTrue);
    final normalizedPhotosOnly = localOnly.withKeepLocalCopy(false);
    expect(normalizedPhotosOnly.keepLocalCopy, isFalse);
    expect(normalizedPhotosOnly.saveToPhotoLibrary, isTrue);
    final normalizedLocalOnly = photosOnly.withPhotoLibrary(false);
    expect(normalizedLocalOnly.keepLocalCopy, isTrue);
    expect(normalizedLocalOnly.saveToPhotoLibrary, isFalse);
    final filesOnly = localOnly.withFiles(true).withKeepLocalCopy(false);
    expect(filesOnly.keepLocalCopy, isFalse);
    expect(filesOnly.saveToPhotoLibrary, isFalse);
    expect(filesOnly.saveToFiles, isTrue);
    expect(filesOnly.toJson()['saveToFiles'], isTrue);
    expect(filesOnly.withFiles(false).keepLocalCopy, isTrue);
    expect(localOnly.videoFormat, VideoOutputFormat.mp4);
    expect(localOnly.toJson()['videoFormat'], 'mp4');
    expect(
      localOnly.copyWith(videoFormat: VideoOutputFormat.mov).videoFormat,
      VideoOutputFormat.mov,
    );
  });

  test('export formats expose the correct file extensions', () {
    expect(ImageOutputFormat.jpeg.extension, 'jpg');
    expect(ImageOutputFormat.png.extension, 'png');
    expect(VideoOutputFormat.mp4.extension, 'mp4');
    expect(VideoOutputFormat.mov.extension, 'mov');
    expect(ExportPreset.proEdit.options.videoFormat, VideoOutputFormat.mov);
  });

  test('individual batch export is available for ready or failed items', () {
    expect(JobStatus.pending.canStartIndividualExport, isTrue);
    expect(JobStatus.failed.canStartIndividualExport, isTrue);
    expect(JobStatus.complete.canStartIndividualExport, isFalse);
    expect(JobStatus.processing.canStartIndividualExport, isFalse);
  });

  test('folder export copies files and avoids overwriting names', () async {
    final directory = await Directory.systemTemp.createTemp(
      'aquarecover_folder_export_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final sourceDirectory = Directory('${directory.path}/source')..createSync();
    final destinationDirectory = Directory('${directory.path}/destination')
      ..createSync();
    final source = File('${sourceDirectory.path}/reef.jpg')
      ..writeAsBytesSync([1, 2, 3, 4]);
    const service = FolderExportService();

    final first = await service.copyToDirectory(
      sourcePath: source.path,
      directoryPath: destinationDirectory.path,
    );
    final second = await service.copyToDirectory(
      sourcePath: source.path,
      directoryPath: destinationDirectory.path,
    );

    expect(File(first).readAsBytesSync(), [1, 2, 3, 4]);
    expect(File(second).readAsBytesSync(), [1, 2, 3, 4]);
    expect(first, isNot(second));
    expect(second, endsWith('reef_2.jpg'));
  });

  test(
    'image restoration service applies crop settings before encoding',
    () async {
      final source = img.Image(width: 8, height: 4, numChannels: 4);
      source.clear(img.ColorRgba8(20, 120, 180, 255));
      final bytes = await const ImageRestorationService().restoreBytes(
        Uint8List.fromList(img.encodePng(source)),
        RestorationPreset.none.settings,
        exportOptions: const ExportOptions(imageFormat: ImageOutputFormat.png),
        transform: const ImageTransformSettings(
          aspectRatio: CropAspectRatio.square,
        ),
      );
      final transformed = img.decodePng(bytes);

      expect(transformed, isNotNull);
      expect(transformed!.width, 4);
      expect(transformed.height, 4);
    },
  );

  test('media inspection reads local image metadata', () async {
    final dir = await Directory.systemTemp.createTemp('aqua_recover_test_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/reef.jpg');
    final image = img.Image(width: 5, height: 3, numChannels: 4);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        image.setPixelRgba(x, y, 20, 140, 190, 255);
      }
    }
    await file.writeAsBytes(img.encodeJpg(image));

    final metadata = await const MediaInspectionService().inspect(file.path);

    expect(metadata.fileName, 'reef.jpg');
    expect(metadata.kind.label, 'Photo');
    expect(metadata.width, 5);
    expect(metadata.height, 3);
    expect(metadata.fileSizeBytes, greaterThan(0));
  });

  test('media inspection reports the displayed EXIF orientation', () async {
    final dir = await Directory.systemTemp.createTemp('aqua_recover_exif_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/portrait.jpg');
    final image = img.Image(width: 8, height: 4, numChannels: 4)
      ..exif.imageIfd.orientation = 6;
    await file.writeAsBytes(img.encodeJpg(image));

    final metadata = await const MediaInspectionService().inspect(file.path);

    expect(metadata.width, 4);
    expect(metadata.height, 8);
  });

  test(
    'media inspection reports unsupported and missing files cleanly',
    () async {
      final dir = await Directory.systemTemp.createTemp('aqua_recover_test_');
      addTearDown(() => dir.delete(recursive: true));
      final unsupported = File('${dir.path}/notes.txt');
      await unsupported.writeAsString('not media');

      expect(
        () => const MediaInspectionService().inspect(unsupported.path),
        throwsA(isA<UnsupportedError>()),
      );
      expect(
        () => const MediaInspectionService().inspect('${dir.path}/missing.jpg'),
        throwsA(isA<FileSystemException>()),
      );
    },
  );

  test(
    'workflow state gates edit and export steps until media is selected',
    () {
      const empty = EditorWorkflowState(
        step: EditorWorkflowStep.import,
        hasSelection: false,
      );
      expect(empty.canEnter(EditorWorkflowStep.import), isTrue);
      expect(empty.canEnter(EditorWorkflowStep.edit), isFalse);
      expect(empty.canEnter(EditorWorkflowStep.export), isFalse);
      expect(empty.canGoForward, isFalse);

      const selected = EditorWorkflowState(
        step: EditorWorkflowStep.edit,
        hasSelection: true,
      );
      expect(selected.canEnter(EditorWorkflowStep.export), isTrue);
      expect(selected.canGoBack, isTrue);
      expect(selected.canGoForward, isTrue);
      expect(selected.next, EditorWorkflowStep.export);

      const busy = EditorWorkflowState(
        step: EditorWorkflowStep.edit,
        hasSelection: true,
        busy: true,
      );
      expect(busy.canEnter(EditorWorkflowStep.import), isFalse);
      expect(busy.canEnter(EditorWorkflowStep.edit), isTrue);
    },
  );

  test('queue removal keeps the nearest remaining item selected', () {
    const jobs = [
      MediaJob(id: 'one', inputPath: '/one.jpg', kind: MediaKind.photo),
      MediaJob(id: 'two', inputPath: '/two.jpg', kind: MediaKind.photo),
      MediaJob(id: 'three', inputPath: '/three.jpg', kind: MediaKind.photo),
    ];

    final afterSelectedExport = removeMediaJobFromQueue(
      jobs: jobs,
      selectedIndex: 1,
      id: 'two',
    );
    expect(afterSelectedExport.jobs.map((job) => job.id), ['one', 'three']);
    expect(afterSelectedExport.selectedIndex, 1);

    final afterFinalExport = removeMediaJobFromQueue(
      jobs: [afterSelectedExport.jobs.last],
      selectedIndex: 0,
      id: 'three',
    );
    expect(afterFinalExport.jobs, isEmpty);
    expect(afterFinalExport.selectedIndex, 0);
  });

  test(
    'export review helpers format media details and video frame positions',
    () {
      expect(MediaMetadata.formatBytes(1536), '1.50 KB');
      expect(
        MediaMetadata.formatDuration(const Duration(minutes: 2, seconds: 4)),
        '2:04',
      );
      expect(
        VideoFramePreviewTile.representativePositionFor(
          const Duration(seconds: 1),
        ),
        Duration.zero,
      );
      expect(
        VideoFramePreviewTile.representativePositionFor(
          const Duration(seconds: 8),
        ),
        const Duration(seconds: 2),
      );
      expect(
        VideoFramePreviewTile.representativePositionFor(
          const Duration(seconds: 20),
        ),
        const Duration(seconds: 3),
      );
      expect(
        VideoFramePreviewTile.clampPosition(
          const Duration(seconds: 10),
          const Duration(seconds: 4),
        ),
        const Duration(milliseconds: 3950),
      );
    },
  );

  test('editor tool groups expose expected controls and media visibility', () {
    final english = AppLocalizationsEn();
    expect(EditorToolGroup.effects.labelIn(english), 'LUT');
    expect(
      activeEditorToolGroupsFor(MediaKind.photo),
      isNot(contains(EditorToolGroup.video)),
    );
    expect(activeEditorToolGroupsFor(MediaKind.photo), [
      EditorToolGroup.presets,
      EditorToolGroup.light,
      EditorToolGroup.crop,
      EditorToolGroup.effects,
    ]);
    expect(
      activeEditorToolGroupsFor(MediaKind.video),
      isNot(contains(EditorToolGroup.crop)),
    );
    expect(
      activeEditorToolGroupsFor(MediaKind.video),
      contains(EditorToolGroup.video),
    );

    final colorIds = EditorToolGroup.color.adjustments
        .map((control) => control.id)
        .toList();
    expect(
      colorIds,
      containsAll([
        'red_recovery',
        'auto_white_balance',
        'saturation',
        'vibrance',
        'hue',
        'temperature',
        'tint',
      ]),
    );

    final redRecovery = EditorToolGroup.color.adjustments.firstWhere(
      (control) => control.id == 'red_recovery',
    );
    final updated = redRecovery.apply(RestorationPreset.auto.settings, 1.8);
    expect(updated.preset, RestorationPreset.auto);
    expect(updated.redRecovery, 1.8);

    expect(allImageAdjustmentControls, hasLength(21));
    expect(
      allImageAdjustmentControls.map((control) => control.id).toSet(),
      hasLength(21),
    );
    final waterCorrection = allImageAdjustmentControls.firstWhere(
      (control) => control.id == 'recovery',
    );
    expect(waterCorrection.label(english), 'Water correction');
    expect(waterCorrection.max, 1.5);
    expect(waterCorrection.help!(english), contains('does not scale exposure'));
    expect(
      allImageAdjustmentControls.every(
        (control) => control.help?.call(english).isNotEmpty ?? false,
      ),
      isTrue,
    );
  });

  test('editor presets and compare mode use existing app state values', () {
    expect(editorPresetChoices, contains(RestorationPreset.auto));
    expect(editorPresetChoices.first, RestorationPreset.none);
    expect(editorPresetChoices, contains(RestorationPreset.deep));
    expect(
      RestorationPreset.deep.settings.redRecovery,
      greaterThan(RestorationPreset.auto.settings.redRecovery),
    );

    expect(EditorCompareMode.edited.toggled, EditorCompareMode.split);
    expect(EditorCompareMode.original.toggled, EditorCompareMode.split);
    expect(EditorCompareMode.split.toggled, EditorCompareMode.edited);
  });

  test('gpu preview matrix responds to color and hue settings', () {
    expect(GpuPreviewFilter.matrixFor(RestorationPreset.none.settings), const [
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ]);
    final base = GpuPreviewFilter.matrixFor(RestorationPreset.auto.settings);
    final tuned = GpuPreviewFilter.matrixFor(
      RestorationPreset.auto.settings.copyWith(saturation: 1.8, hue: .12),
    );

    expect(base, hasLength(20));
    expect(tuned, hasLength(20));
    expect(tuned, isNot(equals(base)));
    expect(tuned[1].abs() + tuned[2].abs(), greaterThan(0));
  });

  test('photo preview renderer follows preview processor output', () async {
    final dir = await Directory.systemTemp.createTemp('aqua_preview_test_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/blue_water.jpg');
    final image = img.Image(width: 12, height: 12, numChannels: 4);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        image.setPixelRgba(x, y, 24, 145, 188, 255);
      }
    }
    await file.writeAsBytes(img.encodeJpg(image, quality: 96));
    final settings = RestorationPreset.deep.settings.copyWith(
      recovery: 1.5,
      redRecovery: 2.5,
      autoWhiteBalance: 1,
      contrastStretch: 1,
      saturation: 2.4,
      vibrance: .8,
    );

    final source = img.decodeImage(await file.readAsBytes())!;
    final exact = const UnderwaterProcessor().restoreImage(
      source,
      settings,
      quality: RestorationRenderQuality.preview,
    );
    final previewBytes = await RestoredImagePreview.renderPreviewBytesForTest(
      path: file.path,
      settings: settings,
      maxDimension: 64,
    );
    final preview = img.decodeImage(previewBytes)!;
    final expected = exact.getPixel(4, 4);
    final rendered = preview.getPixel(4, 4);

    expect(rendered.r, closeTo(expected.r, 12));
    expect(rendered.g, closeTo(expected.g, 12));
    expect(rendered.b, closeTo(expected.b, 12));
  });

  testWidgets('editor page renders a controlled import state without media', (
    tester,
  ) async {
    await tester.pumpWidget(const CupertinoApp(home: EditorPage()));

    expect(find.text('No media selected'), findsNothing);
    expect(find.text('Import Files'), findsOneWidget);
    expect(find.text('Restore underwater color'), findsOneWidget);
    expect(find.text('AquaRecover'), findsOneWidget);
    expect(find.byKey(const Key('start_brand_icon')), findsOneWidget);
    expect(find.byType(CupertinoSliverNavigationBar), findsNothing);
    expect(find.text('Import. Edit. Export.'), findsNothing);
    expect(find.text('Edit selected'), findsNothing);
  });

  testWidgets('about dialog opens the in-app license list', (tester) async {
    await tester.pumpWidget(const CupertinoApp(home: EditorPage()));

    await tester.tap(find.byKey(const Key('start_about')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Version $aquaRecoverVersion'), findsOneWidget);

    await tester.tap(find.text('Licenses'));
    await tester.pumpAndSettle();
    expect(find.byType(AppLicensePage), findsOneWidget);
    expect(find.text('Open-source licenses'), findsOneWidget);
  });

  testWidgets('queue overview locks item changes while export is active', (
    tester,
  ) async {
    final removed = <String>[];
    final jobs = [
      const MediaJob(
        id: 'active',
        inputPath: '/tmp/active.jpg',
        kind: MediaKind.photo,
        displayName: 'Active.jpg',
        status: JobStatus.processing,
      ),
      const MediaJob(
        id: 'pending',
        inputPath: '/tmp/pending.jpg',
        kind: MediaKind.photo,
        displayName: 'Pending.jpg',
      ),
    ];

    await tester.pumpWidget(
      CupertinoApp(
        home: QueueOverviewSheet(
          jobs: jobs,
          selectedJobId: 'active',
          busy: true,
          onSelected: (_) {},
          onRemove: (id) {
            removed.add(id);
            return true;
          },
        ),
      ),
    );

    expect(find.byKey(const Key('queue_overview_list')), findsOneWidget);
    expect(find.text('2 items in the queue'), findsOneWidget);
    expect(
      tester
          .widget<CupertinoButton>(find.byKey(const Key('queue_remove_active')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<CupertinoButton>(
            find.byKey(const Key('queue_remove_pending')),
          )
          .onPressed,
      isNull,
    );

    expect(removed, isEmpty);
    expect(find.text('Pending.jpg'), findsOneWidget);
    expect(find.text('2 items in the queue'), findsOneWidget);
  });

  testWidgets('batch edit picker applies to selected targets', (tester) async {
    Set<String>? appliedIds;
    const source = MediaJob(
      id: 'source',
      inputPath: '/tmp/source.jpg',
      kind: MediaKind.photo,
      displayName: 'Source.jpg',
    );
    const targets = [
      MediaJob(
        id: 'one',
        inputPath: '/tmp/one.jpg',
        kind: MediaKind.photo,
        displayName: 'One.jpg',
      ),
      MediaJob(
        id: 'two',
        inputPath: '/tmp/two.jpg',
        kind: MediaKind.photo,
        displayName: 'Two.jpg',
      ),
    ];

    await tester.pumpWidget(
      CupertinoApp(
        home: BatchEditCopySheet(
          source: source,
          targets: targets,
          onApplySelected: (ids) async {
            appliedIds = ids;
            return false;
          },
          onApplyAll: () async => false,
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('batch_edit_target_two')));
    await tester.pump();
    expect(find.text('Apply to 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('batch_edit_apply_selected')));
    await tester.pump();
    expect(appliedIds, {'two'});
  });

  testWidgets('start queue opens the selected photo in the editor', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_start_queue_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/queue-photo.jpg');
    file.writeAsBytesSync(
      img.encodeJpg(img.Image(width: 16, height: 12), quality: 90),
    );

    await tester.pumpWidget(
      CupertinoApp(
        home: EditorPage(
          initialPaths: [file.path],
          libraryOnStart: true,
          inspectionService: const _FakeMediaInspectionService(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('start_selected_media')), findsNothing);
    expect(find.byKey(const Key('start_local_exports')), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Add or open media')).dy,
      lessThan(tester.getTopLeft(find.text('Queue')).dy),
    );
    final queueItem = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'start_queue_item_',
          ),
    );
    expect(queueItem, findsOneWidget);

    // Font metrics differ between hosts; on macOS the item sits just below
    // the 800 × 600 test window.
    await tester.ensureVisible(queueItem);
    await tester.pump();
    await tester.tap(queueItem);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const Key('editor_review_export')), findsOneWidget);
  });

  testWidgets('interactive Photos import always opens the editor', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_photo_picker_route_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/picked-photo.jpg');
    file.writeAsBytesSync(
      img.encodeJpg(img.Image(width: 16, height: 12), quality: 90),
    );

    await tester.pumpWidget(
      CupertinoApp(
        home: EditorPage(
          reviewExportOnStart: true,
          inspectionService: const _FakeMediaInspectionService(),
          photoMediaPicker: () async => [file.path],
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('start_choose_photos')));
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }

    expect(find.byKey(const Key('editor_review_export')), findsOneWidget);
    expect(find.byKey(const Key('export_commit')), findsNothing);
  });

  testWidgets('export ignores a repeated tap while the first export runs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_export_lock_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final input = File('${directory.path}/input.jpg');
    input.writeAsBytesSync(
      img.encodeJpg(img.Image(width: 16, height: 12), quality: 90),
    );
    final imageService = _BlockingImageRestorationService();

    await tester.pumpWidget(
      CupertinoApp(
        home: EditorPage(
          initialPaths: [input.path],
          reviewExportOnStart: true,
          inspectionService: const _FakeMediaInspectionService(),
          imageService: imageService,
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }

    final exportButton = find.byKey(const Key('export_commit'));
    expect(exportButton, findsOneWidget);
    await tester.tap(exportButton);
    await tester.tap(exportButton);
    await tester.pump();

    expect(imageService.calls, 1);
    expect(tester.widget<CupertinoButton>(exportButton).onPressed, isNull);
  });

  testWidgets('copy to all requires confirmation and keeps per-photo edits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_copy_edits_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final first = File('${directory.path}/first.jpg');
    final second = File('${directory.path}/second.jpg');
    final bytes = img.encodeJpg(img.Image(width: 16, height: 12), quality: 90);
    first.writeAsBytesSync(bytes);
    second.writeAsBytesSync(bytes);

    await tester.pumpWidget(
      CupertinoApp(
        home: EditorPage(
          initialPaths: [first.path, second.path],
          inspectionService: const _FakeMediaInspectionService(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }

    await tester.drag(
      find.byKey(const Key('preset_list')),
      const Offset(-220, 0),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('preset_deep')));
    await tester.pump();
    expect(find.text('Deep dive - Photo'), findsOneWidget);

    await tester.tap(find.byKey(const Key('editor_next_item')));
    await tester.pump();
    expect(find.text('Auto - Photo'), findsOneWidget);
    await tester.tap(find.byKey(const Key('editor_previous_item')));
    await tester.pump();
    expect(find.text('Deep dive - Photo'), findsOneWidget);

    await tester.tap(find.byKey(const Key('editor_copy_edits')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Copy edits'), findsOneWidget);

    await tester.tap(find.byKey(const Key('batch_edit_apply_all')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.text(
        'This photo’s edits will be applied to all other photos in the queue.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('confirm_apply_edits_to_all')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('editor_next_item')));
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Deep dive - Photo'), findsOneWidget);
  });

  testWidgets('completed export shows only the saved photo', (tester) async {
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_export_preview_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final exported = File('${directory.path}/exported.png');
    exported.writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 30)));

    await tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 380,
            child: ExportedPhotoPreview(
              path: exported.path,
              aspectRatio: 4 / 3,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final preview = find.byKey(const Key('exported_photo_preview'));
    expect(tester.getSize(preview).width, 360);
    expect(find.byKey(const Key('exported_photo_image')), findsOneWidget);
    expect(find.byType(CupertinoSlider), findsNothing);
    expect(find.text('Before / after'), findsNothing);
  });

  testWidgets('PNG export hides the JPEG quality control', (tester) async {
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_png_export_options_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/reef.jpg');
    file.writeAsBytesSync(
      img.encodeJpg(img.Image(width: 16, height: 12), quality: 90),
    );

    await tester.pumpWidget(
      CupertinoApp(
        home: EditorPage(
          initialPaths: [file.path],
          reviewExportOnStart: true,
          inspectionService: const _FakeMediaInspectionService(),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }

    expect(find.byKey(const Key('image_output_format')), findsOneWidget);
    expect(find.byKey(const Key('jpeg_quality')), findsOneWidget);
    final formatControl = tester
        .widget<CupertinoSlidingSegmentedControl<ImageOutputFormat>>(
          find.byKey(const Key('image_output_format')),
        );
    formatControl.onValueChanged(ImageOutputFormat.png);
    await tester.pump();

    expect(find.byKey(const Key('jpeg_quality')), findsNothing);
  });

  testWidgets('video export shows containers instead of image controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_video_export_options_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/reef.mp4')..writeAsBytesSync([0]);

    await tester.pumpWidget(
      CupertinoApp(
        home: EditorPage(
          initialPaths: [file.path],
          reviewExportOnStart: true,
          inspectionService: const _FakeVideoInspectionService(),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }

    expect(find.byKey(const Key('video_output_format')), findsOneWidget);
    expect(find.byKey(const Key('image_output_format')), findsNothing);
    expect(find.byKey(const Key('jpeg_quality')), findsNothing);
    expect(find.text('Keep video audio'), findsOneWidget);
  });

  testWidgets('local export library opens and deletes an export', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_library_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/reef_aqua.png');
    file.writeAsBytesSync(img.encodePng(img.Image(width: 8, height: 8)));
    final item = LocalExportItem(
      path: file.path,
      kind: MediaKind.photo,
      sizeBytes: file.lengthSync(),
      modified: DateTime(2026, 8, 5),
    );
    final service = _FakeExportLibraryService([item]);

    await tester.pumpWidget(
      CupertinoApp(home: ExportLibraryPage(service: service)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Local Exports'), findsOneWidget);
    expect(find.text('reef_aqua.png'), findsOneWidget);

    await tester.tap(find.byKey(const Key('local_export_reef_aqua.png')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(ExportDetailPage), findsOneWidget);

    final deleteButton = find
        .byKey(const Key('delete_local_export'))
        .hitTestable();
    expect(deleteButton, findsOneWidget);
    await tester.tap(deleteButton);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(service.deleted, [item]);
    expect(find.text('No local exports yet.'), findsOneWidget);
  });

  testWidgets('local video export opens an embedded player', (tester) async {
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_video_library_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/reef_aqua.mp4')..writeAsBytesSync([0]);
    final item = LocalExportItem(
      path: file.path,
      kind: MediaKind.video,
      sizeBytes: file.lengthSync(),
      modified: DateTime(2026, 8, 10),
    );

    await tester.pumpWidget(CupertinoApp(home: ExportDetailPage(item: item)));
    await tester.pump();

    expect(find.byKey(const Key('local_export_video_player')), findsOneWidget);
    expect(find.byType(VideoPreviewTile), findsOneWidget);
  });

  testWidgets('local export library batch selects and deletes all exports', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'aquarecover_batch_library_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final items = <LocalExportItem>[];
    for (var index = 1; index <= 3; index++) {
      final file = File('${directory.path}/export_$index.png');
      file.writeAsBytesSync(img.encodePng(img.Image(width: 8, height: 8)));
      items.add(
        LocalExportItem(
          path: file.path,
          kind: MediaKind.photo,
          sizeBytes: file.lengthSync(),
          modified: DateTime(2026, 8, index),
        ),
      );
    }
    final service = _FakeExportLibraryService(items);

    await tester.pumpWidget(
      CupertinoApp(home: ExportLibraryPage(service: service)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byKey(const Key('local_export_selection_mode')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('local_export_export_1.png')));
    await tester.tap(find.byKey(const Key('local_export_export_2.png')));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.text('Delete 2'), findsOneWidget);

    await tester.tap(find.byKey(const Key('delete_selected_local_exports')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Delete'));
    await tester.pump(const Duration(milliseconds: 600));

    expect(service.deleted.length, 2);
    expect(find.text('export_3.png'), findsOneWidget);
    expect(find.text('Delete all'), findsOneWidget);

    await tester.tap(find.byKey(const Key('delete_all_local_exports')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Delete all local exports?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pump(const Duration(milliseconds: 600));

    expect(service.deleted.length, 3);
    expect(find.text('No local exports yet.'), findsOneWidget);
  });

  testWidgets('editor tool rail selects groups and bottom panel closes', (
    tester,
  ) async {
    var selected = EditorToolGroup.presets;
    var open = true;

    await tester.pumpWidget(
      CupertinoApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            return Column(
              children: [
                EditorToolRail(
                  groups: activeEditorToolGroupsFor(MediaKind.photo),
                  selectedGroup: selected,
                  panelOpen: open,
                  onSelected: (group) => setState(() {
                    selected = group;
                    open = true;
                  }),
                ),
                if (!open)
                  EditorCollapsedPanelButton(
                    group: selected,
                    onPressed: () => setState(() => open = true),
                  ),
                EditorBottomPanel(
                  group: selected,
                  open: open,
                  height: 180,
                  onClose: () => setState(() => open = false),
                  child: Text(
                    '${selected.labelIn(AppLocalizationsEn())} panel',
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );

    expect(find.text('Presets panel'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.rectangle_grid_2x2), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.slider_horizontal_3), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.crop_rotate), findsOneWidget);
    // Color and LUT tools never share a symbol.
    expect(find.byIcon(CupertinoIcons.sparkles), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.color_filter), findsNothing);

    await tester.tap(find.byKey(const Key('editor_tool_light')));
    await tester.pumpAndSettle();
    expect(find.text('Adjust panel'), findsOneWidget);

    await tester.tap(find.byKey(const Key('editor_tool_panel_close')));
    await tester.pumpAndSettle();
    expect(find.text('Adjust panel'), findsNothing);
    expect(find.byKey(const Key('editor_tool_panel_open')), findsOneWidget);
    expect(find.text('Open Adjust'), findsOneWidget);

    await tester.tap(find.byKey(const Key('editor_tool_panel_open')));
    await tester.pumpAndSettle();
    expect(find.text('Adjust panel'), findsOneWidget);
  });

  testWidgets(
    'adjustment browser shows the active value once and uses a full-width wheel',
    (tester) async {
      const width = 360.0;
      await tester.pumpWidget(
        CupertinoApp(
          home: Center(
            child: SizedBox(
              width: width,
              child: AdjustmentBrowser(
                controls: allImageAdjustmentControls,
                settings: RestorationPreset.auto.settings,
                presetSettings: RestorationPreset.auto.settings,
                selectedId: 'recovery',
                onSelected: (_) {},
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Water correction'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      final wheelWidth = tester.getSize(find.byType(PrecisionWheel)).width;
      expect(wheelWidth, width);
      final wheel = tester.widget<PrecisionWheel>(find.byType(PrecisionWheel));
      expect(wheel.showValue, isFalse);

      final hint = find.text('Tap a value to adjust it');
      final wheelLeft = tester.getRect(find.byType(PrecisionWheel)).left;
      expect(tester.getTopLeft(hint).dx, closeTo(wheelLeft, 1));
      final reset = tester.getSize(find.byKey(const Key('adjustment_reset')));
      expect(reset.height, greaterThanOrEqualTo(44));
      final valuesBottom = tester
          .getRect(find.byKey(const Key('all_adjustment_values')))
          .bottom;
      final wheelTop = tester.getRect(find.byType(PrecisionWheel)).top;
      expect(wheelTop - valuesBottom, greaterThanOrEqualTo(12));
    },
  );

  testWidgets('precision wheel moves through discrete adjustment values', (
    tester,
  ) async {
    var value = 50.0;
    await tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 320,
            child: StatefulBuilder(
              builder: (context, setState) => PrecisionWheel(
                value: value,
                min: 0,
                max: 100,
                divisions: 100,
                semanticLabel: 'Strength',
                valueFormatter: (current) => current.round().toString(),
                onChanged: (current) => setState(() => value = current),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byType(PrecisionWheel), const Offset(-90, 0));
    await tester.pumpAndSettle();

    expect(value, greaterThan(50));
    expect(find.text(value.round().toString()), findsOneWidget);
  });

  testWidgets('precision wheel emits selection haptics while turning', (
    tester,
  ) async {
    var value = 50.0;
    var hapticCount = 0;
    await tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 320,
            child: StatefulBuilder(
              builder: (context, setState) => PrecisionWheel(
                value: value,
                min: 0,
                max: 100,
                divisions: 100,
                valueFormatter: (current) => current.round().toString(),
                onChanged: (current) => setState(() => value = current),
                hapticFeedback: () => hapticCount++,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byType(PrecisionWheel), const Offset(-90, 0));
    await tester.pumpAndSettle();

    expect(hapticCount, greaterThan(0));
  });

  testWidgets(
    'tapping a bubble only selects it; Reset restores just that value',
    (tester) async {
      final preset = RestorationPreset.deep.settingsAtStrength(.5);
      var settings = preset.copyWith(contrast: 1.4, saturation: 1.5);
      var selectedId = 'recovery';
      await tester.pumpWidget(
        CupertinoApp(
          home: StatefulBuilder(
            builder: (context, setState) => AdjustmentBrowser(
              controls: allImageAdjustmentControls,
              settings: settings,
              presetSettings: preset,
              selectedId: selectedId,
              onSelected: (id) => setState(() => selectedId = id),
              onChanged: (value) => setState(() => settings = value),
            ),
          ),
        ),
      );

      CupertinoButton reset() => tester.widget<CupertinoButton>(
        find.byKey(const Key('adjustment_reset')),
      );
      // Water correction still has its preset value.
      expect(reset().onPressed, isNull);

      await tester.tap(find.byKey(const Key('adjustment_contrast')));
      await tester.pumpAndSettle();
      expect(selectedId, 'contrast');
      expect(settings.contrast, 1.4);
      expect(reset().onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('adjustment_reset')));
      await tester.pumpAndSettle();
      expect(settings.contrast, preset.contrast);
      expect(settings.saturation, 1.5);
      expect(settings.preset, RestorationPreset.deep);
      expect(reset().onPressed, isNull);
    },
  );

  testWidgets('presets scroll and keep their identity through adjustments', (
    tester,
  ) async {
    var settings = RestorationPreset.auto.settings;
    await tester.pumpWidget(
      CupertinoApp(
        home: StatefulBuilder(
          builder: (context, setState) => PresetBrowser(
            settings: settings,
            onChanged: (value) => setState(() => settings = value),
          ),
        ),
      ),
    );

    expect(find.text('Choose a preset'), findsNothing);
    expect(find.byKey(const Key('preset_list')), findsOneWidget);
    expect(find.byKey(const Key('preset_none')), findsOneWidget);
    expect(find.text('Auto Fix'), findsNothing);
    expect(find.text('Color correction'), findsNothing);

    await tester.tap(find.byKey(const Key('preset_deep')));
    await tester.pumpAndSettle();
    expect(settings.preset, RestorationPreset.deep);
    expect(
      find.textContaining('Deep dive: Stronger red recovery'),
      findsOneWidget,
    );

    settings = allImageAdjustmentControls
        .firstWhere((control) => control.id == 'contrast')
        .apply(settings, 1.2);
    expect(settings.preset, RestorationPreset.deep);
  });

  testWidgets('crop browser updates aspect, rotation, and reset', (
    tester,
  ) async {
    var settings = const ImageTransformSettings();
    await tester.pumpWidget(
      CupertinoApp(
        home: StatefulBuilder(
          builder: (context, setState) => CropBrowser(
            settings: settings,
            sourceAspectRatio: 4 / 3,
            onChanged: (value) => setState(() => settings = value),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Square'));
    await tester.pump();
    expect(settings.aspectRatio, CropAspectRatio.square);

    await tester.tap(find.byKey(const Key('crop_rotate_right')));
    await tester.pump();
    expect(settings.normalizedQuarterTurns, 1);

    await tester.tap(find.text('Free'));
    await tester.pump();
    expect(settings.aspectRatio, CropAspectRatio.freeform);
    expect(find.byKey(const Key('crop_freeform_ratio')), findsOneWidget);

    await tester.tap(find.byKey(const Key('crop_flip_horizontal')));
    await tester.pump();
    expect(settings.flipHorizontal, isTrue);

    await tester.tap(find.byKey(const Key('crop_reset')));
    await tester.pump();
    expect(settings.isIdentity, isTrue);
  });

  testWidgets('freeform crop edges set a custom rectangle', (tester) async {
    var settings = const ImageTransformSettings(
      aspectRatio: CropAspectRatio.freeform,
    );
    await tester.pumpWidget(
      CupertinoApp(
        home: StatefulBuilder(
          builder: (context, setState) => SizedBox(
            width: 320,
            height: 480,
            child: ImageTransformPreview(
              settings: settings,
              sourceAspectRatio: 4 / 3,
              showGrid: true,
              onCropChanged: (value) => setState(() => settings = value),
              builder: (_, _) => const ColoredBox(color: CupertinoColors.black),
            ),
          ),
        ),
      ),
    );

    final surface = find.byKey(const Key('crop_gesture_surface'));
    final frame = tester.getRect(surface);
    await tester.dragFrom(
      Offset(frame.right - 2, frame.center.dy),
      const Offset(-80, 0),
    );
    await tester.pump();

    final crop = settings.normalizedCropRect(4 / 3);
    final expectedWidth = (frame.width - 80) / frame.width;
    expect(settings.customAspectRatio, closeTo(expectedWidth * (4 / 3), .03));
    expect(crop.left, closeTo(0, .03));
    expect(crop.width, closeTo(expectedWidth, .03));
    expect(crop.height, closeTo(1, .03));
  });

  testWidgets('fixed crop corner keeps its aspect ratio', (tester) async {
    var settings = const ImageTransformSettings(
      aspectRatio: CropAspectRatio.square,
    );
    await tester.pumpWidget(
      CupertinoApp(
        home: StatefulBuilder(
          builder: (context, setState) => SizedBox(
            width: 320,
            height: 480,
            child: ImageTransformPreview(
              settings: settings,
              sourceAspectRatio: 4 / 3,
              showGrid: true,
              onCropChanged: (value) => setState(() => settings = value),
              builder: (_, _) => const ColoredBox(color: CupertinoColors.black),
            ),
          ),
        ),
      ),
    );

    final frame = tester.getRect(find.byKey(const Key('crop_gesture_surface')));
    final squareExtent = frame.width < frame.height
        ? frame.width
        : frame.height;
    final cropTopLeft = Offset(
      frame.left + (frame.width - squareExtent) / 2,
      frame.top + (frame.height - squareExtent) / 2,
    );
    await tester.dragFrom(
      cropTopLeft + const Offset(2, 2),
      const Offset(60, 60),
    );
    await tester.pump();

    final crop = settings.normalizedCropRect(4 / 3);
    final expectedScale = (squareExtent - 60) / squareExtent;
    expect(settings.zoom, closeTo(1 / expectedScale, .03));
    expect(crop.width * (4 / 3) / crop.height, closeTo(1, .001));
    expect(crop.left, greaterThan(.12));
    expect(crop.top, greaterThan(0));
  });

  testWidgets('a committed freeform crop can expand again', (tester) async {
    var settings = const ImageTransformSettings(
      aspectRatio: CropAspectRatio.freeform,
    );
    await tester.pumpWidget(
      CupertinoApp(
        home: StatefulBuilder(
          builder: (context, setState) => SizedBox(
            width: 320,
            height: 480,
            child: ImageTransformPreview(
              settings: settings,
              sourceAspectRatio: 4 / 3,
              showGrid: true,
              onCropChanged: (value) => setState(() => settings = value),
              builder: (_, _) => const ColoredBox(color: CupertinoColors.black),
            ),
          ),
        ),
      ),
    );

    final surface = find.byKey(const Key('crop_gesture_surface'));
    final frame = tester.getRect(surface);
    await tester.dragFrom(
      Offset(frame.right - 2, frame.center.dy),
      const Offset(-96, 0),
    );
    await tester.pump();
    final shrunken = settings.normalizedCropRect(4 / 3);
    expect(shrunken.width, closeTo((frame.width - 96) / frame.width, .03));

    final currentRight = frame.left + shrunken.right * frame.width;
    await tester.dragFrom(
      Offset(currentRight - 1, frame.center.dy),
      const Offset(64, 0),
    );
    await tester.pump();

    final expanded = settings.normalizedCropRect(4 / 3);
    expect(expanded.width, greaterThan(shrunken.width + .06));
    expect(expanded.right, lessThanOrEqualTo(1));
  });

  testWidgets('immersive split preview reserves space for editor tools', (
    tester,
  ) async {
    const inset = 220.0;
    const topInset = 112.0;
    final job = MediaJob(
      id: 'split-stage',
      inputPath: '/tmp/split-stage.raw',
      kind: MediaKind.photo,
      displayName: 'split-stage.raw',
    );

    await tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 393,
          height: 760,
          child: EditorPreviewStage(
            job: job,
            settings: RestorationPreset.auto.settings,
            compareMode: EditorCompareMode.split,
            immersive: true,
            immersiveTopInset: topInset,
            immersiveBottomInset: inset,
          ),
        ),
      ),
    );

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Padding &&
            widget.padding == const EdgeInsets.fromLTRB(8, topInset, 8, inset),
      ),
      findsOneWidget,
    );
    expect(find.byType(ImageFiltered), findsWidgets);
  });

  testWidgets('preview Fit contains the image and Fill covers the viewport', (
    tester,
  ) async {
    BoxFit? observedFit;
    Widget preview(EditorPreviewFit previewFit) => CupertinoApp(
      home: SizedBox(
        width: 320,
        height: 480,
        child: ImageTransformPreview(
          settings: const ImageTransformSettings(),
          sourceAspectRatio: 4 / 3,
          previewFit: previewFit,
          builder: (fit, _) {
            observedFit = fit;
            return const ColoredBox(color: CupertinoColors.black);
          },
        ),
      ),
    );

    await tester.pumpWidget(preview(EditorPreviewFit.fit));
    expect(observedFit, BoxFit.contain);

    await tester.pumpWidget(preview(EditorPreviewFit.fill));
    expect(observedFit, BoxFit.cover);

    await tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 320,
          height: 480,
          child: ImageTransformPreview(
            settings: const ImageTransformSettings(
              aspectRatio: CropAspectRatio.square,
            ),
            sourceAspectRatio: 16 / 9,
            builder: (fit, _) {
              observedFit = fit;
              return const ColoredBox(color: CupertinoColors.black);
            },
          ),
        ),
      ),
    );
    expect(observedFit, BoxFit.cover);
  });

  testWidgets('original crop frame follows the oriented photo ratio', (
    tester,
  ) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 320,
          height: 480,
          child: ImageTransformPreview(
            settings: const ImageTransformSettings(),
            sourceAspectRatio: 3 / 4,
            showGrid: true,
            builder: (_, _) => const ColoredBox(color: CupertinoColors.black),
          ),
        ),
      ),
    );

    final frame = tester.getSize(
      find.byKey(const Key('transform_preview_frame')),
    );
    expect(frame.width / frame.height, closeTo(3 / 4, .001));
  });

  testWidgets('crop preview derives the viewport from the safe source canvas', (
    tester,
  ) async {
    const settings = ImageTransformSettings(
      aspectRatio: CropAspectRatio.square,
      zoom: 2,
      offsetX: .6,
      offsetY: -.4,
      straightenDegrees: 15,
    );
    await tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 320,
          height: 480,
          child: ImageTransformPreview(
            settings: settings,
            sourceAspectRatio: 4 / 3,
            builder: (_, _) => const ColoredBox(color: CupertinoColors.black),
          ),
        ),
      ),
    );

    final straighten = find.byWidgetPredicate((widget) {
      if (widget is! Transform) return false;
      return widget.transform.entry(0, 1).abs() > .01;
    });

    expect(straighten, findsOneWidget);
    final frame = tester.getSize(
      find.byKey(const Key('transform_preview_frame')),
    );
    final canvas = tester.getSize(
      find.byKey(const Key('transform_safe_canvas')),
    );
    final canvasTransform = tester.widget<Transform>(
      find.byKey(const Key('transform_selected_crop_canvas')),
    );
    final canvasScale = canvasTransform.transform.entry(0, 0);
    final crop = settings.normalizedCropRect(4 / 3);
    expect(canvas.width * canvasScale * crop.width, closeTo(frame.width, .001));
    expect(
      canvas.height * canvasScale * crop.height,
      closeTo(frame.height, .001),
    );
  });

  testWidgets('preview zoom supports pinch inspection and resets by key', (
    tester,
  ) async {
    Future<void> pumpZoom(String resetKey) => tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 320,
          height: 480,
          child: EditorPreviewZoom(
            resetKey: resetKey,
            child: const ColoredBox(color: CupertinoColors.black),
          ),
        ),
      ),
    );

    await pumpZoom('photo-fit');

    var viewer = tester.widget<InteractiveViewer>(
      find.byKey(const Key('editor_preview_zoom')),
    );
    expect(viewer.minScale, 1);
    expect(viewer.maxScale, 5);
    expect(viewer.panEnabled, isTrue);
    expect(viewer.scaleEnabled, isTrue);

    viewer.transformationController!.value = Matrix4.diagonal3Values(2, 2, 1);
    await tester.pump();
    expect(
      viewer.transformationController!.value.getMaxScaleOnAxis(),
      greaterThan(1),
    );

    await pumpZoom('another-photo');
    viewer = tester.widget<InteractiveViewer>(
      find.byKey(const Key('editor_preview_zoom')),
    );
    expect(viewer.transformationController!.value.getMaxScaleOnAxis(), 1);
  });

  testWidgets('holding the edited preview temporarily reveals the original', (
    tester,
  ) async {
    final job = MediaJob(
      id: 'hold-preview',
      inputPath: '/tmp/hold-preview.dng',
      kind: MediaKind.rawPhoto,
      displayName: 'hold-preview.dng',
    );

    await tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 393,
          height: 700,
          child: EditorHoldPreview(
            compareMode: EditorCompareMode.edited,
            previewBuilder: (mode) => EditorPreviewStage(
              job: job,
              settings: RestorationPreset.auto.settings,
              compareMode: mode,
            ),
            heldIndicator: const Align(
              alignment: Alignment.topLeft,
              child: Text('Holding original'),
            ),
          ),
        ),
      ),
    );

    EditorPreviewStage stage() =>
        tester.widget<EditorPreviewStage>(find.byType(EditorPreviewStage));
    expect(stage().compareMode, EditorCompareMode.edited);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(EditorHoldPreview)),
    );
    await tester.pump(const Duration(milliseconds: 650));
    expect(stage().compareMode, EditorCompareMode.original);
    expect(find.text('Holding original'), findsOneWidget);

    await gesture.up();
    await tester.pump();
    expect(stage().compareMode, EditorCompareMode.edited);
    expect(find.text('Holding original'), findsNothing);
  });

  testWidgets(
    'edit preview stage keeps placeholder preview and panel visible',
    (tester) async {
      final job = MediaJob(
        id: 'stage',
        inputPath: '/tmp/stage.raw',
        kind: MediaKind.rawPhoto,
        displayName: 'stage.raw',
      );

      await tester.pumpWidget(
        CupertinoApp(
          home: Center(
            child: SizedBox(
              width: 393,
              height: 760,
              child: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: EditorPreviewStage(
                        job: job,
                        settings: RestorationPreset.deep.settings,
                        compareMode: EditorCompareMode.split,
                      ),
                    ),
                    EditorToolRail(
                      groups: activeEditorToolGroupsFor(MediaKind.photo),
                      selectedGroup: EditorToolGroup.light,
                      panelOpen: true,
                      onSelected: (_) {},
                    ),
                    EditorBottomPanel(
                      group: EditorToolGroup.light,
                      open: true,
                      height: 220,
                      onClose: () {},
                      child: const Text('Light controls'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byType(EditorPreviewStage), findsOneWidget);
      expect(find.text('Preview generated during export'), findsOneWidget);
      expect(find.text('Light controls'), findsOneWidget);
    },
  );
}

class _FakeExportLibraryService extends ExportLibraryService {
  _FakeExportLibraryService(this.items);

  final List<LocalExportItem> items;
  final List<LocalExportItem> deleted = [];

  @override
  Future<List<LocalExportItem>> load() async => [...items];

  @override
  Future<void> delete(LocalExportItem item) async {
    deleted.add(item);
    items.remove(item);
  }
}

class _FakeMediaInspectionService extends MediaInspectionService {
  const _FakeMediaInspectionService();

  @override
  Future<MediaMetadata> inspect(String path) => Future.value(
    MediaMetadata(
      path: path,
      fileName: File(path).uri.pathSegments.last,
      kind: MediaKind.photo,
      fileSizeBytes: 256,
      width: 16,
      height: 12,
    ),
  );
}

class _FakeVideoInspectionService extends MediaInspectionService {
  const _FakeVideoInspectionService();

  @override
  Future<MediaMetadata> inspect(String path) => Future.value(
    MediaMetadata(
      path: path,
      fileName: File(path).uri.pathSegments.last,
      kind: MediaKind.video,
      fileSizeBytes: 256,
      width: 1920,
      height: 1080,
      duration: const Duration(seconds: 20),
    ),
  );
}

class _BlockingImageRestorationService extends ImageRestorationService {
  final Completer<String> _result = Completer<String>();
  int calls = 0;

  @override
  Future<String> restoreFile(
    String inputPath,
    RestorationSettings settings, {
    ExportOptions exportOptions = const ExportOptions(),
    LutProfile lutProfile = LutProfile.none,
    ImageTransformSettings transform = const ImageTransformSettings(),
    String? metadataSourcePath,
  }) {
    calls++;
    return _result.future;
  }
}

double _meanAbsDelta(img.Image a, img.Image b) {
  final width = a.width < b.width ? a.width : b.width;
  final height = a.height < b.height ? a.height : b.height;
  var sum = 0.0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final pa = a.getPixel(x, y);
      final pb = b.getPixel(x, y);
      sum += (pa.r - pb.r).abs();
      sum += (pa.g - pb.g).abs();
      sum += (pa.b - pb.b).abs();
    }
  }
  return sum / (width * height * 3);
}

List<int> _referencePairIndices() {
  final fixtureDirectory = Directory('test/img');
  if (!fixtureDirectory.existsSync()) return const [];
  final beforePattern = RegExp(r'^before(\d+)\.webp$');
  final afterPattern = RegExp(r'^after(\d+)\.webp$');
  final before = <int>{};
  final after = <int>{};
  for (final file in fixtureDirectory.listSync().whereType<File>()) {
    final name = file.uri.pathSegments.last;
    final beforeMatch = beforePattern.firstMatch(name);
    if (beforeMatch != null) {
      before.add(int.parse(beforeMatch.group(1)!));
      continue;
    }
    final afterMatch = afterPattern.firstMatch(name);
    if (afterMatch != null) after.add(int.parse(afterMatch.group(1)!));
  }
  return before.intersection(after).toList()..sort();
}
