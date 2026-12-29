import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'water_colour_weights.dart';

/// Colour statistics of a scene, gathered pixel by pixel.
///
/// `SceneSamples` in `AquaMediaPipeline.swift` collects the same numbers.
class WaterSceneSamples {
  final _histograms = List.generate(3, (_) => Int32List(256));
  final _sum = Float64List(3);
  final _products = Float64List(6);
  final _starvedSum = Float64List(3);
  final _intactSum = Float64List(3);
  var _starvedWeight = 0.0;
  var _intactWeight = 0.0;
  var _deficit = 0.0;
  var _deficit4 = 0.0;
  var _count = 0;

  static const _percentiles = [.01, .10, .25, .50, .75, .90, .99];

  void add(int red, int green, int blue) {
    _histograms[0][red]++;
    _histograms[1][green]++;
    _histograms[2][blue]++;
    final r = red / 255.0, g = green / 255.0, b = blue / 255.0;
    _sum[0] += r;
    _sum[1] += g;
    _sum[2] += b;
    _products[0] += r * r;
    _products[1] += g * g;
    _products[2] += b * b;
    _products[3] += r * g;
    _products[4] += r * b;
    _products[5] += g * b;
    // How much red the pixel lacks compared with its strongest channel.
    final strongest = math.max(r, math.max(g, b));
    final deficit = strongest <= 0
        ? 0.0
        : (strongest - r) / math.max(strongest, 1 / 255.0);
    final deficit2 = deficit * deficit;
    final intact2 = (1 - deficit) * (1 - deficit);
    final starvedWeight = deficit2 * deficit2 + 1e-4;
    final intactWeight = intact2 * intact2 + 1e-4;
    _starvedSum[0] += r * starvedWeight;
    _starvedSum[1] += g * starvedWeight;
    _starvedSum[2] += b * starvedWeight;
    _intactSum[0] += r * intactWeight;
    _intactSum[1] += g * intactWeight;
    _intactSum[2] += b * intactWeight;
    _starvedWeight += starvedWeight;
    _intactWeight += intactWeight;
    _deficit += deficit;
    _deficit4 += deficit2 * deficit2;
    _count++;
  }

  /// The model input, in the order `tool/water_model/train.py` uses.
  Float64List features() {
    final out = Float64List(WaterColourModel.featureCount);
    if (_count == 0) return out;
    final n = _count.toDouble();
    var i = 0;
    for (final fraction in _percentiles) {
      for (var c = 0; c < 3; c++) {
        out[i++] = _percentile(_histograms[c], fraction) / 255.0;
      }
    }
    for (var c = 0; c < 3; c++) {
      out[i++] = _sum[c] / n;
    }
    for (var c = 0; c < 3; c++) {
      out[i++] = _starvedSum[c] / _starvedWeight;
    }
    for (var c = 0; c < 3; c++) {
      out[i++] = _intactSum[c] / _intactWeight;
    }
    out[i++] = _deficit / n;
    out[i++] = _deficit4 / n;
    const pairs = [(0, 0), (1, 1), (2, 2), (0, 1), (0, 2), (1, 2)];
    for (final (index, (a, b)) in pairs.indexed) {
      out[i++] = 10 * (_products[index] / n - _sum[a] / n * _sum[b] / n);
    }
    return out;
  }

  int _percentile(Int32List histogram, double fraction) {
    final target = math.max(1, (_count * fraction).round());
    var running = 0;
    for (var i = 0; i < 256; i++) {
      running += histogram[i];
      if (running >= target) return i;
    }
    return 255;
  }
}

/// Undoes what the water did to a scene's colours.
///
/// Light loses red, then green, on its way down and to the camera, and the
/// water adds its own glow. How much depends on the water, the depth, and the
/// distance, none of which a photo records. The model is a very small neural
/// network that learned the inverse from simulated dives: air photos put under
/// water with the physics of light absorption, where the true colours are
/// known. It reads the scene's colour statistics and answers one question:
/// what was this colour before the water? The answer is a colour table, so
/// photos, video, and every platform share it.
///
/// Everything runs on the device. `tool/water_model` holds the training code.
class WaterColourModel {
  WaterColourModel._(this._tensors);

  factory WaterColourModel.bundled() => _bundled;
  static final _bundled = WaterColourModel._decode(waterColourWeights);

  static const featureCount = 38;

  /// Table size. The model is smooth, so more nodes change nothing visible.
  static const latticeSize = 17;

  static const _hidden = 48;
  static const _code = 32;
  static const _shapes = [
    featureCount, featureCount, // feature mean and spread
    _hidden * featureCount, _hidden,
    _code * _hidden, _code,
    _hidden * (3 + _code), _hidden,
    _hidden * _hidden, _hidden,
    3 * _hidden, 3,
  ];

  final List<Float64List> _tensors;

  /// Each tensor is a little-endian float32 scale and its int16 values.
  static WaterColourModel _decode(String encoded) {
    final bytes = base64Decode(encoded);
    final data = ByteData.sublistView(bytes);
    var offset = 0;
    final tensors = <Float64List>[];
    for (final length in _shapes) {
      final scale = data.getFloat32(offset, Endian.little);
      offset += 4;
      final tensor = Float64List(length);
      for (var i = 0; i < length; i++, offset += 2) {
        tensor[i] = data.getInt16(offset, Endian.little) * scale;
      }
      tensors.add(tensor);
    }
    return WaterColourModel._(tensors);
  }

  /// The restored colour of every node of a [latticeSize]³ RGB cube, on a 0
  /// to 255 scale, red fastest.
  Float64List lattice(Float64List features) {
    final [
      mean,
      spread, //
      encodeW1,
      encodeB1,
      encodeW2,
      encodeB2, //
      inW,
      inB,
      midW,
      midB,
      outW,
      outB,
    ] = _tensors;
    final normal = Float64List(featureCount);
    for (var i = 0; i < featureCount; i++) {
      // Far outside the training range the model would only extrapolate.
      normal[i] = ((features[i] - mean[i]) / spread[i]).clamp(-4.0, 4.0);
    }
    final code = _layer(encodeW2, encodeB2, _layer(encodeW1, encodeB1, normal));

    // The scene is the same for every node, so its share is computed once.
    const inputs = 3 + _code;
    final sceneShare = Float64List(_hidden);
    for (var h = 0; h < _hidden; h++) {
      var sum = inB[h];
      for (var i = 0; i < _code; i++) {
        sum += inW[h * inputs + 3 + i] * code[i];
      }
      sceneShare[h] = sum;
    }
    final certainty = _certainty(features);
    const n = latticeSize;
    final out = Float64List(n * n * n * 3);
    final first = Float64List(_hidden);
    final second = Float64List(_hidden);
    final colour = Float64List(3);
    for (var node = 0, o = 0; node < n * n * n; node++, o += 3) {
      colour[0] = (node % n) / (n - 1);
      colour[1] = (node ~/ n % n) / (n - 1);
      colour[2] = (node ~/ (n * n)) / (n - 1);
      final r = colour[0] * 4 - 2, g = colour[1] * 4 - 2;
      final b = colour[2] * 4 - 2;
      for (var h = 0; h < _hidden; h++) {
        final w = h * inputs;
        first[h] = _tanh(
          sceneShare[h] + inW[w] * r + inW[w + 1] * g + inW[w + 2] * b,
        );
      }
      for (var h = 0; h < _hidden; h++) {
        var sum = midB[h];
        final w = h * _hidden;
        for (var i = 0; i < _hidden; i++) {
          sum += midW[w + i] * first[i];
        }
        second[h] = first[h] + _tanh(sum);
      }
      for (var c = 0; c < 3; c++) {
        var change = outB[c];
        for (var h = 0; h < _hidden; h++) {
          change += outW[c * _hidden + h] * second[h];
        }
        // The network answers in logits, relative to the source colour.
        final v = colour[c].clamp(.004, .996);
        final gain = math.exp(change);
        final restored = v * gain / (1 - v + v * gain);
        out[o + c] = 255.0 * (colour[c] + (restored - colour[c]) * certainty);
      }
    }
    return out;
  }

  /// 0 for a scene without any colour, such as a black frame or a grey
  /// picture, and 1 from a tint of 8 levels on. Water always leaves a tint, so
  /// without one there is nothing to undo.
  static double _certainty(Float64List features) {
    var tint = 0.0;
    // The mean colour, and those of the pixels with the least and most red.
    for (var i = 21; i < 30; i += 3) {
      final r = features[i], g = features[i + 1], b = features[i + 2];
      final spread = math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
      tint = math.max(tint, spread);
    }
    return math.min(1.0, tint * 255.0 / 8.0);
  }

  static Float64List _layer(
    Float64List weights,
    Float64List bias,
    Float64List input,
  ) {
    final out = Float64List(bias.length);
    for (var o = 0; o < out.length; o++) {
      var sum = bias[o];
      for (var i = 0; i < input.length; i++) {
        sum += weights[o * input.length + i] * input[i];
      }
      out[o] = _tanh(sum);
    }
    return out;
  }

  static double _tanh(double x) {
    if (x > 20) return 1;
    if (x < -20) return -1;
    final e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }

  /// Reads [lattice] at an RGB colour of 0 to 255 with trilinear blending.
  static void sample(
    Float64List lattice,
    double r,
    double g,
    double b,
    Float64List out,
  ) {
    const n = latticeSize;
    const scale = (n - 1) / 255.0;
    final x = r * scale, y = g * scale, z = b * scale;
    final x0 = x >= n - 1 ? n - 2 : x.toInt();
    final y0 = y >= n - 1 ? n - 2 : y.toInt();
    final z0 = z >= n - 1 ? n - 2 : z.toInt();
    final fx = x - x0, fy = y - y0, fz = z - z0;
    final base = ((z0 * n + y0) * n + x0) * 3;
    const dy = n * 3, dz = n * n * 3;
    for (var c = 0; c < 3; c++) {
      final i = base + c;
      final a = lattice[i] + (lattice[i + 3] - lattice[i]) * fx;
      final d = lattice[i + dy] + (lattice[i + dy + 3] - lattice[i + dy]) * fx;
      final e = lattice[i + dz] + (lattice[i + dz + 3] - lattice[i + dz]) * fx;
      final f =
          lattice[i + dz + dy] +
          (lattice[i + dz + dy + 3] - lattice[i + dz + dy]) * fx;
      final near = a + (d - a) * fy;
      out[c] = near + (e + (f - e) * fy - near) * fz;
    }
  }
}
