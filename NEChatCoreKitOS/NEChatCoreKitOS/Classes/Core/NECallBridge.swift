import Foundation

/// The shell injects the call implementation so UI modules do not depend on the RTC SDK.
public enum NECallBridge {
  public static var handler: ((_ accountId: String, _ name: String, _ avatar: String?, _ video: Bool) -> Void)?

  public static func call(accountId: String, name: String, avatar: String?, video: Bool) {
    handler?(accountId, name, avatar, video)
  }
}
