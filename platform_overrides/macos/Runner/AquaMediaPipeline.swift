import AVFoundation
import CoreImage
import Foundation
import ImageIO

/// Platform-neutral Core Image + AVFoundation renderer shared by the iOS and
/// macOS runners. The Flutter channel glue lives in IosVideoProcessor.swift
/// and MacMediaProcessor.swift; this file must not import Flutter or UIKit.
final class AquaMediaPipeline {
  private static let maxImagePixels: CGFloat = 120_000_000
  private static let maxImageDimension: CGFloat = 16_384

  /// Mirrors `_WaterGuard` in underwater_processor.dart: red-starved pixels
  /// may turn neutral but not red, open water keeps a blue or cyan hue, and
  /// blue-leaning light does not flip to yellow.
  private static let waterGuardSource = """
    float aquaEase(float from, float to, float value) {
      float t = clamp((value - from) / (to - from), 0.0, 1.0);
      return t * t * (3.0 - 2.0 * t);
    }

    vec3 aquaWaterGuard(
      vec3 source,
      vec3 color,
      float strength,
      float waterBlueStart,
      float sceneStarvation
    ) {
      float sourceBlueGreen = max(0.004, max(source.g, source.b));
      float starvation = (sourceBlueGreen - source.r) / sourceBlueGreen;
      float starved = aquaEase(0.35, 0.75, starvation) * strength * step(0.004, max(source.g, source.b));
      float water = aquaEase(waterBlueStart, waterBlueStart + 0.30, source.b / max(0.004, source.g)) *
        aquaEase(0.55, 0.90, starvation);
      float warm = clamp((sceneStarvation - starvation) / 0.25, 0.0, 1.0);
      vec3 weights = vec3(0.2126, 0.7152, 0.0722);
      float luma = dot(color, weights);
      float redCeiling = max(color.g, 0.0) * mix(1.05 + warm * 0.40, 0.54, water) + 0.0078431;
      float r = mix(color.r, min(color.r, redCeiling), starved);
      float bright = aquaEase(0.4313725, 0.8627451, luma);
      float blueFloor = color.g * mix(0.88, 1.0, max(bright, water));
      float blueLeaning = 1.0 - step(source.b, source.g);
      float b = mix(color.b, max(color.b, blueFloor), starved * blueLeaning);
      vec3 guarded = vec3(r, color.g, b);
      float guardedLuma = max(0.004, dot(guarded, weights));
      return guarded * mix(1.0, clamp(max(luma, 0.0) / guardedLuma, 0.8, 1.35), step(0.004, luma));
    }

  """

  /// Mirrors `_CorrectionPlan.correctRows` in underwater_processor.dart.
  /// `restored` is the source without the water, see `WaterColourModel`.
  private static let baseRecoveryKernel = CIColorKernel(source: waterGuardSource + """
    kernel vec4 aquaBaseRecovery(
      __sample original,
      __sample restored,
      float amount,
      float neutralize,
      float redTrim,
      float low,
      float stretchGain,
      float contrastStretch,
      float contrast,
      float gamma,
      float saturation,
      float vibrance,
      float hazeReduction,
      float highlightProtection,
      float brightness,
      float exposure,
      float highlights,
      float shadows,
      float blackPoint,
      float guardStrength,
      float waterBlueStart,
      float sceneStarvation
    ) {
      vec3 weights = vec3(0.2126, 0.7152, 0.0722);
      vec3 source = clamp(original.rgb, vec3(0.0), vec3(1.0));
      vec3 color = source;
      if (amount > 0.0) {
        // Keep the source's colour cast at the restored brightness.
        vec3 tinted = source * (dot(restored.rgb, weights) / max(0.0039216, dot(source, weights)));
        vec3 target = mix(tinted, restored.rgb, neutralize);
        color += (target - color) * (min(1.0, amount) + max(0.0, amount - 1.0) * 0.35);
        float starved = clamp((max(source.g, source.b) - source.r) * 1.9921875, 0.0, 1.0);
        color.r *= 1.0 + redTrim * starved * min(1.0, amount);
      }

      // Haze adds the same light to every channel.
      color -= vec3(min(color.r, min(color.g, color.b)) * 0.16 * hazeReduction);

      float before = dot(color, weights);
      if (before > 0.0039216) {
        float after = max(0.0, before - low) * stretchGain;
        color *= mix(1.0, min(after / before, 2.0), contrastStretch);
      }
      color = (color - vec3(0.5019608)) * contrast + vec3(0.5019608);

      // Bring bright colours back into range as a whole. Clipping each
      // channel on its own would shift their hue.
      float peak = max(color.r, max(color.g, color.b));
      color *= mix(1.0, 1.0 / max(1.0, peak), highlightProtection);
      color = clamp(color, vec3(0.0), vec3(1.0));
      float invGamma = 1.0 / gamma;
      color = vec3(pow(color.r, invGamma), pow(color.g, invGamma), pow(color.b, invGamma));

      float luma = dot(color, weights);
      float maxChannel = max(color.r, max(color.g, color.b));
      color = vec3(luma) + (color - vec3(luma)) * (saturation * (1.0 + vibrance * (1.0 - maxChannel)));

      float offset = shadows * 0.3529412 * (1.0 - luma) * (1.0 - luma) +
        highlights * 0.3529412 * luma * luma - blackPoint * 0.4705882;
      color = (color + vec3(offset)) * pow(2.0, exposure) + vec3(brightness * 0.2745098);

      vec3 guarded = aquaWaterGuard(source, color, guardStrength, waterBlueStart, sceneStarvation);
      return vec4(clamp(guarded, vec3(0.0), vec3(1.0)), original.a);
    }
  """)

  /// Mirrors `_FusionPlan.fuseRows` in underwater_processor.dart: lifts local
  /// contrast that the water's haze flattened, without touching colours.
  private static let localContrastKernel = CIColorKernel(source: waterGuardSource + """
    kernel vec4 aquaLocalContrast(
      __sample original,
      __sample current,
      __sample surround,
      float amount
    ) {
      vec3 weights = vec3(0.2126, 0.7152, 0.0722);
      float luma = dot(current.rgb, weights);
      if (luma < 0.0039216) {
        return current;
      }
      float blueGreen = max(original.g, original.b);
      float starvation = blueGreen <= 0.004 ? 0.0 : (blueGreen - original.r) / blueGreen;
      // Smooth open water has no detail to lift, only noise.
      float water = 1.0 - 0.6 * aquaEase(0.55, 0.95, starvation);
      float detail = clamp(luma - dot(surround.rgb, weights), -0.2509804, 0.2509804);
      float scale = clamp(1.0 + detail * amount * water / luma, 0.6, 1.5);
      return vec4(clamp(current.rgb * scale, vec3(0.0), vec3(1.0)), current.a);
    }
  """)

  let context = CIContext(options: [
    .workingColorSpace: NSNull(),
    .outputColorSpace: NSNull(),
  ])
  private let exportLock = NSLock()
  private var activeExporters: [ObjectIdentifier: AVAssetExportSession] = [:]

  /// Cancels every running video export. Each cancelled export completes
  /// with `AquaMediaPipeline.cancelledError`.
  func cancelAllVideoExports() {
    exportLock.lock()
    let exporters = Array(activeExporters.values)
    exportLock.unlock()
    for exporter in exporters {
      exporter.cancelExport()
    }
  }

  static let errorDomain = "AquaRecoverMedia"
  static let cancelledCode = 2

  static func isCancellation(_ error: Error) -> Bool {
    let nsError = error as NSError
    return nsError.domain == errorDomain && nsError.code == cancelledCode
  }

  private func track(_ exporter: AVAssetExportSession) {
    exportLock.lock()
    activeExporters[ObjectIdentifier(exporter)] = exporter
    exportLock.unlock()
  }

  private func untrack(_ exporter: AVAssetExportSession) {
    exportLock.lock()
    activeExporters.removeValue(forKey: ObjectIdentifier(exporter))
    exportLock.unlock()
  }
  func restoreVideo(
    inputPath: String,
    outputPath: String,
    args: [String: Any],
    onExporterReady: @escaping (AVAssetExportSession) -> Void,
    completion: @escaping (Result<String, Error>) -> Void
  ) throws {
    let inputURL = try checkedInputURL(inputPath)
    let outputURL = try checkedOutputURL(outputPath)
    let asset = AVURLAsset(url: inputURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    guard let sourceVideo = asset.tracks(withMediaType: .video).first else {
      throw bridgeError("The selected file does not contain a video track.")
    }

    let trim = args["trim"] as? [String: Any] ?? [:]
    let timeRange = try exportTimeRange(asset: asset, trim: trim)
    let settings = VideoSettings(args["settings"] as? [String: Any] ?? [:])
    let exportOptions = ExportSettings(args["exportOptions"] as? [String: Any] ?? [:])
    let lut = try LutSettings(args["lutProfile"] as? [String: Any] ?? [:])
    let sceneTrack = estimateSceneTrack(asset: asset, timeRange: timeRange)

    let composition = AVMutableComposition()
    guard let videoTrack = composition.addMutableTrack(
      withMediaType: .video,
      preferredTrackID: kCMPersistentTrackID_Invalid
    ) else {
      throw bridgeError("Could not create the export video track.")
    }
    try videoTrack.insertTimeRange(timeRange, of: sourceVideo, at: .zero)
    videoTrack.preferredTransform = sourceVideo.preferredTransform

    if exportOptions.keepAudio {
      for sourceAudio in asset.tracks(withMediaType: .audio) {
        guard let audioTrack = composition.addMutableTrack(
          withMediaType: .audio,
          preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
          continue
        }
        try audioTrack.insertTimeRange(timeRange, of: sourceAudio, at: .zero)
      }
    }

    let videoComposition = AVVideoComposition(asset: composition) { [weak self] request in
      guard let self = self else {
        request.finish(with: request.sourceImage, context: nil)
        return
      }
      let extent = request.sourceImage.extent
      let filtered = self.applyFilters(
        to: request.sourceImage,
        extent: extent,
        settings: settings,
        lut: lut,
        sceneStats: sceneTrack.stats(at: request.compositionTime.seconds)
      )
      request.finish(with: filtered.cropped(to: extent), context: self.context)
    }

    try FileManager.default.createDirectory(
      at: outputURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    if FileManager.default.fileExists(atPath: outputURL.path) {
      try FileManager.default.removeItem(at: outputURL)
    }

    guard let exporter = AVAssetExportSession(
      asset: composition,
      presetName: AVAssetExportPresetHighestQuality
    ) else {
      throw bridgeError("Could not create an AVFoundation export session.")
    }
    let outputFileType: AVFileType = exportOptions.videoFormat == "mov" ? .mov : .mp4
    guard exporter.supportedFileTypes.contains(outputFileType) else {
      throw bridgeError(
        "This device cannot export the selected video as \(exportOptions.videoFormat.uppercased())."
      )
    }
    exporter.outputURL = outputURL
    exporter.outputFileType = outputFileType
    exporter.videoComposition = videoComposition
    exporter.shouldOptimizeForNetworkUse = true
    if exportOptions.stripMetadata {
      exporter.metadata = []
    }
    onExporterReady(exporter)
    track(exporter)

    exporter.exportAsynchronously {
      self.untrack(exporter)
      switch exporter.status {
      case .completed:
        completion(.success(outputURL.path))
      case .failed:
        completion(.failure(exporter.error ?? self.bridgeError("AVFoundation video export failed.")))
      case .cancelled:
        completion(.failure(Self.cancelledError))
      default:
        completion(.failure(self.bridgeError("AVFoundation video export ended unexpectedly.")))
      }
    }
  }

  func restoreImage(inputPath: String, outputPath: String, args: [String: Any]) throws -> String {
    try autoreleasepool {
      let inputURL = try checkedInputURL(inputPath)
      let outputURL = try checkedOutputURL(outputPath)
      let settings = VideoSettings(args["settings"] as? [String: Any] ?? [:])
      let exportOptions = ExportSettings(args["exportOptions"] as? [String: Any] ?? [:])
      let lut = try LutSettings(args["lutProfile"] as? [String: Any] ?? [:])
      let transform = ImageTransformSettings(args["transform"] as? [String: Any] ?? [:])
      guard let image = CIImage(contentsOf: inputURL, options: [.applyOrientationProperty: true]) else {
        throw bridgeError("Could not load image with the platform decoder.")
      }

      let sourceExtent = image.extent.integral
      let requestedMaxDimension = double(args, key: "maxDimension", fallback: 0.0)
      if requestedMaxDimension <= 0.0 {
        try validateImageExtent(sourceExtent)
      }
      var source = image
        .cropped(to: sourceExtent)
        .transformed(by: CGAffineTransform(translationX: -sourceExtent.origin.x, y: -sourceExtent.origin.y))
      if requestedMaxDimension > 0.0 {
        let maxDimension = clamp(requestedMaxDimension, 64.0, Self.maxImageDimension)
        let maxSide = max(source.extent.width, source.extent.height)
        if maxSide > maxDimension {
          let scale = maxDimension / maxSide
          source = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
      }
      let extent = source.extent.integral
      try validateImageExtent(extent)
      let sceneStats = estimateSceneStats(image: source, extent: extent)
      let restored = applyFilters(
        to: source,
        extent: extent,
        settings: settings,
        lut: lut,
        sceneStats: sceneStats
      ).cropped(to: extent)
      let transformed = applyImageTransform(to: restored, settings: transform)

      try writeImage(transformed, outputURL: outputURL, exportOptions: exportOptions, settings: settings)
      return outputURL.path
    }
  }

  private func applyImageTransform(
    to image: CIImage,
    settings: ImageTransformSettings
  ) -> CIImage {
    if settings.isIdentity { return image }
    var output = image
    switch settings.normalizedQuarterTurns {
    case 1:
      output = output.oriented(.right)
    case 2:
      output = output.oriented(.down)
    case 3:
      output = output.oriented(.left)
    default:
      break
    }
    if settings.flipHorizontal {
      output = output.oriented(.upMirrored)
    }
    if settings.flipVertical {
      output = output.oriented(.downMirrored)
    }
    output = output.transformed(
      by: CGAffineTransform(
        translationX: -output.extent.origin.x,
        y: -output.extent.origin.y
      )
    )
    let sourceWidth = output.extent.width
    let sourceHeight = output.extent.height
    if abs(settings.straightenDegrees) > 0.0000001 {
      let radians = CGFloat(-settings.straightenDegrees * Double.pi / 180.0)
      output = output.transformed(by: CGAffineTransform(rotationAngle: radians))
      output = output.transformed(
        by: CGAffineTransform(
          translationX: -output.extent.origin.x,
          y: -output.extent.origin.y
        )
      )
    }
    let extent = output.extent.integral
    let crop = settings.cropRect(
      outputWidth: extent.width,
      outputHeight: extent.height,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight
    )
    let coreImageCrop = CGRect(
      x: crop.origin.x,
      y: extent.height - crop.origin.y - crop.height,
      width: crop.width,
      height: crop.height
    ).integral.intersection(extent)
    let cropped = output.cropped(to: coreImageCrop)
    return cropped.transformed(
      by: CGAffineTransform(
        translationX: -cropped.extent.origin.x,
        y: -cropped.extent.origin.y
      )
    )
  }

  func applyFilters(
    to image: CIImage,
    extent: CGRect,
    settings: VideoSettings,
    lut: LutSettings,
    sceneStats: VideoSceneStats
  ) -> CIImage {
    let original = image
    var output = image
    if !settings.isIdentity {
      output = applyBaseRecovery(
        to: image,
        extent: extent,
        settings: settings,
        sceneStats: sceneStats
      )
    }

    if abs(settings.hue) > 0.0001, let filter = CIFilter(name: "CIHueAdjust") {
      filter.setValue(output, forKey: kCIInputImageKey)
      filter.setValue(settings.hue * Double.pi, forKey: kCIInputAngleKey)
      output = filter.outputImage?.cropped(to: extent) ?? output
    }

    if settings.recovery > 0.000001 {
      output = applyLocalContrast(
        original: original,
        corrected: output,
        extent: extent,
        settings: settings
      )
    }

    // White balance is the final colour trim, before any look LUT, matching
    // the Dart renderer.
    if settings.hasWhiteBalance {
      let gains = settings.whiteBalanceGains
      output = colorMatrix(
        image: output,
        extent: extent,
        redGain: gains.r,
        greenGain: gains.g,
        blueGain: gains.b,
        redBias: 0,
        greenBias: 0,
        blueBias: 0
      )
    }

    output = applyBuiltInLut(output, extent: extent, lut: lut)

    let sharpness = clamp((settings.sharpness + settings.clarity * 0.65) * 0.70, 0.0, 1.5)
    if sharpness > 0.001, let filter = CIFilter(name: "CISharpenLuminance") {
      filter.setValue(output, forKey: kCIInputImageKey)
      filter.setValue(sharpness, forKey: kCIInputSharpnessKey)
      output = filter.outputImage?.cropped(to: extent) ?? output
    }

    if settings.vignette > 0.001, let filter = CIFilter(name: "CIVignette") {
      let radius = max(extent.width, extent.height) * 0.80
      filter.setValue(output, forKey: kCIInputImageKey)
      filter.setValue(settings.vignette * 0.85, forKey: kCIInputIntensityKey)
      filter.setValue(radius, forKey: kCIInputRadiusKey)
      output = filter.outputImage?.cropped(to: extent) ?? output
    }

    return output
  }

  private func applyBaseRecovery(
    to image: CIImage,
    extent: CGRect,
    settings: VideoSettings,
    sceneStats: VideoSceneStats
  ) -> CIImage {
    guard let kernel = Self.baseRecoveryKernel else { return image }
    let amount = clamp(settings.recovery, 0.0, 1.5)
    var restored = image
    if amount > 0.0, let filter = CIFilter(name: "CIColorCube") {
      filter.setValue(image, forKey: kCIInputImageKey)
      filter.setValue(WaterColourModel.latticeSize, forKey: "inputCubeDimension")
      filter.setValue(
        sceneStats.lattice.withUnsafeBufferPointer { Data(buffer: $0) },
        forKey: "inputCubeData"
      )
      restored = filter.outputImage?.cropped(to: extent) ?? image
    }
    let (low, high) = sceneStats.restoredRange(amount: amount)
    let hasRange = high > low + 1.0 / 255.0
    return kernel.apply(
      extent: extent,
      arguments: [
        image,
        restored,
        amount,
        clamp(settings.autoWhiteBalance / 0.6, 0.0, 1.0),
        (clamp(settings.redRecovery, 0.0, 2.5) - 1.24) * 0.16,
        low,
        hasRange ? min(1.0 / (high - low), 2.0) : 1.0,
        hasRange ? clamp(settings.contrastStretch, 0.0, 1.0) : 0.0,
        clamp(settings.contrast, 0.1, 3.0),
        clamp(settings.gamma, 0.1, 3.0),
        clamp(settings.saturation, 0.0, 3.0),
        clamp(settings.vibrance, 0.0, 1.0),
        clamp(settings.hazeReduction, 0.0, 1.0),
        clamp(settings.highlightProtection, 0.0, 1.0),
        clamp(settings.brightness, -1.0, 1.0),
        clamp(settings.exposure, -1.0, 1.0),
        clamp(settings.highlights, -1.0, 1.0),
        clamp(settings.shadows, -1.0, 1.0),
        clamp(settings.blackPoint, 0.0, 1.0),
        waterGuardStrength(settings),
        sceneStats.waterBlueStart,
        sceneStats.redStarvation,
      ]
    )?.cropped(to: extent) ?? image
  }

  private func applyLocalContrast(
    original: CIImage,
    corrected: CIImage,
    extent: CGRect,
    settings: VideoSettings
  ) -> CIImage {
    guard let kernel = Self.localContrastKernel else { return corrected }
    let shortSide = max(8.0, min(extent.width, extent.height))
    let amount = clamp(settings.recovery, 0.0, 1.5) * (0.14 + 0.30 * clamp(settings.clarity, 0.0, 1.0))
    return kernel.apply(
      extent: extent,
      arguments: [
        original,
        corrected,
        blurred(corrected, extent: extent, radius: max(1.0, shortSide / 29.0)),
        amount,
      ]
    )?.cropped(to: extent) ?? corrected
  }

  /// A deliberate hue rotation must stay visible, so the guard steps back.
  private func waterGuardStrength(_ settings: VideoSettings) -> Double {
    clamp(settings.recovery / 0.5, 0.0, 1.0) * (1.0 - clamp(abs(settings.hue) * 6.0, 0.0, 1.0))
  }

  private func blurred(_ image: CIImage, extent: CGRect, radius: Double) -> CIImage {
    guard let filter = CIFilter(name: "CIGaussianBlur") else { return image }
    filter.setValue(image.clampedToExtent(), forKey: kCIInputImageKey)
    filter.setValue(radius, forKey: kCIInputRadiusKey)
    return filter.outputImage?.cropped(to: extent) ?? image
  }

  func estimateSceneStats(asset: AVAsset, timeRange: CMTimeRange) -> VideoSceneStats {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = false
    generator.maximumSize = CGSize(width: 256, height: 256)
    // The middle of five equal slices, like the Android and Windows export, so
    // one unusual moment does not decide the colours of the whole clip.
    let slices = 5
    var samples = SceneSamples()
    for index in 0..<slices {
      let time = CMTimeAdd(
        timeRange.start,
        CMTimeMultiplyByFloat64(
          timeRange.duration,
          multiplier: Double(2 * index + 1) / Double(2 * slices)
        )
      )
      if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
        addSamples(from: cgImage, to: &samples)
      }
    }
    return samples.stats ?? .fallback
  }

  /// The light along a clip, so a long one follows a descent. Sampling and
  /// averaging match `VideoSceneSampling` in `video_cube_track.dart`.
  func estimateSceneTrack(asset: AVAsset, timeRange: CMTimeRange) -> SceneStatsTrack {
    let duration = timeRange.duration.seconds
    guard duration.isFinite, duration >= 40.0 else {
      return SceneStatsTrack(steady: estimateSceneStats(asset: asset, timeRange: timeRange))
    }
    let count = min(40, max(5, Int((duration / 4.0).rounded(.up))))
    let halfWindow = max(12.0, duration / Double(count) * 1.5)
    let times = (0..<count).map { duration * Double(2 * $0 + 1) / Double(2 * count) }

    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = false
    generator.maximumSize = CGSize(width: 192, height: 192)
    let frames = times.map { seconds -> SceneSamples in
      var samples = SceneSamples()
      let time = CMTimeAdd(
        timeRange.start,
        CMTime(seconds: seconds, preferredTimescale: 600)
      )
      autoreleasepool {
        if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
          addSamples(from: cgImage, to: &samples)
        }
      }
      return samples
    }

    var keys: [(time: Double, stats: VideoSceneStats)] = []
    for time in times {
      var around = SceneSamples()
      for (index, frame) in frames.enumerated() where abs(times[index] - time) <= halfWindow {
        around.add(frame)
      }
      if let stats = around.stats {
        keys.append((time, stats))
      }
    }
    return SceneStatsTrack(keys: keys)
  }

  func estimateSceneStats(image: CIImage, extent: CGRect) -> VideoSceneStats {
    let maxSide = max(extent.width, extent.height)
    guard maxSide.isFinite, maxSide > 0 else { return .fallback }
    let scale = maxSide > 256.0 ? 256.0 / maxSide : 1.0
    let sample = scale < 0.999
      ? image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
      : image
    guard let cgImage = context.createCGImage(sample, from: sample.extent) else {
      return .fallback
    }
    var samples = SceneSamples()
    addSamples(from: cgImage, to: &samples)
    return samples.stats ?? .fallback
  }

  private func addSamples(from cgImage: CGImage, to samples: inout SceneSamples) {
    let width = cgImage.width
    let height = cgImage.height
    guard width > 0 && height > 0 else { return }
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue |
      CGBitmapInfo.byteOrder32Big.rawValue
    guard let bitmap = CGContext(
      data: &rgba,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: bitmapInfo
    ) else {
      return
    }
    bitmap.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    for index in stride(from: 0, to: rgba.count, by: 4) {
      samples.add(r: Int(rgba[index]), g: Int(rgba[index + 1]), b: Int(rgba[index + 2]))
    }
  }

  private func applyBuiltInLut(_ image: CIImage, extent: CGRect, lut: LutSettings) -> CIImage {
    guard lut.intensity > 0.001 else { return image }
    if let cube = lut.cube {
      return applyCube(image, extent: extent, cube: cube, intensity: lut.intensity)
    }
    switch lut.kind {
    case "coralWarm":
      return recipe(image: image, extent: extent, red: 1.08, green: 1.02, blue: 0.94, saturation: 1.08, contrast: 1.03, intensity: lut.intensity)
    case "blueWater":
      return recipe(image: image, extent: extent, red: 1.02, green: 1.01, blue: 1.05, saturation: 1.04, contrast: 1.05, intensity: lut.intensity)
    case "greenWater":
      return recipe(image: image, extent: extent, red: 1.10, green: 0.96, blue: 1.05, saturation: 1.06, contrast: 1.04, intensity: lut.intensity)
    default:
      return image
    }
  }

  private func applyCube(_ image: CIImage, extent: CGRect, cube: CubeLut, intensity: Double) -> CIImage {
    guard let filter = CIFilter(name: "CIColorCubeWithColorSpace"),
          let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
      return image
    }
    filter.setValue(image, forKey: kCIInputImageKey)
    filter.setValue(cube.size, forKey: "inputCubeDimension")
    filter.setValue(cube.data, forKey: "inputCubeData")
    filter.setValue(colorSpace, forKey: "inputColorSpace")
    guard let mapped = filter.outputImage?.cropped(to: extent) else { return image }
    let amount = clamp(intensity, 0.0, 1.0)
    if amount >= 0.999 { return mapped }
    guard let mix = CIFilter(name: "CIDissolveTransition") else { return mapped }
    mix.setValue(image, forKey: kCIInputImageKey)
    mix.setValue(mapped, forKey: kCIInputTargetImageKey)
    mix.setValue(amount, forKey: kCIInputTimeKey)
    return mix.outputImage?.cropped(to: extent) ?? mapped
  }

  private func recipe(
    image: CIImage,
    extent: CGRect,
    red: Double,
    green: Double,
    blue: Double,
    saturation: Double,
    contrast: Double,
    intensity: Double
  ) -> CIImage {
    let amount = clamp(intensity, 0.0, 1.0)
    var output = colorMatrix(
      image: image,
      extent: extent,
      redGain: 1.0 + (red - 1.0) * amount,
      greenGain: 1.0 + (green - 1.0) * amount,
      blueGain: 1.0 + (blue - 1.0) * amount,
      redBias: 0,
      greenBias: 0,
      blueBias: 0
    )
    if let filter = CIFilter(name: "CIColorControls") {
      filter.setValue(output, forKey: kCIInputImageKey)
      filter.setValue(1.0 + (saturation - 1.0) * amount, forKey: kCIInputSaturationKey)
      filter.setValue(1.0 + (contrast - 1.0) * amount, forKey: kCIInputContrastKey)
      filter.setValue(0.0, forKey: kCIInputBrightnessKey)
      output = filter.outputImage?.cropped(to: extent) ?? output
    }
    return output
  }

  private func colorMatrix(
    image: CIImage,
    extent: CGRect,
    redGain: Double,
    greenGain: Double,
    blueGain: Double,
    redBias: Double,
    greenBias: Double,
    blueBias: Double
  ) -> CIImage {
    guard let filter = CIFilter(name: "CIColorMatrix") else { return image }
    filter.setValue(image, forKey: kCIInputImageKey)
    filter.setValue(CIVector(x: CGFloat(redGain), y: 0, z: 0, w: 0), forKey: "inputRVector")
    filter.setValue(CIVector(x: 0, y: CGFloat(greenGain), z: 0, w: 0), forKey: "inputGVector")
    filter.setValue(CIVector(x: 0, y: 0, z: CGFloat(blueGain), w: 0), forKey: "inputBVector")
    filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
    filter.setValue(CIVector(x: CGFloat(redBias), y: CGFloat(greenBias), z: CGFloat(blueBias), w: 0), forKey: "inputBiasVector")
    return filter.outputImage?.cropped(to: extent) ?? image
  }

  private func exportTimeRange(asset: AVAsset, trim: [String: Any]) throws -> CMTimeRange {
    let duration = CMTimeGetSeconds(asset.duration)
    guard duration.isFinite, duration > 0 else {
      throw bridgeError("The video duration could not be read.")
    }
    let enabled = bool(trim, key: "enabled", fallback: false)
    let startSeconds = enabled ? max(0.0, double(trim, key: "startSeconds", fallback: 0.0)) : 0.0
    let requestedEnd = enabled ? optionalDouble(trim, key: "endSeconds") : nil
    let endSeconds = min(requestedEnd ?? duration, duration)
    guard startSeconds < endSeconds else {
      throw bridgeError("Trim start must be before the video end.")
    }
    let timescale = asset.duration.timescale == 0 ? CMTimeScale(600) : asset.duration.timescale
    let start = CMTime(seconds: startSeconds, preferredTimescale: timescale)
    let end = CMTime(seconds: endSeconds, preferredTimescale: timescale)
    return CMTimeRange(start: start, duration: end - start)
  }

  private func checkedInputURL(_ path: String) throws -> URL {
    let url = URL(fileURLWithPath: path)
    guard url.isFileURL else { throw bridgeError("Only local files are supported.") }
    guard FileManager.default.fileExists(atPath: url.path) else { throw bridgeError("Input file does not exist.") }
    return url
  }

  private func checkedOutputURL(_ path: String) throws -> URL {
    let url = URL(fileURLWithPath: path)
    guard url.isFileURL else { throw bridgeError("Only local output files are supported.") }
    return url
  }

  private func writeImage(
    _ image: CIImage,
    outputURL: URL,
    exportOptions: ExportSettings,
    settings: VideoSettings
  ) throws {
    try FileManager.default.createDirectory(
      at: outputURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    if FileManager.default.fileExists(atPath: outputURL.path) {
      try FileManager.default.removeItem(at: outputURL)
    }
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
      throw bridgeError("Could not create sRGB color space.")
    }

    let data: Data?
    if exportOptions.outputPng {
      data = context.pngRepresentation(of: image, format: .RGBA8, colorSpace: colorSpace)
    } else {
      let qualityKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
      data = context.jpegRepresentation(
        of: image,
        colorSpace: colorSpace,
        options: [qualityKey: clamp(settings.jpegQuality / 100.0, 0.01, 1.0)]
      )
    }
    guard let rendered = data else {
      throw bridgeError("Could not render image export.")
    }
    try rendered.write(to: outputURL, options: .atomic)
  }

  private func validateImageExtent(_ extent: CGRect) throws {
    let width = abs(extent.width.rounded(.up))
    let height = abs(extent.height.rounded(.up))
    guard width.isFinite, height.isFinite, width > 0, height > 0 else {
      throw bridgeError("Decoded image dimensions are invalid.")
    }
    guard width <= Self.maxImageDimension, height <= Self.maxImageDimension else {
      throw bridgeError("Decoded image dimensions exceed the safe limit.")
    }
    guard width * height <= Self.maxImagePixels else {
      throw bridgeError("Decoded image is too large for local processing.")
    }
  }

  static let cancelledError = NSError(
    domain: errorDomain,
    code: cancelledCode,
    userInfo: [NSLocalizedDescriptionKey: "Video export was cancelled."]
  )

  func bridgeError(_ message: String) -> NSError {
    NSError(domain: Self.errorDomain, code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }
}

/// Colour statistics over one or more sampled frames, the same numbers as
/// `WaterSceneSamples` in water_colour_model.dart.
private struct SceneSamples {
  private var histograms = [Int](repeating: 0, count: 3 * 256)
  private var sum = [Double](repeating: 0, count: 3)
  private var products = [Double](repeating: 0, count: 6)
  private var starvedSum = [Double](repeating: 0, count: 3)
  private var intactSum = [Double](repeating: 0, count: 3)
  private var starvedWeight = 0.0
  private var intactWeight = 0.0
  private var deficitSum = 0.0
  private var deficit4Sum = 0.0
  private var count = 0

  mutating func add(r red: Int, g green: Int, b blue: Int) {
    histograms[red] += 1
    histograms[256 + green] += 1
    histograms[512 + blue] += 1
    let r = Double(red) / 255.0
    let g = Double(green) / 255.0
    let b = Double(blue) / 255.0
    sum[0] += r
    sum[1] += g
    sum[2] += b
    products[0] += r * r
    products[1] += g * g
    products[2] += b * b
    products[3] += r * g
    products[4] += r * b
    products[5] += g * b
    // How much red the pixel lacks compared with its strongest channel.
    let strongest = max(r, max(g, b))
    let deficit = strongest <= 0.0 ? 0.0 : (strongest - r) / max(strongest, 1.0 / 255.0)
    let deficit2 = deficit * deficit
    let intact2 = (1.0 - deficit) * (1.0 - deficit)
    let starved = deficit2 * deficit2 + 1e-4
    let intact = intact2 * intact2 + 1e-4
    starvedSum[0] += r * starved
    starvedSum[1] += g * starved
    starvedSum[2] += b * starved
    intactSum[0] += r * intact
    intactSum[1] += g * intact
    intactSum[2] += b * intact
    starvedWeight += starved
    intactWeight += intact
    deficitSum += deficit
    deficit4Sum += deficit2 * deficit2
    count += 1
  }

  mutating func add(_ other: SceneSamples) {
    for index in histograms.indices { histograms[index] += other.histograms[index] }
    for index in 0..<3 {
      sum[index] += other.sum[index]
      starvedSum[index] += other.starvedSum[index]
      intactSum[index] += other.intactSum[index]
    }
    for index in 0..<6 { products[index] += other.products[index] }
    starvedWeight += other.starvedWeight
    intactWeight += other.intactWeight
    deficitSum += other.deficitSum
    deficit4Sum += other.deficit4Sum
    count += other.count
  }

  /// Nil when no frame could be read.
  var stats: VideoSceneStats? {
    guard count > 0 else { return nil }
    return VideoSceneStats(features: features)
  }

  private var features: [Double] {
    let n = Double(count)
    var out: [Double] = []
    for fraction in [0.01, 0.10, 0.25, 0.50, 0.75, 0.90, 0.99] {
      for channel in 0..<3 { out.append(percentile(channel, fraction) / 255.0) }
    }
    out += sum.map { $0 / n }
    out += starvedSum.map { $0 / starvedWeight }
    out += intactSum.map { $0 / intactWeight }
    out.append(deficitSum / n)
    out.append(deficit4Sum / n)
    let pairs: [(Int, Int)] = [(0, 0), (1, 1), (2, 2), (0, 1), (0, 2), (1, 2)]
    for (index, pair) in pairs.enumerated() {
      let expected: Double = (sum[pair.0] / n) * (sum[pair.1] / n)
      out.append(10.0 * (products[index] / n - expected))
    }
    return out
  }

  private func percentile(_ channel: Int, _ fraction: Double) -> Double {
    let target = max(1, Int((Double(count) * fraction).rounded()))
    var running = 0
    for value in 0..<256 {
      running += histograms[channel * 256 + value]
      if running >= target { return Double(value) }
    }
    return 255.0
  }
}

/// Scene statistics along a clip, in seconds from the start of the export.
struct SceneStatsTrack {
  init(steady: VideoSceneStats) {
    keys = [(time: 0.0, stats: steady)]
  }

  init(keys: [(time: Double, stats: VideoSceneStats)]) {
    self.keys = keys.isEmpty ? [(time: 0.0, stats: VideoSceneStats.fallback)] : keys
  }

  let keys: [(time: Double, stats: VideoSceneStats)]

  func stats(at seconds: Double) -> VideoSceneStats {
    guard let next = keys.firstIndex(where: { $0.time > seconds }) else {
      return keys[keys.count - 1].stats
    }
    guard next > 0 else { return keys[0].stats }
    let from = keys[next - 1]
    let to = keys[next]
    return from.stats.blended(with: to.stats, amount: (seconds - from.time) / (to.time - from.time))
  }
}

/// What the renderer needs to know about a scene.
struct VideoSceneStats {
  /// Typical blue water, for the rare clip without a readable frame.
  static let fallback: VideoSceneStats = {
    var samples = SceneSamples()
    for shade in 2...14 { samples.add(r: shade * 8, g: shade * 11, b: shade * 15) }
    return samples.stats!
  }()

  init(features: [Double]) {
    self.init(
      features: features,
      lattice: WaterColourModel.lattice(features: features) ?? WaterColourModel.identity
    )
  }

  private init(features: [Double], lattice: [Float]) {
    self.features = features
    self.lattice = lattice
  }

  private let features: [Double]

  /// Colours without the water, see `WaterColourModel`.
  let lattice: [Float]

  func blended(with other: VideoSceneStats, amount: Double) -> VideoSceneStats {
    var mixedFeatures = features
    for index in features.indices {
      mixedFeatures[index] += (other.features[index] - features[index]) * amount
    }
    let share = Float(amount)
    var mixedLattice = lattice
    for index in lattice.indices {
      mixedLattice[index] += (other.lattice[index] - lattice[index]) * share
    }
    return VideoSceneStats(features: mixedFeatures, lattice: mixedLattice)
  }

  /// The brightness from 0 to 1 that the scene's darkest and brightest
  /// percentiles have once the water is gone.
  func restoredRange(amount: Double) -> (low: Double, high: Double) {
    func luma(at index: Int) -> Double {
      let source: [Double] = Array(features[index..<(index + 3)])
      let restored = WaterColourModel.sample(lattice, r: source[0], g: source[1], b: source[2])
      let weights: [Double] = [0.2126, 0.7152, 0.0722]
      var result = 0.0
      for channel in 0..<3 {
        let change = (restored[channel] - source[channel]) * min(1.0, amount)
        result += (source[channel] + change) * weights[channel]
      }
      return result
    }
    return (luma(at: 0), luma(at: 18))
  }

  private var meanR: Double { features[21] }
  private var meanG: Double { features[22] }
  private var meanB: Double { features[23] }

  /// How much red the average pixel lacks relative to green or blue, 0 to 1.
  var redStarvation: Double { clamp(1.0 - meanR / max(1.0 / 255.0, max(meanG, meanB)), 0.0, 1.0) }

  /// Blue/green ratio from which red-starved pixels start to count as water.
  var waterBlueStart: Double { clamp(meanB / max(1.0 / 255.0, meanG) * 0.98, 1.0, 1.14) }
}

struct VideoSettings {
  init(_ values: [String: Any]) {
    recovery = double(values, key: "recovery", fallback: 1.0)
    redRecovery = double(values, key: "redRecovery", fallback: 1.24)
    autoWhiteBalance = double(values, key: "autoWhiteBalance", fallback: 0.76)
    contrastStretch = double(values, key: "contrastStretch", fallback: 0.30)
    contrast = double(values, key: "contrast", fallback: 1.02)
    gamma = double(values, key: "gamma", fallback: 1.0)
    saturation = double(values, key: "saturation", fallback: 1.12)
    vibrance = double(values, key: "vibrance", fallback: 0.06)
    clarity = double(values, key: "clarity", fallback: 0.18)
    sharpness = double(values, key: "sharpness", fallback: 0.18)
    hazeReduction = double(values, key: "hazeReduction", fallback: 0.08)
    highlightProtection = double(values, key: "highlightProtection", fallback: 0.55)
    hue = double(values, key: "hue", fallback: 0.0)
    brightness = double(values, key: "brightness", fallback: 0.0)
    exposure = double(values, key: "exposure", fallback: 0.06)
    highlights = double(values, key: "highlights", fallback: 0.0)
    shadows = double(values, key: "shadows", fallback: 0.0)
    blackPoint = double(values, key: "blackPoint", fallback: 0.0)
    vignette = double(values, key: "vignette", fallback: 0.0)
    temperature = clamp(double(values, key: "temperature", fallback: 0.0), -1.0, 1.0)
    tint = clamp(double(values, key: "tint", fallback: 0.0), -1.0, 1.0)
    jpegQuality = double(values, key: "jpegQuality", fallback: 94.0)
  }

  let recovery: Double
  let redRecovery: Double
  let autoWhiteBalance: Double
  let contrastStretch: Double
  let contrast: Double
  let gamma: Double
  let saturation: Double
  let vibrance: Double
  let clarity: Double
  let sharpness: Double
  let hazeReduction: Double
  let highlightProtection: Double
  let hue: Double
  let brightness: Double
  let exposure: Double
  let highlights: Double
  let shadows: Double
  let blackPoint: Double
  let vignette: Double
  let temperature: Double
  let tint: Double
  let jpegQuality: Double

  /// Mirrors RestorationSettings.whiteBalanceRange in Dart.
  static let whiteBalanceRange = 0.35

  var hasWhiteBalance: Bool { abs(temperature) > 0.0001 || abs(tint) > 0.0001 }

  var whiteBalanceGains: (r: Double, g: Double, b: Double) {
    (
      r: 1 + Self.whiteBalanceRange * temperature,
      g: 1 - Self.whiteBalanceRange * tint,
      b: 1 - Self.whiteBalanceRange * temperature
    )
  }

  var isIdentity: Bool {
    func same(_ lhs: Double, _ rhs: Double) -> Bool {
      abs(lhs - rhs) < 0.0000001
    }
    return same(recovery, 0.0)
      && same(redRecovery, 0.0)
      && same(autoWhiteBalance, 0.0)
      && same(contrastStretch, 0.0)
      && same(contrast, 1.0)
      && same(gamma, 1.0)
      && same(saturation, 1.0)
      && same(vibrance, 0.0)
      && same(clarity, 0.0)
      && same(sharpness, 0.0)
      && same(hazeReduction, 0.0)
      && same(highlightProtection, 0.0)
      && same(hue, 0.0)
      && same(brightness, 0.0)
      && same(exposure, 0.0)
      && same(highlights, 0.0)
      && same(shadows, 0.0)
      && same(blackPoint, 0.0)
      && same(vignette, 0.0)
      && !hasWhiteBalance
  }
}

private struct ExportSettings {
  init(_ values: [String: Any]) {
    imageFormat = values["imageFormat"] as? String ?? "jpeg"
    videoFormat = values["videoFormat"] as? String ?? "mp4"
    keepAudio = bool(values, key: "keepAudio", fallback: true)
    stripMetadata = bool(values, key: "stripMetadata", fallback: true)
  }

  let imageFormat: String
  let videoFormat: String
  let keepAudio: Bool
  let stripMetadata: Bool

  var outputPng: Bool { imageFormat == "png" }
}

private struct ImageTransformSettings {
  init(_ values: [String: Any]) {
    aspectRatio = values["aspectRatio"] as? String ?? "original"
    zoom = double(values, key: "zoom", fallback: 1.0)
    offsetX = double(values, key: "offsetX", fallback: 0.0)
    offsetY = double(values, key: "offsetY", fallback: 0.0)
    quarterTurns = Int(double(values, key: "quarterTurns", fallback: 0.0))
    straightenDegrees = double(values, key: "straightenDegrees", fallback: 0.0)
    customAspectRatio = double(values, key: "customAspectRatio", fallback: 4.0 / 3.0)
    flipHorizontal = bool(values, key: "flipHorizontal", fallback: false)
    flipVertical = bool(values, key: "flipVertical", fallback: false)
  }

  let aspectRatio: String
  let zoom: Double
  let offsetX: Double
  let offsetY: Double
  let quarterTurns: Int
  let straightenDegrees: Double
  let customAspectRatio: Double
  let flipHorizontal: Bool
  let flipVertical: Bool

  var normalizedQuarterTurns: Int {
    ((quarterTurns % 4) + 4) % 4
  }

  var isIdentity: Bool {
    aspectRatio == "original"
      && abs(zoom - 1.0) < 0.0000001
      && abs(offsetX) < 0.0000001
      && abs(offsetY) < 0.0000001
      && normalizedQuarterTurns == 0
      && abs(straightenDegrees) < 0.0000001
      && !flipHorizontal
      && !flipVertical
  }

  func cropRect(
    outputWidth: CGFloat,
    outputHeight: CGFloat,
    sourceWidth: CGFloat,
    sourceHeight: CGFloat
  ) -> CGRect {
    let safeOutputWidth = max(1.0, outputWidth)
    let safeOutputHeight = max(1.0, outputHeight)
    let safeSourceWidth = max(1.0, sourceWidth)
    let safeSourceHeight = max(1.0, sourceHeight)
    let sourceAspect = safeSourceWidth / safeSourceHeight
    let portrait = sourceAspect < 1.0
    let targetAspect: CGFloat
    switch aspectRatio {
    case "freeform":
      targetAspect = CGFloat(clamp(customAspectRatio, 0.05, 20.0))
    case "square":
      targetAspect = 1.0
    case "fourThree":
      targetAspect = portrait ? 3.0 / 4.0 : 4.0 / 3.0
    case "sixteenNine":
      targetAspect = portrait ? 9.0 / 16.0 : 16.0 / 9.0
    default:
      targetAspect = sourceAspect
    }

    let radians = CGFloat(abs(straightenDegrees) * Double.pi / 180.0)
    let cosine = abs(cos(radians))
    let sine = abs(sin(radians))
    let rotationSafety: CGFloat = abs(straightenDegrees) > 0.0000001 ? 0.98 : 1.0
    let safeCanvasHeight = min(
      safeSourceWidth / (sourceAspect * cosine + sine),
      safeSourceHeight / (sourceAspect * sine + cosine)
    ) * rotationSafety
    let safeCanvasWidth = safeCanvasHeight * sourceAspect
    let safeCanvasLeft = (safeOutputWidth - safeCanvasWidth) / 2.0
    let safeCanvasTop = (safeOutputHeight - safeCanvasHeight) / 2.0

    var normalizedWidth: CGFloat = 1.0
    var normalizedHeight: CGFloat = 1.0
    if sourceAspect > targetAspect {
      normalizedWidth = targetAspect / sourceAspect
    } else if sourceAspect < targetAspect {
      normalizedHeight = sourceAspect / targetAspect
    }
    let baseWidth = safeCanvasWidth * normalizedWidth
    let baseHeight = safeCanvasHeight * normalizedHeight
    let safeZoom = CGFloat(clamp(zoom, 1.0, 20.0))
    let cropWidth = max(1.0, min(safeOutputWidth, baseWidth / safeZoom))
    let cropHeight = max(1.0, min(safeOutputHeight, baseHeight / safeZoom))
    let baseLeft = safeCanvasLeft + (safeCanvasWidth - baseWidth) / 2.0
    let baseTop = safeCanvasTop + (safeCanvasHeight - baseHeight) / 2.0
    let safeX = CGFloat(clamp(offsetX, -1.0, 1.0))
    let safeY = CGFloat(clamp(offsetY, -1.0, 1.0))
    let left = baseLeft + (baseWidth - cropWidth) * (safeX + 1.0) / 2.0
    let top = baseTop + (baseHeight - cropHeight) * (safeY + 1.0) / 2.0
    return CGRect(
      x: left,
      y: top,
      width: cropWidth,
      height: cropHeight
    )
  }
}

struct LutSettings {
  init(_ values: [String: Any]) throws {
    kind = values["kind"] as? String ?? "none"
    intensity = double(values, key: "intensity", fallback: 0.0)
    if kind == "customCube", intensity > 0.001 {
      guard let path = values["path"] as? String, !path.isEmpty else {
        throw CubeLut.error("The custom LUT has no file path.")
      }
      cube = try CubeLut.load(path: path)
    } else {
      cube = nil
    }
  }

  let kind: String
  let intensity: Double
  let cube: CubeLut?
}

/// A parsed Adobe/Resolve `.cube` 3D LUT in the layout Core Image expects:
/// RGBA float32 entries with red changing fastest, which is also the order
/// the `.cube` format stores its samples in.
struct CubeLut {
  static let maxFileBytes = 8 * 1024 * 1024

  let size: Int
  let data: Data

  private static let cacheLock = NSLock()
  private static var cache: [String: (modified: Date, lut: CubeLut)] = [:]

  static func load(path: String) throws -> CubeLut {
    let url = URL(fileURLWithPath: path)
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let modified = attributes[.modificationDate] as? Date ?? .distantPast
    let bytes = (attributes[.size] as? NSNumber)?.intValue ?? 0
    guard bytes <= maxFileBytes else {
      throw error("LUT file is too large. Maximum is 8 MB.")
    }
    cacheLock.lock()
    if let cached = cache[url.path], cached.modified == modified {
      cacheLock.unlock()
      return cached.lut
    }
    cacheLock.unlock()
    let lut = try parse(String(contentsOf: url, encoding: .utf8))
    cacheLock.lock()
    if cache.count >= 8 { cache.removeAll() }
    cache[url.path] = (modified, lut)
    cacheLock.unlock()
    return lut
  }

  static func parse(_ text: String) throws -> CubeLut {
    var size = 0
    var values: [Float] = []
    for rawLine in text.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.isEmpty || line.hasPrefix("#") { continue }
      let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
      guard let keyword = parts.first?.uppercased() else { continue }
      switch keyword {
      case "LUT_1D_SIZE":
        throw error("1D LUTs are not supported. Export a 3D .cube LUT.")
      case "LUT_3D_SIZE":
        guard parts.count >= 2, let parsed = Int(parts[1]), (2...65).contains(parsed) else {
          throw error("Only 3D LUT sizes from 2 to 65 are supported.")
        }
        size = parsed
        values.reserveCapacity(parsed * parsed * parsed * 4)
      case "TITLE", "DOMAIN_MIN", "DOMAIN_MAX", "LUT_3D_INPUT_RANGE":
        // Inputs are treated as 0...1 like the Dart renderer does.
        continue
      default:
        guard parts.count >= 3,
              let r = Float(parts[0]), let g = Float(parts[1]), let b = Float(parts[2]) else {
          throw error("Unexpected line in .cube file: \(line.prefix(40))")
        }
        values.append(contentsOf: [r, g, b, 1])
      }
    }
    guard size > 0 else { throw error("Missing LUT_3D_SIZE in .cube file.") }
    let expected = size * size * size
    guard values.count == expected * 4 else {
      throw error("Expected \(expected) LUT samples, found \(values.count / 4).")
    }
    let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
    return CubeLut(size: size, data: data)
  }

  static func error(_ message: String) -> NSError {
    NSError(domain: AquaMediaPipeline.errorDomain, code: 3, userInfo: [NSLocalizedDescriptionKey: message])
  }
}

private func double(_ values: [String: Any], key: String, fallback: Double) -> Double {
  if let number = values[key] as? NSNumber {
    return number.doubleValue
  }
  if let value = values[key] as? Double {
    return value
  }
  if let value = values[key] as? String, let parsed = Double(value) {
    return parsed
  }
  return fallback
}

private func optionalDouble(_ values: [String: Any], key: String) -> Double? {
  guard values[key] != nil else { return nil }
  return double(values, key: key, fallback: 0.0)
}

private func bool(_ values: [String: Any], key: String, fallback: Bool) -> Bool {
  if let value = values[key] as? Bool {
    return value
  }
  if let number = values[key] as? NSNumber {
    return number.boolValue
  }
  return fallback
}

private func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
  min(max(value, lower), upper)
}
