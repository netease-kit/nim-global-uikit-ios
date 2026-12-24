import Foundation

/// Sender runs share one identity header across message kinds, up to five minutes.
public enum NEChatGrouping {
  public static let window: TimeInterval = 300

  private static func sharesSenderRun(_ previous: NEChatMessageItem, _ current: NEChatMessageItem) -> Bool {
    guard previous.kind != .notification, previous.kind != .tip,
          current.kind != .notification, current.kind != .tip,
          !previous.isGroupCreationNotice,
          !current.isGroupCreationNotice,
          !current.startsNewSenderGroup else { return false }
    let interval = current.createTime - previous.createTime
    return !current.senderId.isEmpty && current.senderId == previous.senderId
      && current.isSelf == previous.isSelf && interval >= 0 && interval <= window
      && Calendar.current.isDate(Date(timeIntervalSince1970: previous.createTime),
                                 inSameDayAs: Date(timeIntervalSince1970: current.createTime))
  }

  public static func isGroupStart(_ messages: [NEChatMessageItem], at index: Int) -> Bool {
    guard index > 0, index < messages.count else { return true }
    return !sharesSenderRun(messages[index - 1], messages[index])
  }

  public static func isGroupEnd(_ messages: [NEChatMessageItem], at index: Int) -> Bool {
    guard index < messages.count - 1, index >= 0 else { return true }
    return !sharesSenderRun(messages[index], messages[index + 1])
  }

  public static func showsSeparator(_ messages: [NEChatMessageItem], at index: Int) -> Bool {
    index == 0 || isGroupStart(messages, at: index)
  }
}
