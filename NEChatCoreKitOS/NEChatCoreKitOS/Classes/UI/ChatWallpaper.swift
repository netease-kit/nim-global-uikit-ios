import SwiftUI
import UIKit
import Photos

public enum ChatWallpaperStore {
  public static let changedNotification = Notification.Name("NEChatWallpaperChanged")
  public static let globalKey = "global"

  private static func key(_ conversationId: String) -> String {
    "ne.chat.wallpaper.\(conversationId)"
  }

  public static func image(for conversationId: String) -> UIImage? {
    guard let data = UserDefaults.standard.data(forKey: key(conversationId)) else { return nil }
    return UIImage(data: data)
  }

  /// Conversation-specific background takes priority; otherwise use the global chat background.
  public static func resolvedImage(for conversationId: String) -> UIImage? {
    image(for: conversationId) ?? globalImage()
  }

  public static func globalImage() -> UIImage? {
    image(for: globalKey)
  }

  public static func save(_ image: UIImage, for conversationId: String) {
    guard let data = image.jpegData(compressionQuality: 0.9) else { return }
    UserDefaults.standard.set(data, forKey: key(conversationId))
    NotificationCenter.default.post(name: changedNotification, object: conversationId)
  }

  public static func clear(for conversationId: String) {
    UserDefaults.standard.removeObject(forKey: key(conversationId))
    NotificationCenter.default.post(name: changedNotification, object: conversationId)
  }

  public static func clearGlobal() {
    clear(for: globalKey)
  }
}

public struct ChatBackgroundPickerView: View {
  let conversationId: String
  @Environment(\.dismiss) private var dismiss
  @Environment(\.neSkin) private var skin
  @State private var image: UIImage?
  @State private var showsPicker = false

  public init(conversationId: String) {
    self.conversationId = conversationId
    _image = State(initialValue: ChatWallpaperStore.resolvedImage(for: conversationId))
  }

  public var body: some View {
    VStack(spacing: 0) {
      header
      GeometryReader { geometry in
        ScrollView(showsIndicators: false) {
          VStack(spacing: 20) {
            preview
              .frame(width: geometry.size.width, height: geometry.size.width * 256 / 402)
            changeButton
            if ChatWallpaperStore.image(for: conversationId) != nil {
              Button(NEL10n.text("settings_reset_chat_background")) {
                ChatWallpaperStore.clear(for: conversationId)
                image = ChatWallpaperStore.resolvedImage(for: conversationId)
              }
              .font(Font(ne: skin.fonts.body))
              .foregroundColor(.white)
              .padding(.horizontal, 20)
              .frame(minHeight: 44)
              .background(Capsule().fill(Color.white.opacity(0.14)))
              .buttonStyle(.plain)
              .accessibilityIdentifier("chatBackground.reset")
            }
          }
          .padding(.vertical, 20)
          .frame(maxWidth: .infinity)
          .frame(minHeight: geometry.size.height, alignment: .center)
        }
      }
    }
    .background(Color(uiColor: UIColor(neHex: 0x111111)).ignoresSafeArea())
    .preferredColorScheme(.dark)
    .onReceive(NotificationCenter.default.publisher(for: ChatWallpaperStore.changedNotification)) { _ in
      image = ChatWallpaperStore.resolvedImage(for: conversationId)
    }
    .sheet(isPresented: $showsPicker) {
      NEPhotoPicker { picked in
        image = picked
        ChatWallpaperStore.save(picked, for: conversationId)
        showsPicker = false
      }
    }
  }

  private var header: some View {
    HStack {
      Button { dismiss() } label: {
        NEIconView(skin.icons.close, size: 24, color: .white)
          .frame(width: 44, height: 44)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(NEL10n.text("common_close"))
      .accessibilityIdentifier("chatBackground.close")
      Spacer(minLength: 12)
      Text(NEL10n.text("chat_background_preview_title"))
        .font(Font(ne: skin.fonts.headline.withSize(17)))
        .foregroundColor(.white)
        .lineLimit(1)
      Spacer(minLength: 12)
      Color.clear.frame(width: 44, height: 44)
    }
    .padding(.horizontal, 20)
    .frame(height: 60)
  }

  private var preview: some View {
    Group {
      if let image {
        Image(uiImage: image).resizable().scaledToFit()
      } else {
        skin.colors.canvas
      }
    }
    .accessibilityLabel(NEL10n.text("settings_chat_background"))
    .accessibilityIdentifier("chatBackground.preview")
  }

  private var changeButton: some View {
    Button { showsPicker = true } label: {
      HStack(spacing: 8) {
        NEIconView(skin.icons.edit, size: 24, color: .white)
        Text(NEL10n.text("change_background"))
          .font(Font(ne: skin.fonts.body.withSize(17)))
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      .foregroundColor(.white)
      .padding(.horizontal, 15)
      .padding(.vertical, 12)
      .frame(minHeight: 50)
      .background(Capsule().fill(Color(uiColor: UIColor(neHex: 0x333333))))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("chatBackground.change")
  }

}

public struct NEPhotoPicker: UIViewControllerRepresentable {
  var sourceType: UIImagePickerController.SourceType = .photoLibrary
  var allowEditing = false
  let onPick: ((UIImage) -> Void)?
  private var onAvatarPick: ((NEAvatarImageSelection) -> Void)?
  public init(sourceType: UIImagePickerController.SourceType = .photoLibrary, allowEditing: Bool = false,
              onPick: @escaping (UIImage) -> Void) {
    self.sourceType = sourceType
    self.allowEditing = allowEditing
    self.onPick = onPick
  }
  /// Avatar mode preserves a GIF/APNG original while continuing to use the
  /// native editor's editedImage for static photographs. Wallpaper callers
  /// retain the existing UIImage-only behavior.
  public init(sourceType: UIImagePickerController.SourceType = .photoLibrary, allowEditing: Bool = true,
              onAvatarPick: @escaping (NEAvatarImageSelection) -> Void) {
    self.sourceType = sourceType
    self.allowEditing = allowEditing
    onPick = nil
    self.onAvatarPick = onAvatarPick
  }
  public func makeCoordinator() -> Coordinator {
    Coordinator(sourceType: sourceType, onPick: onPick, onAvatarPick: onAvatarPick)
  }
  public func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = sourceType
    picker.allowsEditing = allowEditing
    picker.delegate = context.coordinator
    return picker
  }
  public func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
  public final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private let sourceType: UIImagePickerController.SourceType
    private let onPick: ((UIImage) -> Void)?
    private let onAvatarPick: ((NEAvatarImageSelection) -> Void)?
    private let accountId: String?
    private let accountGeneration: UUID
    init(sourceType: UIImagePickerController.SourceType, onPick: ((UIImage) -> Void)?,
         onAvatarPick: ((NEAvatarImageSelection) -> Void)?) {
      self.sourceType = sourceType
      self.onPick = onPick
      self.onAvatarPick = onAvatarPick
      accountId = NEAccountContext.accountId
      accountGeneration = NEAccountContext.generation
    }
    public func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
      if let onAvatarPick {
        guard accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else {
          picker.dismiss(animated: true); return
        }
        do {
          let data: Data?
          if let url = info[.imageURL] as? URL {
            guard url.isFileURL, let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
              throw NEAvatarUploadError.originalUnavailable
            }
            guard Int64(size) <= NEChatMediaSelectionPolicy.maxFileBytes else {
              throw NEAvatarUploadError.fileTooLarge
            }
            data = try Data(contentsOf: url, options: .mappedIfSafe)
          } else { data = nil }
          let asset = info[.phAsset] as? PHAsset
          let sourceType = asset.flatMap { asset in
            PHAssetResource.assetResources(for: asset).first { $0.type == .photo }?.uniformTypeIdentifier
          }
          let selection = try NEAvatarImageSelection.picked(originalData: data,
            editedImage: info[.editedImage] as? UIImage, originalImage: info[.originalImage] as? UIImage,
            requiresOriginal: self.sourceType != .camera, assetIsAnimated: asset?.playbackStyle == .imageAnimated,
            expectedSourceType: sourceType)
          onAvatarPick(selection)
        } catch {
          picker.dismiss(animated: true) {
            if self.accountId == NEAccountContext.accountId, self.accountGeneration == NEAccountContext.generation {
              let message = (error as? NEAvatarUploadError)?.localizedMessage ?? NEL10n.text("avatar_original_unavailable")
              NEToast.show(message)
            }
          }
          return
        }
      } else if let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage { onPick?(image) }
      picker.dismiss(animated: true)
    }
    public func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
  }
}
