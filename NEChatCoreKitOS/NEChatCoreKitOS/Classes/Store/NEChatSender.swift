import Foundation
import NIMSDK

/// Lightweight sending entry point without chat-page context, such as forwarding translated text.
@MainActor
public enum NEChatSender {
  static func sendParams(conversationId: String) -> V2NIMSendMessageParams {
    let config = V2NIMMessageConfig()
    config.readReceiptEnabled = NESettingsStore.shared.readReceiptsEnabled
    config.lastMessageUpdateEnabled = true
    config.historyEnabled = true
    config.roamingEnabled = true
    config.onlineSyncEnabled = true
    config.offlineEnabled = true
    config.unreadEnabled = true
    let params = V2NIMSendMessageParams()
    params.messageConfig = config
    // The SDK defaults enable ordinary push/nickname delivery without force-push.
    // The notification route names the sender for P2P and the target for teams.
    let push = V2NIMMessagePushConfig()
    var payload: [String: String]?
    if let target = V2NIMConversationIdUtil.conversationTargetId(conversationId)?
      .trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty {
      switch V2NIMConversationIdUtil.conversationType(conversationId) {
      case .CONVERSATION_TYPE_P2P:
        if let sender = NEAccountContext.accountId?.trimmingCharacters(in: .whitespacesAndNewlines), !sender.isEmpty {
          payload = ["sessionId": sender, "sessionType": "p2p"]
        }
      case .CONVERSATION_TYPE_TEAM:
        payload = ["sessionId": target, "sessionType": "team"]
      default:
        break
      }
    }
    if let payload, let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) {
      push.pushPayload = String(data: data, encoding: .utf8)
    }
    params.pushConfig = push
    return params
  }
  public static func sendText(_ text: String, to conversationId: String,
                              recordFailure: Bool = false,
                              completion: ((Bool) -> Void)? = nil) {
    let message = V2NIMMessageCreator.createTextMessage(text)
    NIMSDK.shared().v2MessageService.send(message, conversationId: conversationId, params: sendParams(conversationId: conversationId)) { _ in
      Task { @MainActor in completion?(true) }
    } failure: { error in
      Task { @MainActor in
        if recordFailure {
          NEForwardFailureStore.shared.record(message: message, conversationId: conversationId,
                                              errorCode: Int(error.code))
        }
        completion?(false)
      }
    } progress: { _ in }
  }

  public static func forwardText(_ text: String, to targets: [String], comment: String = "",
                                 progress: NEForwardDeliveryProgress? = nil, completion: ((Bool) -> Void)? = nil) {
    let progress = progress ?? NEForwardDeliveryProgress()
    let account = NEAccountContext.accountId
    progress.run(to: targets, comment: comment, bodySteps: ["text"], sendBody: { target, _ in
      await sendTextResult(text, to: target)
    }, sendComment: { target, value in
      await sendTextResult(value, to: target)
    }) { success in
      if account == NEAccountContext.accountId { NEToast.show(NEL10n.text(success ? "chat_forwarded" : "chat_forward_failed")) }
      completion?(success)
    }
  }

  static func sendTextResult(_ text: String, to target: String) async -> Bool {
    await withCheckedContinuation { continuation in
      sendText(text, to: target, recordFailure: true) { continuation.resume(returning: $0) }
    }
  }

  static func sendMessage(_ message: V2NIMMessage, to target: String) async -> Bool {
    await withCheckedContinuation { continuation in
      NIMSDK.shared().v2MessageService.send(message, conversationId: target, params: sendParams(conversationId: target)) { _ in
        continuation.resume(returning: true)
      } failure: { error in
        Task { @MainActor in
          NEForwardFailureStore.shared.record(message: message, conversationId: target,
                                              errorCode: Int(error.code))
          continuation.resume(returning: false)
        }
      } progress: { _ in }
    }
  }
}
