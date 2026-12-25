import Foundation

public enum NEMessageSelectionAction {
  case forward, mergeForward, delete
}

/// Message-type and count rules shared by the multi-select actions. The view retains selection
/// until the user cancels it or forwarding has actually succeeded.
public enum NEMessageSelectionPolicy {
  public static func limit(for action: NEMessageSelectionAction) -> Int {
    switch action {
    case .forward: return 10
    case .mergeForward: return 100
    case .delete: return 50
    }
  }

  public static func canSelect(_ message: NEChatMessageItem) -> Bool {
    message.kind != .notification && message.kind != .tip
  }

  public static func eligibleMessages(in messages: [NEChatMessageItem], for action: NEMessageSelectionAction) -> [NEChatMessageItem] {
    messages.filter { message in
      guard canSelect(message) else { return false }
      if case .delete = action { return true }
      guard message.sendState == .sent else { return false }
      if case .forward = action { return message.kind != .audio && message.kind != .call }
      return true
    }
  }
}
