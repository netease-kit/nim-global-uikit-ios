import SwiftUI
import NEChatCoreKitOS
struct LanguageDemoView: View {
  @EnvironmentObject private var localization: NELocalizationManager
  @Environment(\.neSkin) private var skin

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        ForEach(NEAppLanguage.allCases) { language in
          Button {
            localization.setLanguage(language)
          } label: {
            HStack(spacing: skin.spacing.m) {
              VStack(alignment: .leading, spacing: 2) {
                Text(language.nativeName)
                  .font(Font(ne: skin.fonts.body))
                  .foregroundColor(skin.colors.textPrimary)
                Text(language.englishName)
                  .font(Font(ne: skin.fonts.caption))
                  .foregroundColor(skin.colors.textSecondary)
              }
              Spacer()
              if localization.language == language {
                NEIconView(skin.icons.check, size: 20, color: skin.colors.accent)
                  .foregroundColor(skin.colors.accent)
              }
            }
            .padding(.horizontal, skin.spacing.l)
            .frame(minHeight: skin.size.settingsRowHeight)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("language.\(language.rawValue)")
          if language != NEAppLanguage.allCases.last {
            Divider().overlay(skin.colors.separator)
          }
        }
      }
      .background(skin.colors.surface)
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("language"))
    .navigationBarTitleDisplayMode(.inline)
  }
}
