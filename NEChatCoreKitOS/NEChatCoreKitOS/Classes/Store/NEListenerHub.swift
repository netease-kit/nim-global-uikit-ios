import Foundation
import NIMSDK

/// Central registration point for NIM listeners; each listener is registered once to avoid duplicate page registrations.

/// CoreKit is the only layer allowed to import NIMSDK.
@MainActor
public final class NEListenerHub {
  public static let shared = NEListenerHub()

  public init() {}

  public func addLoginListener(_ listener: V2NIMLoginListener) {
    NIMSDK.shared().v2LoginService.add(listener)
  }

  public func removeLoginListener(_ listener: V2NIMLoginListener) {
    NIMSDK.shared().v2LoginService.remove(listener)
  }

  public func addNotificationListener(_ listener: V2NIMNotificationListener) {
    NIMSDK.shared().v2NotificationService.addNoticationListener(listener)
  }

  public func removeNotificationListener(_ listener: V2NIMNotificationListener) {
    NIMSDK.shared().v2NotificationService.remove(listener)
  }

  public func addMessageListener(_ listener: V2NIMMessageListener) {
    NIMSDK.shared().v2MessageService.add(listener)
  }

  public func removeMessageListener(_ listener: V2NIMMessageListener) {
    NIMSDK.shared().v2MessageService.remove(listener)
  }

  public func addConversationListener(_ listener: V2NIMConversationListener) {
    NIMSDK.shared().v2ConversationService.add(listener)
  }

  public func removeConversationListener(_ listener: V2NIMConversationListener) {
    NIMSDK.shared().v2ConversationService.remove(listener)
  }

  public func addLocalConversationListener(_ listener: V2NIMLocalConversationListener) {
    NIMSDK.shared().v2LocalConversationService.add(listener)
  }

  public func removeLocalConversationListener(_ listener: V2NIMLocalConversationListener) {
    NIMSDK.shared().v2LocalConversationService.remove(listener)
  }

  public func addTeamListener(_ listener: V2NIMTeamListener) {
    NIMSDK.shared().v2TeamService.add(listener)
  }

  public func removeTeamListener(_ listener: V2NIMTeamListener) {
    NIMSDK.shared().v2TeamService.remove(listener)
  }

  public func addFriendListener(_ listener: V2NIMFriendListener) {
    NIMSDK.shared().v2FriendService.add(listener)
  }

  public func removeFriendListener(_ listener: V2NIMFriendListener) {
    NIMSDK.shared().v2FriendService.remove(listener)
  }

  public func addUserListener(_ listener: V2NIMUserListener) {
    NIMSDK.shared().v2UserService.add(listener)
  }

  public func removeUserListener(_ listener: V2NIMUserListener) {
    NIMSDK.shared().v2UserService.remove(listener)
  }

  public func addSettingListener(_ listener: V2NIMSettingListener) {
    NIMSDK.shared().v2SettingService.add(listener)
  }

  public func removeSettingListener(_ listener: V2NIMSettingListener) {
    NIMSDK.shared().v2SettingService.remove(listener)
  }

  public func addSubscribeListener(_ listener: V2NIMSubscribeListener) {
    NIMSDK.shared().v2SubscriptionService.add(listener)
  }

  public func removeSubscribeListener(_ listener: V2NIMSubscribeListener) {
    NIMSDK.shared().v2SubscriptionService.remove(listener)
  }
}
