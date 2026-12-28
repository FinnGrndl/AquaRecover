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
      float detail,
      float strength,
      float waterBlueStart,
      float sceneStarvation
    ) {
      float sourceBlueGreen = max(0.004, max(source.g, source.b));
      float starvation = (sourceBlueGreen - source.r) / sourceBlueGreen;
      float starved = aquaEase(0.35, 0.75, starvation) * strength * step(0.004, max(source.g, source.b));
      float water = aquaEase(waterBlueStart, waterBlueStart + 0.30, source.b / max(0.004, source.g)) *
        aquaEase(0.55, 0.90, starvation) * (1.0 - detail * 0.55);
      float warm = clamp((sceneStarvation - starvation) / 0.25, 0.0, 1.0);
      vec3 weights = vec3(0.2126, 0.7152, 0.0722);
      float luma = dot(color, weights);
      float redCeiling = max(color.g, 0.0) * mix(1.05 + detail * 0.08 + warm * 0.40, 0.54, water) + 0.0078431;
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

  private static let baseRecoveryKernel = CIColorKernel(source: waterGuardSource + """
    kernel vec4 aquaBaseRecovery(
      __sample original,
      float meanR,
      float meanG,
      float meanB,
      float recovery,
      float redRecovery,
      float autoWhiteBalance,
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
      float lowMidLuma,
      float lowLuma,
      float highLuma,
      float guardStrength,
      float waterBlueStart,
      float sceneStarvation
    ) {
      float originalR = clamp(original.r, 0.0, 1.0);
      float originalG = clamp(original.g, 0.0, 1.0);
      float originalB = clamp(original.b, 0.0, 1.0);
      float blueGreen = max(originalG, originalB);
      float redDeficit = blueGreen <= 0.004 ? 0.0 : clamp((blueGreen - originalR) / 0.6470588, 0.0, 1.0);
      float blueDominance = clamp((originalB - originalR) / 0.7058824, 0.0, 1.0);
      float greenDominance = clamp((originalG - originalR) / 0.7058824, 0.0, 1.0);
      float maxOriginal = max(originalR, max(originalG, originalB));
      float minOriginal = min(originalR, min(originalG, originalB));
      float chroma = clamp((maxOriginal - minOriginal) / 0.5490196, 0.0, 1.0);
      float openWater = clamp(redDeficit * (0.58 * blueDominance + 0.42 * greenDominance) * chroma, 0.0, 1.0);

      float grayMean = (meanR + meanG + meanB) / 3.0;
      float redGreenRatio = meanR / max(0.004, meanG);
      float blueGreenRatio = meanB / max(0.004, meanG);
      float severeRedLoss = 1.0 - step(0.12, redGreenRatio);
      float blueNotDominant = severeRedLoss * (1.0 - step(meanG * 1.12, meanB));
      float rGain = mix(1.0, clamp(grayMean / max(0.004, meanR), 0.75, 2.05), clamp(autoWhiteBalance, 0.0, 1.0));
      float gGain = mix(1.0, clamp(grayMean / max(0.004, meanG), 0.82, 1.28), clamp(autoWhiteBalance * 0.45, 0.0, 1.0));
      float bGainMin = mix(0.58, 0.90, blueNotDominant);
      float bGainWeight = clamp(autoWhiteBalance * mix(0.62, 0.26, blueNotDominant), 0.0, 1.0);
      float bGain = mix(1.0, clamp(grayMean / max(0.004, meanB), bGainMin, 1.14), bGainWeight);

      float r = originalR;
      float g = originalG;
      float b = originalB;
      float correctionScale = clamp(recovery / 1.18, 0.0, 1.2711864);
      float highlightWeight = 1.0 - clamp(highlightProtection, 0.0, 1.0) * pow(maxOriginal, 2.0);
      float redLiftScale = mix(0.42, 0.18, openWater);
      r += clamp(recovery, 0.0, 1.5) * clamp(redRecovery, 0.0, 2.5) * redLiftScale * max(0.0, g - r) * (1.0 - r) * highlightWeight;
      b += clamp(recovery, 0.0, 1.5) * 0.10 * max(0.0, g - b) * (1.0 - b) * highlightWeight;

      float haze = min(g, b) * 0.08 * clamp(hazeReduction, 0.0, 1.0);
      r = max(0.0, r - haze * 0.25);
      g = max(0.0, g - haze);
      b = max(0.0, b - haze * 0.75);
      // Subjects that kept their red did not go through the scene's water.
      float castWeight = clamp(
        (blueGreen - originalR) / max(0.004, blueGreen) / max(0.025, sceneStarvation * 0.5) + 0.25, 0.0, 1.0
      );
      castWeight = max(castWeight, max(1.0 - step(0.05, sceneStarvation), 1.0 - step(0.004, blueGreen)));
      r *= mix(1.0, rGain, castWeight);
      g *= mix(1.0, gGain, castWeight);
      b *= mix(1.0, bGain, castWeight);

      float lumaBefore = max(0.004, dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722)));
      float lumaAfter = clamp((lumaBefore - lowLuma) / max(0.004, highLuma - lowLuma), 0.0, 1.0);
      float stretch = mix(
        clamp(contrastStretch, 0.0, 1.0),
        min(1.0, clamp(contrastStretch, 0.0, 1.0) + 0.06),
        clamp((blueGreenRatio - 1.20) / 0.18, 0.0, 1.0)
      );
      float lumaScale = mix(1.0, min(lumaAfter / lumaBefore, 2.4), stretch);
      r *= lumaScale;
      g *= lumaScale;
      b *= lumaScale;

      float lumaNow = dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722));
      float redDeficitNow = max(0.0, max(g, b) - r);
      float brightSurface = clamp((dot(vec3(originalR, originalG, originalB), vec3(0.2126, 0.7152, 0.0722)) - 0.1647059) / 0.5176471, 0.0, 1.0);
      float notPureWater = clamp(1.0 - openWater * 0.52, 0.18, 1.0);
      float cyanMaterial = clamp(redDeficit * brightSurface * notPureWater, 0.0, 1.0);
      float neutralize = clamp(clamp(recovery, 0.0, 1.5) * (0.38 + clamp(redRecovery, 0.0, 2.5) * 0.16) * cyanMaterial, 0.0, 0.74);
      r = mix(r, max(r, lumaNow + redDeficitNow * 0.18), neutralize);
      g = mix(g, mix(g, lumaNow, 0.22), neutralize * 0.70);
      b = mix(b, mix(b, lumaNow, 0.18), neutralize * 0.56);

      float contrastFactor = clamp(contrast, 0.1, 3.0);
      r = (r - 0.5) * contrastFactor + 0.5;
      g = (g - 0.5) * contrastFactor + 0.5;
      b = (b - 0.5) * contrastFactor + 0.5;

      float invGamma = 1.0 / clamp(gamma, 0.1, 3.0);
      r = pow(clamp(r, 0.0, 1.0), invGamma);
      g = pow(clamp(g, 0.0, 1.0), invGamma);
      b = pow(clamp(b, 0.0, 1.0), invGamma);

      float maxChannel = max(r, max(g, b));
      float luma = dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722));
      float effectiveSat = clamp(saturation, 0.0, 3.0) * (1.0 + clamp(vibrance, 0.0, 1.0) * (1.0 - clamp(maxChannel, 0.0, 1.0)));
      effectiveSat = mix(effectiveSat, min(effectiveSat, 0.96), openWater * 0.72 * correctionScale);
      r = luma + (r - luma) * effectiveSat;
      g = luma + (g - luma) * effectiveSat;
      b = luma + (b - luma) * effectiveSat;

      float tone = clamp(dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
      float shadowsLift = clamp(shadows, -1.0, 1.0) * 0.3529412 * pow(1.0 - tone, 2.0);
      float highlightsLift = clamp(highlights, -1.0, 1.0) * 0.3529412 * pow(tone, 2.0);
      float blackOffset = clamp(blackPoint, 0.0, 1.0) * 0.4705882;
      float exposureGain = pow(2.0, clamp(exposure, -1.0, 1.0));
      float brightnessOffset = clamp(brightness, -1.0, 1.0) * 0.2745098;
      r = (r + shadowsLift + highlightsLift - blackOffset) * exposureGain + brightnessOffset;
      g = (g + shadowsLift + highlightsLift - blackOffset) * exposureGain + brightnessOffset;
      b = (b + shadowsLift + highlightsLift - blackOffset) * exposureGain + brightnessOffset;

      float darkBlueSceneLift = clamp((0.2156863 - lowMidLuma) / 0.1176471, 0.0, 1.0) * clamp((blueGreenRatio - 1.25) / 0.20, 0.0, 1.0) * clamp((0.14 - redGreenRatio) / 0.14, 0.0, 1.0) * correctionScale;
      float darkTone = clamp(dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
      float darkLift = darkBlueSceneLift * (0.0705882 + 0.4941176 * pow(darkTone, 1.42));
      r += darkLift * 1.20;
      g += darkLift * 1.04;
      b += darkLift * 0.88;

      float shallowLift = blueNotDominant * (1.0 - step(0.3215686, lowMidLuma)) * 0.0392157 * pow(clamp(dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722)), 0.0, 1.0), 2.2) * correctionScale;
      r += shallowLift * 1.04;
      g += shallowLift;
      b += shallowLift;
      float shallowWaterLiftScene = blueNotDominant * clamp((0.3215686 - lowMidLuma) / 0.1176471, 0.0, 1.0) * clamp((1.20 - blueGreenRatio) / 0.25, 0.0, 1.0) * correctionScale;
      float waterTone = clamp(dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
      float waterLift = shallowWaterLiftScene * openWater * (0.0274510 + 0.1098039 * pow(1.0 - waterTone, 1.25));
      r += waterLift * 0.52;
      g += waterLift * 0.90;
      b += waterLift * 1.18;

      float brightShallowDim = blueNotDominant * clamp((lowMidLuma - 0.2980392) / 0.1411765, 0.0, 1.0) * clamp((1.20 - blueGreenRatio) / 0.25, 0.0, 1.0) * correctionScale;
      float dimTone = clamp(dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
      float dim = brightShallowDim * (0.1333333 + 0.2274510 * pow(dimTone, 1.25));
      r -= dim * 1.08;
      g -= dim;
      b -= dim * 0.86;

      float surfaceMask = 1.0 - aquaEase(1.02, 1.22, originalB / max(0.004, originalG));
      float surfaceRedTarget = min(g, b) * 0.94;
      float inputRedLoss = clamp((min(originalG, originalB) - originalR) / 0.5098039, 0.0, 1.0);
      float neutralWeight = clamp((0.18 + inputRedLoss * 0.62) * (1.0 - openWater * 0.25), 0.0, 0.82) * correctionScale;
      r = mix(r, max(r, surfaceRedTarget), surfaceMask * neutralWeight);

      float shallowChromaLuma = dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722));
      float shallowChromaBoost = 1.0 + brightShallowDim * 0.62;
      r = shallowChromaLuma + (r - shallowChromaLuma) * shallowChromaBoost;
      g = shallowChromaLuma + (g - shallowChromaLuma) * shallowChromaBoost;
      b = shallowChromaLuma + (b - shallowChromaLuma) * shallowChromaBoost;

      float materialWarm = clamp(brightShallowDim * cyanMaterial * (1.0 - openWater * 0.55), 0.0, 1.0);
      r *= 1.0 + materialWarm * 0.72;
      g *= 1.0 + materialWarm * 0.08;
      b *= 1.0 - materialWarm * 0.44;
      float warmedLuma = dot(vec3(r, g, b), vec3(0.2126, 0.7152, 0.0722));
      float warmScale = shallowChromaLuma / max(0.004, warmedLuma);
      r *= warmScale;
      g *= warmScale;
      b *= warmScale;

      float pureWaterCeiling = mix(1.32, 0.74, openWater);
      float materialCeiling = mix(pureWaterCeiling, 1.05, cyanMaterial * 0.92);
      float redCeiling = max(g, b) * materialCeiling + 0.0470588;
      r = mix(r, min(r, redCeiling), openWater * 0.78 * correctionScale);

      vec3 guarded = aquaWaterGuard(
        vec3(originalR, originalG, originalB), vec3(r, g, b), 0.0, guardStrength, waterBlueStart, sceneStarvation
      );
      return vec4(clamp(guarded, vec3(0.0), vec3(1.0)), original.a);
    }
  """)

  private static let retinexFusionKernel = CIColorKernel(source: waterGuardSource + """
    kernel vec4 aquaRetinexFusion(
      __sample original,
      __sample current,
      __sample smallBlur,
      __sample mediumBlur,
      __sample largeBlur,
      __sample localRgb,
      float redGreenRatio,
      float blueGreenRatio,
      float recovery,
      float lowMidLuma,
      float guardStrength,
      float waterBlueStart,
      float sceneStarvation
    ) {
      float originalR = clamp(original.r, 0.0, 1.0);
      float originalG = clamp(original.g, 0.0, 1.0);
      float originalB = clamp(original.b, 0.0, 1.0);
      float openBlueGreen = max(originalG, originalB);
      float redDeficit = openBlueGreen <= 0.004 ? 0.0 : clamp((openBlueGreen - originalR) / 0.6470588, 0.0, 1.0);
      float blueDominance = clamp((originalB - originalR) / 0.7058824, 0.0, 1.0);
      float greenDominance = clamp((originalG - originalR) / 0.7058824, 0.0, 1.0);
      float maxOriginal = max(originalR, max(originalG, originalB));
      float minOriginal = min(originalR, min(originalG, originalB));
      float chroma = clamp((maxOriginal - minOriginal) / 0.5490196, 0.0, 1.0);
      float openWater = clamp(redDeficit * (0.58 * blueDominance + 0.42 * greenDominance) * chroma, 0.0, 1.0);

      float luma = dot(current.rgb, vec3(0.2126, 0.7152, 0.0722));
      float smallLuma = dot(smallBlur.rgb, vec3(0.2126, 0.7152, 0.0722));
      float mediumLuma = dot(mediumBlur.rgb, vec3(0.2126, 0.7152, 0.0722));
      float largeLuma = dot(largeBlur.rgb, vec3(0.2126, 0.7152, 0.0722));
      float smallDetail = luma - smallLuma;
      float mediumDetail = luma - mediumLuma;
      float largeDetail = luma - largeLuma;
      float localContrast = clamp(smallDetail * 0.12 + mediumDetail * 0.32 + largeDetail * 0.56, -0.45, 0.45);
      float texture = clamp(abs(smallDetail) * 5.5 + abs(mediumDetail) * 3.0, 0.0, 1.0);

      float blueScene = clamp((blueGreenRatio - 1.08) / 0.34, 0.0, 1.0);
      float darkBlueDepth = clamp((0.2274510 - lowMidLuma) / 0.1058824, 0.0, 1.0);
      float redLossScene = clamp((0.22 - redGreenRatio) / 0.20, 0.0, 1.0);
      float waterSuppression = 1.0 - openWater * mix(0.88, 0.28, texture);
      float material = clamp(redDeficit * (0.14 + texture * 1.72) * waterSuppression * mix(0.38, 1.0, redLossScene), 0.0, 1.0);
      if (material <= 0.002 && abs(localContrast) <= 0.01) {
        return current;
      }

      float localTone = localContrast * (18.0 + 42.0 * material) / 255.0 * (1.0 - openWater * 0.45);
      float hazeLift = material * clamp(1.0 - luma, 0.0, 1.0) * mix(0.2, 13.0, max(blueScene, redLossScene * 0.35)) / 255.0;
      float targetLuma = clamp(luma + localTone + hazeLift, 0.0, 1.0);
      float targetRg = mix(1.00, mix(0.90, 0.84, darkBlueDepth), blueScene);
      float targetBg = mix(0.96, mix(1.08, 1.15, darkBlueDepth), blueScene);
      float targetG = targetLuma / max(0.001, 0.2126 * targetRg + 0.7152 + 0.0722 * targetBg);
      vec3 target = vec3(targetG * targetRg, targetG, targetG * targetBg);

      float localGray = (localRgb.r + localRgb.g + localRgb.b) / 3.0;
      float retinexPower = mix(0.52, 0.72, blueScene) * (0.82 + clamp(recovery, 0.0, 1.5) * 0.12);
      vec3 retinex;
      retinex.r = current.r * pow(clamp(localGray / max(0.012, localRgb.r), 0.72, 1.52), retinexPower);
      retinex.g = current.g * pow(clamp(localGray / max(0.012, localRgb.g), 0.78, 1.28), retinexPower * 0.82);
      retinex.b = current.b * pow(clamp(localGray / max(0.012, localRgb.b), 0.68, 1.24), retinexPower);
      float warmBias = clamp(material * (0.32 + texture * 0.68) * mix(0.48, 1.0, redLossScene), 0.0, 1.0);
      retinex.r *= 1.0 + warmBias * mix(0.08, mix(0.10, 0.085, darkBlueDepth), blueScene);
      retinex.g *= 1.0 - warmBias * 0.015;
      retinex.b *= 1.0 - warmBias * mix(0.04, mix(0.055, 0.045, darkBlueDepth), blueScene);
      float retinexLuma = dot(retinex, vec3(0.2126, 0.7152, 0.0722));
      if (retinexLuma > 0.004) {
        retinex *= targetLuma / retinexLuma;
      }

      vec3 fusedTarget = mix(target, retinex, 0.68);
      float amount = clamp(0.46 + clamp(recovery, 0.0, 1.5) * 0.28, 0.0, 0.88);
      float chromaWeight = clamp(material * amount * (0.56 + texture * 0.44), 0.0, 0.66);
      float lumaWeight = clamp((material * 0.24 + texture * 0.10) * (1.0 - openWater * 0.55), 0.0, 0.32);
      vec3 rgb = mix(current.rgb, fusedTarget, chromaWeight);
      float adjustedLuma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
      if (adjustedLuma > 0.004) {
        rgb *= mix(1.0, targetLuma / adjustedLuma, lumaWeight);
      }
      float brightSandWarm = clamp(blueScene * redLossScene * redDeficit * (1.0 - texture * 0.28) * (1.0 - openWater * 0.32) * clamp((luma - 0.42) / 0.34, 0.0, 1.0), 0.0, 1.0);
      float blueMaterialWarm = clamp(
        blueScene * redLossScene * redDeficit * (0.20 + texture * 0.62) * (1.0 - openWater * 0.72) * clamp((luma - 0.18) / 0.54, 0.0, 1.0) +
        brightSandWarm * 0.24,
        0.0,
        1.0
      );
      float preserveLuma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
      rgb.r *= 1.0 + blueMaterialWarm * mix(0.36, 0.28, darkBlueDepth);
      rgb.g *= 1.0 + blueMaterialWarm * mix(0.05, 0.04, darkBlueDepth);
      rgb.b *= 1.0 - blueMaterialWarm * mix(0.24, 0.17, darkBlueDepth);
      float blueWarmLuma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
      if (blueWarmLuma > 0.004) {
        rgb *= preserveLuma / blueWarmLuma;
      }
      rgb = aquaWaterGuard(
        vec3(originalR, originalG, originalB), rgb, texture, guardStrength, waterBlueStart, sceneStarvation
      );
      return vec4(clamp(rgb, vec3(0.0), vec3(1.0)), current.a);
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
      output = applyRetinexFusion(
        original: original,
        corrected: output,
        extent: extent,
        settings: settings,
        sceneStats: sceneStats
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
    return kernel.apply(
      extent: extent,
      arguments: [
        image,
        sceneStats.meanRUnit,
        sceneStats.meanGUnit,
        sceneStats.meanBUnit,
        clamp(settings.recovery, 0.0, 1.5),
        clamp(settings.redRecovery, 0.0, 2.5),
        clamp(settings.autoWhiteBalance, 0.0, 1.0),
        clamp(settings.contrastStretch, 0.0, 1.0),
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
        sceneStats.lowMidLumaUnit,
        sceneStats.lowLuma / 255.0,
        sceneStats.highLuma / 255.0,
        waterGuardStrength(settings),
        sceneStats.waterBlueStart,
        sceneStats.redStarvation,
      ]
    )?.cropped(to: extent) ?? image
  }

  private func applyRetinexFusion(
    original: CIImage,
    corrected: CIImage,
    extent: CGRect,
    settings: VideoSettings,
    sceneStats: VideoSceneStats
  ) -> CIImage {
    guard let kernel = Self.retinexFusionKernel else { return corrected }
    let shortSide = max(8.0, min(extent.width, extent.height))
    let smallBlur = blurred(corrected, extent: extent, radius: max(1.0, shortSide / 70.0))
    let mediumBlur = blurred(corrected, extent: extent, radius: max(2.0, shortSide / 36.0))
    let largeBlur = blurred(corrected, extent: extent, radius: max(3.0, shortSide / 18.0))
    return kernel.apply(
      extent: extent,
      arguments: [
        original,
        corrected,
        smallBlur,
        mediumBlur,
        largeBlur,
        largeBlur,
        sceneStats.redGreenRatio,
        sceneStats.blueGreenRatio,
        clamp(settings.recovery, 0.0, 1.5),
        sceneStats.lowMidLumaUnit,
        waterGuardStrength(settings),
        sceneStats.waterBlueStart,
        sceneStats.redStarvation,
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

/// Colour sums and a luma histogram over one or more sampled frames.
private struct SceneSamples {
  private var sumR = 0.0
  private var sumG = 0.0
  private var sumB = 0.0
  private var count = 0
  private var lumaHistogram = [Int](repeating: 0, count: 256)

  mutating func add(r: Int, g: Int, b: Int) {
    sumR += Double(r)
    sumG += Double(g)
    sumB += Double(b)
    let luma = (0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)).rounded()
    lumaHistogram[min(255, max(0, Int(luma)))] += 1
    count += 1
  }

  mutating func add(_ other: SceneSamples) {
    sumR += other.sumR
    sumG += other.sumG
    sumB += other.sumB
    count += other.count
    for index in lumaHistogram.indices {
      lumaHistogram[index] += other.lumaHistogram[index]
    }
  }

  /// Nil when no frame could be read.
  var stats: VideoSceneStats? {
    guard count > 0 else { return nil }
    return VideoSceneStats(
      meanR: sumR / Double(count),
      meanG: sumG / Double(count),
      meanB: sumB / Double(count),
      lowMidLuma: percentile(0.10),
      lowLuma: percentile(0.01),
      highLuma: percentile(0.995)
    )
  }

  private func percentile(_ fraction: Double) -> Double {
    let target = max(1, Int((Double(count) * fraction).rounded()))
    var running = 0
    for (index, bin) in lumaHistogram.enumerated() {
      running += bin
      if running >= target { return Double(index) }
    }
    return Double(lumaHistogram.count - 1)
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

struct VideoSceneStats {
  static let fallback = VideoSceneStats(
    meanR: 80.0, meanG: 112.0, meanB: 150.0, lowMidLuma: 55.0, lowLuma: 0.0, highLuma: 255.0
  )

  init(
    meanR: Double,
    meanG: Double,
    meanB: Double,
    lowMidLuma: Double,
    lowLuma: Double,
    highLuma: Double
  ) {
    self.meanR = max(1.0, meanR)
    self.meanG = max(1.0, meanG)
    self.meanB = max(1.0, meanB)
    self.lowMidLuma = min(255.0, max(0.0, lowMidLuma))
    // Without a tonal range there is nothing to stretch.
    let hasRange = highLuma > lowLuma
    self.lowLuma = hasRange ? lowLuma : 0.0
    self.highLuma = hasRange ? highLuma : 255.0
  }

  let meanR: Double
  let meanG: Double
  let meanB: Double
  let lowMidLuma: Double
  let lowLuma: Double
  let highLuma: Double

  func blended(with other: VideoSceneStats, amount: Double) -> VideoSceneStats {
    func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * amount }
    return VideoSceneStats(
      meanR: mix(meanR, other.meanR),
      meanG: mix(meanG, other.meanG),
      meanB: mix(meanB, other.meanB),
      lowMidLuma: mix(lowMidLuma, other.lowMidLuma),
      lowLuma: mix(lowLuma, other.lowLuma),
      highLuma: mix(highLuma, other.highLuma)
    )
  }

  var meanRUnit: Double { meanR / 255.0 }
  var meanGUnit: Double { meanG / 255.0 }
  var meanBUnit: Double { meanB / 255.0 }
  var lowMidLumaUnit: Double { lowMidLuma / 255.0 }
  var redGreenRatio: Double { meanR / max(1.0, meanG) }
  var blueGreenRatio: Double { meanB / max(1.0, meanG) }

  /// How much red the average pixel lacks relative to green or blue, 0 to 1.
  var redStarvation: Double { clamp(1.0 - meanR / max(1.0, max(meanG, meanB)), 0.0, 1.0) }

  /// Blue/green ratio from which red-starved pixels start to count as water.
  var waterBlueStart: Double { clamp(blueGreenRatio * 0.98, 1.0, 1.14) }
}

struct VideoSettings {
  init(_ values: [String: Any]) {
    recovery = double(values, key: "recovery", fallback: 1.18)
    redRecovery = double(values, key: "redRecovery", fallback: 1.24)
    autoWhiteBalance = double(values, key: "autoWhiteBalance", fallback: 0.76)
    contrastStretch = double(values, key: "contrastStretch", fallback: 0.52)
    contrast = double(values, key: "contrast", fallback: 1.04)
    gamma = double(values, key: "gamma", fallback: 0.98)
    saturation = double(values, key: "saturation", fallback: 0.88)
    vibrance = double(values, key: "vibrance", fallback: 0.06)
    clarity = double(values, key: "clarity", fallback: 0.18)
    sharpness = double(values, key: "sharpness", fallback: 0.18)
    hazeReduction = double(values, key: "hazeReduction", fallback: 0.14)
    highlightProtection = double(values, key: "highlightProtection", fallback: 0.55)
    hue = double(values, key: "hue", fallback: 0.0)
    brightness = double(values, key: "brightness", fallback: 0.0)
    exposure = double(values, key: "exposure", fallback: -0.04)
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
