import Combine
import SwiftUI
import UIKit

/// iOS 15 navigation host combining UINavigationController and SwiftUI pages.

/// NERouter.path is the sole source of truth for the page stack; language and skin changes do not rebuild it.
public struct NENavigationHost: View {
  @ObservedObject private var router: NERouter
  @ObservedObject private var skinManager: NESkinManager
  @ObservedObject private var localization: NELocalizationManager

  private let appState: NEAppState
  private let builder: (NERoute) -> AnyView

  public init(appState: NEAppState, builder: @escaping (NERoute) -> AnyView) {
    self.appState = appState
    _router = ObservedObject(wrappedValue: appState.router)
    _skinManager = ObservedObject(wrappedValue: appState.skinManager)
    _localization = ObservedObject(wrappedValue: appState.localizationManager)
    self.builder = builder
  }

  public var body: some View {
    NENavigationControllerHost(
      appState: appState,
      router: router,
      path: router.path,
      rootResetRequestId: router.rootResetRequest?.id,
      skin: skinManager.current,
      language: localization.language,
      builder: builder
    )
    .ignoresSafeArea(.container, edges: [.top, .bottom])
    .sheet(
      isPresented: Binding(
        get: { router.presented != nil },
        set: { if !$0 { router.dismiss() } }
      )
    ) {
      if let route = router.presented {
        NERouteView(appState: appState, route: route, builder: builder)
      }
    }
  }
}

/// Injects the shared environment into one routed page.
public struct NERouteView: View {
  private let appState: NEAppState
  private let route: NERoute
  private let builder: (NERoute) -> AnyView

  @ObservedObject private var skinManager: NESkinManager
  @ObservedObject private var localization: NELocalizationManager

  public init(appState: NEAppState, route: NERoute, builder: @escaping (NERoute) -> AnyView) {
    self.appState = appState
    self.route = route
    self.builder = builder
    _skinManager = ObservedObject(wrappedValue: appState.skinManager)
    _localization = ObservedObject(wrappedValue: appState.localizationManager)
  }

  public var body: some View {
    builder(route)
      .environmentObject(appState)
      .environmentObject(skinManager)
      .environmentObject(localization)
      .environment(\.neSkin, skinManager.current)
      .environment(\.locale, localization.language.locale)
      .environment(\.layoutDirection, localization.language.layoutDirection)
      .neDismissKeyboardOnScroll(enabled: dismissesKeyboardOnScroll)
      // Environment changes update presentation while preserving page State/StateObject identity.
  }

  private var dismissesKeyboardOnScroll: Bool {
    if case .chat = route { return false }
    return true
  }
}

private struct NENavigationControllerHost: UIViewControllerRepresentable {
  let appState: NEAppState
  let router: NERouter
  let path: [NERoute]
  // A reset while already at root still needs a UIKit update and ACK. A router
  // reference alone does not change this representable's stored inputs.
  let rootResetRequestId: UUID?
  let skin: NESkinToken
  let language: NEAppLanguage
  let builder: (NERoute) -> AnyView

  func makeCoordinator() -> Coordinator {
    Coordinator(self)
  }

  func makeUIViewController(context: Context) -> UINavigationController {
    let nav = NEAvailabilityNavigationController()
    nav.navigationBar.prefersLargeTitles = false
    nav.navigationBar.isTranslucent = true
    nav.view.backgroundColor = UIColor(skin.colors.canvas)
    nav.delegate = context.coordinator
    context.coordinator.attach(nav)
    return nav
  }

  func updateUIViewController(_ nav: UINavigationController, context: Context) {
    context.coordinator.update(
      nav: nav,
      path: path,
      skin: skin,
      language: language
    )
  }

  static func dismantleUIViewController(_ controller: UINavigationController, coordinator: Coordinator) {
    coordinator.invalidate()
  }

  final class Coordinator: NSObject, UINavigationControllerDelegate, UIGestureRecognizerDelegate {
    private let parent: NENavigationControllerHost
    private weak var nav: UINavigationController?
    private weak var nativePopDelegate: UIGestureRecognizerDelegate?
    private var teamInvalidationPresenter: NETeamInvalidationPresenter?

    private var renderedPath: [NERoute] = []
    private var hosts: [UIHostingController<AnyView>] = []
    private var lastSkinName: String = ""
    private var lastLanguage: String = ""
    private var waitingRootResetId: UUID?
    private let nativeOwner = UUID()
    private var invalidated = false

    init(_ parent: NENavigationControllerHost) {
      self.parent = parent
    }

    func attach(_ nav: UINavigationController) {
      self.nav = nav
      parent.router.nativeHostDidAttach(nativeOwner)
      teamInvalidationPresenter = NETeamInvalidationPresenter(appState: parent.appState, navigationController: nav)
      (nav as? NEAvailabilityNavigationController)?.teamInvalidationPresenter = teamInvalidationPresenter
      (nav as? NEAvailabilityNavigationController)?.onDidAppear = { [weak self] in
        self?.teamInvalidationPresenter?.update(refreshMembership: true)
        if let self, let nav = self.nav { self.acknowledgeRootResetIfReady(nav) }
      }
      if let pop = nav.interactivePopGestureRecognizer {
        nativePopDelegate = pop.delegate
        pop.delegate = self
      }
    }

    func invalidate() {
      invalidated = true
      parent.router.nativeHostDidDetach(nativeOwner)
      teamInvalidationPresenter = nil
      nav = nil
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let nav, gestureRecognizer === nav.interactivePopGestureRecognizer,
            nav.viewControllers.count > 1, nav.transitionCoordinator == nil,
            nav.presentedViewController == nil else { return false }
      // UIKit's default delegate rejects a pop when the navigation bar is hidden.
      // Our chat owns its header, but still uses the real navigation stack and edge pop.
      if let route = renderedPath.last {
        switch route {
        case .chat, .chatSearch, .chatSearchTab:
          return true
        default:
          break
        }
      }
      return nativePopDelegate?.gestureRecognizerShouldBegin?(gestureRecognizer) ?? true
    }

    func update(nav: UINavigationController, path: [NERoute], skin: NESkinToken, language: NEAppLanguage) {
      guard !invalidated, !path.isEmpty else { return }

      if let request = parent.router.rootResetRequest, path != [request.root] {
        parent.router.acknowledgeRootReset(request.id, owner: nativeOwner, success: false)
      }
      if let request = parent.router.rootResetRequest, let transition = nav.transitionCoordinator {
        guard waitingRootResetId != request.id else { return }
        waitingRootResetId = request.id
        let accepted = transition.animate(alongsideTransition: nil) { [weak self, weak nav] _ in
          DispatchQueue.main.async {
            guard let self, let nav, !self.invalidated,
                  self.parent.router.rootResetRequest?.id == request.id else { return }
            self.waitingRootResetId = nil
            self.update(nav: nav, path: self.parent.router.path,
              skin: self.parent.appState.skinManager.current,
              language: self.parent.appState.localizationManager.language)
          }
        }
        if accepted { return }
        waitingRootResetId = nil
      }

      let skinChanged = lastSkinName != skin.name || lastLanguage != language.rawValue
      lastSkinName = skin.name
      lastLanguage = language.rawValue

      applyAppearance(nav: nav, skin: skin, route: path.last)
      nav.view.backgroundColor = UIColor(skin.colors.canvas)
      // Conversation and chat pages use a custom header; other pages show the system navigation bar.
      let hidesBar = path.last?.hidesNavigationBar ?? false
      nav.setNavigationBarHidden(hidesBar, animated: false)
      if hidesBar {
        nav.navigationBar.layer.removeAllAnimations()
        nav.navigationBar.isHidden = true
      } else {
        nav.navigationBar.isHidden = false
      }

      if renderedPath.isEmpty {
        renderedPath = path
        hosts = path.map { makeHost($0) }
        nav.setViewControllers(hosts, animated: false)
      } else if path.count > renderedPath.count, Array(path.prefix(renderedPath.count)) == renderedPath {
        let newRoutes = Array(path.suffix(from: renderedPath.count))
        let newHosts = newRoutes.map { makeHost($0) }
        renderedPath = path
        hosts.append(contentsOf: newHosts)
        newHosts.forEach { nav.pushViewController($0, animated: true) }
      } else if path.count < renderedPath.count, Array(renderedPath.prefix(path.count)) == path {
        if path.last?.hidesNavigationBar ?? false {
          nav.setNavigationBarHidden(true, animated: false)
        }
        renderedPath = path
        hosts = Array(hosts.prefix(path.count))
        nav.setViewControllers(hosts, animated: true)
      } else if path != renderedPath {
        renderedPath = path
        hosts = path.map { makeHost($0) }
        nav.setViewControllers(hosts, animated: false)
      } else if skinChanged {
        refreshHosts(skin: skin, language: language)
      }
      teamInvalidationPresenter?.update()
      acknowledgeRootResetIfReady(nav)
    }

    private func acknowledgeRootResetIfReady(_ nav: UINavigationController) {
      guard !invalidated, nav.viewIfLoaded?.window != nil, let request = parent.router.rootResetRequest,
            parent.router.path == [request.root], renderedPath == [request.root],
            hosts.count == 1, nav.viewControllers.count == 1,
            hosts[0] === nav.viewControllers[0] else { return }
      if let transition = nav.transitionCoordinator {
        guard waitingRootResetId != request.id else { return }
        waitingRootResetId = request.id
        let accepted = transition.animate(alongsideTransition: nil) { [weak self, weak nav] _ in
          guard let self, let nav else { return }
          self.waitingRootResetId = nil
          DispatchQueue.main.async { self.acknowledgeRootResetIfReady(nav) }
        }
        if accepted { return }
      }
      waitingRootResetId = nil
      let id = request.id
      DispatchQueue.main.async { [weak self, weak nav] in
        guard let self, let nav, !self.invalidated, nav.viewIfLoaded?.window != nil,
              nav.transitionCoordinator == nil,
              let current = self.parent.router.rootResetRequest, current.id == id,
              self.parent.router.path == [current.root], self.renderedPath == [current.root],
              self.hosts.count == 1, nav.viewControllers.count == 1,
              self.hosts[0] === nav.viewControllers[0] else { return }
        self.parent.router.acknowledgeRootReset(id, owner: self.nativeOwner, success: true)
      }
    }

    private func applyAppearance(nav: UINavigationController, skin: NESkinToken, route: NERoute?) {
      let appearance = UINavigationBarAppearance()
      let showsProfileBackdrop: Bool
      switch route {
      case .contact?, .teamCard?, .teamProfile?: showsProfileBackdrop = true
      default: showsProfileBackdrop = false
      }
      if showsProfileBackdrop {
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = .clear
        appearance.shadowColor = .clear
      } else {
        // Preserve the system's live bar material, including Liquid Glass on iOS 26+.
        // Custom opaque colors would cover it and prevent the scroll edge from adapting.
        appearance.configureWithDefaultBackground()
      }
      nav.navigationBar.isTranslucent = true
      if let back = UIImage(named: "back", in: NEAssets.bundle, compatibleWith: nil)?.withRenderingMode(.alwaysTemplate) {
        appearance.setBackIndicatorImage(back, transitionMaskImage: back)
      }
      appearance.titleTextAttributes = [
        .foregroundColor: UIColor(skin.colors.textTitle),
        .font: skin.fonts.headline,
      ]
      appearance.largeTitleTextAttributes = [
        .foregroundColor: UIColor(skin.colors.textTitle),
        .font: skin.fonts.largeTitle,
      ]
      nav.navigationBar.standardAppearance = appearance
      // A profile intentionally exposes its artwork. Standard pages let UIKit derive
      // the scroll-edge appearance from the system bar style and current content.
      nav.navigationBar.scrollEdgeAppearance = showsProfileBackdrop ? appearance : nil
      nav.navigationBar.compactAppearance = appearance
      nav.navigationBar.tintColor = UIColor(skin.colors.textPrimary)
    }

    private func makeHost(_ route: NERoute) -> UIHostingController<AnyView> {
      let host = UIHostingController(rootView: makeView(route))
      // The source item owns the next page's native Back title, even when its own bar is hidden.
      host.navigationItem.backButtonDisplayMode = .minimal
      host.view.backgroundColor = UIColor(parent.skin.colors.canvas)
      host.view.tag = route.hidesNavigationBar ? 1001 : 0
      if route == .conversationList {
        host.navigationItem.title = ""
        host.navigationItem.largeTitleDisplayMode = .never
      }
      return host
    }

    private func makeView(_ route: NERoute) -> AnyView {
      AnyView(
        NERouteView(appState: parent.appState, route: route, builder: parent.builder)
      )
    }

    private func refreshHosts(skin: NESkinToken, language: NEAppLanguage) {
      for (index, host) in hosts.enumerated() where index < renderedPath.count {
        host.rootView = makeView(renderedPath[index])
        host.view.backgroundColor = UIColor(skin.colors.canvas)
      }
    }

    private func applyAppearance(for viewController: UIViewController, in navigationController: UINavigationController) {
      if let index = hosts.firstIndex(where: { $0 === viewController }), renderedPath.indices.contains(index) {
        applyAppearance(nav: navigationController, skin: parent.appState.skinManager.current, route: renderedPath[index])
      }
      navigationController.setNavigationBarHidden(viewController.view.tag == 1001, animated: false)
    }

    func navigationController(
      _ navigationController: UINavigationController,
      willShow viewController: UIViewController,
      animated: Bool
    ) {
      applyAppearance(for: viewController, in: navigationController)
    }

    func navigationController(
      _ navigationController: UINavigationController,
      didShow viewController: UIViewController,
      animated: Bool
    ) {
      // A cancelled interactive pop shows the original controller without changing
      // the stack count. Restore that controller's material before the count guard.
      applyAppearance(for: viewController, in: navigationController)
      teamInvalidationPresenter?.update()
      defer { acknowledgeRootResetIfReady(navigationController) }
      let count = navigationController.viewControllers.count
      guard count > 0, count != renderedPath.count else { return }
      if count < renderedPath.count {
        renderedPath = Array(renderedPath.prefix(count))
        if hosts.count > count { hosts = Array(hosts.prefix(count)) }
        parent.router.syncFromStack(count: count)
      }
    }
  }
}


final class NEAvailabilityNavigationController: UINavigationController {
  weak var teamInvalidationPresenter: NETeamInvalidationPresenter?
  var onDidAppear: (() -> Void)?

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    onDidAppear?()
  }
}

/// One native presenter owns invalid-group feedback for the visible route chain.
/// It observes child stores directly: NEAppState intentionally does not relay all
/// of their changes. No page behind a settings screen can race a second alert.
@MainActor
final class NETeamInvalidationPresenter {
  private struct AlertIdentity: Equatable {
    let accountId: String
    let context: NETeamRouteContext
    let reason: NETeamInvalidReason
    let eventId: UUID
  }

  private let appState: NEAppState
  private weak var navigationController: UINavigationController?
  private var subscriptions = Set<AnyCancellable>()
  private(set) var presentedAlert: UIAlertController?
  private var alertIdentity: AlertIdentity?
  private var lastEntryContext: NETeamRouteContext?
  private var lastValidatedPath: [NERoute] = []
  private var lastAccountId: String?
  private var updateScheduled = false
  private var refreshRequested = false
  private var waitingForTransition = false
  private var isDismissingPresentation = false

  init(appState: NEAppState, navigationController: UINavigationController) {
    self.appState = appState
    self.navigationController = navigationController
    appState.teamStore.objectWillChange.sink { [weak self] _ in
      Task { @MainActor in self?.update() }
    }.store(in: &subscriptions)
    appState.router.objectWillChange.sink { [weak self] _ in
      Task { @MainActor in self?.update() }
    }.store(in: &subscriptions)
    appState.authStore.objectWillChange.sink { [weak self] _ in
      Task { @MainActor in self?.update(refreshMembership: true) }
    }.store(in: &subscriptions)
    NEChatConfiguration.shared.objectWillChange.sink { [weak self] _ in
      Task { @MainActor in self?.update() }
    }.store(in: &subscriptions)
    NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in
      Task { @MainActor in self?.update(refreshMembership: true) }
    }.store(in: &subscriptions)
    NENetworkMonitor.shared.$isConnected.dropFirst().removeDuplicates().sink { [weak self] connected in
      guard connected else { return }
      Task { @MainActor in self?.update(refreshMembership: true) }
    }.store(in: &subscriptions)
  }

  /// Queue after Published's willSet and coalesce simultaneous SDK callbacks.
  /// Only entry/lifecycle/network changes request IO; ordinary store publications
  /// merely reconcile the existing native presentation.
  func update(refreshMembership: Bool = false) {
    refreshRequested = refreshRequested || refreshMembership
    guard !updateScheduled else { return }
    updateScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.updateScheduled = false
      let refresh = self.refreshRequested
      self.refreshRequested = false
      self.reconcile(refreshMembership: refresh)
    }
  }

  private func reconcile(refreshMembership: Bool) {
    let path = appState.router.path
    let context = NETeamRouteContext.current(in: path)
    let accountId = NEAccountContext.accountId
    let changedAccount = lastAccountId != accountId
    let changedEntry = lastEntryContext != context || changedAccount
    let changedPath = lastValidatedPath != path
    lastAccountId = accountId
    lastEntryContext = context
    lastValidatedPath = path
    if let context, accountId != nil {
      if changedEntry {
        appState.teamStore.prepareMembershipEntry(teamId: context.teamId, typeRaw: context.typeRaw)
      }
      if changedPath || changedAccount || refreshMembership {
        appState.teamStore.refreshSendPermission(teamId: context.teamId, typeRaw: context.typeRaw,
          invalidatingKnownRole: false)
      }
    }

    let nextIdentity = currentIdentity()
    if let alert = presentedAlert, alertIdentity != nextIdentity {
      // UIKit completes the in-flight presentation before it can reliably
      // dismiss it. Its presentation completion already schedules reconciliation.
      guard !alert.isBeingPresented else { return }
      presentedAlert = nil
      alertIdentity = nil
      isDismissingPresentation = true
      alert.dismiss(animated: false) { [weak self] in
        guard let self else { return }
        self.isDismissingPresentation = false
        self.update()
      }
      return
    }
    guard let identity = nextIdentity, presentedAlert == nil, !isDismissingPresentation,
          let nav = navigationController, nav.viewIfLoaded?.window != nil,
          UIApplication.shared.applicationState == .active else { return }

    if let transition = nav.transitionCoordinator {
      guard !waitingForTransition else { return }
      waitingForTransition = true
      transition.animate(alongsideTransition: nil) { [weak self] _ in
        guard let self else { return }
        self.waitingForTransition = false
        self.update()
      }
      return
    }

    nav.view.endEditing(true)
    // SwiftUI editors, photo pickers and forward sheets can be presented by an
    // ancestor hosting controller rather than by the UINavigationController.
    let root = nav.view.window?.rootViewController ?? nav
    if let presented = root.presentedViewController ?? nav.presentedViewController ?? nav.visibleViewController?.presentedViewController {
      guard !presented.isBeingDismissed else { return }
      isDismissingPresentation = true
      appState.router.dismiss()
      presented.dismiss(animated: false) { [weak self] in
        guard let self else { return }
        self.isDismissingPresentation = false
        self.update()
      }
      return
    }

    guard currentIdentity() == identity else { update(); return }
    let alert = UIAlertController(title: NEL10n.text("common_tip"),
      message: NEL10n.text("team_invalid_" + identity.reason.rawValue), preferredStyle: .alert)
    alert.view.accessibilityIdentifier = "team.invalid.alert"
    alert.view.tintColor = UIColor(appState.skinManager.current.colors.accent)
    alert.addAction(UIAlertAction(title: NEL10n.text("common_confirm"), style: .default) { [weak self] _ in
      self?.confirm(identity)
    })
    alertIdentity = identity
    presentedAlert = alert
    nav.present(alert, animated: true) { [weak self] in self?.update() }
  }

  func confirmCurrentInvalidation() {
    guard let identity = alertIdentity else { return }
    confirm(identity)
  }

  private func confirm(_ identity: AlertIdentity) {
    guard alertIdentity == identity, currentIdentity() == identity else {
      update()
      return
    }
    let alert = presentedAlert
    presentedAlert = nil
    alertIdentity = nil
    if identity.reason == .unavailable {
      let conversationId = identity.context.conversationId
        ?? "\(identity.accountId)|\(identity.context.typeRaw == 2 ? 3 : 2)|\(identity.context.teamId)"
      appState.conversationStore.delete(conversationId: conversationId, clearMessage: false)
    }
    appState.router.exitTeam(identity.context)
    // UIAlertAction dismisses automatically. Explicit dismissal also makes the
    // same confirmation path usable by accessibility/host tests.
    alert?.dismiss(animated: true)
  }

  private func currentIdentity() -> AlertIdentity? {
    guard NEChatConfiguration.shared.enableDismissTeamDeleteConversation,
          let accountId = NEAccountContext.accountId,
          let context = NETeamRouteContext.current(in: appState.router.path),
          !appState.teamStore.isPerformingExit(in: context.teamId, typeRaw: context.typeRaw),
          let reason = appState.teamStore.invalidReason(in: context.teamId, typeRaw: context.typeRaw),
          let eventId = appState.teamStore.invalidEventId(in: context.teamId, typeRaw: context.typeRaw) else { return nil }
    return AlertIdentity(accountId: accountId, context: context, reason: reason, eventId: eventId)
  }
}
