import Foundation
import ImageIO
import SDWebImage
import UIKit
import UniformTypeIdentifiers
import NIMSDK

public enum NEAvatarUploadError: Error {
  case invalidImageData
  case fileTooLarge
  case originalUnavailable
  case invalidUploadURL

  public var localizationKey: String {
    switch self {
    case .fileTooLarge: return "chat_media_file_size_limit"
    case .originalUnavailable: return "avatar_original_unavailable"
    default: return "team_avatar_prepare_failed"
    }
  }

  @MainActor public var localizedMessage: String {
    switch self {
    case .fileTooLarge: return NEL10n.format(localizationKey, Int(NEChatMediaSelectionPolicy.maxFileBytes / 1_000_000))
    default: return NEL10n.text(localizationKey)
    }
  }
}

/// One avatar selection keeps an animated original separate from an edited
/// static photo. Frames remain lazily decoded by the shared animated renderer.
@MainActor
public struct NEAvatarImageSelection {
  public let image: UIImage
  public let originalAnimatedData: Data?
  public var isAnimated: Bool { originalAnimatedData != nil }

  public init(imageData: Data) throws {
    let metadata = try NEAvatarUploadValidation.metadata(imageData)
    guard let image = SDAnimatedImage(data: imageData) else { throw NEAvatarUploadError.invalidImageData }
    self.image = image
    originalAnimatedData = metadata.isAnimated ? imageData : nil
  }

  public init(editedImage: UIImage) throws {
    guard editedImage.size.width > 0, editedImage.size.height > 0 else {
      throw NEAvatarUploadError.invalidImageData
    }
    image = editedImage
    originalAnimatedData = nil
  }

  public func imageData(compressionQuality: CGFloat = 0.9) throws -> Data {
    guard let data = originalAnimatedData ?? image.jpegData(compressionQuality: compressionQuality) else {
      throw NEAvatarUploadError.invalidImageData
    }
    try NEAvatarUploadValidation.imageData(data)
    return data
  }

  /// An album's original is mandatory: an edited UIImage cannot tell us
  /// whether the asset used to contain animation. Static photos still use the
  /// existing native crop result, while GIF/APNG bypass JPEG conversion.
  static func picked(originalData: Data?, editedImage: UIImage?, originalImage: UIImage?,
                     requiresOriginal: Bool, assetIsAnimated: Bool,
                     expectedSourceType: String? = nil) throws -> NEAvatarImageSelection {
    if let originalData {
      let metadata = try NEAvatarUploadValidation.metadata(originalData)
      if let expectedSourceType, let expected = UTType(expectedSourceType),
         expected.conforms(to: .gif) || expected.conforms(to: .png) {
        guard UTType(metadata.typeIdentifier)?.conforms(to: expected) == true else {
          throw NEAvatarUploadError.originalUnavailable
        }
      }
      let selection = try NEAvatarImageSelection(imageData: originalData)
      guard !assetIsAnimated || selection.isAnimated else { throw NEAvatarUploadError.originalUnavailable }
      if selection.isAnimated { return selection }
    } else if requiresOriginal || assetIsAnimated {
      throw NEAvatarUploadError.originalUnavailable
    }
    guard let image = editedImage ?? originalImage else { throw NEAvatarUploadError.invalidImageData }
    return try NEAvatarImageSelection(editedImage: image)
  }
}

@MainActor
enum NEAvatarUploadValidation {
  struct Metadata {
    let typeIdentifier: String
    let fileExtension: String
    let isAnimated: Bool
  }

  static func metadata(_ data: Data) throws -> Metadata {
    guard Int64(data.count) <= NEChatMediaSelectionPolicy.maxFileBytes else { throw NEAvatarUploadError.fileTooLarge }
    guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData,
                                                                  [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetStatus(source) == .statusComplete,
      let identifier = CGImageSourceGetType(source) as String?, let type = UTType(identifier),
      type.conforms(to: .image), let ext = type.preferredFilenameExtension else {
      throw NEAvatarUploadError.invalidImageData
    }
    let count = CGImageSourceGetCount(source)
    // Inspect metadata rather than materializing every frame. Refuse malformed
    // dimensions and pathological frame tables before any preview decoding.
    guard (1...10_000).contains(count),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
          let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
          width.int64Value > 0, height.int64Value > 0,
          width.int64Value <= 32_768, height.int64Value <= 32_768,
          width.int64Value * height.int64Value <= 100_000_000 else {
      throw NEAvatarUploadError.invalidImageData
    }
    let animated = count > 1 && (type.conforms(to: .gif) || type.conforms(to: .png))
    // HEIF may contain auxiliary images. It remains a static native-edited
    // photo; only GIF and PNG have an animated-avatar contract here.
    return Metadata(typeIdentifier: identifier, fileExtension: ext, isAnimated: animated)
  }

  static func imageData(_ data: Data) throws { _ = try metadata(data) }

  static func url(_ value: String) throws -> String {
    let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: value),
          ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
          let host = url.host, !host.isEmpty else {
      throw NEAvatarUploadError.invalidUploadURL
    }
    return value
  }
}

/// SDK callbacks can arrive off the main queue. Resume each async operation once;
/// its actor-isolated caller handles all subsequent state and temporary-file cleanup.
final class NECallbackContinuation<Value> {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Value, Never>?

  init(_ continuation: CheckedContinuation<Value, Never>) {
    self.continuation = continuation
  }

  func resume(returning value: Value) {
    lock.lock()
    let current = continuation
    continuation = nil
    lock.unlock()
    current?.resume(returning: value)
  }
}

/// Shared avatar bytes-to-URL operation. Callers keep ownership of user/team persistence.
@MainActor
enum NEAvatarUploader {
  /// The same file lifetime is used by local and SDK-backed paths.
  /// An operation owns the file until it reaches a safe terminal callback.
  static func withPreparedFile<Value>(imageData: Data,
                                      temporaryDirectory: URL = FileManager.default.temporaryDirectory,
                                      isCurrent: () -> Bool = { true },
                                      operation: (URL) async throws -> Value) async throws -> Value {
    try Task.checkCancellation()
    guard isCurrent() else { throw CancellationError() }
    let metadata = try NEAvatarUploadValidation.metadata(imageData)
    let fileURL = temporaryDirectory.appendingPathComponent("avatar-\(UUID().uuidString).\(metadata.fileExtension)")
    defer { try? FileManager.default.removeItem(at: fileURL) }
    try imageData.write(to: fileURL, options: .atomic)
    try Task.checkCancellation()
    let result = try await operation(fileURL)
    try Task.checkCancellation()
    guard isCurrent() else { throw CancellationError() }
    return result
  }

  static func upload(imageData: Data) async throws -> String {
    let account = NEAccountContext.accountId
    let generation = NEAccountContext.generation
    return try await withPreparedFile(imageData: imageData, isCurrent: {
      NEAccountContext.accountId == account && NEAccountContext.generation == generation
    }) { fileURL in
      // The continuation ends only after upload or successful SDK cancellation,
      // so cancellation cannot remove a file the SDK is still reading.
      let operation = NEAvatarUploadOperation(fileURL: fileURL)
      let result = await withTaskCancellationHandler(operation: {
        await operation.run()
      }, onCancel: {
        Task { @MainActor in operation.cancel() }
      })
      guard NEAccountContext.accountId == account, NEAccountContext.generation == generation else { throw CancellationError() }
      return try NEAvatarUploadValidation.url(result.get())
    }
  }
}

@MainActor
private final class NEAvatarUploadOperation {
  private let fileURL: URL
  private var task: V2NIMUploadFileTask?
  private var once: NECallbackContinuation<Result<String, Error>>?
  private var cancelled = false

  init(fileURL: URL) { self.fileURL = fileURL }

  func run() async -> Result<String, Error> {
    if cancelled || Task.isCancelled { return .failure(CancellationError()) }
    return await withCheckedContinuation { continuation in
      let once = NECallbackContinuation(continuation)
      self.once = once
      let params = V2NIMUploadFileParams()
      params.filePath = fileURL.path
      params.sceneName = V2NIMStorageSceneConfig.default_IM().sceneName ?? ""
      let task = NIMSDK.shared().v2StorageService.createUploadFileTask(params)
      self.task = task
      NIMSDK.shared().v2StorageService.uploadFile(task) { url in
        once.resume(returning: .success(url))
      } failure: { error in
        once.resume(returning: .failure(NSError(domain: "NIMSDK", code: Int(error.code),
                                                userInfo: [NSLocalizedDescriptionKey: error.desc])))
      } progress: { _ in }
    }
  }

  func cancel() {
    cancelled = true
    guard let task, let once else { return }
    NIMSDK.shared().v2StorageService.cancelUploadFile(task) {
      once.resume(returning: .failure(CancellationError()))
    } failure: { _ in
      // Cancellation can race terminal completion. Retain the file until the
      // original upload callback; its caller then observes Task cancellation.
    }
  }
}
