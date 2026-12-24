import SwiftUI
import NEChatCoreKitOS
struct AppearanceDemoView: View {
  @EnvironmentObject private var skinManager: NESkinManager
  @Environment(\.neSkin) private var skin

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: skin.spacing.l) {
        sectionTitle(NEL10n.text("theme"))
        VStack(spacing: 0) {
          ForEach(Array(NESkin.allCasesSorted.enumerated()), id: \.element) { index, item in
            skinRow(item)
            if index < NESkin.allCasesSorted.count - 1 {
              Divider().overlay(skin.colors.separator)
            }
          }
        }
        .background(skin.colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: skin.radius.card))

      }
      .padding(skin.spacing.l)
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("appearance"))
    .navigationBarTitleDisplayMode(.inline)
  }

  private func sectionTitle(_ text: String) -> some View {
    Text(text)
      .font(Font(ne: skin.fonts.caption))
      .foregroundColor(skin.colors.textSecondary)
  }

  private func radio(selected: Bool) -> some View {
    ZStack {
      Circle()
        .stroke(selected ? skin.colors.accent : skin.colors.separator, lineWidth: 1.5)
        .frame(width: 20, height: 20)
      if selected {
        Circle()
          .fill(skin.colors.accent)
          .frame(width: 10, height: 10)
      }
    }
  }

  private func skinRow(_ item: NESkin) -> some View {
    Button {
      skinManager.select(item)
    } label: {
      HStack(spacing: skin.spacing.m) {
        HStack(spacing: 0) {
          Rectangle().fill(item.token.colors.canvas).frame(width: 20, height: 28)
          Rectangle().fill(item.token.colors.bubbleOut).frame(width: 20, height: 28)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
          RoundedRectangle(cornerRadius: 6).stroke(skin.colors.separator, lineWidth: skin.size.hairline)
        )

        Text(NEL10n.text(item.displayNameKey))
          .font(Font(ne: skin.fonts.body))
          .foregroundColor(skin.colors.textPrimary)
        Spacer()
        radio(selected: skinManager.skin == item)
      }
      .padding(.horizontal, skin.spacing.l)
      .frame(minHeight: skin.size.settingsRowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
