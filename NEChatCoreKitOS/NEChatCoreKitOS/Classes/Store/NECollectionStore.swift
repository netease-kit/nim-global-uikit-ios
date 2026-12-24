import Combine
import Foundation
import NIMSDK

public struct NECollectionItem: Identifiable, Hashable {
  public let id: String
  public let text: String
  public let createTime: TimeInterval
  public let message: NEChatMessageItem?
  public let serializedMessage: String?
  /// A saved payload opened after logout/login must not cross that session boundary.
  public let accountGeneration: UUID

  public init(id: String, text: String, createTime: TimeInterval, message: NEChatMessageItem? = nil, serializedMessage: String? = nil) {
    self.id = id
    self.text = text
    self.createTime = createTime
    self.message = message
    self.serializedMessage = serializedMessage
    accountGeneration = NEAccountContext.generation
  }

  /// Legacy text collections have no serialized SDK message, but still retain their full content.
  public var detailMessage: NEChatMessageItem? {
    guard isCurrentAccountSession else { return nil }
    if let message { return message.historyPreview() }
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return NEChatMessageItem(id: "collection." + id, text: text, isSelf: false, senderId: "",
                             createTime: createTime, isFailed: false, isSending: false)
  }

  public var isCurrentAccountSession: Bool { accountGeneration == NEAccountContext.generation }

  /// SDK serialization carries type and participants, not conversationId itself.
  /// Only use an ID the SDK actually restored for its authenticated context.
  public var originalConversation: (id: String, type: NEConversationType)? {
    guard isCurrentAccountSession, let serializedMessage,
          let raw = V2NIMMessageConverter.messageDeserialization(serializedMessage) else { return nil }
    return Self.projectOriginalConversation(message: raw, conversationId: raw.conversationId,
                                            currentAccount: NEAccountContext.accountId)
  }

  /// Validation is shared by the SDK-backed property and offline serialized payloads.
  /// This accepts a restored SDK identity; it never constructs a conversation ID.
  static func projectOriginalConversation(message: V2NIMMessage, conversationId: String?, currentAccount: String?)
    -> (id: String, type: NEConversationType)? {
    guard let currentAccount, !currentAccount.isEmpty, let conversationId,
          let sender = message.senderId, !sender.isEmpty,
          let receiver = message.receiverId, !receiver.isEmpty else { return nil }
    let components = conversationId.split(separator: "|", omittingEmptySubsequences: false)
    guard components.count == 3, components.first.map(String.init) == currentAccount,
          let target = V2NIMConversationIdUtil.conversationTargetId(conversationId), !target.isEmpty else { return nil }
    let type = V2NIMConversationIdUtil.conversationType(conversationId)
    guard type == message.conversationType else { return nil }
    switch type {
    case .CONVERSATION_TYPE_P2P:
      guard sender == currentAccount || receiver == currentAccount,
            target == (sender == currentAccount ? receiver : sender) else { return nil }
      return (conversationId, .p2p)
    case .CONVERSATION_TYPE_TEAM:
      guard target == receiver else { return nil }
      return (conversationId, .team)
    default: return nil
    }
  }

}

struct NECollectionLoadRequest: Equatable {
  let id: UUID
  let accountId: String?
  let accountGeneration: UUID
  let reset: Bool
}

@MainActor
public final class NECollectionStore: NSObject, ObservableObject, NEStore {
  @Published public private(set) var items: [NECollectionItem] = []
  @Published public private(set) var isLoading = false
  @Published public private(set) var hasMore = false
  @Published public private(set) var loadFailed = false
  private var request: NECollectionLoadRequest?
  public private(set) var loadedAccountId: String?
  public private(set) var loadedAccountGeneration: UUID?
  public var isCurrentAccountSnapshot: Bool {
    loadedAccountId == NEAccountContext.accountId && loadedAccountGeneration == NEAccountContext.generation
  }
  private var failedReset = true
  private let pageSize = 100
  private var raw: [String: V2NIMCollection] = [:]
  private var anchor: V2NIMCollection?
  private var collectionAnchorIds: Set<String> = []

  public func load() {
    if !isCurrentAccountSnapshot { resetForAccountChange() }
    hasMore = false
    anchor = nil
    collectionAnchorIds = []
    loadPage(reset: true)
  }

  public func resetForAccountChange() {
    request = nil
    loadedAccountId = NEAccountContext.accountId
    loadedAccountGeneration = NEAccountContext.generation
    items = []
    isLoading = false
    loadFailed = false
    hasMore = false
    anchor = nil
    collectionAnchorIds = []
    raw = [:]
  }

  public func loadMore() {
    guard hasMore, !isLoading, !loadFailed else { return }
    guard isCurrentAccountSnapshot else { load(); return }
    loadPage(reset: false)
  }

  public func retry() {
    guard loadFailed, !isLoading else { return }
    guard isCurrentAccountSnapshot else { load(); return }
    loadPage(reset: failedReset)
  }

  func beginLoad(reset: Bool) -> NECollectionLoadRequest {
    let value = NECollectionLoadRequest(id: UUID(), accountId: NEAccountContext.accountId,
                                        accountGeneration: NEAccountContext.generation, reset: reset)
    request = value
    loadedAccountId = value.accountId
    loadedAccountGeneration = value.accountGeneration
    isLoading = true
    loadFailed = false
    failedReset = reset
    return value
  }

  @discardableResult
  func completeLoad(_ value: NECollectionLoadRequest, items page: [NECollectionItem]?, hasMore: Bool) -> Bool {
    guard isCurrentLoad(value) else { return false }
    request = nil
    isLoading = false
    loadFailed = page == nil
    if let page {
      var seen = Set<String>()
      let merged = ((value.reset ? [] : items) + page).filter { seen.insert($0.id).inserted }
      // Keep SDK page order for equal record times so later pages extend the
      // visible tail, including when a timestamp bucket spans multiple pages.
      items = merged.enumerated().sorted {
        if $0.element.createTime != $1.element.createTime { return $0.element.createTime > $1.element.createTime }
        return $0.offset < $1.offset
      }.map(\.element)
      self.hasMore = hasMore
    }
    return true
  }

  private func isCurrentLoad(_ value: NECollectionLoadRequest) -> Bool {
    request == value && value.accountId == NEAccountContext.accountId
      && value.accountGeneration == NEAccountContext.generation
  }

  private func loadPage(reset: Bool) {
    let value = beginLoad(reset: reset)
    let option = V2NIMCollectionOption()
    option.collectionType = 0 // Use the current collection type plus the message type.
    option.limit = pageSize
    option.anchorCollection = anchor
    option.direction = .QUERY_DIRECTION_DESC
    NIMSDK.shared().v2MessageService.getCollectionList(by: option) { [weak self] collections in
      Task { @MainActor in
        self?.completeCollectionPage(value, collections: collections)
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        self?.completeLoad(value, items: nil, hasMore: false)
      }
    }
  }

  /// Only an advancing SDK anchor may replace the previous paging snapshot.
  /// Failure retains the old cursor and rows, so the same page can be retried.
  @discardableResult
  func completeCollectionPage(_ value: NECollectionLoadRequest, collections: [V2NIMCollection]) -> Bool {
    guard isCurrentLoad(value) else { return false }
    let nextAnchor = collections.last
    let nextAnchorId = nextAnchor?.collectionId?.trimmingCharacters(in: .whitespacesAndNewlines)
    if !collections.isEmpty && (nextAnchorId?.isEmpty != false
      || (!value.reset && collectionAnchorIds.contains(nextAnchorId ?? ""))) {
      completeLoad(value, items: nil, hasMore: false)
      return false
    }
    let mapped = collections.compactMap { collection -> NECollectionItem? in
      guard let id = collection.collectionId, !id.isEmpty else { return nil }
      return Self.item(id: id, data: collection.collectionData, createTime: collection.createTime)
    }
    guard completeLoad(value, items: mapped, hasMore: collections.count >= pageSize) else { return false }
    if value.reset { raw = [:]; collectionAnchorIds = [] }
    for collection in collections {
      if let id = collection.collectionId, !id.isEmpty { raw[id] = collection }
    }
    if let nextAnchorId { collectionAnchorIds.insert(nextAnchorId) }
    anchor = nextAnchor
    return true
  }

  public func remove(_ item: NECollectionItem) {
    guard let collection = raw[item.id], isCurrentAccountSnapshot, item.isCurrentAccountSession else { return }
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    NIMSDK.shared().v2MessageService.remove([collection]) { [weak self] _ in
      Task { @MainActor in
        guard let self, accountId == NEAccountContext.accountId,
              accountGeneration == NEAccountContext.generation else { return }
        self.items.removeAll { $0.id == item.id }
        self.raw[item.id] = nil
      }
    } failure: { _ in
      Task { @MainActor in
        guard accountId == NEAccountContext.accountId,
              accountGeneration == NEAccountContext.generation else { return }
        NEToast.show(NEL10n.text("common_failed"))
      }
    }
  }

  public func forward(_ item: NECollectionItem, to conversationIds: [String], comment: String = "",
                      progress: NEForwardDeliveryProgress? = nil, completion: ((Bool) -> Void)? = nil) {
    guard item.isCurrentAccountSession else { completion?(false); return }
    let progress = progress ?? NEForwardDeliveryProgress()
    let account = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    progress.run(to: conversationIds, comment: comment, bodySteps: ["collection." + item.id], sendBody: { target, _ in
      guard account == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else { return false }
      let message: V2NIMMessage
      if let serialized = item.serializedMessage, let original = V2NIMMessageConverter.messageDeserialization(serialized) {
        message = V2NIMMessageCreator.createForwardMessage(original)
        NEChatStore.clearForwardMetadata(message)
      } else {
        guard !item.text.isEmpty else { return false }
        message = V2NIMMessageCreator.createTextMessage(item.text)
      }
      return await NEChatSender.sendMessage(message, to: target)
    }, sendComment: { target, value in
      guard account == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else { return false }
      return await NEChatSender.sendTextResult(value, to: target)
    }) { success in
      guard account == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else { return }
      NEToast.show(NEL10n.text(success ? "chat_forwarded" : "chat_forward_failed"))
      completion?(success)
    }
  }

  static func item(id: String, data: String?, createTime: TimeInterval) -> NECollectionItem {
    if let data, let bytes = data.data(using: .utf8),
       let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
       let serialized = object["message"] as? String,
       let raw = V2NIMMessageConverter.messageDeserialization(serialized) {
      let message = NEChatStore.map(raw)
      return NECollectionItem(id: id, text: NEChatStore.summary(message), createTime: createTime,
                              message: message, serializedMessage: serialized)
    }
    return NECollectionItem(id: id, text: messageText(from: data), createTime: createTime)
  }

  static func messageText(from data: String?) -> String {
    guard let data, let raw = data.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
      return data ?? ""
    }
    if let text = object["text"] as? String { return text }
    // Never display a broken serialized SDK archive as user-facing JSON.
    return object["message"] == nil ? data : ""
  }
}
