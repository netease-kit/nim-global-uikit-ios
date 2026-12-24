import SwiftUI
import UIKit

/// A local avatar transaction. Preparing a group does not upload or mutate a team.
@MainActor
public struct NETeamAvatarDraft {
  public var colorIndex = 2
  public var iconIndex = 3
  public var text = ""
  public var photo: UIImage? {
    didSet { animatedPhotoData = nil }
  }
  private var animatedPhotoData: Data?

  public init() {}

  public func image(size: CGFloat = 512) -> UIImage? {
    if animatedPhotoData != nil { return photo }
    return NETeamAvatarArtwork.image(size: size, color: NETeamAvatarArtwork.colors[safeColorIndex],
      iconIndex: safeIconIndex, text: String(text.prefix(4)), photo: photo)
  }

  public func jpegData() -> Data? { image()?.jpegData(compressionQuality: 0.9) }

  /// Persistence uses the original compressed GIF/APNG, never a preview frame.
  /// Generated artwork and static cropped photographs keep their existing JPEG.
  public func imageData() -> Data? { animatedPhotoData ?? jpegData() }

  public mutating func selectPhoto(_ selection: NEAvatarImageSelection) {
    photo = selection.image
    animatedPhotoData = selection.originalAnimatedData
  }

  private var safeColorIndex: Int { NETeamAvatarArtwork.colors.indices.contains(colorIndex) ? colorIndex : 2 }
  private var safeIconIndex: Int { NETeamAvatarArtwork.icons.indices.contains(iconIndex) ? iconIndex : 3 }
}

/// The same 40-point artwork coordinates drive the preview, candidates and uploaded JPEG.
@MainActor
private enum NETeamAvatarArtwork {
  struct Icon {
    let asset: String
    let frame: CGRect
    let color: UIColor
  }

  static let colors: [UIColor] = ([0xC069EC, 0x0078FF, 0x5856D6, 0x21D0D0,
    0x34C759, 0xF4C44A, 0xFFA419, 0xF5544A] as [UInt32]).map { UIColor(neHex: $0) }

  static let icons: [Icon] = [
    Icon(asset: "team_avatar_bolt", frame: CGRect(x: 12.5, y: 10.5, width: 15, height: 19), color: UIColor(neHex: 0xC069EC)),
    Icon(asset: "team_avatar_smile", frame: CGRect(x: 10.5, y: 10.5, width: 19, height: 19), color: UIColor(neHex: 0x0078FF)),
    Icon(asset: "team_avatar_chat", frame: CGRect(x: 10.5, y: 10.5, width: 20, height: 19), color: UIColor(neHex: 0x1861DF)),
    Icon(asset: "team_avatar_building", frame: CGRect(x: 11, y: 10.5, width: 18, height: 19), color: UIColor(neHex: 0x5856D6)),
    Icon(asset: "team_avatar_bulb", frame: CGRect(x: 12.23889, y: 10, width: 16, height: 20), color: UIColor(neHex: 0x21D0D0)),
    Icon(asset: "team_avatar_shield", frame: CGRect(x: 13, y: 13, width: 14, height: 16), color: UIColor(neHex: 0x34C759)),
    Icon(asset: "team_avatar_rocket", frame: CGRect(x: 10.5, y: 10.49902, width: 19, height: 19), color: UIColor(neHex: 0xF4C44A)),
    Icon(asset: "team_avatar_diamond", frame: CGRect(x: 10.5, y: 11.5, width: 20, height: 17), color: UIColor(neHex: 0xFF9500)),
  ]

  static func image(size: CGFloat, color: UIColor, iconIndex: Int, text: String = "", photo: UIImage? = nil) -> UIImage? {
    guard size.isFinite, size > 0, icons.indices.contains(iconIndex) else { return nil }
    let icon = icons[iconIndex]
    let glyph: UIImage?
    if photo == nil, text.isEmpty {
      guard let image = UIImage(named: icon.asset, in: NEAssets.bundle, compatibleWith: nil) else { return nil }
      glyph = image.withTintColor(.white, renderingMode: .alwaysOriginal)
    } else { glyph = nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
      color.setFill()
      context.fill(CGRect(x: 0, y: 0, width: size, height: size))
      if let photo, photo.size.width > 0, photo.size.height > 0 {
        let scale = max(size / photo.size.width, size / photo.size.height)
        let width = photo.size.width * scale, height = photo.size.height * scale
        photo.draw(in: CGRect(x: (size - width) / 2, y: (size - height) / 2, width: width, height: height))
      } else if !text.isEmpty {
        let value = text as NSString
        var font = UIFont.systemFont(ofSize: size * 0.4, weight: .semibold)
        let originalWidth = value.size(withAttributes: [.font: font]).width
        if originalWidth > size * 0.8 { font = font.withSize(font.pointSize * size * 0.8 / originalWidth) }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
        let measured = value.size(withAttributes: attributes)
        value.draw(at: CGPoint(x: (size - measured.width) / 2, y: (size - measured.height) / 2), withAttributes: attributes)
      } else if let glyph {
        let scale = size / 40
        glyph.draw(in: CGRect(x: icon.frame.minX * scale, y: icon.frame.minY * scale,
          width: icon.frame.width * scale, height: icon.frame.height * scale))
      }
    }
  }
}

/// Draft-only editor shared by group creation and an existing team's avatar change.
/// Its owner decides when a confirmed draft should be uploaded.
@MainActor
public struct NETeamAvatarEditor: View {
  private let onCancel: () -> Void
  private let onDone: (NETeamAvatarDraft) -> Void
  private let isSaving: Bool
  private let allowsSaving: Bool
  @State private var draft: NETeamAvatarDraft
  @State private var photoSource: PhotoSource?
  @Environment(\.neSkin) private var skin

  public init(initialDraft: NETeamAvatarDraft, onCancel: @escaping () -> Void,
              onDone: @escaping (NETeamAvatarDraft) -> Void, isSaving: Bool = false,
              allowsSaving: Bool = true) {
    _draft = State(initialValue: initialDraft)
    self.onCancel = onCancel
    self.onDone = onDone
    self.isSaving = isSaving
    self.allowsSaving = allowsSaving
  }

  private enum PhotoSource: Int, Identifiable {
    case camera, album
    var id: Int { rawValue }
    var sourceType: UIImagePickerController.SourceType { self == .camera ? .camera : .photoLibrary }
  }

  public var body: some View {
    GeometryReader { geometry in
      let columns = max(1, min(6, Int((max(0, geometry.size.width - 40) + 20) / 60)))
      VStack(spacing: 10) {
        NENavigationBar(title: NEL10n.text("team_avatar"), onBack: onCancel,
                        titleFont: skin.fonts.headline, centeredTitle: true,
                        backAccessibilityIdentifier: "teamAvatar.cancel") {
          HStack(spacing: 8) {
            if isSaving {
              ProgressView().accessibilityIdentifier("teamAvatar.saving")
            }
            if allowsSaving {
              Button(NEL10n.text("common_done")) {
                guard allowsSaving else { return }
                onDone(draft)
              }
              .font(.system(size: 15, weight: .medium))
              .foregroundColor(skin.colors.accent)
              .padding(.horizontal, 16)
              .frame(height: 44)
              .modifier(NEGlassSurface(in: Capsule(), isInteractive: true))
              .accessibilityIdentifier("teamAvatar.done")
            }
          }
        }

        ScrollView {
          VStack(spacing: 20) {
            ZStack(alignment: .bottomTrailing) {
              preview(draft: draft, size: 136)
                .accessibilityIdentifier("teamAvatar.preview")
              Menu {
                Button(NEL10n.text("avatar_take_photo")) { photoSource = .camera }
                  .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                Button(NEL10n.text("avatar_choose_album")) { photoSource = .album }
              } label: {
                Image("team_avatar_camera", bundle: NEAssets.bundle)
                  .renderingMode(.template).resizable().scaledToFit()
                  .frame(width: 18, height: 18)
                  .foregroundColor(skin.colors.surface)
                  .frame(width: 38, height: 38)
                  .background(Circle().fill(skin.colors.textPrimary))
              }
              .accessibilityLabel(NEL10n.text("team_avatar"))
              .accessibilityIdentifier("teamAvatar.camera")
            }

            HStack(spacing: 0) {
              ForEach(NETeamAvatarArtwork.colors.indices, id: \.self) { index in
                if index > 0 { Spacer(minLength: 0) }
                Button {
                  draft.colorIndex = index
                  draft.photo = nil
                } label: {
                  Circle().fill(Color(uiColor: NETeamAvatarArtwork.colors[index])).frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NEL10n.text("team_avatar"))
                .accessibilityValue("\(index + 1)")
                .accessibilityAddTraits(draft.colorIndex == index && draft.photo == nil ? .isSelected : [])
                .accessibilityIdentifier("teamAvatar.color.\(index)")
              }
            }

            TextField("", text: $draft.text,
              prompt: Text(NEL10n.text("avatar_text_placeholder")).foregroundColor(skin.colors.textPlaceholder))
              .font(Font(ne: skin.fonts.body.withSize(15)))
              .foregroundColor(skin.colors.textPrimary)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
              .neClearable(text: $draft.text)
              .padding(.horizontal, 16)
              .frame(height: 40)
              .background(Capsule().fill(skin.colors.inputBackground))
              .accessibilityIdentifier("teamAvatar.text")
              .onChange(of: draft.text) { value in
                if value.count > 4 { draft.text = String(value.prefix(4)) }
                if !value.isEmpty { draft.photo = nil }
              }

            VStack(spacing: 12) {
              Text(NEL10n.text("avatar_select_icon"))
                .font(Font(ne: skin.fonts.body.withSize(17)))
                .foregroundColor(skin.colors.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(skin.colors.separator).frame(height: 1) }
              LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: 20), count: columns),
                        alignment: .leading, spacing: 20) {
                ForEach(NETeamAvatarArtwork.icons.indices, id: \.self) { index in
                  Button {
                    draft.iconIndex = index
                    draft.text = ""
                    draft.photo = nil
                  } label: {
                    if let image = NETeamAvatarArtwork.image(size: 120,
                      color: NETeamAvatarArtwork.icons[index].color, iconIndex: index) {
                      Image(uiImage: image).resizable().frame(width: 40, height: 40).clipShape(Circle())
                    }
                  }
                  .buttonStyle(.plain)
                  .accessibilityLabel(NEL10n.text("avatar_select_icon"))
                  .accessibilityValue("\(index + 1)")
                  .accessibilityAddTraits(draft.iconIndex == index && draft.text.isEmpty && draft.photo == nil ? .isSelected : [])
                  .accessibilityIdentifier("teamAvatar.icon.\(index)")
                }
              }
            }
          }
          .padding(.horizontal, 20)
          .padding(.top, 20)
          .padding(.bottom, 20)
        }
      }
      .padding(.bottom, 12)
      .background(skin.colors.surface)
      .disabled(isSaving)
    }
    .sheet(item: $photoSource) { source in
      NEPhotoPicker(sourceType: source.sourceType, allowEditing: true, onAvatarPick: { selection in
        draft.selectPhoto(selection)
        photoSource = nil
      })
      .ignoresSafeArea()
    }
  }

  @ViewBuilder
  private func preview(draft: NETeamAvatarDraft, size: CGFloat) -> some View {
    if let image = draft.image() {
      NEAnimatedImage(image: image, contentMode: .scaleAspectFill)
        .frame(width: size, height: size).clipShape(Circle())
    } else {
      Circle().fill(skin.colors.inputBackground).frame(width: size, height: size)
    }
  }
}
