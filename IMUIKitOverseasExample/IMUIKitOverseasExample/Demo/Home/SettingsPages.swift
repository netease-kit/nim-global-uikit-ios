import SwiftUI
import UIKit
import WebKit
import UserNotifications
import NEChatCoreKitOS
struct NotificationsSettingsView: View {
  @EnvironmentObject private var appState: NEAppState
  @ObservedObject var settingsStore: NESettingsStore
  @Environment(\.neSkin) private var skin
  @State private var systemAuthorized = true
  @State private var message: String?

  var body: some View {
    Form {
      Section {
        Toggle(NEL10n.text("allow_notifications"), isOn: Binding(
          get: { settingsStore.notificationsEnabled },
          set: { value in
            message = nil
            if value { requestPermission() }
            else { settingsStore.notificationsEnabled = false; apply() }
          }
        ))
        Toggle(NEL10n.text("notify_sound"), isOn: Binding(
          get: { settingsStore.notificationSound },
          set: { settingsStore.notificationSound = $0; apply() }
        ))
        Toggle(NEL10n.text("notify_vibration"), isOn: Binding(
          get: { settingsStore.notificationVibration },
          set: { settingsStore.notificationVibration = $0; apply() }
        ))
        Toggle(NEL10n.text("show_preview"), isOn: Binding(
          get: { settingsStore.notificationPreview },
          set: { settingsStore.notificationPreview = $0; apply() }
        ))
        Toggle(NEL10n.text("settings_dnd"), isOn: Binding(
          get: { settingsStore.dndEnabled },
          set: { settingsStore.dndEnabled = $0; apply() }
        ))
      } footer: {
        Text(NEL10n.text("settings_notification_behavior_hint"))
          .foregroundColor(skin.colors.textSecondary)
      }

      Section {
          Button(NEL10n.text("settings_open_system_notifications")) {
            if let url = URL(string: UIApplication.openSettingsURLString) {
              UIApplication.shared.open(url)
            }
          }
      } footer: {
        if !systemAuthorized {
          Text(NEL10n.text("settings_system_notifications_denied"))
            .foregroundColor(skin.colors.dangerInk)
        }
      }

      if let message {
        Section {
          Text(message).foregroundColor(skin.colors.dangerInk)
        }
      }
    }
    .disabled(settingsStore.isApplyingNotificationConfig)
    .tint(skin.colors.accent)
    .navigationTitle(NEL10n.text("settings_notifications"))
    .navigationBarTitleDisplayMode(.inline)
    .background(skin.colors.canvas)
    .onAppear(perform: refreshAuthorization)
  }

  private func apply() {
    message = nil
    settingsStore.applyNotificationConfig { ok in
      if !ok { message = NEL10n.text("common_failed") }
    }
  }

  private func requestPermission() {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
      DispatchQueue.main.async {
        systemAuthorized = granted
        settingsStore.notificationsEnabled = granted
        if granted {
          UIApplication.shared.registerForRemoteNotifications()
        }
        apply()
      }
    }
  }

  private func refreshAuthorization() {
    UNUserNotificationCenter.current().getNotificationSettings { settings in
      DispatchQueue.main.async {
        systemAuthorized = settings.authorizationStatus == .authorized
          || settings.authorizationStatus == .provisional
      }
    }
  }
}

struct StorageSettingsView: View {
  @EnvironmentObject private var appState: NEAppState

  var body: some View {
    StorageSettingsContent(settingsStore: appState.settingsStore)
  }
}

private struct StorageSettingsContent: View {
  @EnvironmentObject private var appState: NEAppState
  @ObservedObject var settingsStore: NESettingsStore
  @Environment(\.neSkin) private var skin
  @State private var showsClearHistory = false
  @State private var cacheSize = "—"
  @State private var isClearing = false
  @State private var message: String?

  var body: some View {
    Form {
      Section {
        HStack {
          Text(NEL10n.text("settings_cache"))
          Spacer()
          Text(cacheSize).foregroundColor(skin.colors.textSecondary)
        }
        Button(NEL10n.text("settings_clear_cache")) {
          guard !isClearing, !settingsStore.isClearingChatHistory else { return }
          isClearing = true
          settingsStore.clearCache {
            isClearing = false
            cacheSize = settingsStore.formattedCacheSize()
            NEToast.show(NEL10n.text("cache_cleared"))
          }
        }
        .disabled(isClearing)
      }
      Section {
        Button(role: .destructive) {
          showsClearHistory = true
        } label: {
          HStack {
            Text(NEL10n.text("settings_clear_history"))
            if settingsStore.isClearingChatHistory {
              Spacer()
              ProgressView()
            }
          }
        }
        .accessibilityIdentifier("settings.clearHistory")
      } footer: {
        Text(NEL10n.text("settings_clear_history_hint"))
          .foregroundColor(skin.colors.textSecondary)
      }
      if let message {
        Section { Text(message).foregroundColor(skin.colors.dangerInk) }
      }
    }
    .disabled(isClearing || settingsStore.isClearingChatHistory)
    .tint(skin.colors.accent)
    .navigationTitle(NEL10n.text("settings_storage"))
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      cacheSize = settingsStore.formattedCacheSize()
    }
    .neConfirmDialog(
      isPresented: $showsClearHistory,
      title: NEL10n.text("settings_clear_history"),
      message: NEL10n.text("cannot_be_undone"),
      confirmTitle: NEL10n.text("common_delete"),
      cancelTitle: NEL10n.text("common_cancel"),
      destructive: true
    ) {
      guard !isClearing, !settingsStore.isClearingChatHistory else { return }
      message = nil
      settingsStore.clearAllChatHistory { ok in
        // A partial clear also changes local previews; reload on either result.
        appState.conversationStore.reload()
        if ok {
          NEToast.show(NEL10n.text("history_cleared"))
        } else {
          message = NEL10n.text("common_failed")
        }
      }
    }
  }
}

struct AccountSecurityView: View {
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @ObservedObject private var profiles = NEProfileResolver.shared

  private var accountId: String {
    appState.authStore.currentAccountId ?? NEAccountContext.accountId ?? "—"
  }

  var body: some View {
    Form {
      Section {
        HStack(spacing: 12) {
          NEAvatarView(url: profiles.avatarURL(accountId: accountId),
                       name: profiles.displayName(accountId: accountId, showAlias: false), accountId: accountId, size: 48)
          VStack(alignment: .leading, spacing: 3) {
            Text(profiles.displayName(accountId: accountId, showAlias: false)).font(Font(ne: skin.fonts.body))
              .foregroundColor(skin.colors.textPrimary)
            Text(NEL10n.text("settings_account_id"))
              .font(Font(ne: skin.fonts.caption))
              .foregroundColor(skin.colors.textSecondary)
          }
        }
        HStack {
          Text(NEL10n.text("settings_account_id"))
          Spacer()
          Text(accountId).foregroundColor(skin.colors.textSecondary)
        }
        Button(NEL10n.text("common_copy")) {
          UIPasteboard.general.string = accountId
          NEToast.show(NEL10n.text("common_copied"))
        }
      }
      Section {
        Button(NEL10n.text("settings_logout"), role: .destructive) {
          SessionStore.clear()
          appState.authStore.logout { appState.resetForLogout() }
        }
      }
    }
    .tint(skin.colors.accent)
    .navigationTitle(NEL10n.text("settings_account"))
    .navigationBarTitleDisplayMode(.inline)
    .task(id: accountId) { await profiles.resolveUsers([accountId]) }
  }
}

struct PrivacySettingsView: View {
  @EnvironmentObject private var appState: NEAppState
  @ObservedObject var settingsStore: NESettingsStore
  @Environment(\.neSkin) private var skin

  var body: some View {
    Form {
      Section {
        Toggle(NEL10n.text("settings_read_receipts"), isOn: Binding(
          get: { settingsStore.readReceiptsEnabled },
          set: { settingsStore.readReceiptsEnabled = $0 }
        ))
        Toggle(NEL10n.text("settings_online_status"), isOn: Binding(
          get: { settingsStore.onlineStatusVisible },
          set: { settingsStore.onlineStatusVisible = $0 }
        ))
      } footer: {
        Text(NEL10n.text("settings_privacy_hint"))
          .foregroundColor(skin.colors.textSecondary)
      }

    }
    .tint(skin.colors.accent)
    .navigationTitle(NEL10n.text("settings_privacy"))
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct ChatSettingsView: View {
  @EnvironmentObject private var appState: NEAppState
  @ObservedObject var settingsStore: NESettingsStore
  @Environment(\.neSkin) private var skin
  @State private var showsBackgroundPicker = false
  @State private var hasGlobalWallpaper = ChatWallpaperStore.globalImage() != nil

  var body: some View {
    Form {
      Section {
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text(NEL10n.text("settings_font_size"))
            Spacer()
            Text("\(Int(settingsStore.fontScale * 100))%")
              .foregroundColor(skin.colors.textSecondary)
          }
          Slider(value: Binding(
            get: { settingsStore.fontScale },
            set: { settingsStore.fontScale = $0 }
          ), in: 0.85...1.3, step: 0.05)
            .tint(skin.colors.accent)
        }
        Toggle(NEL10n.text("settings_auto_download"), isOn: Binding(
          get: { settingsStore.autoDownloadAttachments },
          set: { settingsStore.autoDownloadAttachments = $0 }
        ))
      }

      Section {
        Button {
          showsBackgroundPicker = true
        } label: {
          HStack {
            Text(NEL10n.text("settings_chat_background"))
              .foregroundColor(skin.colors.textPrimary)
            Spacer()
            NEIconView(skin.icons.chevron, size: 16, color: skin.colors.textPlaceholder)
          }
        }
        if hasGlobalWallpaper {
          Button(NEL10n.text("settings_reset_chat_background")) {
            ChatWallpaperStore.clearGlobal()
            hasGlobalWallpaper = false
            NEToast.show(NEL10n.text("common_done"))
          }
        }
      } footer: {
        Text(NEL10n.text("settings_chat_background_hint"))
          .foregroundColor(skin.colors.textSecondary)
      }
    }
    .tint(skin.colors.accent)
    .navigationTitle(NEL10n.text("settings_chat"))
    .navigationBarTitleDisplayMode(.inline)
    .sheet(isPresented: $showsBackgroundPicker, onDismiss: {
      hasGlobalWallpaper = ChatWallpaperStore.globalImage() != nil
    }) {
      ChatBackgroundPickerView(conversationId: ChatWallpaperStore.globalKey)
    }
  }
}

struct HelpSupportView: View {
  @Environment(\.neSkin) private var skin

  var body: some View {
    Form {
      Section(NEL10n.text("settings_help_faq")) {
        NavigationLink(NEL10n.text("settings_help_faq_account")) { HelpDetailView(topic: .account) }
        NavigationLink(NEL10n.text("settings_help_faq_message")) { HelpDetailView(topic: .message) }
        NavigationLink(NEL10n.text("settings_help_faq_team")) { HelpDetailView(topic: .team) }
      }
    }
    .navigationTitle(NEL10n.text("settings_help"))
    .navigationBarTitleDisplayMode(.inline)
  }
}

private enum HelpTopic {
  case account, message, team
}

private struct HelpDetailView: View {
  let topic: HelpTopic
  @Environment(\.neSkin) private var skin

  private var rows: [(String, String)] {
    switch topic {
    case .account:
      return [
        (NEL10n.text("settings_help_faq_account_q1"), NEL10n.text("settings_help_faq_account_a1")),
        (NEL10n.text("settings_help_faq_account_q2"), NEL10n.text("settings_help_faq_account_a2")),
      ]
    case .message:
      return [
        (NEL10n.text("settings_help_faq_message_q1"), NEL10n.text("settings_help_faq_message_a1")),
        (NEL10n.text("settings_help_faq_message_q2"), NEL10n.text("settings_help_faq_message_a2")),
      ]
    case .team:
      return [
        (NEL10n.text("settings_help_faq_team_q1"), NEL10n.text("settings_help_faq_team_a1")),
        (NEL10n.text("settings_help_faq_team_q2"), NEL10n.text("settings_help_faq_team_a2")),
      ]
    }
  }

  var body: some View {
    List {
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        VStack(alignment: .leading, spacing: 6) {
          Text(row.0).font(Font(ne: skin.fonts.headline))
            .foregroundColor(skin.colors.textPrimary)
          Text(row.1).font(Font(ne: skin.fonts.body))
            .foregroundColor(skin.colors.textSecondary)
        }
        .padding(.vertical, 4)
      }
    }
    .listStyle(.plain)
    .navigationTitle(NEL10n.text("settings_help_faq"))
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct AboutView: View {
  var body: some View {
    NEEmbeddedWebPage(url: URL(string: "https://commsease.com/")!, title: "CommsEase")
  }
}

private struct NEEmbeddedWebPage: View {
  let url: URL
  let title: String

  var body: some View {
    NEEmbeddedWebView(url: url)
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
  }
}

private struct NEEmbeddedWebView: UIViewRepresentable {
  let url: URL

  func makeUIView(context: Context) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.allowsBackForwardNavigationGestures = true
    webView.backgroundColor = .clear
    webView.isOpaque = false
    webView.load(URLRequest(url: url))
    return webView
  }

  func updateUIView(_ webView: WKWebView, context: Context) {
    guard webView.url != url else { return }
    webView.load(URLRequest(url: url))
  }
}
