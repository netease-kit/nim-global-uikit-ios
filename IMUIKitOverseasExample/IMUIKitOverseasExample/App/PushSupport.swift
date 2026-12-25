import UIKit
import UserNotifications
import AudioToolbox
import Combine
import SwiftUI
import NIMSDK
import NEChatCoreKitOS
extension Notification.Name {
  static let NEConversationOpen = Notification.Name("NEConversationOpen")
}

/// The push payload supplies sessionId/sessionType. Legacy payloads
/// conversationId form remains supported, with its recipient checked explicitly.
struct NEPushChatTarget: Equatable, Sendable {
  enum Kind: String, Sendable { case p2p, team }
  let targetId: String
  let kind: Kind
  let conversationId: String?
  let ownerAccountId: String?

  init?(userInfo: [AnyHashable: Any]) {
    func string(_ key: String) -> String? {
      guard let value = userInfo[key] as? String else { return nil }
      let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
      return result.isEmpty ? nil : result
    }
    if userInfo["conversationId"] != nil {
      guard let id = string("conversationId"), let raw = string("conversationType"),
            let kind = Kind(rawValue: raw), let parts = Self.parts(id, kind: kind) else { return nil }
      targetId = parts.target
      self.kind = kind
      conversationId = id
      ownerAccountId = parts.owner
    } else {
      guard let target = string("sessionId"), !target.contains("|"),
            let raw = string("sessionType"), let kind = Kind(rawValue: raw) else { return nil }
      targetId = target
      self.kind = kind
      conversationId = nil
      ownerAccountId = nil
    }
  }

  @MainActor
  func route(for accountId: String, makeConversationId: ((String, Kind) -> String?)? = nil) -> NERoute? {
    let id: String?
    if let conversationId { id = conversationId }
    else if let makeConversationId { id = makeConversationId(targetId, kind) }
    else {
      id = kind == .p2p ? V2NIMConversationIdUtil.p2pConversationId(targetId)
        : V2NIMConversationIdUtil.teamConversationId(targetId)
    }
    guard let id, let parts = Self.parts(id, kind: kind),
          parts.owner == accountId, parts.target == targetId else { return nil }
    return .chat(conversationId: id, type: kind == .p2p ? .p2p : .team)
  }

  private static func parts(_ id: String, kind: Kind) -> (owner: String, target: String)? {
    let parts = id.split(separator: "|", omittingEmptySubsequences: false)
    guard parts.count == 3, !parts[0].isEmpty, !parts[2].isEmpty,
          parts[1] == (kind == .p2p ? "1" : "2") else { return nil }
    return (String(parts[0]), String(parts[2]))
  }
}

/// A click can arrive before SwiftUI or login. Keep the latest intent until its
/// owning account and presentation container are ready; never route on receipt.
@MainActor
final class NEPushNotificationRouter: ObservableObject {
  static let shared = NEPushNotificationRouter()
  @Published private(set) var revision = 0

  struct Context: Equatable {
    let accountId: String
    let generation: UUID
  }
  private struct Pending {
    let id = UUID()
    let responseId: String
    let target: NEPushChatTarget
    let owner: String?
    let generation: UUID?

    func accepts(_ context: Context) -> Bool {
      (owner == nil || owner == context.accountId)
        && (generation == nil || generation == context.generation)
    }
  }
  private var pending: Pending?
  private var inFlight: UUID?
  private var handledResponses: [String] = []
  private var lastAuthenticatedAccount: String?

  func enqueue(_ target: NEPushChatTarget, responseId: String, accountId: String?,
               cachedAccountId: String?, generation: UUID) {
    guard !handledResponses.contains(responseId), pending?.responseId != responseId else { return }
    let receivingAccount = accountId ?? cachedAccountId
    if let owner = target.ownerAccountId, let receivingAccount, owner != receivingAccount { return }
    if let accountId { lastAuthenticatedAccount = accountId }
    pending = Pending(responseId: responseId, target: target,
      owner: target.ownerAccountId ?? receivingAccount, generation: accountId == nil ? nil : generation)
    revision &+= 1
  }

  func authenticationDidChange(accountId: String?) {
    if let previous = lastAuthenticatedAccount, previous != accountId { pending = nil }
    if let accountId, let owner = pending?.owner, owner != accountId { pending = nil }
    lastAuthenticatedAccount = accountId
  }

  func openPending(context: @escaping () -> Context?,
                   makeConversationId: ((String, NEPushChatTarget.Kind) -> String?)? = nil,
                   dismissPresented: (@escaping () -> Bool, @escaping (Bool) -> Void) -> Void,
                   open: @escaping (NERoute) -> Void, didFinish: @escaping () -> Void = {}) {
    guard inFlight == nil, let request = pending, let original = context() else { return }
    guard request.accepts(original) else { pending = nil; return }
    guard let route = request.target.route(for: original.accountId, makeConversationId: makeConversationId) else { return }
    inFlight = request.id
    let isCurrent = { [weak self] in
      guard let self, self.inFlight == request.id, self.pending?.id == request.id,
            let current = context() else { return false }
      return current == original && request.accepts(current)
    }
    dismissPresented(isCurrent) { [weak self] completed in
      guard let self else { return }
      defer {
        if self.inFlight == request.id { self.inFlight = nil }
        didFinish()
      }
      guard completed else {
        if self.pending?.id == request.id { self.pending = nil }
        return
      }
      guard isCurrent() else { return }
      self.pending = nil
      self.handledResponses.append(request.responseId)
      if self.handledResponses.count > 32 { self.handledResponses.removeFirst(self.handledResponses.count - 32) }
      open(route)
    }
  }
}

/// This is the RootView's own UIKit attachment, used only to dismiss existing
/// presentations. It never selects a global window or presents a proxy popup.
struct NEPushNotificationNavigationAnchor: UIViewControllerRepresentable {
  let notifications: NEPushNotificationRouter
  let appState: NEAppState
  let ready: Bool
  let revision: Int

  func makeUIViewController(context: Context) -> NEPushNotificationNavigationController {
    NEPushNotificationNavigationController()
  }
  func updateUIViewController(_ controller: NEPushNotificationNavigationController, context: Context) {
    controller.configure(notifications: notifications, appState: appState, ready: ready, revision: revision)
  }
  static func dismantleUIViewController(_ controller: NEPushNotificationNavigationController, coordinator: ()) {
    controller.invalidate()
  }
}

final class NEPushNotificationNavigationController: UIViewController {
  private var notifications: NEPushNotificationRouter?
  private weak var appState: NEAppState?
  private weak var owningWindow: UIWindow?
  private var ready = false
  private var revision = 0
  private var invalidated = false
  private var scheduled = false

  override func loadView() {
    view = UIView()
    view.isUserInteractionEnabled = false
    view.isAccessibilityElement = false
    view.backgroundColor = .clear
  }
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    owningWindow = view.window
    schedule()
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    if let window = view.window { owningWindow = window }
  }
  func configure(notifications: NEPushNotificationRouter, appState: NEAppState, ready: Bool, revision: Int) {
    self.notifications = notifications
    self.appState = appState
    self.ready = ready
    self.revision = revision
    if let window = viewIfLoaded?.window { owningWindow = window }
    schedule()
  }
  func invalidate() { invalidated = true; ready = false }

  private func owner() -> UIViewController? {
    guard !invalidated, let window = viewIfLoaded?.window ?? owningWindow,
          window.windowScene?.activationState == .foregroundActive else { return nil }
    var root: UIViewController = self
    while let parent = root.parent { root = parent }
    return root === window.rootViewController ? root : nil
  }
  private func currentContext() -> NEPushNotificationRouter.Context? {
    guard ready, owner() != nil, let account = appState?.authStore.currentAccountId,
          account == NEAccountContext.accountId else { return nil }
    return .init(accountId: account, generation: NEAccountContext.generation)
  }
  private func schedule() {
    guard !scheduled, !invalidated else { return }
    scheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.scheduled = false
      guard let state = self.appState else { return }
      self.notifications?.openPending(context: { [weak self] in self?.currentContext() },
        dismissPresented: { [weak self] isCurrent, completion in
          guard let root = self?.owner() else { completion(true); return }
          Self.dismissOwnedPresentation(from: root, appState: state, isCurrent: isCurrent, completion: completion)
        }, open: { route in
          state.pendingChatAnchor = nil
          state.router.push(route)
          NotificationCenter.default.post(name: .NEConversationOpen, object: nil)
        }, didFinish: { [weak self] in self?.schedule() })
    }
  }

  static func dismissOwnedPresentation(from owner: UIViewController, appState: NEAppState,
                                       isCurrent: @escaping () -> Bool, completion: @escaping (Bool) -> Void) {
    guard isCurrent() else { completion(true); return }
    owner.viewIfLoaded?.window?.endEditing(true)
    if let presented = presentationOwner(in: owner)?.presentedViewController,
       (presented.isBeingPresented || presented.isBeingDismissed),
       let transition = presented.transitionCoordinator {
      let deferred = transition.animate(alongsideTransition: nil) { [weak owner, weak presented] _ in
        DispatchQueue.main.async {
          guard let owner else { completion(true); return }
          if let current = presentationOwner(in: owner)?.presentedViewController, current !== presented {
            completion(false) // A newer user presentation superseded this click.
            return
          }
          dismissOwnedPresentation(from: owner, appState: appState, isCurrent: isCurrent, completion: completion)
        }
      }
      if deferred { return }
    }
    appState.router.dismiss()
    let reset = {
      guard isCurrent() else { completion(true); return }
      appState.pendingChatAnchor = nil
      // The host acknowledges its actual native root before this click pushes
      // its target. A delayed didShow must never truncate the newly opened chat.
      appState.router.resetToRoot(.conversationList, completion: completion)
    }
    if let presenter = presentationOwner(in: owner) { presenter.dismiss(animated: false, completion: reset) }
    else { reset() }
  }
  private static func presentationOwner(in owner: UIViewController) -> UIViewController? {
    if owner.presentedViewController != nil { return owner }
    for child in owner.children {
      if let presenter = presentationOwner(in: child) { return presenter }
    }
    return nil
  }
}

@MainActor
final class NEAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  private static var deviceToken: Data?
  private static var registeredAccount: String?
  private static var registeredToken: Data?
  private static var currentAccount: String?

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return true
  }

  static func requestPushPermission() {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
      guard granted else { return }
      DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() }
    }
  }

  /// Always submit raw bytes to the SDK. Token strings are neither persisted nor printed.
  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
    Self.deviceToken = token
    Self.submitDeviceTokenIfNeeded()
  }

  static func authenticationDidChange(accountId: String?, settings: NESettingsStore) {
    guard currentAccount != accountId else { return }
    currentAccount = accountId
    registeredAccount = nil
    registeredToken = nil
    settings.notificationAccountDidChange()
    guard accountId != nil else { return }
    settings.applyNotificationConfig()
    #if !targetEnvironment(simulator)
    // APNs returns the current token again after launches; an earlier in-memory token also covers account switches.
    UIApplication.shared.registerForRemoteNotifications()
    #endif
    submitDeviceTokenIfNeeded()
  }

  private static func submitDeviceTokenIfNeeded() {
    guard let token = deviceToken, !token.isEmpty,
          let account = NEAccountContext.accountId, !account.isEmpty,
          registeredAccount != account || registeredToken != token else { return }
    _ = NIMSDK.shared().updateApnsToken(token)
    registeredAccount = account
    registeredToken = token
  }

  func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    NSLog("[NEAppDelegate] APNs registration failed: %@", error.localizedDescription)
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    Task { @MainActor in
      let preferences = NESettingsStore.shared.notificationPreferences
      guard NEAccountContext.accountId != nil, !preferences.suppressesNotifications else {
        completionHandler([])
        return
      }
      // UN .sound can couple sound with system haptics. Application foreground preferences are consumed separately.
      if preferences.playsForegroundSound { AudioServicesPlaySystemSound(1007) }
      if preferences.vibratesInForeground { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) }
      completionHandler([.banner, .badge])
    }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    defer { completionHandler() }
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
          let target = NEPushChatTarget(userInfo: response.notification.request.content.userInfo) else { return }
    let identifier = response.notification.request.identifier
    Task { @MainActor in
      NEPushNotificationRouter.shared.enqueue(target, responseId: identifier,
        accountId: NEAccountContext.accountId, cachedAccountId: SessionStore.accountId,
        generation: NEAccountContext.generation)
    }
  }
}
