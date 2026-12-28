import CoreImage
import Foundation

// Checks the Core Image colour kernels against the Dart renderer.
//
// Core Image compiles the kernels at run time and `AquaMediaPipeline` shows the
// uncorrected picture when that fails, so a normal app build cannot notice a
// broken kernel. Run from the repository root on a Mac:
//
//   swiftc -suppress-warnings -o /tmp/colour_check \
//     macos/Runner/AquaMediaPipeline.swift tool/apple_colour_check/main.swift
//   /tmp/colour_check
//
// `test/water_aware_correction_test.dart` holds the Dart renderer to the same
// reference file.

struct Reference: Decodable {
  let shades: [[Double]]
  let bandHeight: Int
  let width: Int
  let presets: [String: Preset]

  struct Preset: Decodable {
    let settings: [String: Double]
    let expected: [[Double]]
  }
}

let tolerance = 14.0
let data = try Data(contentsOf: URL(fileURLWithPath: "test/fixtures/water_colours.json"))
let reference = try JSONDecoder().decode(Reference.self, from: data)
let pipeline = AquaMediaPipeline()
let width = reference.width
let height = reference.shades.count * reference.bandHeight
let extent = CGRect(x: 0, y: 0, width: width, height: height)

var source = [UInt8]()
for shade in reference.shades {
  for _ in 0..<(reference.bandHeight * width) {
    source.append(contentsOf: shade.map { UInt8($0) } + [255])
  }
}
let image = CIImage(
  bitmapData: Data(source),
  bytesPerRow: width * 4,
  size: extent.size,
  format: .RGBA8,
  colorSpace: nil
)
let stats = pipeline.estimateSceneStats(image: image, extent: extent)

var failures = 0
for (name, preset) in reference.presets.sorted(by: { $0.key < $1.key }) {
  let output = pipeline.applyFilters(
    to: image,
    extent: extent,
    settings: VideoSettings(preset.settings),
    lut: try LutSettings([:]),
    sceneStats: stats
  )
  var pixels = [UInt8](repeating: 0, count: source.count)
  pipeline.context.render(
    output,
    toBitmap: &pixels,
    rowBytes: width * 4,
    bounds: extent,
    format: .RGBA8,
    colorSpace: nil
  )
  for (band, expected) in preset.expected.enumerated() {
    let row = band * reference.bandHeight + reference.bandHeight / 2
    let offset = (row * width + width / 2) * 4
    let actual = (0..<3).map { Double(pixels[offset + $0]) }
    let worst = zip(actual, expected).map { abs($0 - $1) }.max() ?? .infinity
    let ok = worst <= tolerance
    if !ok { failures += 1 }
    print("\(ok ? "ok  " : "FAIL") \(name) \(reference.shades[band]) -> \(actual), Dart \(expected)")
  }
}
if failures > 0 {
  print("\(failures) colours differ from the Dart renderer by more than \(Int(tolerance)).")
  exit(1)
}
