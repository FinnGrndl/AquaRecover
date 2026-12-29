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
