import Combine
import Foundation

/// The single entry point for global state; the root injects it once and NavigationHost propagates it to pages.
@MainActor
public final class NEAppState: ObservableObject {
  public let skinManager: NESkinManager
  public let localizationManager: NELocalizationManager
  public let router: NERouter
  public let viewState: NEViewStateStore
  public let authStore: NEAuthStore
  public let conversationStore: NEConversationStore
  public let contactStore: NEContactStore
  public let teamStore: NETeamStore
  public let collectionStore: NECollectionStore
  public let settingsStore: NESettingsStore
  public let recentForwardStore: NERecentForwardStore
  public let viewStateStore: NEViewStateStore

  /// Selection results for callers to read without passing closures across modules.
  @Published public var pickerSelection: [String] = []
  @Published public var pendingChatAnchor: NEChatAnchorRequest?

  /// Forwarding task started by chat and executed after picker confirmation.
  public var forwardTask: NEForwardTask?
  public var mergeForwardTask: NEForwardTask?
  public var pendingCollectionForward: NECollectionItem?
  public var pendingForwardText: String?
  public var pendingCreateDiscussion = false

  /// A completion may only finish the forwarding page that started it.
  public private(set) var forwardPickerSessionId: UUID?
  private var forwardPickerRouteObservation: AnyCancellable?
  private var readStatusRouteObservation: AnyCancellable?

  public init(
    skinManager: NESkinManager? = nil,
    localizationManager: NELocalizationManager? = nil,
    router: NERouter? = nil,
    viewState: NEViewStateStore? = nil,
    authStore: NEAuthStore? = nil,
    conversationStore: NEConversationStore? = nil,
    contactStore: NEContactStore? = nil,
    teamStore: NETeamStore? = nil,
    collectionStore: NECollectionStore? = nil,
    settingsStore: NESettingsStore? = nil,
    viewStateStore: NEViewStateStore? = nil
  ) {
    self.skinManager = skinManager ?? .shared
    self.localizationManager = localizationManager ?? .shared
    self.router = router ?? NERouter()
    self.viewState = viewState ?? NEDefaultViewStateStore.shared
    self.authStore = authStore ?? NEAuthStore()
    self.conversationStore = conversationStore ?? NEConversationStore()
    self.contactStore = contactStore ?? NEContactStore()
    self.teamStore = teamStore ?? NETeamStore()
    self.collectionStore = collectionStore ?? NECollectionStore()
    self.settingsStore = settingsStore ?? NESettingsStore.shared
    self.recentForwardStore = NERecentForwardStore()
    self.viewStateStore = viewStateStore ?? NEDefaultViewStateStore.shared

    // Use the emitted path: @Published publishes before router.path is assigned.
    // Synchronous invalidation also protects a new picker from an old completion.
    forwardPickerRouteObservation = self.router.$path
      .map { $0.last == .picker(mode: .forward) }
      .removeDuplicates()
      .sink { [weak self] isActive in
        guard let self else { return }
        self.forwardPickerSessionId = isActive ? UUID() : nil
        if !isActive {
          self.forwardTask = nil
          self.mergeForwardTask = nil
          self.pendingForwardText = nil
          self.pendingCollectionForward = nil
        }
      }

    // SwiftUI's onDisappear can precede the native navigation path update.
    // Observe the emitted path so a completed pop cancels its own receipt request,
    // while a replacement page using the same store keeps its request alive.
    var previousReadStatusContexts: [NEReadStatusContext] = []
    readStatusRouteObservation = self.router.$path
      .map { path in
        path.compactMap { route -> NEReadStatusContext? in
          if case .readStatus(let context) = route { return context }
          return nil
        }
      }
      .removeDuplicates()
      .sink { contexts in
        let previousContexts = previousReadStatusContexts
        previousReadStatusContexts = contexts
        let currentIds = Set(contexts.map(\.id))
        var cancelledSources = Set<ObjectIdentifier>()
        for previousContext in previousContexts where !currentIds.contains(previousContext.id) {
          guard !contexts.contains(where: { $0.source === previousContext.source }) else { continue }
          guard cancelledSources.insert(ObjectIdentifier(previousContext.source)).inserted else { continue }
          previousContext.source.cancelReadDetail()
        }
      }
  }

  /// Called by the Demo after login to reset to the conversation list.
  public func enterMain() {
    router.popToRoot()
  }

  /// Clears navigation and page state on logout.
  public func resetForLogout() {
    pendingChatAnchor = nil
    teamStore.resetSessionState()
    router.popToRoot()
    router.dismiss()
  }
}


/// Forwarding task holding the source Store and messages instead of passing closures between pages.
@MainActor
public final class NEForwardTask {
  public let source: NEChatStore
  public let items: [NEChatMessageItem]
  public let deliveryProgress = NEForwardDeliveryProgress()
  private var onSuccess: (() -> Void)?

  public init(source: NEChatStore, items: [NEChatMessageItem], onSuccess: (() -> Void)? = nil) {
    self.source = source
    self.items = items
    self.onSuccess = onSuccess
  }

  public convenience init(source: NEChatStore, item: NEChatMessageItem, onSuccess: (() -> Void)? = nil) {
    self.init(source: source, items: [item], onSuccess: onSuccess)
  }

  /// Called after the complete target/body/comment plan succeeds, never on picker cancellation.
  public func didForwardSuccessfully() {
    let callback = onSuccess
    onSuccess = nil
    callback?()
  }
}


/// The app keeps the latest five confirmed forward targets per account.
/// Ordering follows selection order, with repeated targets moved to the front.
public final class NERecentForwardStore {
  public static let defaultLimit = 5
  private let store: NEUserDefaultsStore
  public let limit: Int

  public init(store: NEUserDefaultsStore = .shared, limit: Int = NERecentForwardStore.defaultLimit) {
    self.store = store
    self.limit = max(1, limit)
  }

  private func key(for accountId: String) -> String { "ne.recentForward.\(accountId)" }

  public func conversationIds(for accountId: String) -> [String] {
    guard !accountId.isEmpty else { return [] }
    let cached = store.object(forKey: key(for: accountId)) as? [String] ?? []
    return Self.merging([], with: cached, limit: limit)
  }

  public func record(_ conversationIds: [String], for accountId: String) {
    guard !accountId.isEmpty else { return }
    let result = Self.merging(conversationIds, with: self.conversationIds(for: accountId), limit: limit)
    store.set(result, forKey: key(for: accountId))
  }

  public static func merging(_ latest: [String], with previous: [String], limit: Int = NERecentForwardStore.defaultLimit) -> [String] {
    guard limit > 0 else { return [] }
    var seen = Set<String>()
    return Array((latest + previous).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(limit))
  }
}
