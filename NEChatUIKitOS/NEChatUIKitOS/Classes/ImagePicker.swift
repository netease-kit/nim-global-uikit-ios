import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import NEChatCoreKitOS
struct ImagePicker: UIViewControllerRepresentable {
  var sourceType: UIImagePickerController.SourceType = .photoLibrary
  let onPick: (UIImage) -> Void
  var onVideo: ((URL) -> Void)? = nil

  @Environment(\.dismiss) private var dismiss

  func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = sourceType
    if onVideo != nil { picker.mediaTypes = ["public.image", "public.movie"] }
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

  func makeCoordinator() -> Coordinator {
    Coordinator(onPick: onPick, onVideo: onVideo, dismiss: { dismiss() })
  }

  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let onPick: (UIImage) -> Void
    let onVideo: ((URL) -> Void)?
    let dismiss: () -> Void

    init(onPick: @escaping (UIImage) -> Void, onVideo: ((URL) -> Void)?, dismiss: @escaping () -> Void) {
      self.onPick = onPick
      self.onVideo = onVideo
      self.dismiss = dismiss
    }

    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      if let url = info[.mediaURL] as? URL { onVideo?(url) }
      else if let image = info[.originalImage] as? UIImage { onPick(image) }
      dismiss()
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
      dismiss()
    }
  }
}

/// One album presentation belongs to one account and conversation. Camera and
/// avatar callers continue to use the single-result ImagePicker above.
struct ChatMediaPickerRequest: Identifiable, Equatable {
  let id = UUID()
  let accountId: String
  let conversationId: String
  let replyMessageId: String?

  init(accountId: String, conversationId: String, replyMessageId: String? = nil) {
    self.accountId = accountId
    self.conversationId = conversationId
    self.replyMessageId = replyMessageId
  }

  var selectionLimit: Int {
    NEChatMediaSelectionPolicy.selectionLimit(isReply: replyMessageId != nil)
  }
}

struct ChatMediaPicker: UIViewControllerRepresentable {
  let request: ChatMediaPickerRequest
  let canSubmit: () -> Bool
  let onPick: (NEChatMediaBatch) throws -> Void
  let onClose: () -> Void

  static func configuration(isReply: Bool = false) -> PHPickerConfiguration {
    var configuration = PHPickerConfiguration()
    configuration.filter = .any(of: [.images, .videos])
    configuration.selectionLimit = NEChatMediaSelectionPolicy.selectionLimit(isReply: isReply)
    configuration.selection = .ordered
    configuration.preferredAssetRepresentationMode = .current
    return configuration
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(request: request, canSubmit: canSubmit, onPick: onPick, onClose: onClose)
  }

  func makeUIViewController(context: Context) -> PHPickerViewController {
    let picker = PHPickerViewController(configuration: Self.configuration(isReply: request.replyMessageId != nil))
    picker.delegate = context.coordinator
    picker.view.accessibilityIdentifier = "chat.media.picker"
    return picker
  }

  func updateUIViewController(_ controller: PHPickerViewController, context: Context) {
    context.coordinator.canSubmit = canSubmit
    context.coordinator.onPick = onPick
    context.coordinator.onClose = onClose
  }

  static func dismantleUIViewController(_ controller: PHPickerViewController, coordinator: Coordinator) {
    coordinator.cancel()
  }

  @MainActor final class Coordinator: NSObject, PHPickerViewControllerDelegate {
    let request: ChatMediaPickerRequest
    var canSubmit: () -> Bool
    var onPick: (NEChatMediaBatch) throws -> Void
    var onClose: () -> Void
    private var generation = UUID()
    private var task: Task<Void, Never>?
    private var currentLoad: ChatMediaItemLoad?
    private var batch: NEChatMediaBatch?
    private var committed = false
    private var indicator: UIActivityIndicatorView?

    init(request: ChatMediaPickerRequest, canSubmit: @escaping () -> Bool,
         onPick: @escaping (NEChatMediaBatch) throws -> Void, onClose: @escaping () -> Void) {
      self.request = request
      self.canSubmit = canSubmit
      self.onPick = onPick
      self.onClose = onClose
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
      if results.isEmpty {
        cancel()
        onClose()
      } else {
        loadProviders(results.map(\.itemProvider), in: picker)
      }
    }

    /// The delegate and component paths share the same ordered provider path.
    func loadProviders(_ providers: [NSItemProvider], in picker: PHPickerViewController) {
      guard !committed else { return }
      cancelPending()
      guard canSubmit() else { onClose(); return }
      let selections: [(NSItemProvider, NEChatMediaKind, String)]
      let prepared: NEChatMediaBatch
      do {
        selections = try providers.map { provider in
          let (kind, identifier) = try Self.representation(for: provider)
          return (provider, kind, identifier)
        }
        try NEChatMediaSelectionPolicy.validateSelection(selections.map { $0.1 }, isReply: request.replyMessageId != nil)
        prepared = try NEChatMediaBatch(accountId: request.accountId, conversationId: request.conversationId,
          isReply: request.replyMessageId != nil)
      } catch {
        showError(error, in: picker)
        return
      }
      batch = prepared
      let token = generation
      showProgress(in: picker)
      task = Task { [weak self] in
        do {
          for (provider, kind, identifier) in selections {
            try Task.checkCancellation()
            guard let self, self.generation == token, self.canSubmit() else { throw CancellationError() }
            let load = ChatMediaItemLoad()
            self.currentLoad = load
            try await load.stage(provider, identifier: identifier, kind: kind, into: prepared)
            if self.generation == token, self.currentLoad === load { self.currentLoad = nil }
          }
          try Task.checkCancellation()
          try await prepared.prepare()
          try Task.checkCancellation()
          guard let self, self.generation == token, self.canSubmit() else { throw CancellationError() }
          // No await between current-request validation and the store's atomic
          // adoption. The SDK keeps the adopted files for upload and retry.
          try self.onPick(prepared)
          self.committed = true
          self.batch = nil
          self.task = nil
          self.hideProgress()
          self.onClose()
        } catch {
          prepared.cancel()
          guard let self, self.generation == token else { return }
          self.currentLoad = nil
          self.batch = nil
          self.task = nil
          self.hideProgress()
          if error is CancellationError || Self.isCancellation(error) || !self.canSubmit() {
            self.onClose()
          } else {
            self.showError(error, in: picker)
          }
        }
      }
    }

    static func representation(for provider: NSItemProvider) throws -> (NEChatMediaKind, String) {
      // Live Photos may expose more than one representation. Prefer their
      // static image, matching the image-message handling without PHAsset.
      if let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }) {
        return (.image, type)
      }
      if let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .movie) == true }) {
        return (.video, type)
      }
      throw NEChatMediaError.invalidFile
    }

    private static func isCancellation(_ error: Error) -> Bool {
      guard let value = error as? NEChatMediaError else { return false }
      switch value {
      case .cancelled, .contextChanged: return true
      default: return false
      }
    }

    func cancel() {
      cancelPending()
    }

    private func cancelPending() {
      generation = UUID()
      task?.cancel()
      task = nil
      currentLoad?.cancel()
      currentLoad = nil
      batch?.cancel()
      batch = nil
      hideProgress()
    }

    private func showProgress(in picker: PHPickerViewController) {
      let spinner = UIActivityIndicatorView(style: .large)
      spinner.color = .label
      spinner.center = CGPoint(x: picker.view.bounds.midX, y: picker.view.bounds.midY)
      spinner.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
      spinner.isUserInteractionEnabled = false
      spinner.isAccessibilityElement = true
      spinner.accessibilityLabel = NEL10n.text("chat_media_preparing")
      spinner.accessibilityIdentifier = "chat.media.preparing"
      picker.view.addSubview(spinner)
      spinner.startAnimating()
      indicator = spinner
    }

    private func hideProgress() {
      indicator?.stopAnimating()
      indicator?.removeFromSuperview()
      indicator = nil
    }

    private func showError(_ error: Error, in picker: PHPickerViewController) {
      let description: String
      if let error = error as? NEChatMediaError {
        switch error {
        case .selectionLimit:
          description = NEL10n.format(error.localizationKey, request.selectionLimit)
        case .videoDuration:
          description = NEL10n.format(error.localizationKey, Int(NEChatMediaSelectionPolicy.maxVideoDuration))
        case .fileSize:
          description = NEL10n.format(error.localizationKey, Int(NEChatMediaSelectionPolicy.maxFileBytes / 1_000_000))
        default:
          description = NEL10n.text(error.localizationKey)
        }
      } else {
        description = NEL10n.text("chat_media_prepare_failed")
      }
      let alert = UIAlertController(title: NEL10n.text("common_failed"), message: description, preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: NEL10n.text("common_ok"), style: .default))
      picker.present(alert, animated: true)
    }
  }
}

/// A cancellation can precede registration or race a late item-provider callback.
/// Resume once, and retain the batch until any in-progress copy has returned.
final class ChatMediaItemLoad: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Void, Error>?
  private var result: Result<Void, Error>?
  private var progress: Progress?

  func stage(_ provider: NSItemProvider, identifier: String, kind: NEChatMediaKind,
             into batch: NEChatMediaBatch) async throws {
    try await withTaskCancellationHandler(operation: {
      try await withCheckedThrowingContinuation { pending in
        lock.lock()
        if let result {
          lock.unlock()
          pending.resume(with: result)
          return
        }
        continuation = pending
        lock.unlock()
        let loading = provider.loadFileRepresentation(forTypeIdentifier: identifier) { [self, batch] url, error in
          lock.lock()
          let finished = result != nil
          lock.unlock()
          guard !finished else { return }
          do {
            if let error { throw error }
            guard let url else { throw NEChatMediaError.invalidFile }
            // Provider files stop being valid when this block returns.
            try batch.stageFile(from: url, kind: kind)
            finish(.success(()))
          } catch {
            finish(.failure(error))
          }
        }
        lock.lock()
        let finished = result != nil
        if !finished { progress = loading }
        lock.unlock()
        if finished { loading.cancel() }
      }
    }, onCancel: { self.cancel() })
  }

  func cancel() {
    finish(.failure(CancellationError()), cancelProgress: true)
  }

  private func finish(_ value: Result<Void, Error>, cancelProgress: Bool = false) {
    lock.lock()
    guard result == nil else { lock.unlock(); return }
    result = value
    let pending = continuation
    let loading = progress
    continuation = nil
    progress = nil
    lock.unlock()
    if cancelProgress { loading?.cancel() }
    pending?.resume(with: value)
  }
}
