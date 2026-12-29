// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'AquaRecover';

  @override
  String get cancel => 'Cancel';

  @override
  String get ok => 'OK';

  @override
  String get done => 'Done';

  @override
  String get apply => 'Apply';

  @override
  String get edit => 'Edit';

  @override
  String get delete => 'Delete';

  @override
  String get share => 'Share';

  @override
  String get undo => 'Undo';

  @override
  String get redo => 'Redo';

  @override
  String get change => 'Change';

  @override
  String get manage => 'Manage';

  @override
  String get optional => 'Optional';

  @override
  String get preview => 'Preview';

  @override
  String get original => 'Original';

  @override
  String get selected => 'Selected';

  @override
  String get status => 'Status';

  @override
  String get libraryBack => 'Library';

  @override
  String get exportAction => 'Export';

  @override
  String get exportTitle => 'Export';

  @override
  String get exportAll => 'Export all';

  @override
  String get exportingEllipsis => 'Exporting...';

  @override
  String get exportingShort => 'Exporting';

  @override
  String get licenses => 'Licenses';

  @override
  String get movies => 'Movies';

  @override
  String get diveLogbook => 'Dive logbook';

  @override
  String get localExports => 'Local exports';

  @override
  String get aboutApp => 'About AquaRecover';

  @override
  String get quickTour => 'Quick Tour';

  @override
  String aboutBody(String version) {
    return 'Version $version\\n\\nOn-device underwater color recovery for photos, RAW stills, videos, LUTs, and local exports.';
  }

  @override
  String get destinationPhotos => 'Photos';

  @override
  String get destinationFiles => 'Files';

  @override
  String get presetNone => 'None';

  @override
  String get presetAuto => 'Auto';

  @override
  String get presetNatural => 'Natural';

  @override
  String get presetVivid => 'Vivid reef';

  @override
  String get presetDeep => 'Deep dive';

  @override
  String get presetMacro => 'Macro';

  @override
  String get presetShallow => 'Shallow';

  @override
  String get presetGreenWater => 'Green water';

  @override
  String get presetRedFilter => 'Red filter';

  @override
  String get presetArtificialLight => 'Artificial light';

  @override
  String get presetNoneHelp => 'Leaves the image unchanged.';

  @override
  String get presetAutoHelp =>
      'Balanced one-tap correction for common blue-green water.';

  @override
  String get presetNaturalHelp =>
      'Lower contrast and saturation for a documentary look.';

  @override
  String get presetVividHelp => 'Extra contrast and color for reef scenes.';

  @override
  String get presetDeepHelp => 'Stronger red recovery for deeper dives.';

  @override
  String get presetMacroHelp => 'More local detail for close subjects.';

  @override
  String get presetShallowHelp =>
      'Gentle correction for snorkeling and sunlit shallow water.';

  @override
  String get presetGreenWaterHelp =>
      'Counters green plankton-rich water without overdoing magenta.';

  @override
  String get presetRedFilterHelp =>
      'Compensates footage shot with a red dive filter.';

  @override
  String get presetArtificialLightHelp =>
      'Protects highlights from torches and strobes.';

  @override
  String get mediaKindPhoto => 'Photo';

  @override
  String get mediaKindRawPhoto => 'RAW photo';

  @override
  String get mediaKindVideo => 'Video';

  @override
  String get mediaKindRawVideo => 'RAW video';

  @override
  String get jobStatusReady => 'Ready';

  @override
  String get jobStatusProcessing => 'Processing';

  @override
  String get jobStatusComplete => 'Complete';

  @override
  String get jobStatusFailed => 'Failed';

  @override
  String get beforeAfterSideBySide => 'Side by side';

  @override
  String get beforeAfterSplit => 'Split';

  @override
  String get exportPresetSocial => 'Social';

  @override
  String get exportPresetArchive => 'Archive';

  @override
  String get exportPresetProEdit => 'Pro edit';

  @override
  String get lutNone => 'None';

  @override
  String get lutCoralWarm => 'Coral Warm';

  @override
  String get lutBlueWater => 'Blue Water';

  @override
  String get lutGreenWater => 'Green Water';

  @override
  String get lutCustomCube => 'Custom .cube';

  @override
  String get cropOriginal => 'Original';

  @override
  String get cropFree => 'Free';

  @override
  String get cropSquare => 'Square';

  @override
  String get workflowImport => 'Import';

  @override
  String get workflowEdit => 'Edit';

  @override
  String get workflowExport => 'Export';

  @override
  String get toolPresets => 'Presets';

  @override
  String get toolAdjust => 'Adjust';

  @override
  String get toolCrop => 'Crop';

  @override
  String get toolColor => 'Color';

  @override
  String get toolDetails => 'Details';

  @override
  String get toolLut => 'LUT';

  @override
  String get toolVideo => 'Video';

  @override
  String get toolPresetsSubtitle => 'Starting profile and strength';

  @override
  String get toolAdjustSubtitle => 'All image adjustments';

  @override
  String get toolCropSubtitle => 'Crop, rotate, and flip';

  @override
  String get toolColorSubtitle => 'Water cast and color balance';

  @override
  String get toolDetailsSubtitle => 'Haze, clarity, and sharpening';

  @override
  String get toolLutSubtitle => 'Look-up table and vignette';

  @override
  String get toolVideoSubtitle => 'Preview frame and trim';

  @override
  String get adjRecovery => 'Water correction';

  @override
  String get adjRecoveryHelp =>
      'Controls the underwater cast-recovery stage only. It strengthens color recovery and local neutralization, but does not scale exposure, contrast, saturation, or sharpening.';

  @override
  String get adjContrastStretch => 'Contrast stretch';

  @override
  String get adjContrastStretchHelp =>
      'Expands the measured dark-to-bright range. High values can make murky scenes punchier but may clip detail.';

  @override
  String get adjContrast => 'Contrast';

  @override
  String get adjContrastHelp =>
      'Changes separation around the midtones without re-running the underwater color recovery.';

  @override
  String get adjGamma => 'Gamma';

  @override
  String get adjGammaHelp =>
      'Moves midtone brightness while keeping the black and white endpoints mostly fixed.';

  @override
  String get adjBrightness => 'Brightness';

  @override
  String get adjBrightnessHelp =>
      'Adds or removes a uniform amount of light after the main correction.';

  @override
  String get adjExposure => 'Exposure';

  @override
  String get adjExposureHelp =>
      'Multiplies scene brightness like a small exposure adjustment. It affects shadows and highlights together.';

  @override
  String get adjHighlights => 'Highlights';

  @override
  String get adjHighlightsHelp =>
      'Brightens or darkens the lightest parts while protecting the rest of the tonal range.';

  @override
  String get adjShadows => 'Shadows';

  @override
  String get adjShadowsHelp =>
      'Opens or deepens darker areas without applying a full-image brightness change.';

  @override
  String get adjBlackPoint => 'Black point';

  @override
  String get adjBlackPointHelp =>
      'Deepens the darkest tones. Increase carefully to avoid losing shadow detail.';

  @override
  String get adjTemperature => 'Temperature';

  @override
  String get adjTemperatureHelp =>
      'Final warm-cool trim after the water correction. The white balance picker sets it from a tap.';

  @override
  String get adjTint => 'Tint';

  @override
  String get adjTintHelp =>
      'Final green-magenta trim. Positive values remove a leftover green cast.';

  @override
  String get adjRedRecovery => 'Red recovery';

  @override
  String get adjRedRecoveryHelp =>
      'Targets warm colors absorbed by water. Its result is multiplied by Water correction, so both controls work together.';

  @override
  String get adjAutoWhiteBalance => 'Auto white balance';

  @override
  String get adjAutoWhiteBalanceHelp =>
      'Balances the average red, green, and blue levels within safe bounds. Lower it when intentional lighting should stay warm or cool.';

  @override
  String get adjSaturation => 'Saturation';

  @override
  String get adjSaturationHelp =>
      'Changes the intensity of all colors equally. High values can exaggerate color noise and water tint.';

  @override
  String get adjVibrance => 'Vibrance';

  @override
  String get adjVibranceHelp =>
      'Boosts muted colors more than colors that are already strong.';

  @override
  String get adjHue => 'Hue';

  @override
  String get adjHueHelp =>
      'Small hue rotations help match strobes, filters, and water type.';

  @override
  String get adjHighlightProtection => 'Highlight protection';

  @override
  String get adjHighlightProtectionHelp =>
      'Reduces correction in the brightest areas to preserve strobes, the sun, and reflective equipment.';

  @override
  String get adjHazeReduction => 'Haze reduction';

  @override
  String get adjHazeReductionHelp =>
      'Reduces blue-green veil and increases separation in low-contrast water.';

  @override
  String get adjClarity => 'Clarity';

  @override
  String get adjClarityHelp =>
      'Adds local midtone contrast to reveal texture. It is gentler than sharpening edges directly.';

  @override
  String get adjSharpness => 'Sharpness';

  @override
  String get adjSharpnessHelp =>
      'Strengthens fine edges during export. Too much can emphasize noise or compression artifacts.';

  @override
  String get adjVignette => 'Vignette';

  @override
  String get adjVignetteHelp =>
      'Darkens the image edges to guide attention toward the center.';

  @override
  String get compareEdited => 'Edited';

  @override
  String get compareOriginal => 'Original';

  @override
  String get compareSplit => 'Split';

  @override
  String get previewFitLabel => 'Fit';

  @override
  String get previewFillLabel => 'Fill';

  @override
  String get previewFillAction => 'Fill preview area';

  @override
  String get previewFitAction => 'Fit entire image';

  @override
  String get importHeroTitle => 'Restore underwater color';

  @override
  String get importHeroTitleQueue => 'Add or open media';

  @override
  String get importHeroBody =>
      'Choose one photo or video to edit. Select several to prepare one batch, then export everything with one confirmation.';

  @override
  String get importHeroBodyQueue =>
      'Add more items to the queue or continue with the selected image.';

  @override
  String get chooseFromPhotos => 'Choose from Photos';

  @override
  String get importFiles => 'Import Files';

  @override
  String makeMovie(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Make a movie from $count items',
      one: 'Make a movie',
    );
    return '$_temp0';
  }

  @override
  String get editSelected => 'Edit selected';

  @override
  String get showEditedPreview => 'Show edited preview';

  @override
  String get showSplitPreview => 'Show split preview';

  @override
  String previewFitHint(String action) {
    return '$action. Pinch with two fingers to inspect details; double-tap to reset zoom.';
  }

  @override
  String get reviewExport => 'Review export';

  @override
  String get previousItem => 'Previous item';

  @override
  String get nextItem => 'Next item';

  @override
  String selectionPosition(int current, int total) {
    return 'Selection $current/$total';
  }

  @override
  String itemPosition(int current, int total, String name) {
    return '$current of $total - $name';
  }

  @override
  String queueReadyCount(int count) {
    return '$count ready';
  }

  @override
  String queueProcessingCount(int count) {
    return '$count processing';
  }

  @override
  String queueFailedCount(int count) {
    return '$count failed';
  }

  @override
  String get copyEditsTooltip => 'Copy this photo’s edits';

  @override
  String copiedEdits(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Copied edits to $count photos.',
      one: 'Copied edits to 1 photo.',
    );
    return '$_temp0';
  }

  @override
  String get applyEditsToAllTitle => 'Apply edits to all photos?';

  @override
  String get applyEditsToAllBody =>
      'This photo’s edits will be applied to all other photos in the queue.';

  @override
  String get whiteBalance => 'White balance';

  @override
  String get manualAdjustments => 'Manual adjustments';

  @override
  String get videoExportUnavailable => 'Video export unavailable';

  @override
  String get backToEdit => 'Back to edit';

  @override
  String get noMediaSelected => 'No media selected';

  @override
  String get noMediaSelectedBody => 'Choose a local photo or video to begin.';

  @override
  String get goToImport => 'Go to import';

  @override
  String get importedVideo => 'Imported video';

  @override
  String get importedPhoto => 'Imported photo';

  @override
  String lutNamed(String name) {
    return 'LUT $name';
  }

  @override
  String get retrySelected => 'Retry selected';

  @override
  String get exportingSelected => 'Exporting selected...';

  @override
  String get exportedStatus => 'Exported';

  @override
  String get exportSelected => 'Export selected';

  @override
  String get batchExport => 'Batch export';

  @override
  String get selectedItem => 'Selected item';

  @override
  String get noItemSelected => 'No item selected';

  @override
  String get videoFrameHelp =>
      'Choose the frame used in the editor and export preview. This does not change the exported video timeline.';

  @override
  String get previewFrame => 'Preview frame';

  @override
  String get framePreviewUnavailable =>
      'Frame preview is not available for this video on this device.';

  @override
  String get preparingVideoTimeline => 'Preparing video timeline…';

  @override
  String get trimVideo => 'Trim video';

  @override
  String get startSeconds => 'Start seconds';

  @override
  String get endSeconds => 'End seconds';

  @override
  String rawVideoSummary(int width, int height, String fps, String format) {
    return 'RAW video: ${width}x$height ${fps}fps $format';
  }

  @override
  String get importCubeLut => 'Import .cube LUT';

  @override
  String get lutIntensity => 'LUT intensity';

  @override
  String get exportSettings => 'Export settings';

  @override
  String get exportSettingsSubtitle => 'Format, quality, and destination';

  @override
  String get keepInApp => 'Keep in AquaRecover';

  @override
  String get addToPhotos => 'Add to Photos';

  @override
  String get exportToFiles => 'Export to Files';

  @override
  String get destinationsHelpWithPhotos =>
      'Choose one or more destinations. Photos and Files exports do not appear under Local Exports unless a local copy is enabled.';

  @override
  String get destinationsHelp =>
      'Choose one or more destinations. Files exports do not appear under Local Exports unless a local copy is enabled.';

  @override
  String get jpegQuality => 'JPEG quality';

  @override
  String get stripMetadata => 'Strip metadata';

  @override
  String get keepVideoAudio => 'Keep video audio';

  @override
  String get beforeAfterImage => 'Before/After image';

  @override
  String get beforeAfterImageHelp =>
      'Export each photo as one image showing the original and the restored version';

  @override
  String get beforeAfterSplitHelp =>
      'Split: original on the left half, restored on the right';

  @override
  String get beforeAfterSideBySideHelp =>
      'Side by side: landscape photos are stacked, portrait photos sit next to each other';

  @override
  String get beforeAfterLabels => 'Before and After labels';

  @override
  String get beforeAfterLabelsHelp =>
      'Show small Before and After labels on the image';

  @override
  String get beforeLabel => 'Before';

  @override
  String get afterLabel => 'After';

  @override
  String get queue => 'Queue';

  @override
  String itemsSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items selected',
      one: '1 item selected',
    );
    return '$_temp0';
  }

  @override
  String get noMediaImported => 'No media imported.';

  @override
  String editItem(String name) {
    return 'Edit $name';
  }

  @override
  String get removeFromQueue => 'Remove from queue';

  @override
  String removeItemFromQueue(String name) {
    return 'Remove $name from queue';
  }

  @override
  String get workingLocally => 'Working locally';

  @override
  String get idle => 'Idle';

  @override
  String get exportContinuesInBackground =>
      'The export can continue if you switch apps. Return to AquaRecover to check its progress.';

  @override
  String get statusReady => 'Ready.';

  @override
  String get statusNoFileSelected => 'No file selected.';

  @override
  String get statusNoPhotosImported => 'No local Photos items were imported.';

  @override
  String photosImportFailedStatus(String error) {
    return 'Photos import failed: $error';
  }

  @override
  String get photosImportFailed => 'Photos import failed';

  @override
  String get itemsSkippedTitle => 'Some items were skipped';

  @override
  String itemsSkippedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count selected items could not be copied from Photos.',
      one: '1 selected item could not be copied from Photos.',
    );
    return '$_temp0 Items stored only in iCloud must be downloaded in Photos first.';
  }

  @override
  String get waitingForPhotos => 'Waiting for your Photos selection...';

  @override
  String loadedLut(String name) {
    return 'Loaded LUT $name.';
  }

  @override
  String get inspectingMedia => 'Inspecting imported media...';

  @override
  String inspectingMediaProgress(int done, int total) {
    return 'Inspecting imported media... $done/$total';
  }

  @override
  String get noSupportedMedia => 'No supported readable media files found.';

  @override
  String importedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Imported $count items',
      one: 'Imported 1 item',
    );
    return '$_temp0';
  }

  @override
  String importedSkipped(int count) {
    return ', skipped $count unsupported';
  }

  @override
  String get importNothingSaved => 'Nothing is saved until you confirm export.';

  @override
  String get preparingExport => 'Preparing export...';

  @override
  String failedStatus(String message) {
    return 'Failed: $message';
  }

  @override
  String get exportFailed => 'Export failed';

  @override
  String get exportCompleteEmpty => 'Export complete. The queue is empty.';

  @override
  String exportCompleteRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Export complete. $count items remaining.',
      one: 'Export complete. 1 item remaining.',
    );
    return '$_temp0';
  }

  @override
  String get exportingAllMedia => 'Exporting all selected media...';

  @override
  String get queueCancelled => 'Queue cancelled.';

  @override
  String get exportCancelled => 'Export cancelled.';

  @override
  String batchFinished(int count) {
    return 'Batch export finished: $count exported and removed';
  }

  @override
  String batchFinishedFailed(int count) {
    return ', $count failed';
  }

  @override
  String exportingItem(String name) {
    return 'Exporting $name on this device...';
  }

  @override
  String get chooseFilesFolderFirst =>
      'Choose a Files export folder before exporting.';

  @override
  String exportedTo(String file, String destinations) {
    return 'Exported $file to $destinations.';
  }

  @override
  String get trimStartNotNumber => 'Trim start must be a number of seconds.';

  @override
  String get trimEndNotNumber => 'Trim end must be a number of seconds.';

  @override
  String get trimStartNegative => 'Trim start must be zero or greater.';

  @override
  String get trimStartTooLate => 'Trim start must be less than 24 hours.';

  @override
  String get trimEndBeforeStart => 'Trim end must be after trim start.';

  @override
  String get trimEndTooLate => 'Trim end must be less than 24 hours.';

  @override
  String removedFromQueue(String name) {
    return 'Removed $name from the queue.';
  }

  @override
  String get cannotCancelExport =>
      'This export cannot be cancelled safely. It will finish shortly.';

  @override
  String get cancelRequested => 'Cancel requested.';

  @override
  String get chooseExportFolder => 'Choose export folder';

  @override
  String get exportFolderUnavailable =>
      'The selected export folder is unavailable.';

  @override
  String get folderUnavailable => 'Folder unavailable';

  @override
  String folderUnavailableBody(String error) {
    return 'AquaRecover could not use the selected folder. $error';
  }

  @override
  String shareExportedTooltip(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Share all $count exported files',
      one: 'Share the exported file',
    );
    return '$_temp0';
  }

  @override
  String shareExportsButton(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Share all $count',
      one: 'Share',
    );
    return '$_temp0';
  }

  @override
  String get videoUnavailableBuild =>
      'Video export is not available in this build. Photo recovery remains available.';

  @override
  String get videoUnavailableIos =>
      'Native iOS video export is missing from this build. Rebuild the iOS runner or run the bootstrap script, then try again.';

  @override
  String get videoUnavailableMacos =>
      'Native macOS video export is missing from this build. Rebuild the macOS runner or run the bootstrap script, then try again.';

  @override
  String get videoRawNeedsFfmpeg =>
      'RAW video export needs an ffmpeg command-line binary, which a sandboxed macOS app cannot launch. Standard MP4 and MOV clips export natively.';

  @override
  String get videoWindowsNeedsFfmpeg =>
      'Video export on Windows needs ffmpeg. Install it (for example with \"winget install ffmpeg\"), restart AquaRecover, and try again. Photo recovery remains available.';

  @override
  String get photosPermissionDenied => 'Photos permission was not granted.';

  @override
  String get timelineEmptyError =>
      'Add at least one photo or clip to the timeline.';

  @override
  String get tapValueToAdjust => 'Tap a value to adjust it';

  @override
  String get reset => 'Reset';

  @override
  String resetItem(String name) {
    return 'Reset $name';
  }

  @override
  String get openSourceLicenses => 'Open-source licenses';

  @override
  String get licensesLoadFailed => 'The license list could not be loaded.';

  @override
  String licensesIntro(String version) {
    return 'AquaRecover $version includes the following software. Select a component to read its license text.';
  }

  @override
  String get noOtherPhotosInBatch => 'There are no other photos in this batch.';

  @override
  String get copyEdits => 'Copy edits';

  @override
  String get copyEditsSubtitle =>
      'Choose the photos that should use these values.';

  @override
  String get copyFrom => 'Copy from';

  @override
  String selectItem(String name) {
    return 'Select $name';
  }

  @override
  String deselectItem(String name) {
    return 'Deselect $name';
  }

  @override
  String get applyToAll => 'Apply to all';

  @override
  String applyToCount(int count) {
    return 'Apply to $count';
  }

  @override
  String get freeformRatio => 'Freeform ratio';

  @override
  String get rotateLeft => 'Rotate left';

  @override
  String get rotateRight => 'Rotate right';

  @override
  String get flipHorizontally => 'Flip horizontally';

  @override
  String get flipVertically => 'Flip vertically';

  @override
  String get resetCrop => 'Reset crop';

  @override
  String get straighten => 'Straighten';

  @override
  String openToolsNamed(String tool) {
    return 'Open $tool tools';
  }

  @override
  String collapseToolsNamed(String tool) {
    return 'Collapse $tool tools';
  }

  @override
  String openTool(String tool) {
    return 'Open $tool';
  }

  @override
  String toolsNamed(String tool) {
    return '$tool tools';
  }

  @override
  String collapseItem(String name) {
    return 'Collapse $name';
  }

  @override
  String get editingTools => 'Editing tools';

  @override
  String get framePreview => 'Frame preview';

  @override
  String get representativeFrame => 'Representative frame';

  @override
  String get framePreviewUnavailableFormat =>
      'Frame preview unavailable for this format';

  @override
  String get previewGeneratedDuringExport => 'Preview generated during export';

  @override
  String compareModeFrame(String mode) {
    return '$mode frame';
  }

  @override
  String get exportedPhotoPreviewUnavailable =>
      'Exported photo preview unavailable.';

  @override
  String get renameHint => 'Rename';

  @override
  String get previewUnavailableFormat => 'Preview unavailable for this format.';

  @override
  String get cropArea => 'Crop area';

  @override
  String get cropAreaHint =>
      'Drag an edge or corner to crop. Drag inside to move the crop and pinch to resize it.';

  @override
  String get moveCropLeft => 'Move crop left';

  @override
  String get moveCropRight => 'Move crop right';

  @override
  String get moveCropUp => 'Move crop up';

  @override
  String get moveCropDown => 'Move crop down';

  @override
  String get photoUnreadable => 'This photo could not be read.';

  @override
  String get whiteBalanceSubtitle => 'Tap something white or grey';

  @override
  String whiteBalanceValues(String temperature, String tint) {
    return 'Temperature $temperature  ·  Tint $tint';
  }

  @override
  String get whiteBalanceTip =>
      'Sand, a slate, or a tank work well. Drag to compare spots.';

  @override
  String get photosTitle => 'Photos';

  @override
  String importCount(int count) {
    return 'Import $count';
  }

  @override
  String get openSystemSettings => 'Open System Settings';

  @override
  String get tryAgain => 'Try again';

  @override
  String get noPhotosOrVideos => 'No photos or videos found.';

  @override
  String get noneDownloadedFromPhotos =>
      'None of the selected Photos items could be downloaded. Open them in Photos first, then try again.';

  @override
  String itemsNotDownloaded(int count, int remaining) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count selected items could not be downloaded from Photos.',
      one: '1 selected item could not be downloaded from Photos.',
    );
    String _temp1 = intl.Intl.pluralLogic(
      remaining,
      locale: localeName,
      other: 'The remaining $remaining will be imported.',
      one: 'The remaining 1 will be imported.',
    );
    return '$_temp0 $_temp1';
  }

  @override
  String get continueAction => 'Continue';

  @override
  String get photosAccessDenied =>
      'Photos access is turned off. Allow AquaRecover to access your photo library in System Settings, then try again.';

  @override
  String get photosAccessRestricted =>
      'Photos access is restricted by the system or device settings.';

  @override
  String get photosAccessNotDetermined =>
      'Photos access has not been granted yet. Try again to show the system permission request.';

  @override
  String get photosAccessAvailable => 'Photos access is available.';

  @override
  String get photosItemNotLocal =>
      'The selected Photos item is not available locally. Open it in Photos to download the original from iCloud, then import it again.';

  @override
  String get photosItemUnreadable =>
      'The selected Photos item could not be read from local storage. Choose another item or download the original first.';

  @override
  String get photosPickerFailed => 'The Photos picker failed.';

  @override
  String get presetStrength => 'Preset strength';

  @override
  String get presetStrengthNoneHelp =>
      'None leaves the image unchanged. Choose another preset to adjust its strength.';

  @override
  String get presetStrengthHelp =>
      'Scales the selected preset while keeping later manual adjustments.';

  @override
  String presetSummary(String preset, String help) {
    return '$preset: $help';
  }

  @override
  String get waterBlue => 'Blue water';

  @override
  String get waterGreen => 'Green water';

  @override
  String get waterNeutral => 'Little color cast';

  @override
  String suggestionSemantics(String water, String preset, int strength) {
    return '$water. Suggested $preset at $strength percent.';
  }

  @override
  String suggestionTitle(String water, String preset, int strength) {
    return '$water: $preset $strength%';
  }

  @override
  String get applied => 'Applied';

  @override
  String presetChipSemantics(String preset) {
    return '$preset preset';
  }

  @override
  String presetChipSuggestedSemantics(String preset) {
    return '$preset preset, suggested';
  }

  @override
  String get reasonArtificialLight =>
      'Colors are close to neutral and highlights clip, which is typical for strobe or video-light shots.';

  @override
  String get reasonRedFilter =>
      'Red is mostly present but slightly low, as with a red dive filter.';

  @override
  String get reasonNatural =>
      'Little red is missing, so only a gentle correction.';

  @override
  String reasonGreenWater(String ratio) {
    return 'Green dominates blue (blue/green $ratio), typical for plankton-rich or lake water.';
  }

  @override
  String get reasonDeep =>
      'Almost no red remains and the scene is dark, which points to depth.';

  @override
  String get reasonShallow =>
      'Bright, moderately blue scene, typical for shallow water.';

  @override
  String get reasonAuto =>
      'Typical blue water cast; the balanced default fits.';

  @override
  String get queueLocked =>
      'Queue changes are locked until the current export finishes.';

  @override
  String get noSelectedMedia => 'No selected media.';

  @override
  String get selection => 'Selection';

  @override
  String itemsInQueue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items in the queue',
      one: '1 item in the queue',
    );
    return '$_temp0';
  }

  @override
  String itemWithStatus(String name, String status) {
    return '$name, $status';
  }

  @override
  String get rawVideoSettings => 'RAW video settings';

  @override
  String get width => 'Width';

  @override
  String get height => 'Height';

  @override
  String get frameRate => 'Frame rate';

  @override
  String get rawVideoNumbersRequired =>
      'Enter whole numbers for width and height and a number for the frame rate.';

  @override
  String get rawVideoTooSmall => 'RAW video dimensions are too small.';

  @override
  String rawVideoTooLarge(int max) {
    return 'RAW video dimensions must be at most ${max}x$max.';
  }

  @override
  String rawVideoTooManyPixels(int max) {
    return 'RAW video frames are too large. Maximum is $max pixels per frame.';
  }

  @override
  String rawVideoFrameRateRange(String min, String max) {
    return 'Frame rate must be between $min and $max fps.';
  }

  @override
  String get renderingPreview => 'Rendering preview';

  @override
  String get previewUnavailable => 'Preview unavailable';

  @override
  String get videoFramePreviewUnavailable => 'Video frame preview unavailable.';

  @override
  String get videoPreviewUnavailable => 'Video preview unavailable.';

  @override
  String get play => 'Play';

  @override
  String get pause => 'Pause';

  @override
  String metersValue(String value) {
    return '$value m';
  }

  @override
  String celsiusValue(String value) {
    return '$value °C';
  }

  @override
  String minutesValue(int count) {
    return '$count min';
  }

  @override
  String get logbook => 'Logbook';

  @override
  String get back => 'Back';

  @override
  String get importAndExport => 'Import and export';

  @override
  String get addDive => 'Add dive';

  @override
  String get dives => 'Dives';

  @override
  String get map => 'Map';

  @override
  String get noDivesYet => 'No dives yet';

  @override
  String get noDivesYetBody =>
      'Import a log from your dive computer, Garmin Connect or Subsurface, or add a dive by hand. Your logbook stays on this device.';

  @override
  String get importLog => 'Import log';

  @override
  String linkedMediaCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count linked media',
      one: '1 linked media item',
    );
    return '$_temp0';
  }

  @override
  String get noSitePositions =>
      'No dive site has a position yet. Add latitude and longitude to a dive to see it here.';

  @override
  String get diveSite => 'Dive site';

  @override
  String diveCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dives',
      one: '1 dive',
    );
    return '$_temp0';
  }

  @override
  String get linkPhotosByTime => 'Link photos by capture time';

  @override
  String get exportGpx => 'Export GPX';

  @override
  String get exportUddf => 'Export UDDF';

  @override
  String get exportGeoJson => 'Export GeoJSON';

  @override
  String get logImported => 'Log imported';

  @override
  String logImportedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new dives were added.',
      one: '1 new dive was added.',
      zero: 'Every dive in this log is already in your logbook.',
    );
    return '$_temp0';
  }

  @override
  String get cannotImportFile => 'Can’t import this file';

  @override
  String get notADiveLog =>
      'The file holds no dives AquaRecover can read. UDDF, Subsurface and Garmin FIT files work, also inside a ZIP.';

  @override
  String logFilesSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files had no dives.',
      one: '1 file had no dives.',
    );
    return '$_temp0';
  }

  @override
  String get noDiveTimes => 'No dive times';

  @override
  String get noDiveTimesBody =>
      'Dives need a start time and duration to match photos.';

  @override
  String get photosLinked => 'Photos linked';

  @override
  String photosLinkedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos and videos were linked to their dives.',
      zero: 'No new photos or videos were taken during your dives.',
    );
    return '$_temp0';
  }

  @override
  String get cannotReadPhotoLibrary => 'Can’t read the photo library';

  @override
  String get editDive => 'Edit dive';

  @override
  String get newDive => 'New dive';

  @override
  String get save => 'Save';

  @override
  String get diveNumber => 'Number';

  @override
  String get site => 'Site';

  @override
  String get latitude => 'Latitude';

  @override
  String get longitude => 'Longitude';

  @override
  String get maxDepthMeters => 'Max depth (m)';

  @override
  String get durationMinutes => 'Duration (min)';

  @override
  String get waterTemperatureCelsius => 'Water temperature (°C)';

  @override
  String get buddy => 'Buddy';

  @override
  String get notes => 'Notes';

  @override
  String get deleteDive => 'Delete dive';

  @override
  String get dateAndTime => 'Date and time';

  @override
  String dateAndTimeValue(String date) {
    return 'Date and time, $date';
  }

  @override
  String get checkPosition => 'Check the position';

  @override
  String get checkPositionBody =>
      'Enter both latitude (−90 to 90) and longitude (−180 to 180) in decimal degrees, or leave both empty.';

  @override
  String get deleteDiveTitle => 'Delete this dive?';

  @override
  String get deleteDiveBody =>
      'Its photos and videos stay where they are; only the log entry is removed.';

  @override
  String get date => 'Date';

  @override
  String get notSet => 'Not set';

  @override
  String get position => 'Position';

  @override
  String get maxDepth => 'Max depth';

  @override
  String get duration => 'Duration';

  @override
  String get waterTemperature => 'Water temperature';

  @override
  String get profile => 'Profile';

  @override
  String get photosAndVideos => 'Photos and videos';

  @override
  String get nothingLinked =>
      'Nothing linked yet. Linked media stays where it is; the logbook never copies it.';

  @override
  String get makeMovieFromDive => 'Make a movie from this dive';

  @override
  String get restoreDiveMedia => 'Restore colors in the editor';

  @override
  String get restoreMedia => 'Restore colors';

  @override
  String get addPhotosAndVideos => 'Add photos and videos';

  @override
  String get findInPhotos => 'Find in Photos';

  @override
  String get shareDive => 'Share dive';

  @override
  String get cardPhoto => 'Photo';

  @override
  String get cardNoPhoto => 'No photo';

  @override
  String cardPhotoNumber(int number, int count) {
    return 'Photo $number of $count';
  }

  @override
  String get saveAsFile => 'Save as file';

  @override
  String get cardPrivacyNote =>
      'The image shows the dive site\'s name, but not its position, your buddy or your notes.';

  @override
  String mediaDepthSuffix(String depth) {
    return ', $depth deep';
  }

  @override
  String get removeFromDive => 'Remove from dive';

  @override
  String profileSemantics(String depth, String duration) {
    return 'Dive profile, down to $depth, $duration';
  }

  @override
  String maxDepthShort(String depth) {
    return 'Max $depth';
  }

  @override
  String averageDepthShort(String depth) {
    return 'Average $depth';
  }

  @override
  String get statistics => 'Statistics';

  @override
  String get diveTimeTotal => 'Time under water';

  @override
  String get diveSites => 'Dive sites';

  @override
  String get averageMaxDepth => 'Average max depth';

  @override
  String get gasConsumption => 'Air consumption';

  @override
  String litersPerMinute(String value) {
    return '$value l/min';
  }

  @override
  String get divesPerYear => 'Dives per year';

  @override
  String get records => 'Records';

  @override
  String get deepestDive => 'Deepest dive';

  @override
  String get longestDive => 'Longest dive';

  @override
  String get coldestDive => 'Coldest dive';

  @override
  String get mostDivedSites => 'Most dived sites';

  @override
  String speciesSeen(int count) {
    return 'Animals and finds ($count)';
  }

  @override
  String hoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String get tank => 'Tank';

  @override
  String get tankVolumeLiters => 'Tank volume (l)';

  @override
  String get gas => 'Gas';

  @override
  String get gasAir => 'Air';

  @override
  String get oxygenPercentLabel => 'Oxygen (%)';

  @override
  String gasNitrox(String percent) {
    return 'Nitrox $percent';
  }

  @override
  String get tankPressure => 'Tank pressure';

  @override
  String get startPressureBar => 'Start pressure (bar)';

  @override
  String get endPressureBar => 'End pressure (bar)';

  @override
  String pressureRange(String start, String end) {
    return '$start to $end bar';
  }

  @override
  String litersValue(String value) {
    return '$value l';
  }

  @override
  String get visibility => 'Visibility';

  @override
  String get visibilityMeters => 'Visibility (m)';

  @override
  String get weight => 'Weight';

  @override
  String get weightKilograms => 'Weight (kg)';

  @override
  String kilogramsValue(String value) {
    return '$value kg';
  }

  @override
  String get rating => 'Rating';

  @override
  String ratingValue(int stars) {
    return 'Rating, $stars of 5';
  }

  @override
  String get sightings => 'Animals and finds';

  @override
  String get sightingsHint => 'Turtle, octopus, wreck';

  @override
  String get moreDetails => 'More details';

  @override
  String get searchDives => 'Search dives';

  @override
  String get syncAndBackup => 'Sync and backup';

  @override
  String get sync => 'Sync';

  @override
  String get syncIntro =>
      'Keep one logbook on all your devices. Put a file in your own cloud storage, such as iCloud Drive, Google Drive or OneDrive, and open the same file on your other devices.';

  @override
  String get syncPrivacy =>
      'No account needed. Only your cloud app moves the file; AquaRecover has no server and never receives your logbook.';

  @override
  String get syncCreateFile => 'Create sync file';

  @override
  String get syncOpenFile => 'Open existing file';

  @override
  String get syncFile => 'File';

  @override
  String get lastSync => 'Last sync';

  @override
  String get syncing => 'Syncing…';

  @override
  String get syncNow => 'Sync now';

  @override
  String get syncRewrite => 'Write the file again';

  @override
  String get syncRewriteTitle => 'Replace the damaged file?';

  @override
  String get syncRewriteBody =>
      'The file is written again from the logbook on this device. Dives that only other devices have are added the next time those devices sync.';

  @override
  String get syncDisconnect => 'Stop syncing';

  @override
  String get syncDisconnectTitle => 'Stop syncing on this device?';

  @override
  String get syncDisconnectBody =>
      'Your logbook stays on this device, and the file stays in your cloud storage.';

  @override
  String get syncMediaNote =>
      'Dives, sites and profiles are synced. Photos and videos stay on the device they are on; “Link photos by capture time” finds them again on another one.';

  @override
  String get backup => 'Backup';

  @override
  String get backupBody =>
      'Save the whole logbook to a file. Restoring adds the dives that are missing, including deleted ones, and keeps everything you have.';

  @override
  String get createBackup => 'Create backup';

  @override
  String get restoreBackup => 'Restore backup';

  @override
  String get backupRestored => 'Backup restored';

  @override
  String backupRestoredBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dives came back.',
      one: '1 dive came back.',
      zero: 'Every dive in the backup is already in your logbook.',
    );
    return '$_temp0';
  }

  @override
  String get syncUnavailable =>
      'The sync file can’t be reached. Check your connection and that the file still exists in your cloud storage. Your logbook on this device is safe.';

  @override
  String get syncNotALogbook =>
      'This file is not an AquaRecover logbook, or it is damaged. It was not changed.';

  @override
  String get syncNewerVersion =>
      'This file comes from a newer version of AquaRecover. Update the app on this device first.';

  @override
  String get noSearchResults => 'No matching dives';

  @override
  String get somethingWentWrong => 'Something went wrong';

  @override
  String diveMediaLinkedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos and videos were linked.',
      one: '1 photo or video was linked.',
      zero: 'No new photos or videos from this dive were found.',
    );
    return '$_temp0';
  }

  @override
  String get mediaNotFound => 'Media not found';

  @override
  String get mediaNotFoundBody =>
      'None of the linked photos or videos can be opened. They may have been moved or deleted.';

  @override
  String diveSiteNamed(String name) {
    return 'Dive site $name';
  }

  @override
  String get osmAttributionSemantics =>
      'Map data © OpenStreetMap contributors. Show license.';

  @override
  String get osmAttribution => '© OpenStreetMap contributors';

  @override
  String get diveTitleUnnamed => 'Dive';

  @override
  String diveTitleNumber(int number) {
    return 'Dive $number';
  }

  @override
  String diveTitleNumberSite(int number, String site) {
    return '#$number $site';
  }

  @override
  String coordinatePair(String latitude, String longitude) {
    return '$latitude, $longitude';
  }

  @override
  String get localExportsTitle => 'Local Exports';

  @override
  String get select => 'Select';

  @override
  String get exportsLoadFailed => 'Exports could not be loaded.';

  @override
  String get noLocalExports => 'No local exports yet.';

  @override
  String selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get deselectAll => 'Deselect all';

  @override
  String get selectAll => 'Select all';

  @override
  String localExportCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count local exports',
      one: '1 local export',
    );
    return '$_temp0';
  }

  @override
  String get deleteAll => 'Delete all';

  @override
  String deleteCount(int count) {
    return 'Delete $count';
  }

  @override
  String shareSelectedExports(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Share the selected exports',
      one: 'Share the selected export',
    );
    return '$_temp0';
  }

  @override
  String shareCount(int count) {
    return 'Share $count';
  }

  @override
  String get deleteAllExportsTitle => 'Delete all local exports?';

  @override
  String deleteExportsTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count exports?',
      one: 'Delete 1 export?',
    );
    return '$_temp0';
  }

  @override
  String get deleteExportsBody =>
      'The local files and their settings sidecars will be deleted. Imported originals and copies in Photos are not affected.';

  @override
  String get someExportsNotDeleted => 'Some exports could not be deleted';

  @override
  String someExportsNotDeletedBody(int failures, int count) {
    return '$failures of $count files may have been moved or are currently unavailable.';
  }

  @override
  String get shareExport => 'Share export';

  @override
  String get deleteExport => 'Delete export';

  @override
  String get previewUnavailableShort => 'Preview unavailable.';

  @override
  String get deleteExportTitle => 'Delete local export?';

  @override
  String get deleteExportBody =>
      'The local file and its settings sidecar will be deleted. The imported original and any copy in Photos are not affected.';

  @override
  String get exportNotDeleted => 'Export could not be deleted';

  @override
  String get exportNotDeletedBody =>
      'The file may have been moved or is currently unavailable.';

  @override
  String get couldNotShare => 'Could not share';

  @override
  String get shareSheetUnavailable =>
      'The share sheet could not be opened on this device. The export is still in Local Exports.';

  @override
  String get exportedFileGone =>
      'The exported file is no longer available. It may have been deleted from Local Exports.';

  @override
  String get exportedFilesGone =>
      'The exported files are no longer available. They may have been deleted from Local Exports.';

  @override
  String get previewSize => 'Preview size';

  @override
  String get dragToResizePreview => 'Drag to resize preview';

  @override
  String get resetPreviewSize => 'Reset preview size';

  @override
  String get appIconLabel => 'AquaRecover app icon';

  @override
  String get skip => 'Skip';

  @override
  String get tourWelcomeTitle => 'Restore color with a clear workflow';

  @override
  String get tourWelcomeBody =>
      'AquaRecover keeps the process simple: choose media, refine the result, then decide where to export it.';

  @override
  String get tourImportTitle => 'One photo or a complete batch';

  @override
  String get tourImportBody =>
      'A single selection opens in the editor. Select several items and they stay together in a queue you can review at any time.';

  @override
  String get tourEditTitle => 'Edit, inspect, and compare';

  @override
  String get tourEditBody =>
      'Start with a preset, then fine-tune adjustments, crop, and LUT. Tap a value bubble to adjust it; Reset restores the preset value.';

  @override
  String get tourExportTitle => 'You choose when and where to save';

  @override
  String get tourExportBody =>
      'Importing and editing never create a saved copy. On export, choose one or more destinations for the finished media.';

  @override
  String get previousPage => 'Previous page';

  @override
  String get startEditing => 'Start editing';

  @override
  String get next => 'Next';

  @override
  String tutorialPageOf(int page, int count) {
    return 'Tutorial page $page of $count';
  }

  @override
  String get onDevicePrivacy =>
      'Your media is processed on this device. AquaRecover does not upload it to a service.';

  @override
  String get onePhoto => 'One photo';

  @override
  String get batch => 'Batch';

  @override
  String get tourOnePhotoHint => 'The photo opens directly in the editor.';

  @override
  String get tourBatchHint => 'Three items are ready in one editable queue.';

  @override
  String get tourPresetsHint => 'Choose a starting look.';

  @override
  String get tourAdjustHint => 'Fine-tune each value.';

  @override
  String get tourCropHint => 'Crop, rotate, and flip.';

  @override
  String get tourLutHint => 'Apply a finishing LUT.';

  @override
  String get originalSlashEdited => 'Original / Edited';

  @override
  String get tourCompareHint =>
      'Try Split, or press and hold the preview for the original.';

  @override
  String editorToolNamed(String tool) {
    return '$tool editor tool';
  }

  @override
  String exportDestinationNamed(String destination) {
    return '$destination export destination';
  }

  @override
  String get tourExportCallout =>
      'Only a confirmed export writes the finished file. Completed batch items then leave the queue.';

  @override
  String get effectCategoryLook => 'Look';

  @override
  String get effectCategoryLens => 'Lens';

  @override
  String get effectCategoryUnderwater => 'Underwater';

  @override
  String get effectCategoryMotion => 'Motion';

  @override
  String get effectMono => 'Mono';

  @override
  String get effectSepia => 'Sepia';

  @override
  String get effectCyanotype => 'Cyanotype';

  @override
  String get effectDeepBlue => 'Deep Blue';

  @override
  String get effectVivid => 'Vivid';

  @override
  String get effectFaded => 'Faded Film';

  @override
  String get effectSoftFocus => 'Soft Focus';

  @override
  String get effectClarity => 'Clarity';

  @override
  String get effectGrain => 'Film Grain';

  @override
  String get effectVignette => 'Vignette';

  @override
  String get effectCinemaBars => 'Cinema Bars';

  @override
  String get effectSunRays => 'Sun Rays';

  @override
  String get effectCaustics => 'Caustics';

  @override
  String get effectStrobe => 'Strobe Flash';

  @override
  String get effectSwell => 'Swell';

  @override
  String get effectDrift => 'Slow Drift';

  @override
  String get effectWarm => 'Warm';

  @override
  String get effectCool => 'Cool';

  @override
  String get effectNoir => 'Noir';

  @override
  String get effectVintage => 'Vintage';

  @override
  String get effectOceanDuotone => 'Ocean Duotone';

  @override
  String get effectCoralPop => 'Coral Pop';

  @override
  String get effectTropical => 'Tropical Water';

  @override
  String get effectNightDive => 'Night Dive';

  @override
  String get effectBubbles => 'Bubbles';

  @override
  String get effectMarineSnow => 'Marine Snow';

  @override
  String get effectDepthGradient => 'Depth Gradient';

  @override
  String get effectLightLeak => 'Light Leak';

  @override
  String get effectShake => 'Camera Shake';

  @override
  String get effectPulse => 'Pulse';

  @override
  String get effectPushIn => 'Push In';

  @override
  String get aspectLandscape => 'Landscape 16:9';

  @override
  String get aspectPortrait => 'Portrait 9:16';

  @override
  String get aspectSquare => 'Square 1:1';

  @override
  String get aspectPortrait45 => 'Portrait 4:5';

  @override
  String get fadeColorBlack => 'Black';

  @override
  String get fadeColorWhite => 'White';

  @override
  String get fadeColorDeepBlue => 'Deep blue';

  @override
  String get animationNone => 'None';

  @override
  String get animationFade => 'Fade';

  @override
  String get animationSlideUp => 'Slide up';

  @override
  String get animationPop => 'Pop';

  @override
  String get titleStyleClassic => 'Classic';

  @override
  String get titleStyleBox => 'Box';

  @override
  String get titleStyleOutline => 'Outline';

  @override
  String get titleStyleCaption => 'Caption';

  @override
  String get titleStyleDiveStamp => 'Dive stamp';

  @override
  String get audioRoleMusic => 'Music';

  @override
  String get audioRoleVoiceover => 'Voiceover';

  @override
  String get audioRoleSound => 'Sound';

  @override
  String get audioRoleExtracted => 'Extracted audio';

  @override
  String selectionClip(int index) {
    return 'Clip $index';
  }

  @override
  String selectionPhoto(int index) {
    return 'Photo $index';
  }

  @override
  String get selectionTitle => 'Title';

  @override
  String get videoOverlay => 'Video overlay';

  @override
  String get photoOverlay => 'Photo overlay';

  @override
  String get soundFallback => 'Sound';

  @override
  String get defaultTitleText => 'Title';

  @override
  String extractedAudioName(String name) {
    return '$name audio';
  }

  @override
  String get someFilesSkipped => 'Some files were skipped';

  @override
  String filesNotOnTimeline(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count files cannot go on a timeline (RAW video or unknown type).',
      one: '1 file cannot go on a timeline (RAW video or unknown type).',
    );
    return '$_temp0';
  }

  @override
  String get cannotAddOverlay => 'Can’t add this overlay';

  @override
  String get cannotAddOverlayBody =>
      'Pick a photo or clip in a format AquaRecover can read. RAW video cannot go on a timeline.';

  @override
  String get cannotReplaceClip => 'Can’t replace this clip';

  @override
  String get cannotReplaceClipBody =>
      'Pick a photo or clip in a format AquaRecover can read.';

  @override
  String get nothingToExport => 'Nothing to export';

  @override
  String get nothingToExportBody => 'Add at least one photo or clip first.';

  @override
  String get movieSaved => 'Movie saved to your AquaRecover exports.';

  @override
  String get renderCancelled => 'Render cancelled.';

  @override
  String get mediaMissing => 'Media not found';

  @override
  String get copyingMedia => 'Copying media into the movie…';

  @override
  String get mediaNotKept => 'Media could not be copied';

  @override
  String get changesNotSaved => 'Changes could not be saved.';

  @override
  String mediaMissingBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos, videos or sounds of this movie no longer exist.',
      one: 'One photo, video or sound of this movie no longer exists.',
    );
    return '$_temp0 Select the clip, then use More and Replace to choose a new file.';
  }

  @override
  String get savedToPhotos => 'Saved to Photos.';

  @override
  String get notSavedToPhotos => 'Not saved to Photos';

  @override
  String get backendNoteAndroid => 'fades render as dips to black';

  @override
  String get backendNoteNoFfmpeg => 'needs ffmpeg on this computer';

  @override
  String get movieName => 'Movie name';

  @override
  String get rename => 'Rename';

  @override
  String get cannotSplitHere => 'Can’t split here';

  @override
  String get cannotSplitHereBody =>
      'Move the playhead inside the item, away from its first and last frames, then split.';

  @override
  String get toolSplit => 'Split';

  @override
  String get toolDuplicate => 'Duplicate';

  @override
  String get toolDelete => 'Delete';

  @override
  String get toolEffects => 'Effects';

  @override
  String get toolColorGrade => 'Color';

  @override
  String get toolFade => 'Fade';

  @override
  String get toolSpeed => 'Speed';

  @override
  String get toolVolume => 'Volume';

  @override
  String get toolDuration => 'Duration';

  @override
  String get toolOpacity => 'Opacity';

  @override
  String get toolAnimate => 'Animate';

  @override
  String get toolLayer => 'Layer';

  @override
  String get toolEdit => 'Edit';

  @override
  String get toolAudio => 'Audio';

  @override
  String get toolText => 'Text';

  @override
  String get toolOverlay => 'Overlay';

  @override
  String get toolFormat => 'Format';

  @override
  String get toolDepth => 'Depth';

  @override
  String get toolDepthHint =>
      'Shows or hides depth and temperature in the movie';

  @override
  String get toolMotion => 'Motion';

  @override
  String get toolMore => 'More';

  @override
  String get toolCompare => 'Before/After';

  @override
  String get selectClipToCompare =>
      'Select a photo or clip to show its original.';

  @override
  String get compareNotForRaw =>
      'RAW photos cannot show their original in a movie. Export the photo first and add the export.';

  @override
  String get compareOff => 'Off';

  @override
  String get compareReveal => 'Reveal';

  @override
  String get compareWipe => 'Wipe';

  @override
  String get compareOffHint =>
      'Show the unedited original in the movie to let everyone see the difference.';

  @override
  String get compareRevealHint =>
      'Starts with the original, which then dissolves into the restored picture.';

  @override
  String get compareWipeHint =>
      'A line moves across the picture and uncovers the restored version.';

  @override
  String get cannotCompare => 'Can\'t compare this clip';

  @override
  String get cannotCompareBody => 'Its size could not be read.';

  @override
  String get toolTransition => 'Transition';

  @override
  String get movieTools => 'Movie tools';

  @override
  String itemTools(String name) {
    return '$name tools';
  }

  @override
  String noClipsYet(String aspect) {
    return 'No clips yet · $aspect';
  }

  @override
  String movieSummary(int count, String duration, String aspect) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items · $duration · $aspect',
      one: '1 item · $duration · $aspect',
    );
    return '$_temp0';
  }

  @override
  String get exportMovie => 'Export movie';

  @override
  String get startWithBestShots => 'Start with your best shots';

  @override
  String get startWithBestShotsBody =>
      'Photos and clips play in the order you add them.';

  @override
  String get addPhotosAndClips => 'Add photos and clips';

  @override
  String playheadOf(String position, String duration) {
    return 'Playhead $position of $duration';
  }

  @override
  String get zoomOutTimeline => 'Zoom out timeline';

  @override
  String get zoomInTimeline => 'Zoom in timeline';

  @override
  String playPauseShortcut(String action) {
    return '$action (Space)';
  }

  @override
  String secondsValue(String value) {
    return '$value s';
  }

  @override
  String speedValue(String value) {
    return '$value×';
  }

  @override
  String get musicFromFiles => 'Music from Files';

  @override
  String get audioFormatsDetail => 'MP3, M4A, AAC, WAV, or AIFF';

  @override
  String get extractAudioFromClip => 'Extract Audio from Clip';

  @override
  String get putPlayheadOnVideo => 'Put the playhead on a video clip';

  @override
  String clipGoesSilent(int index) {
    return 'Clip $index goes silent; its sound gets a lane';
  }

  @override
  String get protectedMusicNote =>
      'Music from Apple Music and other protected tracks can’t be used.';

  @override
  String effectsOnCount(String name, int count) {
    return '$name · $count on';
  }

  @override
  String get addClipForEffect => 'Add a clip first, then give it an effect.';

  @override
  String get effectCategoryLooks => 'Looks';

  @override
  String effectIntensity(String name) {
    return '$name intensity';
  }

  @override
  String get remove => 'Remove';

  @override
  String get effectTapHint =>
      'Tap an effect to add it. Tap it again to adjust or remove it.';

  @override
  String get effectHintRemoves => 'Removes the effect';

  @override
  String get effectHintShowsIntensity => 'Shows its intensity';

  @override
  String get effectHintAdds => 'Adds the effect';

  @override
  String get selectItemToFade => 'Select an item to fade it.';

  @override
  String get fadeIn => 'Fade in';

  @override
  String get fadeOut => 'Fade out';

  @override
  String get fadeColorLabel => 'Color';

  @override
  String get formatUseLandscape => 'TV, YouTube, and computers';

  @override
  String get formatUsePortrait => 'Stories, Reels, and TikTok';

  @override
  String get formatUseSquare => 'Feeds that crop to a square';

  @override
  String get formatUsePortrait45 => 'Portrait feed posts';

  @override
  String formatSummary(String aspect, int width, int height) {
    return '$aspect · $width × $height';
  }

  @override
  String get moveEarlier => 'Move Earlier';

  @override
  String get moveLater => 'Move Later';

  @override
  String get trimStartToPlayhead => 'Trim Start to Playhead';

  @override
  String get trimEndToPlayhead => 'Trim End to Playhead';

  @override
  String get cannotSetStart => 'Can’t set the start';

  @override
  String get cannotSetStartBody =>
      'Put the playhead inside the selected clip to set its start.';

  @override
  String get cannotSetEnd => 'Can’t set the end';

  @override
  String get cannotSetEndBody =>
      'Put the playhead inside the selected clip to set its end.';

  @override
  String get replaceEllipsis => 'Replace…';

  @override
  String get replaceDetail => 'Keeps the grade, effects, and fades';

  @override
  String get extractAudio => 'Extract Audio';

  @override
  String get extractAudioDetail => 'Moves the sound to its own lane';

  @override
  String get selectPhotoForZoom => 'Select a photo to give it a slow zoom.';

  @override
  String get motionStill => 'Still';

  @override
  String get motionZoomIn => 'Zoom in';

  @override
  String get motionZoomOut => 'Zoom out';

  @override
  String get motionDriftHint =>
      'For a drifting, swaying camera, try Slow Drift and Swell in Effects › Motion.';

  @override
  String get selectOverlayForOpacity =>
      'Select an overlay to change its opacity.';

  @override
  String get animation => 'Animation';

  @override
  String get selectOverlayToAnimate =>
      'Select an overlay or title to animate it.';

  @override
  String get animationIn => 'In';

  @override
  String get animationOut => 'Out';

  @override
  String animationDuration(String seconds) {
    return 'Each animation takes $seconds s.';
  }

  @override
  String layerOf(int layer, int count) {
    return '$layer of $count';
  }

  @override
  String get selectOverlayOrTitle => 'Select an overlay or title.';

  @override
  String get bringForward => 'Bring Forward';

  @override
  String get bringForwardDetail => 'Shows in front of the layer above';

  @override
  String get sendBackward => 'Send Backward';

  @override
  String get sendBackwardDetail => 'Shows behind the layer below';

  @override
  String get selectVideoForSpeed => 'Select a video clip to change its speed.';

  @override
  String get speedPitchNote =>
      'Sound keeps its pitch. Length on the timeline changes with speed.';

  @override
  String get selectPhotoForDuration =>
      'Select a photo or title to change its length.';

  @override
  String get lengthOnScreen => 'Length on screen';

  @override
  String get halfSecondShorter => 'Half a second shorter';

  @override
  String get halfSecondLonger => 'Half a second longer';

  @override
  String get colorWhite => 'White';

  @override
  String get colorSand => 'Sand';

  @override
  String get colorCoral => 'Coral';

  @override
  String get colorYellow => 'Yellow';

  @override
  String get colorAqua => 'Aqua';

  @override
  String get colorBlack => 'Black';

  @override
  String get titleStyleBoldBox => 'Bold box';

  @override
  String get selectTitleToEdit => 'Select a title to edit it.';

  @override
  String get alignLeft => 'Left';

  @override
  String get alignCenter => 'Center';

  @override
  String get alignRight => 'Right';

  @override
  String get titleSize => 'Size';

  @override
  String percentOfHeight(int percent) {
    return '$percent % of height';
  }

  @override
  String swatchText(String color) {
    return '$color text';
  }

  @override
  String get transitionCut => 'Cut';

  @override
  String get transitionCrossfade => 'Crossfade';

  @override
  String get transitionDipBlack => 'Dip to black';

  @override
  String get transitionDipWhite => 'Dip to white';

  @override
  String clipsRange(int first, int second) {
    return 'Clips $first–$second';
  }

  @override
  String get tapBetweenClips => 'Tap the button between two clips.';

  @override
  String get transitionLength => 'Length of every transition';

  @override
  String applyTransitionToAll(String transition) {
    return 'Apply $transition to All';
  }

  @override
  String get noSoundNote => 'Photos and titles have no sound.';

  @override
  String get volumeLevel => 'Level';

  @override
  String get muted => 'Muted';

  @override
  String get mute => 'Mute';

  @override
  String get gradeStrength => 'Strength';

  @override
  String get gradeRecovery => 'Recovery';

  @override
  String get gradeRed => 'Red';

  @override
  String get gradeBalance => 'Balance';

  @override
  String get gradeTemp => 'Temp';

  @override
  String get gradeHaze => 'Haze';

  @override
  String get gradeApplyToAll => 'Apply to All';

  @override
  String get selectToGrade => 'Select a clip or overlay to grade it.';

  @override
  String get saveToPhotos => 'Save to Photos';

  @override
  String get shareTheMovie => 'Share the movie';

  @override
  String get openExports => 'Open exports';

  @override
  String movieExportSummary(int width, int height, String duration) {
    return '$width × $height · $duration · H.264 MP4';
  }

  @override
  String cancelWithProgress(int percent) {
    return 'Cancel · $percent%';
  }

  @override
  String get exportFrame => 'Frame';

  @override
  String get exportQuality => 'Quality';

  @override
  String get exportFades => 'Fades';

  @override
  String get allTools => 'All tools';

  @override
  String get addText => 'Add text';

  @override
  String get addOverlayHint => 'Add a photo or video overlay';

  @override
  String get addMusicOrSound => 'Add music or sound';

  @override
  String get timelineLabel => 'Timeline';

  @override
  String get zoomIn => 'Zoom in';

  @override
  String get zoomOut => 'Zoom out';

  @override
  String get trimStart => 'Trim start';

  @override
  String get trimEnd => 'Trim end';

  @override
  String get dragSideways => 'Drag sideways';

  @override
  String overlayLayerN(int index) {
    return 'Overlay track $index';
  }

  @override
  String audioLaneN(int index) {
    return 'Audio track $index';
  }

  @override
  String get addVideoTrack => 'Add an empty video track';

  @override
  String get addAudioTrack => 'Add an empty audio track';

  @override
  String get trackOptionsHint => 'Shows the track\'s options';

  @override
  String get trackMute => 'Mute track';

  @override
  String get trackUnmute => 'Unmute track';

  @override
  String get trackHide => 'Hide track';

  @override
  String get trackShow => 'Show track';

  @override
  String get trackLock => 'Lock track';

  @override
  String get trackUnlock => 'Unlock track';

  @override
  String get trackRenameTitle => 'Rename track';

  @override
  String get trackVolume => 'Track volume';

  @override
  String get trackMoveUp => 'Move track up';

  @override
  String get trackMoveDown => 'Move track down';

  @override
  String get trackDelete => 'Delete track';

  @override
  String get trackStateMuted => 'muted';

  @override
  String get trackStateHidden => 'hidden';

  @override
  String get trackStateLocked => 'locked';

  @override
  String trackItemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String videoTrackN(int index) {
    return 'Video track $index';
  }

  @override
  String get trackAddTitle => 'Add a track';

  @override
  String get trackAddVideo => 'Video track';

  @override
  String get trackAddOverlay => 'Overlay track';

  @override
  String get trackAddMediaHere => 'Add photo or video here';

  @override
  String get trackAddTitleHere => 'Add text here';

  @override
  String get trackAddAudioHere => 'Add audio here';

  @override
  String get trackAddVideoAbove => 'Add video track above';

  @override
  String get trackAddVideoBelow => 'Add video track below';

  @override
  String get trackAddOverlayAbove => 'Add overlay track above';

  @override
  String get trackAddOverlayBelow => 'Add overlay track below';

  @override
  String get trackAddAudioAbove => 'Add audio track above';

  @override
  String get trackAddAudioBelow => 'Add audio track below';

  @override
  String get magnetOn => 'Magnet on: clips on each track stay end to end';

  @override
  String get magnetOff => 'Magnet off: clips stay where you put them';

  @override
  String get magnetLabel => 'Magnet';

  @override
  String get trackEmpty => 'Empty track';

  @override
  String trackDeleteConfirm(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'its $count items',
      one: 'its item',
    );
    return 'Delete $name with $_temp0?';
  }

  @override
  String get unmuteClipAudio => 'Unmute clip audio';

  @override
  String get muteClipAudio => 'Mute clip audio';

  @override
  String get mainTrack => 'Main track';

  @override
  String get overlayFallback => 'Overlay';

  @override
  String timelineItemDescription(
    String kind,
    String name,
    String start,
    String seconds,
  ) {
    return '$kind $name, starts at $start, $seconds seconds';
  }

  @override
  String transitionNamed(String name) {
    return '$name transition';
  }

  @override
  String get addTransition => 'Add a transition';

  @override
  String transitionBeforeClip(int index) {
    return 'Transition before clip $index';
  }

  @override
  String clipSpeedSemantics(String speed) {
    return '${speed}x speed';
  }

  @override
  String clipEffectsSemantics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count effects',
      one: '1 effect',
    );
    return '$_temp0';
  }

  @override
  String get touchAndHoldToMove => 'Touch and hold to move';

  @override
  String defaultMovieName(String date) {
    return 'Dive, $date';
  }

  @override
  String deleteNamedQuestion(String name) {
    return 'Delete “$name”?';
  }

  @override
  String get deleteMovieBody =>
      'Only the movie project is removed. Your photos, clips, and exported movies stay.';

  @override
  String movieCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count movies',
      one: '1 movie',
    );
    return '$_temp0';
  }

  @override
  String get newMovie => 'New movie';

  @override
  String get turnDiveIntoMovie => 'Turn a dive into a movie';

  @override
  String get turnDiveIntoMovieBody =>
      'Line up photos and clips, give each the color it needs, and export a movie without leaving this device.';

  @override
  String get autoEditMovie => 'Cut to music';

  @override
  String get autoEditMovieBody =>
      'Pick photos, clips, and a song. AquaRecover cuts them to the beat, adds a short intro, and opens the movie for editing.';

  @override
  String get autoEditTitle => 'Movie to the beat';

  @override
  String autoEditMediaCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos and clips',
      one: '1 photo or clip',
    );
    return '$_temp0';
  }

  @override
  String get autoEditSongStep => 'Now choose a song';

  @override
  String autoEditSongStepBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count photos and clips are ready. AquaRecover cuts them to the beat of the song you pick next.',
      one:
          '1 photo or clip is ready. AquaRecover cuts it to the beat of the song you pick next.',
    );
    return '$_temp0';
  }

  @override
  String get autoEditChooseSong => 'Choose song';

  @override
  String get autoEditIntroTitle => 'Intro title';

  @override
  String get autoEditIntroSubtitle => 'Second line';

  @override
  String get autoEditPace => 'Cuts';

  @override
  String get autoEditPaceCalm => 'Calm';

  @override
  String get autoEditPaceBalanced => 'Medium';

  @override
  String get autoEditPaceFast => 'Fast';

  @override
  String get autoEditLength => 'Length';

  @override
  String get autoEditLengthMedia => 'All media';

  @override
  String autoEditLengthSeconds(int seconds) {
    return '$seconds s';
  }

  @override
  String get autoEditLengthSong => 'Whole song';

  @override
  String get autoEditCreate => 'Create movie';

  @override
  String get autoEditAnalysing => 'Finding the beat…';

  @override
  String get autoEditNoBeat => 'No beat found';

  @override
  String get autoEditNoBeatBody =>
      'The song could not be read on this device, so the cuts follow a steady 120 BPM. You can move them in the editor.';

  @override
  String get autoEditSkipped => 'Not everything fits';

  @override
  String autoEditSkippedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'The song is too short for $count photos and clips. Choose Whole song or a longer song to use everything.',
      one:
          'The song is too short for 1 photo or clip. Choose Whole song or a longer song to use everything.',
    );
    return '$_temp0';
  }

  @override
  String get autoEditFailed => 'Could not make the movie';

  @override
  String get autoEditNoMedia => 'None of the chosen files can go in a movie.';

  @override
  String get recent => 'Recent';

  @override
  String get swipeToDeleteMovie =>
      'Swipe left or touch and hold a movie to delete it.';

  @override
  String get open => 'Open';

  @override
  String titleQuoted(String text) {
    return 'Title “$text”';
  }

  @override
  String selectedOnCanvas(String name) {
    return 'Selected $name on the canvas';
  }

  @override
  String get movieCanvas => 'Movie canvas';

  @override
  String get canvasSelectedHint =>
      'Drag to move, pinch to resize, turn two fingers to rotate';

  @override
  String get canvasHint => 'Tap to select the clip or overlay you see';

  @override
  String get moveLeft => 'Move left';

  @override
  String get moveRight => 'Move right';

  @override
  String get moveUp => 'Move up';

  @override
  String get moveDown => 'Move down';

  @override
  String get makeLarger => 'Make larger';

  @override
  String get makeSmaller => 'Make smaller';

  @override
  String get rotateClockwise => 'Rotate clockwise';

  @override
  String get introGotIt => 'Got it';

  @override
  String get introReplayHint =>
      'To see this again, tap the info button on the start screen and choose “Quick Tour”.';

  @override
  String get introMovieTitle => 'How the movie editor works';

  @override
  String get introMovieTimelineTitle => 'Scrub the timeline';

  @override
  String get introMovieTimelineBody =>
      'Drag the timeline to move through your movie. The white line is the playhead. Pinch or use the magnifiers to zoom.';

  @override
  String get introMovieClipsTitle => 'Edit a clip';

  @override
  String get introMovieClipsBody =>
      'Tap a clip to trim or split it, change its speed or adjust its color. The tools for it appear at the bottom.';

  @override
  String get introMovieTracksTitle => 'Tracks above and below';

  @override
  String get introMovieTracksBody =>
      'Video tracks for picture in picture sit above the main track, audio tracks for music and sound below it. The small “+” on the left adds a track; tap a track header to mute, hide or lock it.';

  @override
  String get introMovieEffectsTitle => 'Effects and transitions';

  @override
  String get introMovieEffectsBody =>
      'Give clips effects such as bubbles or marine snow. The small button between two clips sets a transition.';

  @override
  String get introMovieExportTitle => 'Export when you are ready';

  @override
  String get introMovieExportBody =>
      'Changes save on their own. The button at the top right exports the movie as an MP4, right on this device.';

  @override
  String get introLogbookTitle => 'Your dive logbook';

  @override
  String get introLogbookImportTitle => 'Bring in your dives';

  @override
  String get introLogbookImportBody =>
      'Import UDDF, Subsurface or Garmin FIT files with “…”, or add a dive by hand with “+”.';

  @override
  String get introLogbookMapTitle => 'List, map and statistics';

  @override
  String get introLogbookMapBody =>
      'Switch between your dives and the map of your sites. The chart button shows your statistics.';

  @override
  String get introLogbookMediaTitle => 'Photos belong to their dive';

  @override
  String get introLogbookMediaBody =>
      '“Link photos by capture time” in “…” matches your photos and videos to the right dive. From a dive you can edit them or make a movie.';

  @override
  String get introLogbookSyncTitle => 'The same logbook on every device';

  @override
  String get introLogbookSyncBody =>
      '“Sync and backup” in “…” keeps one file in your own cloud storage. No account, no server.';
}
