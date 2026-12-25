import Combine
import Foundation
import NIMSDK

public struct NEConversationItem: Identifiable, Equatable {
  public let id: String
  public let targetId: String
  public let type: NEConversationType
  public var title: String
  /// Original SDK conversation name is the list avatar's source, independent of nickname/alias projection.
  public var conversationName: String?
  public var avatarName: String {
    if let conversationName, !conversationName.isEmpty { return conversationName }
    return title
  }
  public var avatarURL: URL?
  public var unreadCount: Int
  public var isPinned: Bool
  public var isMuted: Bool
  /// SDK-owned ordering value. Conversation mutations such as pin/unpin update this value.
  public var sortOrder: Int64
  /// Creation time of the conversation's last message, used by the row timestamp.
  public var lastMessageTime: TimeInterval
  public var updateTime: TimeInterval
  public var lastMessageText: String
  public var hasMention: Bool = false

  public init(
    id: String,
    targetId: String,
    type: NEConversationType,
    title: String,
    avatarURL: URL?,
    unreadCount: Int,
    isPinned: Bool,
    isMuted: Bool,
    sortOrder: Int64 = 0,
    updateTime: TimeInterval,
    lastMessageTime: TimeInterval? = nil,
    lastMessageText: String,
    hasMention: Bool = false,
    conversationName: String? = nil
  ) {
    self.id = id
    self.targetId = targetId
    self.type = type
    self.title = title
    self.conversationName = conversationName
    self.avatarURL = avatarURL
    self.unreadCount = unreadCount
    self.isPinned = isPinned
    self.isMuted = isMuted
    self.sortOrder = sortOrder
    self.updateTime = updateTime
    self.lastMessageTime = lastMessageTime ?? updateTime
    self.lastMessageText = lastMessageText
    self.hasMention = hasMention
  }
}

/// Cursor and request identity are committed only with the complete visible-window snapshot.
struct NEConversationPaging {
  enum LoadOperation: Equatable { case refresh, nextPage }

  struct Request {
    let generation: UUID
    let offset: Int
  }
  private(set) var generation = UUID()
  private(set) var offset = 0
  private(set) var hasMore = true
  private(set) var failedOperation: LoadOperation?

  mutating func beginRefresh() -> Request {
    generation = UUID()
    failedOperation = nil
    return request(offset: 0)
  }
  mutating func beginLoadMore() -> Request {
    failedOperation = nil
    return request()
  }
  func request(offset: Int? = nil) -> Request { Request(generation: generation, offset: offset ?? self.offset) }
  func accepts(_ request: Request) -> Bool { request.generation == generation }
  mutating func invalidate() { generation = UUID(); failedOperation = nil }
  mutating func markFailed(_ request: Request, operation: LoadOperation) {
    guard accepts(request) else { return }
    failedOperation = operation
  }
  @discardableResult
  mutating func commit(_ request: Request, nextOffset: Int, finished: Bool) -> Bool {
    guard accepts(request), finished || nextOffset > request.offset else { return false }
    offset = nextOffset
    hasMore = !finished
    failedOperation = nil
    return true
  }
}

/// Conversation-list store: local conversations first, paged by 100, ordered by pin state and time.
@MainActor
public final class NEConversationStore: NSObject, ObservableObject, NEStore {
  @Published public private(set) var items: [NEConversationItem] = []
  @Published public private(set) var isLoading = false
  @Published public private(set) var loadFailed = false
  @Published private var paging = NEConversationPaging()
  @Published private var sdkUnreadCount: Int?
  public var hasMore: Bool { paging.hasMore }

  private let pageSize = 100
  private var unreadGeneration = UUID()
  private var loadingTask: Task<Void, Never>?
  private var suppressedConversationIds = Set<String>()
  private var locallyUnread: Set<String> = []
  private var profileObservation: AnyCancellable?
  private var mentionObservation: AnyCancellable?
  private var mutingConversationIds = Set<String>()
  private var deletionRequests: [String: UUID] = [:]
  @Published private var settingRevision = 0
  private var lastMessages: [String: V2NIMLastMessage] = [:]

  public static func unreadTotal(_ items: [NEConversationItem]) -> Int {
    items.reduce(0) { $0 + $1.unreadCount }
  }

  public var totalUnread: Int {
    if let sdkUnreadCount { return sdkUnreadCount + locallyUnread.count }
    return Self.unreadTotal(items)
  }

  public override init() {
    super.init()
    mentionObservation = NEMentionTracker.shared.$revision.dropFirst().sink { [weak self] _ in
      Task { @MainActor in self?.refreshPresentation() }
    }
    profileObservation = NEProfileResolver.shared.objectWillChange.sink { [weak self] _ in
      Task { @MainActor in self?.refreshPresentation() }
    }
  }

  private func refreshPresentation() {
    let resolver = NEProfileResolver.shared
    let projected = items.map { item in
      var value = item
      value.hasMention = NEMentionTracker.shared.hasMention(conversationId: item.id)
      if item.type == .p2p, resolver.userProfiles[item.targetId] != nil {
        value.title = resolver.displayName(accountId: item.targetId)
        value.avatarURL = resolver.avatarURL(accountId: item.targetId)
      } else if item.type == .team {
        if let profile = resolver.teamProfiles.values.first(where: { $0.teamId == item.targetId && $0.typeRaw == 1 }) {
          value.title = profile.name
          value.avatarURL = profile.avatarURL
        }
      }
      if let lastMessage = lastMessages[item.id] { value.lastMessageText = Self.summary(lastMessage) }
      return value
    }
    if projected != items { items = projected }
  }

  private func resolvePresentation(_ values: [NEConversationItem]) async {
    let resolver = NEProfileResolver.shared
    let userIds = Set(values.filter { $0.type == .p2p }.map(\.targetId))
    await resolver.resolveUsers(Array(userIds))
    for item in values where item.type == .team {
      guard !Task.isCancelled else { return }
      await resolver.resolveTeam(teamId: item.targetId, typeRaw: 1)
    }
    refreshPresentation()
  }

  private var isStarted = false

  public func start() {
    NEMentionTracker.shared.start()
    guard !isStarted else { return }
    isStarted = true
    NEListenerHub.shared.addLocalConversationListener(self)
    NEListenerHub.shared.addSettingListener(self)
    NEListenerHub.shared.addTeamListener(self)
    reload()
  }

  public func stop() {
    guard isStarted else { return }
    isStarted = false
    loadingTask?.cancel()
    paging.invalidate()
    isLoading = false
    NEListenerHub.shared.removeLocalConversationListener(self)
    NEListenerHub.shared.removeSettingListener(self)
    NEListenerHub.shared.removeTeamListener(self)
    lastMessages = [:]
  }

  public func reload() {
    let sessionGeneration = NEAccountContext.generation
    NEMentionTracker.shared.start()
    loadingTask?.cancel()
    let request = paging.beginRefresh()
    let visibleCount = max(items.count, pageSize)
    loadFailed = false
    isLoading = true
    loadingTask = Task { @MainActor [weak self] in
      guard let self else { return }
      var accumulated: [NEConversationItem] = []
      var invalidTeamIds = Set<String>()
      var pageRequest = request
      while !Task.isCancelled {
        guard let page = await self.fetchPage(offset: pageRequest.offset), self.paging.accepts(pageRequest), sessionGeneration == NEAccountContext.generation, !Task.isCancelled else {
          if self.paging.accepts(pageRequest), sessionGeneration == NEAccountContext.generation, !Task.isCancelled {
            self.paging.markFailed(pageRequest, operation: .refresh)
            self.isLoading = false
            self.loadFailed = true
          }
          return
        }
        invalidTeamIds.formUnion(self.invalidTeamNotificationIds(in: page.raw))
        self.rememberLastMessages(page.raw)
        accumulated = Self.merge(accumulated, page.items,
                                 excluding: self.suppressedConversationIds.union(invalidTeamIds))
        guard page.finished || page.nextOffset > pageRequest.offset else {
          self.paging.markFailed(pageRequest, operation: .refresh)
          self.isLoading = false
          self.loadFailed = true
          return
        }
        if page.finished || accumulated.count >= visibleCount {
          guard self.paging.commit(pageRequest, nextOffset: page.nextOffset, finished: page.finished) else { return }
          self.locallyUnread.subtract(invalidTeamIds)
          self.locallyUnread = Self.reconciledLocalUnread(self.locallyUnread, sdkItems: accumulated)
          self.items = self.applyingLocalUnread(accumulated)
          self.refreshSupportedUnreadCount()
          self.isLoading = false
          NEMentionTracker.shared.reconcile(accumulated)
          // SDK deletion changes local offsets. Defer it until every page in
          // this visible-window snapshot has committed its original SDK cursor.
          self.deleteInvalidTeamConversations(invalidTeamIds)
          await self.resolvePresentation(accumulated)
          return
        }
        pageRequest = self.paging.request(offset: page.nextOffset)
      }
    }
  }

  public func retry() {
    guard !isLoading else { return }
    switch paging.failedOperation {
    case .nextPage: loadMore()
    case .refresh, .none: reload()
    }
  }

  public func loadMore() {
    let sessionGeneration = NEAccountContext.generation
    guard !isLoading, hasMore else { return }
    let request = paging.beginLoadMore()
    loadFailed = false
    isLoading = true
    loadingTask = Task { @MainActor [weak self] in
      guard let self else { return }
      guard let page = await self.fetchPage(offset: request.offset), self.paging.accepts(request), sessionGeneration == NEAccountContext.generation, !Task.isCancelled else {
        if self.paging.accepts(request), sessionGeneration == NEAccountContext.generation, !Task.isCancelled {
          self.paging.markFailed(request, operation: .nextPage)
          self.isLoading = false
          self.loadFailed = true
        }
        return
      }
      let invalidTeamIds = self.invalidTeamNotificationIds(in: page.raw)
      let visibleItems = page.items.filter { !invalidTeamIds.contains($0.id) }
      self.rememberLastMessages(page.raw)
      guard self.paging.commit(request, nextOffset: page.nextOffset, finished: page.finished) else {
        self.paging.markFailed(request, operation: .nextPage)
        self.isLoading = false
        self.loadFailed = true
        return
      }
      self.locallyUnread.subtract(invalidTeamIds)
      self.locallyUnread = Self.reconciledLocalUnread(self.locallyUnread, sdkItems: visibleItems)
      self.items = self.applyingLocalUnread(Self.merge(self.items, visibleItems,
                                                       excluding: self.suppressedConversationIds.union(invalidTeamIds)))
      self.refreshSupportedUnreadCount()
      self.isLoading = false
      NEMentionTracker.shared.reconcile(visibleItems)
      self.deleteInvalidTeamConversations(invalidTeamIds)
      await self.resolvePresentation(visibleItems)
    }
  }

  /// Classify from the real SDK snapshot without changing its size or cursor.
  /// A notice about another member is never evidence to remove our conversation.
  private func invalidTeamNotificationIds(in conversations: [V2NIMLocalConversation]) -> Set<String> {
    let accountId = NEAccountContext.accountId
    let enabled = NEChatConfiguration.shared.enableDismissTeamDeleteConversation
    return Set(conversations.compactMap { conversation -> String? in
      guard conversation.type == .CONVERSATION_TYPE_TEAM,
            let accountId, conversation.conversationId.hasPrefix("\(accountId)|"),
            let message = conversation.lastMessage, message.messageType == .MESSAGE_TYPE_NOTIFICATION,
            let attachment = message.attachment as? V2NIMMessageNotificationAttachment else { return nil }
      let reference: V2NIMMessageRefer? = message.messageRefer
      return Self.shouldRemoveTeamNotification(typeRaw: attachment.type.rawValue,
                                               targetIds: attachment.targetIds, senderId: reference?.senderId,
                                               currentAccountId: accountId, enabled: enabled) ? conversation.conversationId : nil
    })
  }

  private func deleteInvalidTeamConversations(_ ids: Set<String>) {
    for id in ids where !suppressedConversationIds.contains(id) {
      delete(conversationId: id, clearMessage: false)
    }
  }

  private func rememberLastMessages(_ conversations: [V2NIMLocalConversation]) {
    for conversation in conversations {
      lastMessages[conversation.conversationId] = conversation.lastMessage
    }
  }

  private func fetchRawPage(offset: Int) async -> (items: [NEConversationItem], nextOffset: Int, finished: Bool, raw: [V2NIMLocalConversation])? {
    await withCheckedContinuation { continuation in
      NIMSDK.shared().v2LocalConversationService.getConversationList(offset, limit: pageSize) { result in
        Task { @MainActor in
          continuation.resume(returning: (result.conversationList.filter {
            $0.type != .CONVERSATION_TYPE_SUPER_TEAM
          }.map(Self.map), result.offset, result.finished, result.conversationList))
        }
      } failure: { _ in continuation.resume(returning: nil) }
    }
  }

  private func fetchPage(offset: Int) async -> (items: [NEConversationItem], nextOffset: Int, finished: Bool, raw: [V2NIMLocalConversation])? {
    var cursor = offset
    var raw: [V2NIMLocalConversation] = []
    while !Task.isCancelled {
      guard let page = await fetchRawPage(offset: cursor) else { return nil }
      raw.append(contentsOf: page.raw)
      guard page.finished || page.nextOffset > cursor else { return nil }
      if page.finished || !page.items.isEmpty {
        return (page.items, page.nextOffset, page.finished, raw)
      }
      cursor = page.nextOffset
    }
    return nil
  }

  private func refreshSupportedUnreadCount() {
    unreadGeneration = UUID()
    let request = unreadGeneration
    let account = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    let filter = V2NIMLocalConversationFilter()
    filter.conversationTypes = [NSNumber(value: V2NIMConversationType.CONVERSATION_TYPE_P2P.rawValue),
                                NSNumber(value: V2NIMConversationType.CONVERSATION_TYPE_TEAM.rawValue)]
    NIMSDK.shared().v2LocalConversationService.getUnreadCount(by: filter) { [weak self] count in
      Task { @MainActor in
        guard let self, self.unreadGeneration == request, NEAccountContext.accountId == account, NEAccountContext.generation == sessionGeneration else { return }
        self.sdkUnreadCount = count
      }
    } failure: { _ in }
  }


  /// Last-notification compensation for missed live team events.
  /// Raw values are V2NIMMessageNotificationType (kick=1, leave=2, dismiss=4).
  static func shouldRemoveTeamNotification(typeRaw: Int, targetIds: [String]?, senderId: String?,
                                           currentAccountId: String?, enabled: Bool) -> Bool {
    guard enabled, let accountId = currentAccountId, !accountId.isEmpty else { return false }
    switch typeRaw {
    case 1: return targetIds?.contains(accountId) == true
    case 2: return senderId == accountId
    case 4: return true
    default: return false
    }
  }

  static func reconciledLocalUnread(_ localIds: Set<String>, sdkItems: [NEConversationItem]) -> Set<String> {
    localIds.subtracting(sdkItems.filter { $0.unreadCount > 0 }.map(\.id))
  }

  private func applyingLocalUnread(_ incoming: [NEConversationItem]) -> [NEConversationItem] {
    incoming.map { item in
      var updated = item
      if locallyUnread.contains(item.id) { updated.unreadCount = max(1, item.unreadCount) }
      return updated
    }
  }

  private func removeConversations(_ ids: [String]) {
    for id in ids {
      NEMentionTracker.shared.removeConversation(id, through: items.first { $0.id == id }?.updateTime ?? 0)
    }
    suppressedConversationIds.formUnion(ids)
    locallyUnread.subtract(ids)
    items.removeAll { suppressedConversationIds.contains($0.id) }
    for id in ids { lastMessages[id] = nil }
    reload()
  }

  public func setPinned(_ item: NEConversationItem, pinned: Bool) {
    guard NENetworkMonitor.shared.isConnected else {
      NEToast.show(NEL10n.text("network_error"))
      return
    }
    NIMSDK.shared().v2LocalConversationService.stickTopConversation(item.id, stickTop: pinned) { [weak self] in
      Task { @MainActor in self?.reload() }
    } failure: { _ in
      Task { @MainActor in NEToast.show(NEL10n.text("common_failed")) }
    }
  }

  public func setMuted(_ item: NEConversationItem, muted: Bool) {
    setMuted(conversationId: item.id, targetId: item.targetId, type: item.type, muted: muted)
  }

  public func isMuted(conversationId: String) -> Bool {
    return NIMSDK.shared().v2SettingService.getConversationMuteStatus(conversationId)
  }

  public func setMuted(conversationId: String, targetId: String, type: NEConversationType,
                       muted: Bool, teamTypeRaw: Int = 1, completion: ((Bool) -> Void)? = nil) {
    guard NENetworkMonitor.shared.isConnected else {
      NEToast.show(NEL10n.text("network_error"))
      completion?(false)
      return
    }
    guard !mutingConversationIds.contains(conversationId) else { completion?(false); return }
    mutingConversationIds.insert(conversationId)
    let success: () -> Void = { [weak self] in
      Task { @MainActor in
        guard let self else { completion?(false); return }
        self.mutingConversationIds.remove(conversationId)
        self.refreshMuteState(conversationId: conversationId)
        completion?(true)
      }
    }
    let failure: (V2NIMError) -> Void = { [weak self] error in
      Task { @MainActor in
        self?.mutingConversationIds.remove(conversationId)
        NSLog("[NEConversationStore] mute failed code=\(error.code) description=\(error.desc)")
        NEToast.show(NEL10n.text("common_failed"))
        completion?(false)
      }
    }
    if type == .team {
      NIMSDK.shared().v2SettingService.setTeamMessageMuteMode(targetId,
                                                              teamType: V2NIMTeamType(rawValue: teamTypeRaw) ?? .TEAM_TYPE_NORMAL,
                                                              muteMode: muted ? .TEAM_MESSAGE_MUTE_MODE_ON : .TEAM_MESSAGE_MUTE_MODE_OFF,
                                                              success: success, failure: failure)
    } else {
      NIMSDK.shared().v2SettingService.setP2PMessageMuteMode(targetId,
                                                             muteMode: muted ? .NIM_P2P_MESSAGE_MUTE_MODE_ON : .NIM_P2P_MESSAGE_MUTE_MODE_OFF,
                                                             success: success, failure: failure)
    }
  }

  private func refreshMuteState(conversationId: String) {
    let muted = isMuted(conversationId: conversationId)
    if let index = items.firstIndex(where: { $0.id == conversationId }) { items[index].isMuted = muted }
    // Detail pages may have no local conversation yet; they still observe SDK setting changes.
    settingRevision += 1
  }

  public func ensureConversation(conversationId: String) async -> NEConversationItem? {
    guard NETeamSupportPolicy.supportsConversationId(conversationId) else { return nil }
    if let item = items.first(where: { $0.id == conversationId }) { return item }
    let conversation: V2NIMLocalConversation? = await withCheckedContinuation { continuation in
      NIMSDK.shared().v2LocalConversationService.createConversation(conversationId) {
        continuation.resume(returning: $0)
      } failure: { _ in continuation.resume(returning: nil) }
    }
    guard let conversation else { return nil }
    rememberLastMessages([conversation])
    let item = Self.map(conversation)
    suppressedConversationIds.remove(conversationId)
    items = applyingLocalUnread(Self.merge(items, [item], excluding: suppressedConversationIds))
    return item
  }

  /// NIM has no write API for marking unread; this keeps a local unread marker and clears it when the conversation opens.
  public func markUnread(_ item: NEConversationItem) {
    if !locallyUnread.contains(item.id),
       let index = items.firstIndex(where: { $0.id == item.id }), items[index].unreadCount == 0 {
      locallyUnread.insert(item.id)
      items[index].unreadCount = 1
    }
  }

  public func clearLocalUnread(_ item: NEConversationItem) {
    if locallyUnread.remove(item.id) != nil,
       let index = items.firstIndex(where: { $0.id == item.id }) { items[index].unreadCount = 0 }
  }

  public func delete(_ item: NEConversationItem, clearMessage: Bool = false) {
    delete(conversationId: item.id, clearMessage: clearMessage)
  }

  /// Invalid historical groups may be opened from a route before the paginated
  /// conversation list contains their row. Deletion must not depend on that row.
  public func delete(conversationId: String, clearMessage: Bool = false) {
    // This is the SDK's local conversation service; deleting a local row and
    // preserving its history does not require network connectivity.
    guard deletionRequests[conversationId] == nil else { return }
    let accountId = NEAccountContext.accountId
    let requestId = UUID()
    deletionRequests[conversationId] = requestId
    NIMSDK.shared().v2LocalConversationService.deleteConversationList(byIds: [conversationId], clearMessage: clearMessage) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.deletionRequests[conversationId] == requestId else { return }
        self.deletionRequests[conversationId] = nil
        guard NEAccountContext.accountId == accountId else { return }
        self.removeConversations([conversationId])
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        guard let self, self.deletionRequests[conversationId] == requestId else { return }
        self.deletionRequests[conversationId] = nil
        guard NEAccountContext.accountId == accountId else { return }
        NEToast.show(NEL10n.text("common_failed"))
      }
    }
  }

  static func merge(_ current: [NEConversationItem], _ incoming: [NEConversationItem], excluding ids: Set<String> = []) -> [NEConversationItem] {
    var map = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
    for item in incoming { map[item.id] = item }
    return map.values.filter { !ids.contains($0.id) && NETeamSupportPolicy.supportsConversationId($0.id) }.sorted { lhs, rhs in
      if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder > rhs.sortOrder }
      return lhs.id < rhs.id
    }
  }

  static func hasMention(_ serverExtension: String?, accountId: String?) -> Bool {
    guard let accountId else { return false }
    return NEMentionTracker.kind(serverExtension: serverExtension, accountId: accountId) != nil
  }

  private static func summary(_ message: V2NIMLastMessage?) -> String {
    guard let message else { return "" }
    if message.lastMessageState.rawValue == 1 {
      return NEL10n.text("msg_revoked")
    }
    return summary(messageTypeRaw: message.messageType.rawValue, text: message.text,
                   attachmentRaw: message.attachment?.raw,
                   callType: (message.attachment as? V2NIMMessageCallAttachment)?.type)
  }

  /// Use the message preview contract for list previews. Message-body rendering has
  /// its own richer projection; notices, tips and unknown payloads stay labels here.
  static func summary(messageTypeRaw: Int, text: String?, attachmentRaw: String? = nil,
                      callType: Int? = nil) -> String {
    switch messageTypeRaw {
    case 0: return text ?? ""
    case 1: return NEL10n.text("msg_image")
    case 2: return NEL10n.text("msg_voice")
    case 3: return NEL10n.text("msg_video")
    case 4: return NEL10n.text("msg_location") + " " + (text ?? "")
    case 5: return NEL10n.text("msg_notification")
    case 6: return NEL10n.text("msg_file")
    case 12:
      guard let callType else { return NEL10n.text("msg_unknown") }
      return NEL10n.text(callType == 1 ? "msg_voice_call" : "msg_video_call")
    case 10: return NEL10n.text("msg_tip")
    case 100:
      guard let bytes = attachmentRaw?.data(using: .utf8),
            let payload = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
            let type = payload["type"] as? Int else { return NEL10n.text("msg_unknown") }
      if type == 101 { return NEL10n.text("msg_chat_history") }
      if type == 102, let data = payload["data"] as? [String: Any], let title = data["title"] as? String {
        return title
      }
      return NEL10n.text("msg_custom")
    default: return NEL10n.text("msg_unknown")
    }
  }

  private static func map(_ conversation: V2NIMLocalConversation) -> NEConversationItem {
    let type: NEConversationType = conversation.type == .CONVERSATION_TYPE_TEAM || conversation.type == .CONVERSATION_TYPE_SUPER_TEAM ? .team : .p2p
    let lastText = summary(conversation.lastMessage)
    // updateTime changes when a conversation is pinned or unpinned. Keep the
    // visible row time tied to the latest message instead.
    let lastMessageTime = conversation.lastMessage?.messageRefer.createTime ?? conversation.updateTime
    let targetId = V2NIMConversationIdUtil.conversationTargetId(conversation.conversationId) ?? conversation.conversationId
    let resolver = NEProfileResolver.shared
    let cachedName = type == .p2p ? resolver.displayName(accountId: targetId) : resolver.teamName(teamId: targetId, typeRaw: 1)
    let fallbackName = conversation.name.flatMap { $0.isEmpty ? nil : $0 } ?? targetId
    return NEConversationItem(
      id: conversation.conversationId,
      targetId: targetId,
      type: type,
      title: cachedName == targetId ? fallbackName : cachedName,
      avatarURL: {
        let cached = type == .p2p ? resolver.avatarURL(accountId: targetId) : resolver.teamAvatarURL(teamId: targetId, typeRaw: 1)
        if let cached { return cached }
        guard let avatar = conversation.avatar, !avatar.isEmpty else { return nil }
        return URL(string: avatar)
      }(),
      unreadCount: Int(conversation.unreadCount),
      isPinned: conversation.stickTop,
      isMuted: NIMSDK.shared().v2SettingService.getConversationMuteStatus(conversation.conversationId),
      sortOrder: conversation.sortOrder,
      updateTime: TimeInterval(conversation.updateTime),
      lastMessageTime: TimeInterval(lastMessageTime),
      lastMessageText: lastText,
      hasMention: NEMentionTracker.shared.hasMention(conversationId: conversation.conversationId),
      conversationName: conversation.name
    )
  }

}

extension NEConversationStore: V2NIMLocalConversationListener {
  public func onConversationCreated(_ conversation: V2NIMLocalConversation) {
    let invalidTeamIds = invalidTeamNotificationIds(in: [conversation])
    rememberLastMessages([conversation])
    if invalidTeamIds.isEmpty { suppressedConversationIds.remove(conversation.conversationId) }
    let mapped = invalidTeamIds.isEmpty ? [Self.map(conversation)] : []
    locallyUnread.subtract(invalidTeamIds)
    locallyUnread = Self.reconciledLocalUnread(locallyUnread, sdkItems: mapped)
    items = applyingLocalUnread(Self.merge(items, mapped,
                                           excluding: suppressedConversationIds.union(invalidTeamIds)))
    deleteInvalidTeamConversations(invalidTeamIds)
    reload()
  }

  public func onConversationChanged(_ conversations: [V2NIMLocalConversation]) {
    let invalidTeamIds = invalidTeamNotificationIds(in: conversations)
    rememberLastMessages(conversations)
    let mapped = conversations.filter { !invalidTeamIds.contains($0.conversationId) }.map(Self.map)
    locallyUnread.subtract(invalidTeamIds)
    locallyUnread = Self.reconciledLocalUnread(locallyUnread, sdkItems: mapped)
    items = applyingLocalUnread(Self.merge(items, mapped,
                                           excluding: suppressedConversationIds.union(invalidTeamIds)))
    deleteInvalidTeamConversations(invalidTeamIds)
    reload()
  }

  public func onConversationDeleted(_ conversationIds: [String]) {
    removeConversations(conversationIds)
  }

  public func onTotalUnreadCountChanged(_ unreadCount: Int) {
    refreshSupportedUnreadCount()
    reload()
  }

  public func onConversationReadTimeUpdated(_ conversationId: String, readTime: TimeInterval) {
    locallyUnread.remove(conversationId)
    reload()
  }

  public func onSyncFinished() {
    NEMentionTracker.shared.reconcile(items, force: true)
    reload()
  }
}

extension NEConversationStore: V2NIMSettingListener {
  public func onP2PMessageMuteModeChanged(_ accountId: String, muteMode: V2NIMP2PMessageMuteMode) {
    guard let current = NEAccountContext.accountId else { return }
    refreshMuteState(conversationId: "\(current)|1|\(accountId)")
  }

  public func onTeamMessageMuteModeChanged(_ teamId: String, teamType: V2NIMTeamType, muteMode: V2NIMTeamMessageMuteMode) {
    guard let current = NEAccountContext.accountId else { return }
    refreshMuteState(conversationId: "\(current)|\(teamType == .TEAM_TYPE_SUPER ? 3 : 2)|\(teamId)")
  }
}


extension NEConversationStore: V2NIMTeamListener {
  public func onTeamLeft(_ team: V2NIMTeam, isKicked: Bool) {
    removeInvalidTeamConversation(team)
  }

  public func onTeamDismissed(_ team: V2NIMTeam) {
    removeInvalidTeamConversation(team)
  }

  /// Conversation cleanup removes stale membership conversations. Membership and its prompt remain
  /// owned by NETeamStore; this listener only removes the obsolete list entry.
  private func removeInvalidTeamConversation(_ team: V2NIMTeam) {
    guard team.teamType == .TEAM_TYPE_NORMAL,
          NEChatConfiguration.shared.enableDismissTeamDeleteConversation,
          let accountId = NEAccountContext.accountId else { return }
    let conversationId = team.teamType == .TEAM_TYPE_SUPER
      ? V2NIMConversationIdUtil.superTeamConversationId(team.teamId)
      : V2NIMConversationIdUtil.teamConversationId(team.teamId)
    guard let conversationId, conversationId.hasPrefix("\(accountId)|") else { return }
    deleteInvalidTeamConversations([conversationId])
  }
}
