import Foundation

/// An account-scoped, one-time request to reveal a message in its original chat.
public struct NEChatAnchorRequest: Identifiable, Equatable {
  public let id: UUID
  public let accountId: String
  public let conversationId: String
  public let messageId: String
  /// Both SDK identities are retained when a search result crosses Store
  /// instances. The client id is the UI row identity, while older messages
  /// may only be addressable by their server id.
  public let messageIds: [String]
  public let type: NEConversationType

  public init(id: UUID = UUID(), accountId: String, conversationId: String,
              messageId: String, messageIds: [String] = [], type: NEConversationType) {
    self.id = id
    self.accountId = accountId
    self.conversationId = conversationId
    self.messageId = messageId
    var ids = [messageId]
    for value in messageIds where !value.isEmpty && !ids.contains(value) { ids.append(value) }
    self.messageIds = ids
    self.type = type
  }
}
