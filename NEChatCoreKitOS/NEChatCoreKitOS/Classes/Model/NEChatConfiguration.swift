import Combine
import Foundation

/// Runtime configuration shared by the chat page and its message projection.
/// Defaults follow the current UIKit contract; durations are expressed in minutes.
@MainActor
public final class NEChatConfiguration: ObservableObject {
  public static let shared = NEChatConfiguration()
  /// Acknowledged invalid groups remove their stale conversation.
  @Published public var enableDismissTeamDeleteConversation = true
  @Published public var showP2PMessageStatus = true
  @Published public var showTeamMessageStatus = true
  @Published public var maxReadingNum = 200
  @Published public var revokeTimeGap = 10_080 {
    didSet { let value = min(10_080, max(2, revokeTimeGap)); if value != revokeTimeGap { revokeTimeGap = value } }
  }
  @Published public var revokeEditTimeGap = 2 {
    didSet { let value = min(10_080, max(0, revokeEditTimeGap)); if value != revokeEditTimeGap { revokeEditTimeGap = value } }
  }

  public init() {}
}

/// The SDK's per-message flag applies to group receipts only.
public enum NEMessageReceiptPolicy {
  public static func shouldDisplay(_ message: NEChatMessageItem, isGroup: Bool,
                                   globalEnabled: Bool, isSelecting: Bool,
                                   showP2P: Bool, showTeam: Bool,
                                   recipientTotal: Int, teamMemberCount: Int,
                                   maximumTeamSize: Int) -> Bool {
    guard message.isSelf, globalEnabled, !isSelecting, message.sendState == .sent,
          message.kind != .call, message.kind != .notification, message.kind != .tip else { return false }
    guard isGroup else { return showP2P }
    guard showTeam, message.readReceiptEnabled == true else { return false }
    // Receipt totals exclude the sender; the threshold counts all group members.
    let recipients = max(0, recipientTotal)
    let total = recipients > 0 ? recipients + 1 : max(0, teamMemberCount)
    return total <= max(0, maximumTeamSize)
  }
}
