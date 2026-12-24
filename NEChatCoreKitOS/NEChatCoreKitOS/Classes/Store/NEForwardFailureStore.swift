import Foundation
import NIMSDK

/// Keeps failed outgoing forwards until the target conversation renders them.
/// The SDK does not expose a failed local row when a forward is rejected before
/// it reaches the conversation pipeline, so the chat store needs a small
/// process-local handoff that follows the same retry path as ordinary sends.
@MainActor
public final class NEForwardFailureStore {
  public struct Entry {
    public let id: String
    public let accountId: String
    public let conversationId: String
    public let message: V2NIMMessage
    public let item: NEChatMessageItem

    public init(id: String, accountId: String, conversationId: String, message: V2NIMMessage, item: NEChatMessageItem) {
      self.id = id
      self.accountId = accountId
      self.conversationId = conversationId
      self.message = message
      self.item = item
    }
  }

  public static let shared = NEForwardFailureStore()
  private var entriesByConversation: [String: [Entry]] = [:]

  public init() {}

  @discardableResult
  public func record(message: V2NIMMessage, conversationId: String, errorCode: Int = 0) -> Entry {
    let accountId = NEAccountContext.accountId ?? ""
    let id = "local-forward-\(UUID().uuidString)"
    let mapped = NEChatStore.map(message).withLocalSendState(
      id: id,
      isSelf: true,
      senderId: "me",
      createTime: Date().timeIntervalSince1970,
      isFailed: true,
      isSending: false,
      sendErrorCode: errorCode
    )
    let entry = Entry(id: id, accountId: accountId, conversationId: conversationId, message: message, item: mapped)
    entriesByConversation[conversationId, default: []].append(entry)
    return entry
  }

  public func entries(for conversationId: String) -> [Entry] {
    let accountId = NEAccountContext.accountId ?? ""
    return (entriesByConversation[conversationId] ?? []).filter { $0.accountId == accountId }
  }

  public func remove(id: String, conversationId: String? = nil) {
    if let conversationId {
      entriesByConversation[conversationId]?.removeAll { $0.id == id }
      if entriesByConversation[conversationId]?.isEmpty == true { entriesByConversation[conversationId] = nil }
    } else {
      for key in entriesByConversation.keys {
        entriesByConversation[key]?.removeAll { $0.id == id }
        if entriesByConversation[key]?.isEmpty == true { entriesByConversation[key] = nil }
      }
    }
  }
}
