import SwiftUI
import UIKit
import NEChatCoreKitOS
#if OVERSEAS_UI_TESTING
import NEChatUIKitOS

@main
@MainActor
struct NEPopupAnchorFixtureApp: App {
  init() {
    let arguments = ProcessInfo.processInfo.arguments
    let language = arguments.first { $0.hasPrefix("-NELanguage=") }?
      .split(separator: "=").last.flatMap { NEAppLanguage(rawValue: String($0)) } ?? .en
    NELocalizationManager.shared.setLanguage(language)
    let skin = arguments.first { $0.hasPrefix("-NESkin=") }?
      .split(separator: "=").last.flatMap { NESkin(rawValue: String($0)) } ?? .default
    NESkinManager.shared.select(skin)
    if arguments.contains("-NEDark") { NESkinManager.shared.select(.dark) }
  }

  var body: some Scene {
    WindowGroup {
      Group {
        if ProcessInfo.processInfo.arguments.contains("-NESendFocusFixture") {
          NEChatUIModule.sendFocusFixture()
        } else if ProcessInfo.processInfo.arguments.contains("-NEMutedComposerFixture") {
          NEChatUIModule.mutedComposerFixture()
        } else {
          NEPopupAnchorFixtureView()
        }
      }
        .neInjectTheme(NESkinManager.shared)
        .neInjectLocalization(NELocalizationManager.shared)
        .environment(\.locale, NELocalizationManager.shared.language.locale)
        .environment(\.layoutDirection, NELocalizationManager.shared.language.layoutDirection)
    }
  }
}

@MainActor
private struct NEPopupAnchorFixtureView: View {
  @Environment(\.neSkin) private var skin
  @State private var count = 0
  @State private var lastSelection = "none"
  @State private var isSaving = false
  private let urls = [URL(string: "https://first.example.invalid/one")!, URL(string: "https://second.example.invalid/two")!]

  var body: some View {
    NavigationView {
      ScrollView {
        VStack(spacing: 24) {
          Color.clear.frame(height: 520)
          NEChatUIModule.popupAnchorFixture { source, value in record(source, String(value)) }
          Color.clear.frame(height: 120)
          NEPersonalProfileGenderMenu(value: NEL10n.text("profile_unknown"), isSaving: { isSaving },
            onSelect: { record("profile.gender", String($0)) })
          Color.clear.frame(height: 120)
          NEPersonalProfileAvatarMenu(isSaving: { isSaving }, onSelect: {
            record("profile.avatar", $0 == .camera ? "camera" : "album")
          }) {
            Image(systemName: "person.crop.circle.fill").resizable().scaledToFit()
              .frame(width: 64, height: 64).foregroundColor(skin.colors.textSecondary)
          }
          Color.clear.frame(height: 120)
          NESharedContentPopupTestFactory.menu(urls: urls) { record("popup.fixture.shared.links", $0.absoluteString) }
          Color.clear.frame(height: 420)
        }
        .padding(.horizontal, 20)
      }
      .background(skin.colors.canvas)
      .navigationTitle("Popup anchor fixture")
      .navigationBarTitleDisplayMode(.inline)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        VStack(spacing: 4) {
          Text(verbatim: "\(count)|\(lastSelection)")
            .accessibilityIdentifier("popup.fixture.selection")
          NEPopupAnchorWindowMetrics().frame(height: 16)
          Toggle("Saving", isOn: $isSaving).accessibilityIdentifier("popup.fixture.saving")
        }
        .font(.system(size: 10))
        .padding(8)
        .background(skin.colors.surface)
      }
    }
    .navigationViewStyle(.stack)
  }

  private func record(_ source: String, _ value: String) {
    count += 1
    lastSelection = source + "|" + value
  }
}

private struct NEPopupAnchorWindowMetrics: UIViewRepresentable {
  func makeUIView(context: Context) -> MetricsLabel { MetricsLabel() }
  func updateUIView(_ view: MetricsLabel, context: Context) { view.setNeedsLayout() }

  final class MetricsLabel: UILabel {
    override init(frame: CGRect) {
      super.init(frame: frame)
      font = .systemFont(ofSize: 8)
      numberOfLines = 1
      isAccessibilityElement = true
      accessibilityIdentifier = "popup.fixture.metrics"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
      super.layoutSubviews()
      guard let window else { return }
      let safe = window.safeAreaLayoutGuide.layoutFrame
      let sizeClass = traitCollection.horizontalSizeClass == .regular ? "regular" : "compact"
      let values: [String: Any] = ["sizeClass": sizeClass, "x": Double(safe.minX), "y": Double(safe.minY),
        "width": Double(safe.width), "height": Double(safe.height),
        "skin": NESkinManager.shared.skin.rawValue, "isDark": NESkinManager.shared.isDark,
        "effectiveSkinToken": NESkinManager.shared.current.name,
        "language": NELocalizationManager.shared.language.rawValue]
      guard let data = try? JSONSerialization.data(withJSONObject: values, options: [.sortedKeys]),
        let value = String(data: data, encoding: .utf8) else { return }
      if text != value { text = value; accessibilityValue = value }
    }
  }
}

#else

@main
@MainActor
struct IMUIKitOverseasExampleApp: App {
  @UIApplicationDelegateAdaptor(NEAppDelegate.self) private var appDelegate
  @StateObject private var appState: NEAppState

  init() {
    AppConfig.removeRetiredEnvironmentOverrides()
    NEChatSDK.setup(appKey: AppConfig.imAppKey, regionRaw: AppConfig.serviceRegionRaw,
                    apnsCertificateName: AppConfig.apnsCertificateName)
    NECallService.setup(appKey: AppConfig.imAppKey)
    UIScrollView.appearance().keyboardDismissMode = .onDrag
    NECallBridge.handler = { accountId, name, avatar, video in
      NECallService.call(accountId: accountId, name: name, avatar: avatar, video: video)
    }
    let arguments = ProcessInfo.processInfo.arguments


    if let skinArg = arguments.first(where: { $0.hasPrefix("-NESkin=") })?.split(separator: "=").last,
       let skin = NESkin(rawValue: String(skinArg)) {
      NESkinManager.shared.select(skin)
    }
    if arguments.contains("-NEDark") {
      NESkinManager.shared.setDark(true)
    } else if arguments.contains("-NELight") {
      NESkinManager.shared.setDark(false)
    }
    if let langArg = arguments.first(where: { $0.hasPrefix("-NELanguage=") })?.split(separator: "=").last,
       let language = NEAppLanguage(rawValue: String(langArg)) {
      NELocalizationManager.shared.setLanguage(language)
    }

    let route: NERoute
    if let contactId = arguments.first(where: { $0.hasPrefix("-NEContactId=") })?.split(separator: "=").last.map(String.init) {
      _appState = StateObject(wrappedValue: NEAppState(router: NERouter(root: .contact(accountId: contactId))))
      return
    }
    if let teamId = arguments.first(where: { $0.hasPrefix("-NETeamId=") })?.split(separator: "=").last.map(String.init) {
      let typeRaw = arguments.first(where: { $0.hasPrefix("-NETeamType=") })?.split(separator: "=").last.flatMap { Int($0) } ?? 1
      let root: NERoute
      if arguments.contains("-NETeamAdmins") {
        root = .teamAdmins(teamId: teamId, teamTypeRaw: typeRaw)
      } else if arguments.contains("-NETeamManagement") {
        root = .teamManagement(teamId: teamId, teamTypeRaw: typeRaw)
      } else if arguments.contains("-NETeamPicker") {
        root = .teamMemberPicker(teamId: teamId, teamTypeRaw: typeRaw)
      } else if arguments.contains("-NETeamMembers") {
        root = .teamMembers(teamId: teamId, teamTypeRaw: typeRaw)
      } else {
        root = .teamSetting(teamId: teamId, teamTypeRaw: typeRaw)
      }
      _appState = StateObject(wrappedValue: NEAppState(router: NERouter(root: root)))
      return
    }
    if let conversationId = arguments.first(where: { $0.hasPrefix("-NEConversationId=") })?.split(separator: "=").last.map(String.init) {
      let type: NEConversationType = arguments.contains("-NEConversationType=p2p") ? .p2p : .team
      _appState = StateObject(wrappedValue: NEAppState(router: NERouter(root: .chat(conversationId: conversationId, type: type))))
      return
    }
    switch arguments.first(where: { $0.hasPrefix("-NEStartRoute=") })?.split(separator: "=").last {
    case "appearance": route = .appearance
    case "language": route = .language
    case "addFriend": route = .addFriend
    case "verification": route = .verification
    case "blacklist": route = .blacklist
    case "teamList": route = .teamList
    case "teamSearch": route = .teamSearch
    case "collection": route = .collection
    case "picker": route = .picker(mode: .multiple)
    case "search": route = .globalSearch
    default: route = .conversationList
    }

    _appState = StateObject(wrappedValue: NEAppState(router: NERouter(root: route)))
  }

  var body: some Scene {
    WindowGroup {
      RootView(auth: appState.authStore, appState: appState)
        .background(NEKeyboardDismissInstaller().allowsHitTesting(false))
        .neInjectTheme(appState.skinManager)
        .neInjectLocalization(appState.localizationManager)
        .environmentObject(appState)
        .environmentObject(appState.localizationManager)
        .environment(\.locale, appState.localizationManager.language.locale)
        .environment(\.layoutDirection, appState.localizationManager.language.layoutDirection)
    }
  }
}
#endif

struct RootView: View {
  @ObservedObject var auth: NEAuthStore
  let appState: NEAppState

  @State private var isBootstrapping = true
  @ObservedObject private var network = NENetworkMonitor.shared
  @ObservedObject private var notificationRouter = NEPushNotificationRouter.shared
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    Group {
      if isBootstrapping {
        BootstrapView()
      } else if auth.isLoggedIn {
        NENavigationHost(appState: appState) { route in
          AnyView(DemoRouteView(route: route))
        }
      } else {
        LoginFlowView()
      }
    }
    .background {
      NEPushNotificationNavigationAnchor(notifications: notificationRouter, appState: appState,
        ready: !isBootstrapping && auth.isLoggedIn && scenePhase == .active,
        revision: notificationRouter.revision)
    }
    .task {
      await bootstrap()
      notificationRouter.authenticationDidChange(accountId: auth.currentAccountId)
      NEAppDelegate.authenticationDidChange(accountId: auth.currentAccountId, settings: appState.settingsStore)
      #if !targetEnvironment(simulator)
      if appState.settingsStore.notificationsEnabled, !ProcessInfo.processInfo.arguments.contains("-NESkipPush") {
        NEAppDelegate.requestPushPermission()
      }
      #endif
    }
    .onAppear {
      #if DEBUG
      if let raw = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-NEOpenNotification=") })?
        .split(separator: "=", maxSplits: 1).last {
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false)
        if let type = parts.last, parts.count >= 2,
           let target = NEPushChatTarget(userInfo: [
             "conversationId": parts.dropLast().joined(separator: "|"), "conversationType": String(type),
           ]) {
          notificationRouter.enqueue(target, responseId: "debug-launch-" + String(raw),
            accountId: NEAccountContext.accountId, cachedAccountId: SessionStore.accountId,
            generation: NEAccountContext.generation)
        }
      }
      #endif
    }
    .onChange(of: network.isConnected) { connected in
      if connected {
        appState.conversationStore.reload()
        appState.contactStore.reload()
      }
    }
    .onChange(of: auth.currentAccountId) { accountId in
      notificationRouter.authenticationDidChange(accountId: accountId)
      NEAppDelegate.authenticationDidChange(accountId: accountId, settings: appState.settingsStore)
    }
    .onReceive(NotificationCenter.default.publisher(for: .NELoginKicked)) { _ in
      SessionStore.clear()
    }
  }

  @MainActor
  private func bootstrap() async {
    defer { isBootstrapping = false }
    guard !auth.isLoggedIn else { return }

    if let credentials = AppConfig.configuredCredentials {
      SessionStore.save(accountId: credentials.accountId, imToken: credentials.token, accessToken: nil)
      await login(accountId: credentials.accountId, token: credentials.token)
      return
    }

    guard let accountId = SessionStore.accountId, let imToken = SessionStore.imToken else {
      return
    }

    // Refresh the IM token when an access token is available; otherwise use the local token.
    if let accessToken = SessionStore.accessToken, !accessToken.isEmpty {
      do {
        let user = try await YXAuthService.shared.loginByToken(accountId: accountId)
        SessionStore.save(user)
        await login(accountId: user.imAccid, token: user.imToken)
        if auth.isLoggedIn { return }
      } catch {
        NSLog("[AutoLogin] loginByToken failed: \(error.localizedDescription)")
      }
    }

    await login(accountId: accountId, token: imToken, offline: true)
    if !auth.isLoggedIn {
      SessionStore.clear()
    }
  }

  @MainActor
  private func login(accountId: String, token: String, offline: Bool = false) async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      auth.login(accountId: accountId, token: token, offline: offline) { _ in
        continuation.resume()
      }
    }
  }
}

private struct BootstrapView: View {
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(spacing: skin.spacing.m) {
      RoundedRectangle(cornerRadius: 24, style: .continuous)
        .fill(skin.colors.accent)
        .frame(width: 72, height: 72)
        .overlay(
          Text("N")
            .font(.system(size: 34, weight: .bold))
            .foregroundColor(skin.colors.onAccent)
        )
      Text("CommsEase")
        .font(Font(ne: skin.fonts.title))
        .foregroundColor(skin.colors.textPrimary)
      ProgressView()
        .tint(skin.colors.accent)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(skin.colors.canvas)
  }
}
