import SwiftUI
import NEChatCoreKitOS
import NIMSDK

struct SettingsView: View {
  @EnvironmentObject private var appState: NEAppState
  @EnvironmentObject private var localization: NELocalizationManager
  @Environment(\.neSkin) private var skin
  @State private var showsLogoutConfirm = false

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        header
        SettingsAppearanceSection()
        band
        SettingsAboutSection()
        band
        logoutRow
      }
    }
    .background(skin.colors.canvas)
    .neConfirmDialog(
      isPresented: $showsLogoutConfirm,
      title: NEL10n.text("settings_sign_out"),
      message: NEL10n.text("settings_logout_confirm"),
      confirmTitle: NEL10n.text("settings_sign_out"),
      cancelTitle: NEL10n.text("common_cancel"),
      destructive: true
    ) {
      SessionStore.clear()
      appState.authStore.logout { appState.resetForLogout() }
    }
  }

  private var header: some View {
    HStack {
      Text(localization.string("tab_settings"))
        .font(.system(size: 32, weight: .semibold))
        .foregroundColor(skin.colors.textTitle)
      Spacer()
    }
    .padding(.horizontal, 20)
    .padding(.top, 8)
    .padding(.bottom, 8)
  }

  private var band: some View {
    Rectangle()
      .fill(skin.colors.separatorBand)
      .frame(height: 8)
  }

  private var logoutRow: some View {
    Button { showsLogoutConfirm = true } label: {
      HStack(spacing: 14) {
        NEIconView(skin.icons.logout, size: 24, color: skin.colors.dangerInk)
        Text(NEL10n.text("settings_sign_out"))
          .font(.system(size: 16, weight: .medium))
          .foregroundColor(skin.colors.dangerInk)
        Spacer()
      }
      .padding(.horizontal, 12)
      .frame(height: 60)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

private struct SettingsAppearanceSection: View {
  @EnvironmentObject private var appState: NEAppState
  @EnvironmentObject private var localization: NELocalizationManager
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(spacing: 0) {
      SettingsNavigationRow(
        icon: skin.icons.palette,
        title: localization.string("appearance"),
        subtitle: localization.string(appState.skinManager.skin.displayNameKey),
        showsTopDivider: false
      ) {
        appState.router.push(.appearance)
      }
      SettingsNavigationRow(
        icon: skin.icons.globe,
        title: localization.string("language"),
        subtitle: localization.language.nativeName
      ) {
        appState.router.push(.language)
      }
    }
  }
}

private struct SettingsAboutSection: View {
  @EnvironmentObject private var appState: NEAppState
  @EnvironmentObject private var localization: NELocalizationManager
  @Environment(\.neSkin) private var skin

  var body: some View {
    SettingsNavigationRow(
      icon: skin.icons.info,
      title: localization.string("settings_about"),
      subtitle: "NIM SDK version \(NIMSDK.shared().sdkVersion())",
      showsTopDivider: false
    ) {
      appState.router.push(.about)
    }
  }
}

private struct SettingsNavigationRow: View {
  let icon: NESkinToken.NEIcon
  let title: String
  let subtitle: String
  var showsTopDivider = true
  let action: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(spacing: 0) {
      if showsTopDivider {
        Rectangle()
          .fill(skin.colors.separator)
          .frame(height: 0.5)
          .padding(.leading, 50)
          .padding(.trailing, 12)
      }
      NEListRow(
        title: title,
        subtitle: subtitle,
        minHeight: 60,
        showsChevron: true,
        action: action,
        background: skin.colors.canvas,
        leading: { NEIconView(icon, size: 24, color: skin.colors.textTitle) },
        trailing: { EmptyView() }
      )
    }
  }
}
