import AVFoundation
import CoreImage
import Foundation

// Checks the Core Image colour kernels against the Dart renderer.
//
// Core Image compiles the kernels at run time and `AquaMediaPipeline` shows the
// uncorrected picture when that fails, so a normal app build cannot notice a
// broken kernel. Run from the repository root on a Mac:
//
//   swiftc -suppress-warnings -o /tmp/colour_check \
//     macos/Runner/AquaMediaPipeline.swift macos/Runner/WaterColourModel.swift \
//     tool/apple_colour_check/main.swift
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

// A long clip must follow the light: export one that loses its red and compare
// its end with what a single correction for the whole clip would show there.

let clipSize = 128
let clipSeconds = 48
let clipRate = 4

/// A grey card and darker and lighter patches at a depth from 0 to 1.
func fillDive(_ buffer: CVPixelBuffer, depth: Double) {
  CVPixelBufferLockBaseAddress(buffer, [])
  defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
  let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
  let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
  let water = [160.0, 150.0, 130.0 - 100.0 * depth, 255.0]  // BGRA
  for y in 0..<clipSize {
    let shade = [0.3, 1.0, 1.4][min(2, y * 3 / clipSize)]
    for x in 0..<clipSize {
      for channel in 0..<4 {
        let value = channel == 3 ? 255.0 : min(255.0, water[channel] * shade)
        bytes[y * rowBytes + x * 4 + channel] = UInt8(value)
      }
    }
  }
}

func writeDive(to url: URL) throws {
  let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
  let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: clipSize,
    AVVideoHeightKey: clipSize,
  ])
  let adaptor = AVAssetWriterInputPixelBufferAdaptor(
    assetWriterInput: input,
    sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: clipSize,
      kCVPixelBufferHeightKey as String: clipSize,
    ]
  )
  writer.add(input)
  guard writer.startWriting() else { throw writer.error! }
  writer.startSession(atSourceTime: .zero)
  let frames = clipSeconds * clipRate
  for index in 0..<frames {
    while !input.isReadyForMoreMediaData { usleep(1000) }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
    fillDive(buffer!, depth: Double(index) / Double(frames - 1))
    let time = CMTime(value: CMTimeValue(index), timescale: CMTimeScale(clipRate))
    guard adaptor.append(buffer!, withPresentationTime: time) else { throw writer.error! }
  }
  input.markAsFinished()
  writer.endSession(atSourceTime: CMTime(value: CMTimeValue(clipSeconds), timescale: 1))
  let done = DispatchSemaphore(value: 0)
  writer.finishWriting { done.signal() }
  done.wait()
  if let error = writer.error { throw error }
}

func card(_ image: CGImage) -> [Double] {
  var pixels = [UInt8](repeating: 0, count: clipSize * clipSize * 4)
  let bitmap = CGContext(
    data: &pixels,
    width: clipSize,
    height: clipSize,
    bitsPerComponent: 8,
    bytesPerRow: clipSize * 4,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
  )!
  bitmap.draw(image, in: CGRect(x: 0, y: 0, width: clipSize, height: clipSize))
  let offset = (clipSize / 2 * clipSize + clipSize / 2) * 4
  return (0..<3).map { Double(pixels[offset + $0]) }
}

func frame(of asset: AVAsset, at seconds: Double) throws -> CGImage {
  let generator = AVAssetImageGenerator(asset: asset)
  generator.requestedTimeToleranceBefore = .zero
  generator.requestedTimeToleranceAfter = .zero
  return try generator.copyCGImage(
    at: CMTime(seconds: seconds, preferredTimescale: 600),
    actualTime: nil
  )
}

let folder = FileManager.default.temporaryDirectory
  .appendingPathComponent("aquarecover-check-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let diveURL = folder.appendingPathComponent("dive.mp4")
let restoredURL = folder.appendingPathComponent("restored.mp4")
try writeDive(to: diveURL)

let finished = DispatchSemaphore(value: 0)
var exportError: Error?
try pipeline.restoreVideo(
  inputPath: diveURL.path,
  outputPath: restoredURL.path,
  args: [:],
  onExporterReady: { _ in },
  completion: { result in
    if case .failure(let error) = result { exportError = error }
    finished.signal()
  }
)
finished.wait()
if let error = exportError {
  print("FAIL long clip export: \(error)")
  exit(1)
}

let dive = AVURLAsset(url: diveURL)
let wholeClip = CMTimeRange(start: .zero, duration: dive.duration)
let steadyStats = pipeline.estimateSceneStats(asset: dive, timeRange: wholeClip)
func steadyCard(at seconds: Double) throws -> [Double] {
  let source = CIImage(cgImage: try frame(of: dive, at: seconds))
  let output = pipeline.applyFilters(
    to: source,
    extent: source.extent,
    settings: VideoSettings([:]),
    lut: try LutSettings([:]),
    sceneStats: steadyStats
  )
  return card(pipeline.context.createCGImage(output, from: source.extent)!)
}

let restored = AVURLAsset(url: restoredURL)
let steadyEnd = try steadyCard(at: 47)
let followedStart = card(try frame(of: restored, at: 1))
let followedEnd = card(try frame(of: restored, at: 47))
print("long clip: start \(followedStart), end \(followedEnd), end with one correction \(steadyEnd)")
try? FileManager.default.removeItem(at: folder)
// Grey is what the card should be: red as strong as green.
func cast(_ colour: [Double]) -> Double { abs(colour[0] - colour[1]) }
if cast(followedEnd) >= cast(steadyEnd) - 5 {
  print("FAIL the end of a long clip does not follow the light.")
  exit(1)
}
if abs(restored.duration.seconds - Double(clipSeconds)) > 0.5 {
  print("FAIL the export lasts \(restored.duration.seconds) s.")
  exit(1)
}
