import NEChatCoreKitOS
import SwiftUI

/// The current release exposes one Emoji library. Future sticker libraries do not
/// appear as inactive or placeholder category buttons.
struct ChatEmojiPanel: View {
  let canDelete: Bool
  let onSelect: (String) -> Void
  let onDelete: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    ScrollViewReader { scroll in
      VStack(spacing: 0) {
        ScrollView {
          LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 7), spacing: 8) {
            ForEach(NEEmojiCatalog.inputEmojis, id: \.self) { emoji in
              emojiButton(emoji).frame(height: 44)
            }
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 8)
          .id("emoji.top")
        }
        .accessibilityIdentifier("chat.emoji.library")

        HStack(spacing: 8) {
          category {
            withAnimation { scroll.scrollTo("emoji.top", anchor: .top) }
          }
          Spacer(minLength: 0)
          deleteButton
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .frame(height: 56)
        .background(skin.colors.surfaceAlt)
      }
    }
    // Three 44pt rows, two 8pt gaps and 8pt padding at each end,
    // followed by the independent 56pt toolbar. The remaining rows scroll.
    .frame(height: 220)
    .frame(maxWidth: .infinity)
    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(skin.colors.surfaceAlt))
    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    .accessibilityElement(children: .contain)
  }

  private var deleteButton: some View {
    Button(action: onDelete) {
      Image("emoji_backspace", bundle: NEAssets.bundle)
        .renderingMode(.template).resizable().scaledToFit()
        .foregroundColor(skin.colors.textPrimary)
        .frame(width: 23, height: 20)
        .frame(width: 40, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!canDelete)
    .accessibilityLabel(NEL10n.text("common_delete"))
    .accessibilityIdentifier("chat.emoji.delete")
  }

  private func emojiButton(_ emoji: String) -> some View {
    Button { onSelect(emoji) } label: {
      Group {
        if let image = NEEmojiCatalog.image(for: emoji) {
          Image(uiImage: image).resizable().scaledToFit()
        } else {
          Text(emoji).font(.system(size: 35))
        }
      }
      .frame(width: 35, height: 35)
      .frame(maxWidth: .infinity, minHeight: 40)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(emoji)
    .accessibilityIdentifier("chat.emoji.insert." + NEEmojiCatalog.assetName(for: emoji) + ".all")
  }

  private func category(action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image("emoji_category_faces", bundle: NEAssets.bundle).renderingMode(.template).resizable().scaledToFit()
        .foregroundColor(skin.colors.textPrimary)
        .frame(width: 24, height: 24)
        .frame(width: 56, height: 40)
        .background(Capsule().fill(skin.colors.surface))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(NEL10n.text("chat_emoji_all"))
    .accessibilityIdentifier("chat.emoji.category")
  }
}
