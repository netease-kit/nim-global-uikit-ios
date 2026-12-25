import Combine
import Foundation
import NIMSDK

public enum NEMentionKind: String, Codable, Equatable {
  case me, all
}

public struct NEMentionReference: Codable, Equatable {
  public let messageId: String
  public let serverMessageId: String?
  public let createTime: TimeInterval
  public let kind: NEMentionKind

  public init(messageId: String, serverMessageId: String? = nil, createTime: TimeInterval, kind: NEMentionKind) {
    self.messageId = messageId
    self.serverMessageId = serverMessageId
    self.createTime = createTime
    self.kind = kind
  }
}

/// One reducer owns unread mention records. A read watermark and deletion tombstones also apply
/// to history responses that were requested before the user read or deleted a message.
struct NEMentionLedger: Codable, Equatable {
  struct Conversation: Codable, Equatable {
    var readThrough: TimeInterval = 0
    var references: [String: NEMentionReference] = [:]
    var removedIds: Set<String> = []
  }
  private(set) var conversations: [String: Conversation] = [:]

  func unreadReferences(conversationId: String) -> [NEMentionReference] {
    guard let state = conversations[conversationId] else { return [] }
    return state.references.values.filter { $0.createTime > state.readThrough }.sorted {
      $0.createTime == $1.createTime ? $0.messageId < $1.messageId : $0.createTime < $1.createTime
    }
  }

  func readThrough(conversationId: String) -> TimeInterval { conversations[conversationId]?.readThrough ?? 0 }

  mutating func record(_ reference: NEMentionReference, conversationId: String, senderId: String, accountId: String) {
    guard !conversationId.isEmpty, !reference.messageId.isEmpty,
          !accountId.isEmpty, !senderId.isEmpty, senderId != accountId,
          reference.createTime.isFinite, reference.createTime > 0 else { return }
    var state = conversations[conversationId] ?? Conversation()
    guard reference.createTime > state.readThrough,
          !state.removedIds.contains(reference.messageId),
          !state.removedIds.contains(reference.serverMessageId ?? "") else { return }
    state.references[reference.messageId] = reference
    conversations[conversationId] = state
  }

  mutating func clear(conversationId: String, through timestamp: TimeInterval) {
    guard !conversationId.isEmpty, timestamp.isFinite, timestamp >= 0 else { return }
    var state = conversations[conversationId] ?? Conversation()
    state.readThrough = max(state.readThrough, timestamp)
    state.references = state.references.filter { $0.value.createTime > state.readThrough }
    conversations[conversationId] = state
  }

  mutating func forget(conversationId: String, messageId: String) {
    guard var state = conversations[conversationId] else { return }
    state.references = state.references.filter { $0.key != messageId && $0.value.serverMessageId != messageId }
    conversations[conversationId] = state
  }

  mutating func remove(conversationId: String, messageIds: Set<String>) {
    let ids = messageIds.filter { !$0.isEmpty }
    guard !conversationId.isEmpty, !ids.isEmpty else { return }
    var state = conversations[conversationId] ?? Conversation()
    state.removedIds.formUnion(ids)
    state.references = state.references.filter { !ids.contains($0.key) && !ids.contains($0.value.serverMessageId ?? "") }
    conversations[conversationId] = state
  }

  mutating func removeConversation(_ conversationId: String, through timestamp: TimeInterval) {
    let latest = unreadReferences(conversationId: conversationId).map(\.createTime).max() ?? 0
    clear(conversationId: conversationId, through: max(latest, timestamp))
  }
}

/// The conversation list projects this store instead of inferring mentions from lastMessage.
/// SDK access stays in Core. The tracker runs while navigation moves between list and chat.
@MainActor
public final class NEMentionTracker: NSObject, ObservableObject {
  public static let shared = NEMentionTracker()
  @Published public private(set) var revision: UInt64 = 0
  @Published public private(set) var recoveryFailedConversationIds: Set<String> = []
  private let storage: NEUserDefaultsStore
  private var accountId: String?
  private var generation = UUID()
  private var ledger = NEMentionLedger()
  private var isListening = false
  private var queued: Set<String> = []
  private var tasks: [String: Task<Void, Never>] = [:]
  private var taskTokens: [String: UUID] = [:]
  private var fingerprints: [String: String] = [:]
  private var recoveryThrough: [String: TimeInterval] = [:]
  private var removedConversations: Set<String> = []
  private var pendingMessages: [String: [String: V2NIMMessage]] = [:]
  private var liveRevisions: [String: [String: UUID]] = [:]

  public init(storage: NEUserDefaultsStore = .shared) {
    self.storage = storage
    super.init()
  }

  public func start() {
    activateAccountIfNeeded()
    if !isListening {
      isListening = true
      NEListenerHub.shared.addMessageListener(self)
      NEListenerHub.shared.addLocalConversationListener(self)
    }
  }

  public func unreadReferences(conversationId: String) -> [NEMentionReference] {
    guard let accountId, accountId == NEAccountContext.accountId else { return [] }
    return ledger.unreadReferences(conversationId: conversationId)
  }

  public func firstUnreadMention(conversationId: String) -> NEMentionReference? {
    unreadReferences(conversationId: conversationId).first
  }

  public func hasMention(conversationId: String) -> Bool { firstUnreadMention(conversationId: conversationId) != nil }

  /// Prioritize this conversation when the user enters before cold-start recovery finishes.
  /// Failure remains distinguishable from a legitimate empty snapshot; callers must not mark
  /// the conversation read merely because a read-time/history query failed.
  public func prepareNavigation(conversationId: String) async -> [NEMentionReference]? {
    start()
    guard owns(conversationId), !removedConversations.contains(conversationId) else { return nil }
    let expected = generation
    queued.remove(conversationId)
    if tasks[conversationId] == nil { launchRecovery(conversationId) }
    guard let task = tasks[conversationId] else { return nil }
    await task.value
    guard generation == expected, owns(conversationId), !Task.isCancelled,
          !recoveryFailedConversationIds.contains(conversationId), recoveryThrough[conversationId] != nil else { return nil }
    // Arrivals during the scan are independent of history's coverage watermark. Ingest them
    // before handing navigation to chat even if the background retry is already scheduled.
    let pending = Array(pendingMessages.removeValue(forKey: conversationId)?.values ?? Dictionary<String, V2NIMMessage>().values)
    for message in pending { ingest(message) }
    return unreadReferences(conversationId: conversationId)
  }

  public func clear(conversationId: String, through timestamp: TimeInterval) {
    activateAccountIfNeeded()
    guard owns(conversationId) else { return }
    mutate { $0.clear(conversationId: conversationId, through: timestamp) }
  }

  public func removeConversation(_ conversationId: String, through timestamp: TimeInterval = 0) {
    activateAccountIfNeeded()
    guard owns(conversationId) else { return }
    removedConversations.insert(conversationId)
    queued.remove(conversationId)
    tasks[conversationId]?.cancel()
    tasks[conversationId] = nil
    taskTokens[conversationId] = nil
    fingerprints[conversationId] = nil
    recoveryThrough[conversationId] = nil
    pendingMessages[conversationId] = nil
    mutate { $0.removeConversation(conversationId, through: timestamp) }
    drain()
  }

  /// Only accepted local-conversation snapshots enter this recovery path. Repeated projections
  /// with the same last-message/update-time fingerprint do not repeat the history scan.
  public func reconcile(_ conversations: [NEConversationItem], force: Bool = false) {
    start()
    for conversation in conversations where conversation.type == .team && owns(conversation.id) {
      removedConversations.remove(conversation.id)
      let fingerprint = "\(conversation.updateTime)|\(conversation.unreadCount)"
      if force || fingerprints[conversation.id] != fingerprint || recoveryFailedConversationIds.contains(conversation.id) {
        fingerprints[conversation.id] = fingerprint
        if force { recoveryThrough[conversation.id] = nil }
        queued.insert(conversation.id)
      }
    }
    drain()
  }

  public func retryRecovery(conversationId: String) {
    start()
    guard owns(conversationId), !removedConversations.contains(conversationId) else { return }
    fingerprints[conversationId] = nil
    queued.insert(conversationId)
    drain()
  }

  private func storageKey(_ account: String) -> String { "ne.mentionRecords.\(account)" }

  private func activateAccountIfNeeded() {
    let current = NEAccountContext.accountId
    guard current != accountId else { return }
    generation = UUID()
    tasks.values.forEach { $0.cancel() }
    tasks = [:]; taskTokens = [:]; queued = []; fingerprints = [:]; recoveryThrough = [:]
    removedConversations = []; recoveryFailedConversationIds = []
    pendingMessages = [:]; liveRevisions = [:]
    accountId = current
    if let current, let data = storage.object(forKey: storageKey(current)) as? Data,
       let saved = try? JSONDecoder().decode(NEMentionLedger.self, from: data) {
      ledger = saved
    } else {
      ledger = NEMentionLedger()
    }
    revision &+= 1
  }

  private func owns(_ conversationId: String) -> Bool {
    guard let accountId, accountId == NEAccountContext.accountId else { return false }
    return conversationId.hasPrefix(accountId + "|")
  }

  private func mutate(_ body: (inout NEMentionLedger) -> Void) {
    let before = ledger
    body(&ledger)
    guard before != ledger else { return }
    if let accountId, let data = try? JSONEncoder().encode(ledger) { storage.set(data, forKey: storageKey(accountId)) }
    revision &+= 1
  }

  private func accepts(_ conversationId: String, generation expected: UUID, token: UUID) -> Bool {
    owns(conversationId) && generation == expected && taskTokens[conversationId] == token && !removedConversations.contains(conversationId)
  }

  private func drain() {
    guard accountId != nil else { return }
    while tasks.count < 3, let next = queued.sorted().first(where: { tasks[$0] == nil }) {
      queued.remove(next)
      launchRecovery(next)
    }
  }

  private func launchRecovery(_ conversationId: String) {
    let token = UUID()
    let expected = generation
    taskTokens[conversationId] = token
    tasks[conversationId] = Task { @MainActor [weak self] in
      await self?.recover(conversationId, generation: expected, token: token)
      guard let self, self.generation == expected, self.taskTokens[conversationId] == token else { return }
      self.tasks[conversationId] = nil
      self.taskTokens[conversationId] = nil
      self.drain()
    }
  }

  private func recover(_ conversationId: String, generation expected: UUID, token: UUID) async {
    let readTime: TimeInterval? = await withCheckedContinuation { continuation in
      NIMSDK.shared().v2LocalConversationService.getConversationReadTime(conversationId) {
        continuation.resume(returning: $0)
      } failure: { _ in continuation.resume(returning: nil) }
    }
    guard accepts(conversationId, generation: expected, token: token), !Task.isCancelled else { return }
    guard let readTime else {
      recoveryFailedConversationIds.insert(conversationId)
      return // A failed read-time query is not a successful zero watermark.
    }
    recoveryFailedConversationIds.remove(conversationId)
    mutate { $0.clear(conversationId: conversationId, through: readTime) }
    let pending = Array(pendingMessages.removeValue(forKey: conversationId)?.values ?? Dictionary<String, V2NIMMessage>().values)
    for message in pending { ingest(message) }
    let lowerBound = max(ledger.readThrough(conversationId: conversationId), recoveryThrough[conversationId] ?? 0)
    var anchor: V2NIMMessage?
    var lastAnchorId: String?
    var newestSeen: TimeInterval = lowerBound
    while accepts(conversationId, generation: expected, token: token), !Task.isCancelled {
      let option = V2NIMMessageListOption()
      option.conversationId = conversationId
      option.limit = 100
      option.direction = V2NIMQueryDirection(rawValue: 0)!
      option.onlyQueryLocal = true
      option.strictMode = false
      option.anchorMessage = anchor
      let revisions = liveRevisions[conversationId] ?? [:]
      let page: [V2NIMMessage]? = await withCheckedContinuation { continuation in
        NIMSDK.shared().v2MessageService.getMessageList(option) { messages in
          continuation.resume(returning: messages)
        } failure: { _ in continuation.resume(returning: nil) }
      }
      guard accepts(conversationId, generation: expected, token: token), !Task.isCancelled else { return }
      guard let page else { recoveryFailedConversationIds.insert(conversationId); return }
      guard !page.isEmpty else { break }
      for message in page where message.conversationId == conversationId {
        newestSeen = max(newestSeen, message.createTime)
        let id = message.messageClientId ?? message.messageServerId ?? ""
        if message.createTime > lowerBound, liveRevisions[conversationId]?[id] == revisions[id] { ingest(message) }
      }
      guard page.count == 100, let oldest = page.last,
            oldest.createTime > lowerBound else { break }
      let id = oldest.messageClientId ?? oldest.messageServerId
      guard let id, id != lastAnchorId else { break }
      lastAnchorId = id
      anchor = oldest
    }
    guard accepts(conversationId, generation: expected, token: token), !Task.isCancelled else { return }
    recoveryThrough[conversationId] = max(recoveryThrough[conversationId] ?? 0, newestSeen)
  }

  private func ingest(_ message: V2NIMMessage) {
    guard let conversationId = message.conversationId, owns(conversationId), let accountId,
          !message.isSelf, message.senderId != accountId,
          message.conversationType == .CONVERSATION_TYPE_TEAM || message.conversationType == .CONVERSATION_TYPE_SUPER_TEAM,
          let id = message.messageClientId ?? message.messageServerId else { return }
    guard Self.kind(serverExtension: message.serverExtension, accountId: accountId) != nil,
          let kind = Self.validatedKind(text: NEChatStore.map(message).text,
                                        serverExtension: message.serverExtension, accountId: accountId) else { return }
    let reference = NEMentionReference(messageId: id, serverMessageId: message.messageServerId,
                                       createTime: message.createTime, kind: kind)
    mutate { $0.record(reference, conversationId: conversationId, senderId: message.senderId ?? "", accountId: accountId) }
  }

  private func receive(_ messages: [V2NIMMessage], modified: Bool = false) {
    start()
    for message in messages {
      guard let conversationId = message.conversationId, owns(conversationId),
            message.conversationType == .CONVERSATION_TYPE_TEAM || message.conversationType == .CONVERSATION_TYPE_SUPER_TEAM,
            let id = message.messageClientId ?? message.messageServerId else { continue }
      removedConversations.remove(conversationId)
      liveRevisions[conversationId, default: [:]][id] = UUID()
      if modified, Self.validatedKind(text: NEChatStore.map(message).text,
                                      serverExtension: message.serverExtension, accountId: accountId ?? "") == nil {
        mutate { $0.forget(conversationId: conversationId, messageId: id) }
      }
      pendingMessages[conversationId, default: [:]][id] = message
      queued.insert(conversationId)
    }
    drain()
  }

  private func remove(_ reference: V2NIMMessageRefer) {
    activateAccountIfNeeded()
    guard let conversationId = reference.conversationId, owns(conversationId) else { return }
    let ids = Set([reference.messageClientId, reference.messageServerId].compactMap { $0 })
    for id in ids { liveRevisions[conversationId, default: [:]][id] = UUID() }
    mutate { $0.remove(conversationId: conversationId, messageIds: ids) }
  }

  static func validatedKind(text: String, serverExtension: String?, accountId: String) -> NEMentionKind? {
    guard !accountId.isEmpty else { return nil }
    let tokens = NEMentionDocument.parseTokens(text: text, serverExtension: serverExtension)
    if tokens.contains(where: { $0.accountId == accountId }) { return .me }
    return tokens.contains(where: { $0.accountId == NEMentionDocument.allAccountId }) ? .all : nil
  }

  public static func kind(serverExtension: String?, accountId: String) -> NEMentionKind? {
    guard !accountId.isEmpty, let data = serverExtension?.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let mentions = json["yxAitMsg"] as? [String: Any] else { return nil }
    if mentions[accountId] is [String: Any] { return .me }
    return mentions["ait_all"] is [String: Any] ? .all : nil
  }
}

extension NEMentionTracker: V2NIMMessageListener {
  nonisolated public func onReceive(_ messages: [V2NIMMessage]) {
    Task { @MainActor in receive(messages) }
  }
  nonisolated public func onReceiveMessagesModified(_ messages: [V2NIMMessage]) {
    Task { @MainActor in receive(messages, modified: true) }
  }
  nonisolated public func onMessageRevokeNotifications(_ notifications: [V2NIMMessageRevokeNotification]) {
    Task { @MainActor in for notification in notifications { if let reference = notification.messageRefer { remove(reference) } } }
  }
  nonisolated public func onMessageDeletedNotifications(_ notifications: [V2NIMMessageDeletedNotification]) {
    Task { @MainActor in for notification in notifications { remove(notification.messageRefer) } }
  }
  nonisolated public func onClearHistoryNotifications(_ notifications: [V2NIMClearHistoryNotification]) {
    Task { @MainActor in
      for notification in notifications { clear(conversationId: notification.conversationId, through: notification.deleteTime) }
    }
  }
}

extension NEMentionTracker: V2NIMLocalConversationListener {
  nonisolated public func onConversationReadTimeUpdated(_ conversationId: String, readTime: TimeInterval) {
    Task { @MainActor in clear(conversationId: conversationId, through: readTime) }
  }
  nonisolated public func onConversationDeleted(_ conversationIds: [String]) {
    Task { @MainActor in for id in conversationIds { removeConversation(id) } }
  }
}
