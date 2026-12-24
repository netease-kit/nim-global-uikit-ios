import AVFoundation
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

public enum NEChatMediaKind: String, Sendable {
  case image, video
}

public enum NEChatMediaError: Error, LocalizedError, Equatable {
  case selectionLimit, videoDuration, fileSize, invalidFile
  case cancelled, contextChanged, alreadySubmitted, invalidState

  /// Resolve this key through NEL10n on the presenting UI's MainActor. Preparing
  /// media must not synchronously enter the UI actor just to construct an error.
  public var localizationKey: String {
    switch self {
    case .selectionLimit: return "chat_media_selection_limit"
    case .videoDuration: return "chat_media_video_duration_limit"
    case .fileSize: return "chat_media_file_size_limit"
    default: return "chat_media_prepare_failed"
    }
  }

  public var errorDescription: String? { localizationKey }
}

/// Shared by the picker, preparation and submission. A batch allows mixed media.
public enum NEChatMediaSelectionPolicy {
  public static let totalLimit = 9
  public static let maxVideoDuration: TimeInterval = 120
  public static let maxFileBytes: Int64 = 200_000_000

  public static func selectionLimit(isReply: Bool = false) -> Int {
    isReply ? 1 : totalLimit
  }

  public static func validateSelection(_ kinds: [NEChatMediaKind], isReply: Bool = false) throws {
    guard !kinds.isEmpty, kinds.count <= selectionLimit(isReply: isReply) else {
      throw NEChatMediaError.selectionLimit
    }
  }
}

public struct NEPreparedChatMedia: Sendable {
  public let kind: NEChatMediaKind
  public let url: URL
  public let pixelSize: CGSize
  public let durationMilliseconds: Int32
  public let fileSize: Int64
  public let fileName: String
}

/// Owns all imported files until the store explicitly adopts a fully prepared batch.
/// Staging is synchronous so an item provider's temporary URL never escapes its callback.
public final class NEChatMediaBatch: @unchecked Sendable {
  public struct Origin: Equatable, Sendable {
    public let accountId: String
    public let conversationId: String
  }

  public enum State: String, Sendable {
    case collecting, preparing, prepared, adopted, cancelled
  }

  public let origin: Origin
  public let isReply: Bool
  public var accountId: String { origin.accountId }
  public var conversationId: String { origin.conversationId }
  let temporaryRoot: URL

  private struct Import {
    let sequence: Int
    let kind: NEChatMediaKind
  }

  private let lock = NSLock()
  private var currentState: State = .collecting
  private var nextSequence = 0
  private var imports: [UUID: Import] = [:]
  private var staged: [Int: NEPreparedChatMedia] = [:]
  private var prepared: [NEPreparedChatMedia] = []
  private var adoptionToken: UUID?
  private var exporter: AVAssetExportSession?
  // Only schedules start/cancel; export itself remains asynchronous.
  private static let exportControl = DispatchQueue(label: "com.netease.overseas.media-export-control")

  public var state: State { locked { currentState } }
  public var items: [NEPreparedChatMedia] {
    locked { currentState == .prepared || currentState == .adopted ? prepared : [] }
  }

  public init(accountId: String, conversationId: String, isReply: Bool = false) throws {
    guard !accountId.isEmpty, !conversationId.isEmpty else { throw NEChatMediaError.contextChanged }
    origin = Origin(accountId: accountId, conversationId: conversationId)
    self.isReply = isReply
    temporaryRoot = FileManager.default.temporaryDirectory
      .appendingPathComponent("ne-chat-media-" + UUID().uuidString, isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: temporaryRoot, withIntermediateDirectories: false)
    } catch {
      throw NEChatMediaError.invalidFile
    }
  }

  deinit {
    // Every in-flight import/export retains this owner, so the last reference is
    // also the last possible writer. Adopted paths remain available to SDK retry.
    if currentState != .adopted { try? FileManager.default.removeItem(at: temporaryRoot) }
  }

  public func stageFile(from source: URL, kind: NEChatMediaKind) throws {
    let token = UUID()
    let sequence: Int
    do {
      sequence = try locked {
        try require(.collecting)
        let kinds = staged.values.map(\.kind) + imports.values.map(\.kind) + [kind]
        try NEChatMediaSelectionPolicy.validateSelection(kinds, isReply: isReply)
        let sequence = nextSequence
        nextSequence += 1
        imports[token] = Import(sequence: sequence, kind: kind)
        return sequence
      }
    } catch {
      cancel()
      throw Self.mediaError(error)
    }
    do {
      // AVFoundation requires a supported movie suffix even for a local copy;
      // an opaque .import path can report zero duration and no video tracks.
      let incomingSuffix = kind == .video
        ? try Self.fileExtension(for: source, kind: kind, fallback: source.pathExtension) : "import"
      let incoming = temporaryRoot.appendingPathComponent(UUID().uuidString).appendingPathExtension(incomingSuffix)
      let accessing = source.startAccessingSecurityScopedResource()
      defer { if accessing { source.stopAccessingSecurityScopedResource() } }
      _ = try Self.fileBytes(at: source)
      try FileManager.default.copyItem(at: source, to: incoming)
      let metadata = try Self.inspect(incoming, kind: kind, fileName: source.lastPathComponent)
      let suffix = try Self.fileExtension(for: incoming, kind: kind, fallback: source.pathExtension)
      let target = temporaryRoot.appendingPathComponent(UUID().uuidString).appendingPathExtension(suffix)
      try FileManager.default.moveItem(at: incoming, to: target)
      let name = (source.deletingPathExtension().lastPathComponent.isEmpty ? "media" : source.deletingPathExtension().lastPathComponent)
        + "." + suffix
      let item = NEPreparedChatMedia(kind: kind, url: target, pixelSize: metadata.pixelSize,
        durationMilliseconds: metadata.durationMilliseconds, fileSize: metadata.fileSize, fileName: name)
      try locked {
        try require(.collecting)
        guard imports.removeValue(forKey: token)?.sequence == sequence else { throw NEChatMediaError.invalidState }
        staged[sequence] = item
      }
    } catch {
      locked { imports[token] = nil }
      let wasCancelled = state == .cancelled
      cancel()
      throw wasCancelled ? NEChatMediaError.cancelled : Self.mediaError(error)
    }
  }

  public func prepare() async throws {
    if Task.isCancelled { cancel(); throw NEChatMediaError.cancelled }
    let snapshot: [NEPreparedChatMedia] = try locked {
      try require(.collecting)
      guard imports.isEmpty else { throw NEChatMediaError.invalidState }
      let snapshot = staged.sorted { $0.key < $1.key }.map(\.value)
      try NEChatMediaSelectionPolicy.validateSelection(snapshot.map(\.kind), isReply: isReply)
      currentState = .preparing
      return snapshot
    }
    let worker = Task.detached(priority: .userInitiated) { [self] in
      try await prepareInBackground(snapshot)
    }
    try await withTaskCancellationHandler(operation: {
      try await worker.value
      if Task.isCancelled { cancel(); throw NEChatMediaError.cancelled }
    }, onCancel: { [self] in
      cancel()
      worker.cancel()
    })
  }

  public func cancel() {
    let active: AVAssetExportSession? = locked {
      guard currentState != .adopted else { return nil }
      currentState = .cancelled
      adoptionToken = nil
      return exporter
    }
    if let active { Self.exportControl.async { active.cancelExport() } }
  }

  /// No copying or transcoding occurs here. The store performs this short final
  /// readability check before appending its first placeholder or invoking SDK.
  func adopt(accountId: String, conversationId: String) throws -> [NEPreparedChatMedia] {
    guard origin.accountId == accountId, origin.conversationId == conversationId else {
      throw NEChatMediaError.contextChanged
    }
    let token = UUID()
    let snapshot: [NEPreparedChatMedia] = try locked {
      try require(.prepared)
      guard adoptionToken == nil else { throw NEChatMediaError.alreadySubmitted }
      adoptionToken = token
      return prepared
    }
    do {
      try NEChatMediaSelectionPolicy.validateSelection(snapshot.map(\.kind), isReply: isReply)
      for item in snapshot {
        guard item.url.deletingLastPathComponent().standardizedFileURL == temporaryRoot.standardizedFileURL,
              try Self.fileBytes(at: item.url) == item.fileSize else { throw NEChatMediaError.invalidFile }
      }
      return try locked {
        try require(.prepared)
        guard adoptionToken == token else { throw NEChatMediaError.cancelled }
        adoptionToken = nil
        currentState = .adopted
        return snapshot
      }
    } catch {
      cancel()
      throw Self.mediaError(error)
    }
  }

  private func prepareInBackground(_ snapshot: [NEPreparedChatMedia]) async throws {
    do {
      var result: [NEPreparedChatMedia] = []
      for item in snapshot {
        try ensurePreparing()
        // Revalidate the source immediately before optional conversion.
        let original = try Self.inspect(item.url, kind: item.kind, fileName: item.fileName)
        if item.kind == .video, item.url.pathExtension.lowercased() != "mp4" {
          let output = temporaryRoot.appendingPathComponent(UUID().uuidString + ".mp4")
          if try await exportVideo(item.url, to: output) {
            // A completed export with invalid output fails the whole batch; it
            // is not an operational failure eligible for original-file fallback.
            let name = URL(fileURLWithPath: item.fileName).deletingPathExtension().lastPathComponent + ".mp4"
            result.append(try Self.inspect(output, kind: .video, fileName: name))
          } else {
            try ensurePreparing()
            result.append(try Self.inspect(original.url, kind: .video, fileName: original.fileName))
          }
        } else {
          result.append(original)
        }
      }
      try ensurePreparing()
      try NEChatMediaSelectionPolicy.validateSelection(result.map(\.kind), isReply: isReply)
      let finalURLs = Set(result.map(\.url))
      for item in snapshot where !finalURLs.contains(item.url) {
        try? FileManager.default.removeItem(at: item.url)
      }
      try locked {
        try require(.preparing)
        prepared = result
        currentState = .prepared
      }
    } catch {
      cancel()
      throw Self.mediaError(error)
    }
  }

  private func exportVideo(_ source: URL, to output: URL) async throws -> Bool {
    guard let session = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPresetHighestQuality) else {
      try ensurePreparing()
      return false
    }
    session.outputURL = output
    session.outputFileType = .mp4
    session.shouldOptimizeForNetworkUse = true
    try locked {
      try require(.preparing)
      exporter = session
    }
    let status: AVAssetExportSession.Status = await withCheckedContinuation { continuation in
      Self.exportControl.async { [self] in
        guard state == .preparing else {
          continuation.resume(returning: .cancelled)
          return
        }
        session.exportAsynchronously { continuation.resume(returning: session.status) }
      }
    }
    locked { if exporter === session { exporter = nil } }
    if status == .cancelled { throw NEChatMediaError.cancelled }
    try ensurePreparing()
    if status == .completed { return true }
    try? FileManager.default.removeItem(at: output)
    return false
  }

  private func ensurePreparing() throws {
    if Task.isCancelled { throw NEChatMediaError.cancelled }
    try locked { try require(.preparing) }
  }

  private func require(_ expected: State) throws {
    if currentState == .cancelled { throw NEChatMediaError.cancelled }
    if currentState == .adopted { throw NEChatMediaError.alreadySubmitted }
    guard currentState == expected else { throw NEChatMediaError.invalidState }
  }

  private func locked<T>(_ body: () throws -> T) rethrows -> T {
    lock.lock()
    defer { lock.unlock() }
    return try body()
  }

  private static func fileBytes(at url: URL) throws -> Int64 {
    guard url.isFileURL else { throw NEChatMediaError.invalidFile }
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .isReadableKey])
    guard values.isRegularFile == true, values.isSymbolicLink != true,
          values.isReadable != false, let size = values.fileSize, size > 0 else { throw NEChatMediaError.invalidFile }
    guard Int64(size) <= NEChatMediaSelectionPolicy.maxFileBytes else { throw NEChatMediaError.fileSize }
    return Int64(size)
  }

  private static func inspect(_ url: URL, kind: NEChatMediaKind, fileName: String) throws -> NEPreparedChatMedia {
    let bytes = try fileBytes(at: url)
    let size: CGSize
    let milliseconds: Int32
    switch kind {
    case .image:
      guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
            let height = properties[kCGImagePropertyPixelHeight] as? NSNumber else { throw NEChatMediaError.invalidFile }
      let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
      guard (1...8).contains(orientation) else { throw NEChatMediaError.invalidFile }
      size = (5...8).contains(orientation)
        ? CGSize(width: height.doubleValue, height: width.doubleValue)
        : CGSize(width: width.doubleValue, height: height.doubleValue)
      milliseconds = 0
    case .video:
      let asset = AVURLAsset(url: url)
      let seconds = CMTimeGetSeconds(asset.duration)
      guard seconds.isFinite, seconds > 0, seconds <= NEChatMediaSelectionPolicy.maxVideoDuration else {
        throw NEChatMediaError.videoDuration
      }
      guard let track = asset.tracks(withMediaType: .video).first else { throw NEChatMediaError.invalidFile }
      size = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform).size
      let duration = (seconds * 1000).rounded()
      guard duration >= 1, duration <= Double(Int32.max) else { throw NEChatMediaError.videoDuration }
      milliseconds = Int32(duration)
    }
    guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
          size.width <= CGFloat(Int32.max), size.height <= CGFloat(Int32.max) else { throw NEChatMediaError.invalidFile }
    let pixels = CGSize(width: size.width.rounded(), height: size.height.rounded())
    guard pixels.width >= 1, pixels.height >= 1 else { throw NEChatMediaError.invalidFile }
    return NEPreparedChatMedia(kind: kind, url: url, pixelSize: pixels,
      durationMilliseconds: milliseconds, fileSize: bytes, fileName: fileName)
  }

  private static func fileExtension(for url: URL, kind: NEChatMediaKind, fallback: String) throws -> String {
    switch kind {
    case .image:
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let identifier = CGImageSourceGetType(source),
            let type = UTType(identifier as String), type.conforms(to: .image),
            let suffix = type.preferredFilenameExtension else { throw NEChatMediaError.invalidFile }
      return suffix
    case .video:
      // Photos' current representation remains intact; conversion is performed
      // only after every selected file has been staged and validated.
      if let type = UTType(filenameExtension: fallback), type.conforms(to: .movie) {
        return fallback.lowercased()
      }
      return "mov"
    }
  }

  private static func mediaError(_ error: Error) -> NEChatMediaError {
    if error is CancellationError { return .cancelled }
    return error as? NEChatMediaError ?? .invalidFile
  }
}
