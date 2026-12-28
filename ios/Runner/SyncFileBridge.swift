import Foundation
import UniformTypeIdentifiers

#if os(iOS)
  import Flutter
  import UIKit
#else
  import AppKit
  import FlutterMacOS
#endif

/// Creates, opens, reads and writes one document the user chose, on the
/// `aqua_recover/sync_file` channel.
///
/// The document can live in iCloud Drive or any other file provider. The app
/// keeps a security-scoped bookmark to it, and `NSFileCoordinator` makes the
/// provider download or upload the document around each access. The file is
/// identical in the iOS and macOS runners.
final class SyncFileBridge: NSObject {
  private static let channelName = "aqua_recover/sync_file"
  private static var instance: SyncFileBridge?

  /// Coordinated access can wait for a download, so it never runs on the
  /// main thread, and one after the other.
  private let queue = DispatchQueue(label: "aqua_recover.sync_file")
  private var pendingResult: FlutterResult?
  #if os(iOS)
    private var exportFolder: URL?
  #endif

  static func register(binaryMessenger: FlutterBinaryMessenger) {
    let bridge = SyncFileBridge()
    instance = bridge
    FlutterMethodChannel(name: channelName, binaryMessenger: binaryMessenger)
      .setMethodCallHandler { call, result in bridge.handle(call, result: result) }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let bytes = (args["bytes"] as? FlutterStandardTypedData)?.data
    let token = args["token"] as? String
    switch call.method {
    case "create":
      guard let name = args["name"] as? String, let bytes else {
        return result(Self.badArguments)
      }
      choose(result: result) { try self.presentCreate(name: name, bytes: bytes) }
    case "open":
      choose(result: result) { try self.presentOpen() }
    case "read":
      guard let token else { return result(Self.badArguments) }
      run(result: result) {
        FlutterStandardTypedData(bytes: try Self.read(Self.resolve(token)))
      }
    case "write":
      guard let token, let bytes else { return result(Self.badArguments) }
      run(result: result) {
        try Self.write(bytes, to: Self.resolve(token))
        return nil
      }
    case "forget":
      // A bookmark holds nothing open; dropping it is enough.
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static let badArguments = FlutterError(
    code: "BAD_ARGS", message: "Required arguments are missing.", details: nil)

  private static func failure(_ error: Error) -> FlutterError {
    FlutterError(code: "SYNC_FILE", message: error.localizedDescription, details: nil)
  }

  private func run(result: @escaping FlutterResult, _ work: @escaping () throws -> Any?) {
    queue.async {
      let reply: Any?
      do {
        reply = try work()
      } catch {
        reply = Self.failure(error)
      }
      DispatchQueue.main.async { result(reply) }
    }
  }

  // MARK: - Choosing

  private func choose(result: @escaping FlutterResult, _ present: () throws -> Void) {
    guard pendingResult == nil else {
      return result(
        FlutterError(code: "BUSY", message: "A file dialog is already open.", details: nil))
    }
    pendingResult = result
    do {
      try present()
    } catch {
      finish(Self.failure(error))
    }
  }

  private func finish(_ reply: Any?) {
    #if os(iOS)
      if let exportFolder { try? FileManager.default.removeItem(at: exportFolder) }
      exportFolder = nil
    #endif
    let result = pendingResult
    pendingResult = nil
    result?(reply)
  }

  private func finish(with url: URL) {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    do {
      let bookmark = try url.bookmarkData(
        options: Self.creationOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
      finish(["token": bookmark.base64EncodedString(), "name": url.lastPathComponent])
    } catch {
      finish(Self.failure(error))
    }
  }

  // MARK: - Access

  #if os(iOS)
    private static let creationOptions: URL.BookmarkCreationOptions = []
    private static let resolutionOptions: URL.BookmarkResolutionOptions = []
  #else
    private static let creationOptions: URL.BookmarkCreationOptions = .withSecurityScope
    private static let resolutionOptions: URL.BookmarkResolutionOptions = .withSecurityScope
  #endif

  private static func resolve(_ token: String) throws -> URL {
    guard let data = Data(base64Encoded: token) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    var stale = false
    return try URL(
      resolvingBookmarkData: data, options: resolutionOptions, relativeTo: nil,
      bookmarkDataIsStale: &stale)
  }

  private static func read(_ url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var coordination: NSError?
    var outcome: Result<Data, Error>?
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordination) { target in
      outcome = Result { try Data(contentsOf: target) }
    }
    if let coordination { throw coordination }
    guard let outcome else { throw CocoaError(.fileReadUnknown) }
    return try outcome.get()
  }

  private static func write(_ data: Data, to url: URL) throws {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var coordination: NSError?
    var failure: Error?
    var written = false
    NSFileCoordinator().coordinate(
      writingItemAt: url, options: .forReplacing, error: &coordination
    ) { target in
      do {
        // Not `.atomic`: that needs to create a second file in the folder,
        // and access covers only this one.
        try data.write(to: target)
        written = true
      } catch {
        failure = error
      }
    }
    if let error = coordination ?? failure { throw error }
    if !written { throw CocoaError(.fileWriteUnknown) }
  }
}

#if os(iOS)
  extension SyncFileBridge: UIDocumentPickerDelegate {
    private func presentCreate(name: String, bytes: Data) throws {
      let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      exportFolder = folder
      let file = folder.appendingPathComponent(name)
      try bytes.write(to: file)
      try present(UIDocumentPickerViewController(forExporting: [file], asCopy: true))
    }

    private func presentOpen() throws {
      // Other providers may not know the app's file type, so any file can be
      // chosen; the app checks the content.
      try present(UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: false))
    }

    private func present(_ picker: UIDocumentPickerViewController) throws {
      let window = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows)
        .first(where: \.isKeyWindow)
      guard var host = window?.rootViewController else {
        throw CocoaError(.featureUnsupported)
      }
      while let next = host.presentedViewController { host = next }
      picker.delegate = self
      picker.allowsMultipleSelection = false
      host.present(picker, animated: true)
    }

    func documentPicker(
      _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
    ) {
      guard let url = urls.first else { return finish(nil) }
      finish(with: url)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
      finish(nil)
    }
  }
#else
  extension SyncFileBridge {
    private func presentCreate(name: String, bytes: Data) throws {
      let panel = NSSavePanel()
      panel.nameFieldStringValue = name
      present(panel) { url in
        do {
          try bytes.write(to: url)
          self.finish(with: url)
        } catch {
          self.finish(Self.failure(error))
        }
      }
    }

    private func presentOpen() throws {
      let panel = NSOpenPanel()
      panel.canChooseDirectories = false
      panel.allowsMultipleSelection = false
      present(panel) { self.finish(with: $0) }
    }

    private func present(_ panel: NSSavePanel, chosen: @escaping (URL) -> Void) {
      let done: (NSApplication.ModalResponse) -> Void = { response in
        guard response == .OK, let url = panel.url else { return self.finish(nil) }
        chosen(url)
      }
      if let window = NSApp.keyWindow ?? NSApp.mainWindow {
        panel.beginSheetModal(for: window, completionHandler: done)
      } else {
        panel.begin(completionHandler: done)
      }
    }
  }
#endif
