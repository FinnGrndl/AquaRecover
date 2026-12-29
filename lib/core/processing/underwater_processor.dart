import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../models/restoration_settings.dart';
import 'water_colour_model.dart';

enum RestorationRenderQuality { export, preview }

extension on RestorationRenderQuality {
  int get fusionGuideDimension => switch (this) {
    RestorationRenderQuality.export => 420,
    RestorationRenderQuality.preview => 180,
  };

  double get detailScale => switch (this) {
    RestorationRenderQuality.export => 1.0,
    RestorationRenderQuality.preview => 0.0,
  };
}

class UnderwaterProcessor {
  const UnderwaterProcessor();
  static const maxDimension = 16384;
  static const maxPixels = 120000000;

  Uint8List restoreEncodedImage(
    Uint8List bytes,
    RestorationSettings settings, {
    bool outputPng = false,
  }) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException('Could not decode image bytes.');
    }
    final restored = restoreImage(decoded, settings);
    if (outputPng) return Uint8List.fromList(img.encodePng(restored));
    return Uint8List.fromList(
      img.encodeJpg(
        restored,
        quality: settings.jpegQuality.clamp(1, 100).toInt(),
      ),
    );
  }

  img.Image restoreImage(
    img.Image source,
    RestorationSettings settings, {
    RestorationRenderQuality quality = RestorationRenderQuality.export,
  }) {
    _validateImageSize(source);
    if (settings.isIdentity) return source.clone();
    final src = _Rgba8.of(source);
    final width = src.width;
    final height = src.height;
    final stats = _ImageStats.from(src);
    final output = img.Image(width: width, height: height, numChannels: 4);
    final out = output.data!.toUint8List();
    final plan = _CorrectionPlan.from(settings, stats, width, height);
    plan.correctRows(src.bytes, 0, out, 0, 0, height);
    final fused = _localContrast(src, output, settings, quality);
    _applyWhiteBalance(fused.data!.toUint8List(), settings);
    return _applyDetail(fused, settings, quality);
  }

  /// Same result as [restoreImage], computed in horizontal bands on worker
  /// isolates. Large exports scale with the available CPU cores; small images
  /// and single-core devices fall back to the synchronous path.
  Future<img.Image> restoreImageInParallel(
    img.Image source,
    RestorationSettings settings, {
    RestorationRenderQuality quality = RestorationRenderQuality.export,
    int? workers,
  }) async {
    _validateImageSize(source);
    final bandCount = parallelBandCount(
      source.width * source.height,
      processors: workers ?? Platform.numberOfProcessors,
    );
    if (settings.isIdentity || bandCount <= 1) {
      return restoreImage(source, settings, quality: quality);
    }
    final src = _Rgba8.of(source);
    final width = src.width;
    final height = src.height;
    final rowBytes = width * 4;
    final stats = _ImageStats.from(src);
    final bands = _bands(height, bandCount);

    final correctionPlan = _CorrectionPlan.from(settings, stats, width, height);
    final output = img.Image(width: width, height: height, numChannels: 4);
    final corrected = output.data!.toUint8List();
    await Future.wait([
      for (final band in bands)
        _correctBand(
          correctionPlan,
          TransferableTypedData.fromList([
            Uint8List.sublistView(
              src.bytes,
              band.$1 * rowBytes,
              band.$2 * rowBytes,
            ),
          ]),
          band.$1,
          band.$2,
        ).then(
          (rows) =>
              corrected.setRange(band.$1 * rowBytes, band.$2 * rowBytes, rows),
        ),
    ]);

    if (width >= 8 && height >= 8) {
      final guide = _FusionGuide.from(
        output,
        maxGuideDimension: quality.fusionGuideDimension,
      );
      final guideX = _FusionGuide.positions(width, guide.width);
      final guideY = _FusionGuide.positions(height, guide.height);
      final fusionPlan = _FusionPlan.from(settings, width);
      await Future.wait([
        for (final band in bands)
          _fuseBand(
            fusionPlan,
            TransferableTypedData.fromList([
              Uint8List.sublistView(
                src.bytes,
                band.$1 * rowBytes,
                band.$2 * rowBytes,
              ),
            ]),
            TransferableTypedData.fromList([
              Uint8List.sublistView(
                corrected,
                band.$1 * rowBytes,
                band.$2 * rowBytes,
              ),
            ]),
            guide,
            guideX,
            guideY,
            band.$1,
            band.$2,
          ).then(
            (rows) => corrected.setRange(
              band.$1 * rowBytes,
              band.$2 * rowBytes,
              rows,
            ),
          ),
      ]);
    }
    _applyWhiteBalance(corrected, settings);
    return _applyDetail(output, settings, quality);
  }

  /// Bakes the per-pixel colour stage of [settings] into a `size`³ lattice.
  ///
  /// Scene statistics come from [sceneSample] (for video, a few frames
  /// stacked into one image), so the baked table matches what [restoreImage]
  /// does to flat image regions of that scene. Spatial stages — Retinex
  /// fusion, sharpening, and the vignette — are not representable in a colour
  /// table and are left out. Returns `size`³ RGB byte triples in `.cube` order
  /// (red changes fastest).
  Uint8List bakeColorLattice(
    img.Image sceneSample,
    RestorationSettings settings, {
    int size = 33,
  }) {
    if (size < 2 || size > 65) {
      throw RangeError.range(size, 2, 65, 'size');
    }
    final lattice = Uint8List(size * size * size * 3);
    for (var i = 0, b = 0; b < size; b++) {
      for (var g = 0; g < size; g++) {
        for (var r = 0; r < size; r++, i += 3) {
          lattice[i] = (r * 255 / (size - 1)).round();
          lattice[i + 1] = (g * 255 / (size - 1)).round();
          lattice[i + 2] = (b * 255 / (size - 1)).round();
        }
      }
    }
    final colourSettings = settings.copyWith(vignette: 0);
    if (colourSettings.isIdentity) return lattice;

    final source = Uint8List(size * size * size * 4);
    for (var i = 0, o = 0; i < lattice.length; i += 3, o += 4) {
      source[o] = lattice[i];
      source[o + 1] = lattice[i + 1];
      source[o + 2] = lattice[i + 2];
      source[o + 3] = 255;
    }
    final out = Uint8List(source.length);
    _CorrectionPlan.from(
      colourSettings,
      _ImageStats.from(_Rgba8.of(sceneSample)),
      size,
      size * size,
    ).correctRows(source, 0, out, 0, 0, size * size);
    _applyWhiteBalance(out, colourSettings);
    for (var i = 0, o = 0; i < lattice.length; i += 3, o += 4) {
      lattice[i] = out[o];
      lattice[i + 1] = out[o + 1];
      lattice[i + 2] = out[o + 2];
    }
    return lattice;
  }

  /// The [RestorationSettings.temperature] and [RestorationSettings.tint]
  /// that make a source colour come out neutral grey, for a "tap something
  /// that should be white" picker.
  ///
  /// [r], [g], [b] are the original colour of the tapped area; it goes
  /// through the colour stage of [settings] for the scene in [sceneSample]
  /// (as in [bakeColorLattice]), and the white balance then cancels whatever
  /// cast remains. Values are clamped to the slider range, so very strong
  /// casts are only partly removed.
  ({double temperature, double tint}) neutralBalance(
    img.Image sceneSample,
    RestorationSettings settings,
    int r,
    int g,
    int b,
  ) {
    final colourSettings = settings.copyWith(
      vignette: 0,
      temperature: 0,
      tint: 0,
    );
    var cr = r.toDouble();
    var cg = g.toDouble();
    var cb = b.toDouble();
    if (!colourSettings.isIdentity) {
      final out = Uint8List(4);
      _CorrectionPlan.from(
        colourSettings,
        _ImageStats.from(_Rgba8.of(sceneSample)),
        1,
        1,
      ).correctRows(Uint8List.fromList([r, g, b, 255]), 0, out, 0, 0, 1);
      cr = out[0].toDouble();
      cg = out[1].toDouble();
      cb = out[2].toDouble();
    }
    cr = math.max(1.0, cr);
    cg = math.max(1.0, cg);
    cb = math.max(1.0, cb);
    const range = RestorationSettings.whiteBalanceRange;
    final temperature = _clampD((cb - cr) / (range * (cr + cb)), -1.0, 1.0);
    final grey =
        (cr * (1 + range * temperature) + cb * (1 - range * temperature)) / 2;
    final tint = _clampD((1 - grey / cg) / range, -1.0, 1.0);
    return (temperature: temperature, tint: tint);
  }

  /// Applies the final white-balance gains to RGBA [bytes] in place.
  static void _applyWhiteBalance(
    Uint8List bytes,
    RestorationSettings settings,
  ) {
    if (!settings.hasWhiteBalance) return;
    final gains = settings.whiteBalanceGains;
    final lr = Uint8List(256);
    final lg = Uint8List(256);
    final lb = Uint8List(256);
    for (var v = 0; v < 256; v++) {
      lr[v] = _byte(v * gains.r);
      lg[v] = _byte(v * gains.g);
      lb[v] = _byte(v * gains.b);
    }
    for (var i = 0; i < bytes.length; i += 4) {
      bytes[i] = lr[bytes[i]];
      bytes[i + 1] = lg[bytes[i + 1]];
      bytes[i + 2] = lb[bytes[i + 2]];
    }
  }

  /// How many bands [restoreImageInParallel] uses for [pixels] on a machine
  /// with [processors] cores. Below ~1.5 MP the isolate hand-off costs more
  /// than it saves.
  static int parallelBandCount(int pixels, {required int processors}) {
    if (pixels < 1500000 || processors <= 1) return 1;
    final byWork = (pixels / 1000000).ceil();
    return math.max(1, math.min(math.min(processors, 8), byWork));
  }

  static List<(int, int)> _bands(int height, int count) {
    final bands = <(int, int)>[];
    for (var i = 0; i < count; i++) {
      final start = height * i ~/ count;
      final end = height * (i + 1) ~/ count;
      if (end > start) bands.add((start, end));
    }
    return bands;
  }

  // These helpers keep each worker closure's captured state to its own
  // arguments, so only the band's rows are copied to the worker isolate.
  static Future<Uint8List> _correctBand(
    _CorrectionPlan plan,
    TransferableTypedData input,
    int yStart,
    int yEnd,
  ) async {
    final result = await Isolate.run(() {
      final rows = input.materialize().asUint8List();
      final out = Uint8List((yEnd - yStart) * plan.width * 4);
      plan.correctRows(rows, yStart, out, yStart, yStart, yEnd);
      return TransferableTypedData.fromList([out]);
    }, debugName: 'AquaRecover correction band');
    return result.materialize().asUint8List();
  }

  static Future<Uint8List> _fuseBand(
    _FusionPlan plan,
    TransferableTypedData source,
    TransferableTypedData corrected,
    _FusionGuide guide,
    Float64List guideX,
    Float64List guideY,
    int yStart,
    int yEnd,
  ) async {
    final result = await Isolate.run(() {
      final src = source.materialize().asUint8List();
      final dst = corrected.materialize().asUint8List();
      plan.fuseRows(
        src,
        yStart,
        dst,
        yStart,
        guide,
        guideX,
        guideY,
        yStart,
        yEnd,
      );
      return TransferableTypedData.fromList([dst]);
    }, debugName: 'AquaRecover fusion band');
    return result.materialize().asUint8List();
  }

  static img.Image _applyDetail(
    img.Image image,
    RestorationSettings settings,
    RestorationRenderQuality quality,
  ) {
    final detail =
        _clampD(settings.sharpness + settings.clarity * 0.75, 0.0, 1.2) *
        quality.detailScale;
    return detail <= 0.001 ? image : _unsharp3x3(image, detail);
  }

  static void _validateImageSize(img.Image image) {
    if (image.width <= 0 || image.height <= 0) {
      throw const FormatException('Image dimensions are invalid.');
    }
    if (image.width > maxDimension || image.height > maxDimension) {
      throw FormatException(
        'Images must be at most ${maxDimension}x$maxDimension.',
      );
    }
    if (image.width * image.height > maxPixels) {
      throw FormatException(
        'Image is too large. Maximum is $maxPixels pixels.',
      );
    }
  }

  static img.Image _unsharp3x3(img.Image source, double amount) {
    if (source.width < 3 || source.height < 3) return source;
    final sourceData = source.data;
    if (source.format == img.Format.uint8 &&
        sourceData != null &&
        source.numChannels >= 3) {
      final out = source.clone();
      final outData = out.data;
      if (outData != null &&
          outData.lengthInBytes == sourceData.lengthInBytes) {
        final src = sourceData.toUint8List();
        final dst = outData.toUint8List();
        final channels = source.numChannels;
        final stride = sourceData.rowStride;
        for (var y = 1; y < source.height - 1; y++) {
          final row = y * stride;
          final prevRow = row - stride;
          final nextRow = row + stride;
          for (var x = 1; x < source.width - 1; x++) {
            final index = row + x * channels;
            final left = index - channels;
            final right = index + channels;
            final top = prevRow + x * channels;
            final bottom = nextRow + x * channels;
            final topLeft = top - channels;
            final topRight = top + channels;
            final bottomLeft = bottom - channels;
            final bottomRight = bottom + channels;
            for (var channel = 0; channel < 3; channel++) {
              final i = index + channel;
              final sum =
                  src[topLeft + channel] +
                  src[top + channel] +
                  src[topRight + channel] +
                  src[left + channel] +
                  src[i] +
                  src[right + channel] +
                  src[bottomLeft + channel] +
                  src[bottom + channel] +
                  src[bottomRight + channel];
              dst[i] = _byte(src[i] + (src[i] - sum / 9.0) * amount);
            }
          }
        }
        return out;
      }
    }
    final out = source.clone();
    for (var y = 1; y < source.height - 1; y++) {
      for (var x = 1; x < source.width - 1; x++) {
        var sumR = 0.0, sumG = 0.0, sumB = 0.0;
        for (var yy = -1; yy <= 1; yy++) {
          for (var xx = -1; xx <= 1; xx++) {
            final p = source.getPixel(x + xx, y + yy);
            sumR += p.r.toDouble();
            sumG += p.g.toDouble();
            sumB += p.b.toDouble();
          }
        }
        final center = source.getPixel(x, y);
        out.setPixelRgba(
          x,
          y,
          _byte(center.r + (center.r - sumR / 9.0) * amount),
          _byte(center.g + (center.g - sumG / 9.0) * amount),
          _byte(center.b + (center.b - sumB / 9.0) * amount),
          center.a.toInt(),
        );
      }
    }
    return out;
  }

  /// The luminance-preserving hue rotation matrix, computed once per image.
  static Float64List _hueMatrix(double radians) {
    final cosA = math.cos(radians);
    final sinA = math.sin(radians);
    return Float64List.fromList([
      .213 + cosA * .787 - sinA * .213,
      .715 - cosA * .715 - sinA * .715,
      .072 - cosA * .072 + sinA * .928,
      .213 - cosA * .213 + sinA * .143,
      .715 + cosA * .285 + sinA * .140,
      .072 - cosA * .072 - sinA * .283,
      .213 - cosA * .213 - sinA * .787,
      .715 - cosA * .715 + sinA * .715,
      .072 + cosA * .928 + sinA * .072,
    ]);
  }

  static double _bufferLuma(Uint8List data, int index) =>
      0.2126 * data[index] +
      0.7152 * data[index + 1] +
      0.0722 * data[index + 2];

  static double _luma(double r, double g, double b) =>
      0.2126 * r + 0.7152 * g + 0.0722 * b;

  static img.Image _localContrast(
    _Rgba8 source,
    img.Image corrected,
    RestorationSettings settings,
    RestorationRenderQuality quality,
  ) {
    if (corrected.width < 8 || corrected.height < 8) return corrected;
    final guide = _FusionGuide.from(
      corrected,
      maxGuideDimension: quality.fusionGuideDimension,
    );
    // Each pixel only reads its own corrected value, so the fusion can update
    // the corrected buffer in place instead of cloning it.
    final out = corrected;
    final dst = corrected.data!.toUint8List();
    final src = source.bytes;
    final width = corrected.width;
    final height = corrected.height;
    final guideX = _FusionGuide.positions(width, guide.width);
    final guideY = _FusionGuide.positions(height, guide.height);
    final plan = _FusionPlan.from(settings, width);
    plan.fuseRows(src, 0, dst, 0, guide, guideX, guideY, 0, height);
    return out;
  }

  static double _mix(double a, double b, double t) =>
      a + (b - a) * (t < 0.0 ? 0.0 : (t > 1.0 ? 1.0 : t));
  static double _unit(double v) => _clampD((v / 255.0), 0.0, 1.0);
  static int _byte(double v) {
    final rounded = v.round();
    return rounded < 0 ? 0 : (rounded > 255 ? 255 : rounded);
  }
}

/// A double-only clamp; `num.clamp` is noticeably slower in hot loops.
double _clampD(double value, double lower, double upper) =>
    value < lower ? lower : (value > upper ? upper : value);

/// Eases from 0 at [from] to 1 at [to].
double _smoothstep(double from, double to, double value) {
  final t = _clampD((value - from) / (to - from), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

/// The blurred brightness of a corrected picture, on a small grid.
///
/// Sampled with bilinear blending, so the grid never shows in the result.
class _FusionGuide {
  const _FusionGuide(this.width, this.height, this.surround);

  final int width;
  final int height;
  final Float64List surround;

  factory _FusionGuide.from(
    img.Image corrected, {
    required int maxGuideDimension,
  }) {
    final scale = math.min(
      1.0,
      maxGuideDimension / math.max(corrected.width, corrected.height),
    );
    final small = scale < 1.0
        ? img.copyResize(
            corrected,
            width: math.max(2, (corrected.width * scale).round()),
            height: math.max(2, (corrected.height * scale).round()),
            interpolation: img.Interpolation.average,
          )
        : corrected;
    final width = small.width;
    final height = small.height;
    final bytes = small.data!.toUint8List();
    final luma = Float64List(width * height);
    for (var i = 0; i < luma.length; i++) {
      luma[i] = UnderwaterProcessor._bufferLuma(bytes, i * 4);
    }
    // Two box blurs are close to a Gaussian and leave no visible halo edges.
    final radius = math.max(1, math.min(width, height) ~/ 24);
    final once = _boxBlur(luma, width, height, radius);
    return _FusionGuide(width, height, _boxBlur(once, width, height, radius));
  }

  /// Positions of [length] source pixels on a guide axis.
  static Float64List positions(int length, int guideLength) =>
      Float64List.fromList([
        for (var i = 0; i < length; i++)
          _clampD(
            (i + 0.5) * guideLength / length - 0.5,
            0.0,
            guideLength - 1.0,
          ),
      ]);

  double at(double x, double y) {
    final x0 = x.toInt(), y0 = y.toInt();
    final x1 = x0 + 1 < width ? x0 + 1 : x0;
    final y1 = y0 + 1 < height ? y0 + 1 : y0;
    final fx = x - x0, fy = y - y0;
    final top =
        surround[y0 * width + x0] * (1 - fx) + surround[y0 * width + x1] * fx;
    final bottom =
        surround[y1 * width + x0] * (1 - fx) + surround[y1 * width + x1] * fx;
    return top + (bottom - top) * fy;
  }

  static Float64List _boxBlur(
    Float64List input,
    int width,
    int height,
    int radius,
  ) {
    if (radius <= 0) return Float64List.fromList(input);
    final horizontal = Float64List(input.length);
    final output = Float64List(input.length);
    final diameter = radius * 2 + 1;
    for (var y = 0; y < height; y++) {
      var sum = 0.0;
      for (var x = -radius; x <= radius; x++) {
        final xx = x.clamp(0, width - 1);
        sum += input[y * width + xx];
      }
      for (var x = 0; x < width; x++) {
        horizontal[y * width + x] = sum / diameter;
        final removeX = (x - radius).clamp(0, width - 1);
        final addX = (x + radius + 1).clamp(0, width - 1);
        sum += input[y * width + addX] - input[y * width + removeX];
      }
    }
    for (var x = 0; x < width; x++) {
      var sum = 0.0;
      for (var y = -radius; y <= radius; y++) {
        final yy = y.clamp(0, height - 1);
        sum += horizontal[yy * width + x];
      }
      for (var y = 0; y < height; y++) {
        output[y * width + x] = sum / diameter;
        final removeY = (y - radius).clamp(0, height - 1);
        final addY = (y + radius + 1).clamp(0, height - 1);
        sum += horizontal[addY * width + x] - horizontal[removeY * width + x];
      }
    }
    return output;
  }
}

class _ImageStats {
  const _ImageStats({
    required this.meanR,
    required this.meanG,
    required this.meanB,
    required this.features,
  });
  final double meanR, meanG, meanB;

  /// See [WaterSceneSamples.features].
  final Float64List features;

  /// How much red the average pixel lacks relative to green or blue, 0 to 1.
  double get redStarvation =>
      _clampD(1.0 - meanR / math.max(1.0, math.max(meanG, meanB)), 0.0, 1.0);

  factory _ImageStats.from(_Rgba8 image) {
    final data = image.bytes;
    final pixelCount = image.width * image.height;
    final stride = math.max(1, math.sqrt(pixelCount / 60000.0).floor());
    final samples = WaterSceneSamples();
    for (var y = 0; y < image.height; y += stride) {
      for (var x = 0; x < image.width; x += stride) {
        final index = (y * image.width + x) * 4;
        samples.add(data[index], data[index + 1], data[index + 2]);
      }
    }
    final features = samples.features();
    return _ImageStats(
      meanR: features[21] * 255.0,
      meanG: features[22] * 255.0,
      meanB: features[23] * 255.0,
      features: features,
    );
  }
}

/// A tightly packed 8-bit RGBA view of an image.
///
/// The restoration loops index this buffer directly instead of allocating a
/// `Pixel` per read. Images in other formats (16-bit, float, palette, or
/// without alpha) are converted first so their channel values are always on
/// the 0–255 scale the algorithm expects.
class _Rgba8 {
  const _Rgba8(this.width, this.height, this.bytes);

  factory _Rgba8.of(img.Image image) {
    final data = image.data;
    if (image.format == img.Format.uint8 &&
        image.numChannels == 4 &&
        !image.hasPalette &&
        data != null &&
        data.rowStride == image.width * 4) {
      return _Rgba8(image.width, image.height, data.toUint8List());
    }
    if (image.format == img.Format.uint8 &&
        image.numChannels == 3 &&
        !image.hasPalette &&
        data != null) {
      // JPEG decodes land here; expanding manually is much faster than the
      // generic per-pixel conversion.
      final source = data.toUint8List();
      final stride = data.rowStride;
      final rgba = Uint8List(image.width * image.height * 4);
      var out = 0;
      for (var y = 0; y < image.height; y++) {
        var index = y * stride;
        for (var x = 0; x < image.width; x++) {
          rgba[out] = source[index];
          rgba[out + 1] = source[index + 1];
          rgba[out + 2] = source[index + 2];
          rgba[out + 3] = 255;
          out += 4;
          index += 3;
        }
      }
      return _Rgba8(image.width, image.height, rgba);
    }
    final converted = image.convert(
      format: img.Format.uint8,
      numChannels: 4,
      alpha: 255,
    );
    return _Rgba8(
      converted.width,
      converted.height,
      converted.data!.toUint8List(),
    );
  }

  final int width;
  final int height;
  final Uint8List bytes;
}

/// Evaluates `pow(x, exponent)` on a bounded domain through a dense lookup
/// table with linear interpolation. The exponent is constant for an image, so
/// the table replaces millions of `math.pow` calls with two array reads.
///
/// Values close to the lower bound of a [_PowerCurve.new] curve, where a
/// fractional exponent is steep, still use `math.pow` to keep shadows exact.
class _PowerCurve {
  _PowerCurve(this.exponent)
    : min = 0,
      max = 1,
      _table = _build(exponent, 0, 1);

  static const _segments = 4096;
  static const _exactBelow = 32 / _segments;

  final double exponent;
  final double min;
  final double max;
  final Float64List _table;

  static Float64List _build(double exponent, double min, double max) {
    final table = Float64List(_segments + 1);
    final step = (max - min) / _segments;
    for (var i = 0; i <= _segments; i++) {
      table[i] = math.pow(min + step * i, exponent).toDouble();
    }
    return table;
  }

  /// Returns `pow(value.clamp(min, max), exponent)`.
  double apply(double value) {
    if (exponent == 1.0) return value.clamp(min, max).toDouble();
    if (value <= min) return _table[0];
    if (value >= max) return _table[_segments];
    final position = (value - min) / (max - min);
    if (min == 0 && position < _exactBelow) {
      return math.pow(value, exponent).toDouble();
    }
    final scaled = position * _segments;
    final index = scaled.floor();
    final fraction = scaled - index;
    final low = _table[index];
    return low + (_table[index + 1] - low) * fraction;
  }
}

/// Keeps the correction from inventing hues that light absorption cannot
/// explain.
///
/// Water removes red first. Restoring it is guesswork wherever almost none is
/// left, and strong settings used to turn open water purple, shadows red, and
/// sunlight yellow. The guard compares each corrected pixel with its source:
///
/// * a red-starved pixel may become neutral, but not redder than green;
/// * a red-starved pixel that is also bluer than the scene is open water and
///   keeps a blue or cyan hue;
/// * a blue-leaning pixel does not flip to yellow.
///
/// It is a pure function of the source and corrected colour, so photos and the
/// baked video tables share it. `AquaMediaPipeline.swift` mirrors the maths.
class _WaterGuard {
  const _WaterGuard({
    required this.strength,
    required this.waterBlueStart,
    required this.sceneStarvation,
  });

  factory _WaterGuard.from(RestorationSettings settings, _ImageStats stats) {
    // A deliberate hue rotation must stay visible, so the guard steps back.
    final hueRelease = 1.0 - _clampD(settings.hue.abs() * 6.0, 0.0, 1.0);
    final blueGreenRatio = stats.meanB / math.max(1.0, stats.meanG);
    return _WaterGuard(
      strength: _clampD(settings.recovery / 0.5, 0.0, 1.0) * hueRelease,
      waterBlueStart: _clampD(blueGreenRatio * 0.98, 1.0, 1.14),
      sceneStarvation: stats.redStarvation,
    );
  }

  final double strength;

  /// Blue/green ratio from which red-starved pixels start to count as water.
  final double waterBlueStart;

  /// See [_ImageStats.redStarvation].
  final double sceneStarvation;

  /// Writes the guarded colour to [out].
  void apply(
    double sourceR,
    double sourceG,
    double sourceB,
    double r,
    double g,
    double b,
    Float64List out,
  ) {
    final blueGreen = math.max(sourceG, sourceB);
    if (strength > 0.0 && blueGreen > 1.0) {
      final starvation = (blueGreen - sourceR) / blueGreen;
      if (starvation > 0.25) {
        final starved = _smoothstep(0.35, 0.75, starvation);
        final water =
            _smoothstep(
              waterBlueStart,
              waterBlueStart + 0.30,
              sourceB / math.max(1.0, sourceG),
            ) *
            _smoothstep(0.55, 0.90, starvation);
        // Skin, coral, and other warm subjects keep more red than the scene.
        final warm = _clampD((sceneStarvation - starvation) / 0.25, 0.0, 1.0);
        final luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final redCeiling =
            math.max(g, 0.0) *
                UnderwaterProcessor._mix(1.05 + warm * 0.40, 0.54, water) +
            2.0;
        if (r > redCeiling) {
          r = UnderwaterProcessor._mix(r, redCeiling, starved * strength);
        }
        if (sourceB > sourceG) {
          final bright = _smoothstep(110.0, 220.0, luma);
          final blueFloor =
              g * UnderwaterProcessor._mix(0.88, 1.0, math.max(bright, water));
          if (b < blueFloor) {
            b = UnderwaterProcessor._mix(b, blueFloor, starved * strength);
          }
        }
        final guardedLuma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        if (guardedLuma > 1.0 && luma > 1.0) {
          final scale = _clampD(luma / guardedLuma, 0.8, 1.35);
          r *= scale;
          g *= scale;
          b *= scale;
        }
      }
    }
    out[0] = r;
    out[1] = g;
    out[2] = b;
  }
}

/// Every scene- and settings-derived constant of the global correction pass.
///
/// The plan is computed once per image and is sendable to worker isolates, so
/// independent row bands can be corrected in parallel. Every step looks at one
/// pixel only, so the same maths fits a colour table for video.
class _CorrectionPlan {
  _CorrectionPlan({
    required this.width,
    required this.height,
    required this.lattice,
    required this.amount,
    required this.neutralize,
    required this.redTrim,
    required this.low,
    required this.stretchGain,
    required this.contrastStretch,
    required this.sat,
    required this.vibrance,
    required this.contrast,
    required this.hazeReduction,
    required this.highlightProtection,
    required this.gammaCurve,
    required this.hue,
    required this.brightnessOffset,
    required this.exposureGain,
    required this.highlightAdjust,
    required this.shadowAdjust,
    required this.blackOffset,
    required this.vignette,
    required this.centerX,
    required this.centerY,
    required this.maxRadius,
    required this.guard,
  });

  factory _CorrectionPlan.from(
    RestorationSettings settings,
    _ImageStats stats,
    int width,
    int height,
  ) {
    final amount = _clampD(settings.recovery, 0.0, 1.5);
    final lattice = amount > 0.0
        ? WaterColourModel.bundled().lattice(stats.features)
        : null;
    // The tonal range left after the water is gone, read off the scene's
    // darkest and brightest percentiles.
    double lumaAt(int feature) {
      final r = stats.features[feature] * 255.0;
      final g = stats.features[feature + 1] * 255.0;
      final b = stats.features[feature + 2] * 255.0;
      final out = Float64List.fromList([r, g, b]);
      if (lattice != null) WaterColourModel.sample(lattice, r, g, b, out);
      final t = math.min(1.0, amount);
      return 0.2126 * UnderwaterProcessor._mix(r, out[0], t) +
          0.7152 * UnderwaterProcessor._mix(g, out[1], t) +
          0.0722 * UnderwaterProcessor._mix(b, out[2], t);
    }

    final low = lumaAt(0);
    final high = lumaAt(18);
    final hueShift = _clampD(settings.hue, -1.0, 1.0) * math.pi;
    final centerX = (width - 1) / 2.0;
    final centerY = (height - 1) / 2.0;
    return _CorrectionPlan(
      width: width,
      height: height,
      lattice: lattice,
      amount: amount,
      neutralize: _clampD(settings.autoWhiteBalance / 0.6, 0.0, 1.0),
      redTrim: (_clampD(settings.redRecovery, 0.0, 2.5) - 1.24) * 0.16,
      low: low,
      stretchGain: high > low + 1.0
          ? math.min(255.0 / (high - low), _maxStretchGain)
          : 1.0,
      contrastStretch: high > low + 1.0
          ? _clampD(settings.contrastStretch, 0.0, 1.0)
          : 0.0,
      sat: _clampD(settings.saturation, 0.0, 3.0),
      vibrance: _clampD(settings.vibrance, 0.0, 1.0),
      contrast: _clampD(settings.contrast, 0.1, 3.0),
      hazeReduction: _clampD(settings.hazeReduction, 0.0, 1.0),
      highlightProtection: _clampD(settings.highlightProtection, 0.0, 1.0),
      gammaCurve: _PowerCurve(1.0 / _clampD(settings.gamma, 0.1, 3.0)),
      hue: hueShift.abs() > 0.0001
          ? UnderwaterProcessor._hueMatrix(hueShift)
          : null,
      brightnessOffset: _clampD(settings.brightness, -1.0, 1.0) * 70.0,
      exposureGain: math
          .pow(2.0, _clampD(settings.exposure, -1.0, 1.0))
          .toDouble(),
      highlightAdjust: _clampD(settings.highlights, -1.0, 1.0) * 90.0,
      shadowAdjust: _clampD(settings.shadows, -1.0, 1.0) * 90.0,
      blackOffset: _clampD(settings.blackPoint, 0.0, 1.0) * 120.0,
      vignette: _clampD(settings.vignette, 0.0, 1.0),
      centerX: centerX,
      centerY: centerY,
      maxRadius: math.max(
        1.0,
        math.sqrt(centerX * centerX + centerY * centerY),
      ),
      guard: _WaterGuard.from(settings, stats),
    );
  }

  final int width;
  final int height;

  /// Colours without the water, see [WaterColourModel.lattice].
  final Float64List? lattice;

  /// Share of the restored colour; above 1 it extrapolates a little.
  final double amount;

  /// 1 takes the restored colour, 0 only its brightness.
  final double neutralize;
  final double redTrim;
  final double low;
  final double stretchGain;
  final double contrastStretch;
  final double sat;
  final double vibrance;
  final double contrast;
  final double hazeReduction;
  final double highlightProtection;
  final _PowerCurve gammaCurve;
  final Float64List? hue;
  final double brightnessOffset;
  final double exposureGain;
  final double highlightAdjust;
  final double shadowAdjust;
  final double blackOffset;
  final double vignette;
  final double centerX;
  final double centerY;
  final double maxRadius;
  final _WaterGuard guard;

  /// Very dark scenes have a narrow tonal range. Stretching it all the way
  /// blows out the water and multiplies sensor noise.
  static const _maxStretchGain = 2.0;

  /// Corrects rows `[yStart, yEnd)`. [s] holds source rows from [sRow] on and
  /// [out] receives rows from [outRow] on.
  void correctRows(
    Uint8List s,
    int sRow,
    Uint8List out,
    int outRow,
    int yStart,
    int yEnd,
  ) {
    final hue = this.hue;
    final lattice = this.lattice;
    final mix = math.min(1.0, amount) + math.max(0.0, amount - 1.0) * 0.35;
    final colour = Float64List(3);
    for (var y = yStart; y < yEnd; y++) {
      for (var x = 0; x < width; x++) {
        final index = ((y - sRow) * width + x) * 4;
        final outIndex = ((y - outRow) * width + x) * 4;
        final sourceR = s[index].toDouble();
        final sourceG = s[index + 1].toDouble();
        final sourceB = s[index + 2].toDouble();
        var r = sourceR;
        var g = sourceG;
        var b = sourceB;
        if (lattice != null) {
          WaterColourModel.sample(lattice, r, g, b, colour);
          if (neutralize < 1.0) {
            // Keep the source's colour cast at the restored brightness.
            final scale =
                UnderwaterProcessor._luma(colour[0], colour[1], colour[2]) /
                math.max(1.0, UnderwaterProcessor._luma(r, g, b));
            colour[0] = r * scale + (colour[0] - r * scale) * neutralize;
            colour[1] = g * scale + (colour[1] - g * scale) * neutralize;
            colour[2] = b * scale + (colour[2] - b * scale) * neutralize;
          }
          r += (colour[0] - r) * mix;
          g += (colour[1] - g) * mix;
          b += (colour[2] - b) * mix;
          final starved = _clampD(
            (math.max(sourceG, sourceB) - sourceR) / 128.0,
            0.0,
            1.0,
          );
          r *= 1.0 + redTrim * starved * math.min(1.0, amount);
        }
        if (hazeReduction > 0.0) {
          // Haze adds the same light to every channel.
          final haze = math.min(r, math.min(g, b)) * 0.16 * hazeReduction;
          r -= haze;
          g -= haze;
          b -= haze;
        }
        if (contrastStretch > 0.0) {
          final before = UnderwaterProcessor._luma(r, g, b);
          if (before > 1.0) {
            final after = math.max(0.0, before - low) * stretchGain;
            final scale = UnderwaterProcessor._mix(
              1.0,
              math.min(after / before, _maxStretchGain),
              contrastStretch,
            );
            r *= scale;
            g *= scale;
            b *= scale;
          }
        }
        r = (r - 128.0) * contrast + 128.0;
        g = (g - 128.0) * contrast + 128.0;
        b = (b - 128.0) * contrast + 128.0;
        // Bring bright colours back into range as a whole. Clipping each
        // channel on its own would shift their hue.
        final peak = math.max(r, math.max(g, b));
        if (peak > 255.0) {
          final scale = UnderwaterProcessor._mix(
            1.0,
            255.0 / peak,
            highlightProtection,
          );
          r *= scale;
          g *= scale;
          b *= scale;
        }
        r = 255.0 * gammaCurve.apply(UnderwaterProcessor._unit(r));
        g = 255.0 * gammaCurve.apply(UnderwaterProcessor._unit(g));
        b = 255.0 * gammaCurve.apply(UnderwaterProcessor._unit(b));
        final maxChannel = math.max(r, math.max(g, b));
        final luma = UnderwaterProcessor._luma(r, g, b);
        final effectiveSat =
            sat *
            (1.0 + vibrance * (1.0 - UnderwaterProcessor._unit(maxChannel)));
        r = luma + (r - luma) * effectiveSat;
        g = luma + (g - luma) * effectiveSat;
        b = luma + (b - luma) * effectiveSat;

        final tone = UnderwaterProcessor._unit(luma);
        final offset =
            shadowAdjust * (1.0 - tone) * (1.0 - tone) +
            highlightAdjust * tone * tone -
            blackOffset;
        r = (r + offset) * exposureGain + brightnessOffset;
        g = (g + offset) * exposureGain + brightnessOffset;
        b = (b + offset) * exposureGain + brightnessOffset;

        if (hue != null) {
          final hr = hue[0] * r + hue[1] * g + hue[2] * b;
          final hg = hue[3] * r + hue[4] * g + hue[5] * b;
          b = hue[6] * r + hue[7] * g + hue[8] * b;
          r = hr;
          g = hg;
        }
        guard.apply(sourceR, sourceG, sourceB, r, g, b, colour);
        r = colour[0];
        g = colour[1];
        b = colour[2];
        if (vignette > 0.0001) {
          final dx = x - centerX;
          final dy = y - centerY;
          final radius = math.sqrt(dx * dx + dy * dy) / maxRadius;
          final factor = _clampD(
            (1.0 - vignette * 0.55 * radius * radius),
            0.0,
            1.0,
          );
          r *= factor;
          g *= factor;
          b *= factor;
        }
        out[outIndex] = UnderwaterProcessor._byte(r);
        out[outIndex + 1] = UnderwaterProcessor._byte(g);
        out[outIndex + 2] = UnderwaterProcessor._byte(b);
        out[outIndex + 3] = s[index + 3];
      }
    }
  }
}

/// Lifts local contrast that the water's haze flattened. Only brightness
/// changes, so colours stay as the correction pass left them.
class _FusionPlan {
  const _FusionPlan(this.width, this.amount);

  factory _FusionPlan.from(RestorationSettings settings, int width) =>
      _FusionPlan(
        width,
        _clampD(settings.recovery, 0.0, 1.5) *
            (0.14 + 0.30 * _clampD(settings.clarity, 0.0, 1.0)),
      );

  final int width;
  final double amount;

  /// Fuses rows `[yStart, yEnd)` in place. [src] holds original rows from
  /// [srcRow] on and [dst] holds corrected rows from [dstRow] on.
  void fuseRows(
    Uint8List src,
    int srcRow,
    Uint8List dst,
    int dstRow,
    _FusionGuide guide,
    Float64List guideX,
    Float64List guideY,
    int yStart,
    int yEnd,
  ) {
    if (amount <= 0.0) return;
    for (var y = yStart; y < yEnd; y++) {
      for (var x = 0; x < width; x++) {
        final source = ((y - srcRow) * width + x) * 4;
        final index = ((y - dstRow) * width + x) * 4;
        final luma = UnderwaterProcessor._bufferLuma(dst, index);
        if (luma < 1.0) continue;
        // Smooth open water has no detail to lift, only noise.
        final blueGreen = math.max(src[source + 1], src[source + 2]);
        final starvation = blueGreen <= 1
            ? 0.0
            : (blueGreen - src[source]) / blueGreen;
        final water = 1.0 - 0.6 * _smoothstep(0.55, 0.95, starvation);
        final detail = _clampD(luma - guide.at(guideX[x], guideY[y]), -64, 64);
        final scale = _clampD(1.0 + detail * amount * water / luma, 0.6, 1.5);
        dst[index] = UnderwaterProcessor._byte(dst[index] * scale);
        dst[index + 1] = UnderwaterProcessor._byte(dst[index + 1] * scale);
        dst[index + 2] = UnderwaterProcessor._byte(dst[index + 2] * scale);
      }
    }
  }
}
