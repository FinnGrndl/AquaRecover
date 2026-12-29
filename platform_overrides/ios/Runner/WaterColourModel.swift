import Foundation

/// Undoes what the water did to a scene's colours.
///
/// The Swift side of `WaterColourModel` in water_colour_model.dart, where the
/// model is described. Both read the same weights, and
/// `tool/apple_colour_check` compares their results.
enum WaterColourModel {
  static let featureCount = 38
  static let latticeSize = 17

  private static let hidden = 48
  private static let code = 32
  private static let shapes = [
    featureCount, featureCount,  // feature mean and spread
    hidden * featureCount, hidden,
    code * hidden, code,
    hidden * (3 + code), hidden,
    hidden * hidden, hidden,
    3 * hidden, 3,
  ]

  /// Each tensor is a little-endian float32 scale and its int16 values.
  private static let tensors: [[Float]] = {
    guard let data = Data(base64Encoded: waterColourWeights, options: .ignoreUnknownCharacters) else { return [] }
    let bytes = [UInt8](data)
    guard bytes.count == shapes.reduce(0, { $0 + 4 + $1 * 2 }) else { return [] }
    var offset = 0
    var result: [[Float]] = []
    for length in shapes {
      var bits: UInt32 = 0
      for index in 0..<4 {
        bits |= UInt32(bytes[offset + index]) << UInt32(8 * index)
      }
      offset += 4
      let scale = Float(bitPattern: bits)
      var tensor = [Float](repeating: 0, count: length)
      for index in 0..<length {
        let raw = UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
        tensor[index] = Float(Int16(bitPattern: raw)) * scale
        offset += 2
      }
      result.append(tensor)
    }
    return result
  }()

  /// The restored colour of every node of a `latticeSize`³ cube as RGBA from
  /// 0 to 1, red fastest, the layout `CIColorCube` reads. Nil only when the
  /// weights are damaged.
  static func lattice(features: [Double]) -> [Float]? {
    guard features.count == featureCount, tensors.count == shapes.count else { return nil }
    let normal = (0..<featureCount).map { index -> Float in
      // Far outside the training range the model would only extrapolate.
      min(4, max(-4, (Float(features[index]) - tensors[0][index]) / tensors[1][index]))
    }
    let scene = layer(
      weights: tensors[4],
      bias: tensors[5],
      input: layer(weights: tensors[2], bias: tensors[3], input: normal)
    )
    let inputs = 3 + code
    let inWeights = tensors[6]
    // The scene is the same for every node, so its share is computed once.
    var sceneShare: [Float] = tensors[7]
    for h in 0..<hidden {
      for index in 0..<code {
        sceneShare[h] += inWeights[h * inputs + 3 + index] * scene[index]
      }
    }
    let midWeights = tensors[8]
    let midBias = tensors[9]
    let outWeights = tensors[10]
    let outBias = tensors[11]
    let certainty = self.certainty(features: features)
    let n = latticeSize
    let last = Float(n - 1)
    var out = [Float](repeating: 1, count: n * n * n * 4)
    var first = [Float](repeating: 0, count: hidden)
    var second = [Float](repeating: 0, count: hidden)
    for node in 0..<(n * n * n) {
      let red = Float(node % n) / last
      let green = Float(node / n % n) / last
      let blue = Float(node / (n * n)) / last
      let colour: [Float] = [red, green, blue]
      for h in 0..<hidden {
        let w = h * inputs
        var sum: Float = sceneShare[h]
        sum += inWeights[w] * (red * 4 - 2)
        sum += inWeights[w + 1] * (green * 4 - 2)
        sum += inWeights[w + 2] * (blue * 4 - 2)
        first[h] = tanh(sum)
      }
      for h in 0..<hidden {
        var sum: Float = midBias[h]
        let row = h * hidden
        for index in 0..<hidden {
          sum += midWeights[row + index] * first[index]
        }
        second[h] = first[h] + tanh(sum)
      }
      for c in 0..<3 {
        var change: Float = outBias[c]
        for h in 0..<hidden {
          change += outWeights[c * hidden + h] * second[h]
        }
        // The network answers in logits, relative to the source colour.
        let v: Float = min(0.996, max(0.004, colour[c]))
        let lifted: Float = v * exp(change)
        let restored: Float = lifted / (1 - v + lifted)
        out[node * 4 + c] = colour[c] + (restored - colour[c]) * certainty
      }
    }
    return out
  }

  /// 0 for a scene without any colour, such as a black frame or a grey
  /// picture, and 1 from a tint of 8 levels on. Water always leaves a tint, so
  /// without one there is nothing to undo.
  private static func certainty(features: [Double]) -> Float {
    var tint = 0.0
    // The mean colour, and those of the pixels with the least and most red.
    for index in stride(from: 21, to: 30, by: 3) {
      let colour = features[index..<(index + 3)]
      tint = max(tint, (colour.max() ?? 0) - (colour.min() ?? 0))
    }
    return Float(min(1, tint * 255 / 8))
  }

  /// Leaves every colour as it is.
  static let identity: [Float] = {
    let n = latticeSize
    var out: [Float] = []
    for node in 0..<(n * n * n) {
      out.append(Float(node % n) / Float(n - 1))
      out.append(Float(node / n % n) / Float(n - 1))
      out.append(Float(node / (n * n)) / Float(n - 1))
      out.append(1)
    }
    return out
  }()

  private static func layer(weights: [Float], bias: [Float], input: [Float]) -> [Float] {
    (0..<bias.count).map { row in
      var sum = bias[row]
      for index in 0..<input.count {
        sum += weights[row * input.count + index] * input[index]
      }
      return tanh(sum)
    }
  }

  /// Reads `lattice` at an RGB colour from 0 to 1 with trilinear blending.
  static func sample(_ lattice: [Float], r: Double, g: Double, b: Double) -> [Double] {
    let n = latticeSize
    func cell(_ value: Double) -> (Int, Double) {
      let position = min(1, max(0, value)) * Double(n - 1)
      let index = min(n - 2, Int(position))
      return (index, position - Double(index))
    }
    let (x, fx) = cell(r)
    let (y, fy) = cell(g)
    let (z, fz) = cell(b)
    var out = [0.0, 0.0, 0.0]
    for corner in 0..<8 {
      let dx = corner & 1
      let dy = corner >> 1 & 1
      let dz = corner >> 2
      let weightX = dx == 1 ? fx : 1 - fx
      let weightY = dy == 1 ? fy : 1 - fy
      let weightZ = dz == 1 ? fz : 1 - fz
      let node = ((z + dz) * n + y + dy) * n + x + dx
      for c in 0..<3 {
        out[c] += Double(lattice[node * 4 + c]) * weightX * weightY * weightZ
      }
    }
    return out
  }
}

/// Written by tool/water_model/export.py, the same bytes as
/// water_colour_weights.dart.
private let waterColourWeights = """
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
"""
