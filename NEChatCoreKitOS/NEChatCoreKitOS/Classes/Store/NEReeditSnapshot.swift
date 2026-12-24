import Foundation

/// Account and conversation scoped by the owning Store's persistence key; expires with reedit.
struct NEReeditSnapshot: Codable {
  let id: String
  let senderId: String
  let createTime: TimeInterval
  let document: NEMentionDocument
  let expiresAt: TimeInterval
  let originalMessage: String?
  let replySenderId: String
  let replyMessageId: String
  let replyText: String

  init?(message: NEChatMessageItem, now: TimeInterval) {
    guard message.isSelf, let document = message.reeditDocument,
          let expiresAt = message.reeditExpiresAt, expiresAt > now else { return nil }
    id = message.id
    senderId = message.senderId
    createTime = message.createTime
    self.document = document
    self.expiresAt = expiresAt
    originalMessage = message.reeditOriginalMessage
    replySenderId = message.replySenderId
    replyMessageId = message.replyMessageId
    replyText = message.replyText
  }

  @MainActor var message: NEChatMessageItem {
    NEChatMessageItem(id: id, text: NEL10n.text("msg_revoked_self"), isSelf: true, senderId: senderId,
      createTime: createTime, isFailed: false, isSending: false, kind: .tip,
      replySenderId: replySenderId, replyMessageId: replyMessageId, replyText: replyText,
      reeditDocument: document, reeditExpiresAt: expiresAt, reeditOriginalMessage: originalMessage)
  }
}
