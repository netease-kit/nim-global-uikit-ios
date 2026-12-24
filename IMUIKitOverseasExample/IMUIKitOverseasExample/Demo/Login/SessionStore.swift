import Foundation
import NEChatCoreKitOS
/// Persists the login state in Keychain, including the IM token, access token, and account ID.
enum SessionStore {
  static var accountId: String? {
    NEKeychainStore.shared.string(for: NEKeychainKey.accountId)
  }

  static var imToken: String? {
    NEKeychainStore.shared.string(for: NEKeychainKey.imToken)
  }

  static var accessToken: String? {
    NEKeychainStore.shared.string(for: NEKeychainKey.accessToken)
  }

  static func save(_ user: YXUserInfo) {
    save(
      accountId: user.accountId ?? user.imAccid,
      imToken: user.imToken,
      accessToken: user.accessToken
    )
  }

  static func save(accountId: String, imToken: String, accessToken: String?) {
    NEKeychainStore.shared.set(accountId, for: NEKeychainKey.accountId)
    NEKeychainStore.shared.set(imToken, for: NEKeychainKey.imToken)
    NEKeychainStore.shared.set(accessToken, for: NEKeychainKey.accessToken)
  }

  static func clear() {
    NEKeychainStore.shared.remove(NEKeychainKey.accountId)
    NEKeychainStore.shared.remove(NEKeychainKey.imToken)
    NEKeychainStore.shared.remove(NEKeychainKey.accessToken)
  }
}
