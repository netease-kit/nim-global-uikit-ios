import Combine
import Foundation
import NIMSDK

/// Login state: the Demo performs business login, then this Store logs into IM with the imAccid and imToken.
@MainActor
public final class NEAuthStore: NSObject, ObservableObject, NEStore {
  public enum State: Equatable {
    case loggedOut
    case loggingIn
    case loggedIn(accountId: String)
    case failed(String)
  }

  @Published public private(set) var state: State = .loggedOut

  public override init() {
    super.init()
    NIMSDK.shared().v2LoginService.add(self)
  }

  public var isLoggedIn: Bool {
    if case .loggedIn = state { return true }
    return false
  }

  public var currentAccountId: String? {
    if case .loggedIn(let accountId) = state { return accountId }
    return nil
  }

  public func login(accountId: String, token: String, offline: Bool = false, completion: ((NSError?) -> Void)? = nil) {
    state = .loggingIn
    let option: V2NIMLoginOption? = {
      guard offline else { return nil }
      let value = V2NIMLoginOption()
      value.offlineMode = true
      value.syncLevel = V2NIMDataSyncLevel(rawValue: 1) ?? V2NIMDataSyncLevel(rawValue: 0)!
      value.timeout = 60_000
      return value
    }()
    NIMSDK.shared().v2LoginService.login(accountId, token: token, option: option) { [weak self] in
      Task { @MainActor in
        NSLog("[NEAuthStore] login success account=\(accountId)")
        NEAccountContext.accountId = accountId
        self?.state = .loggedIn(accountId: accountId)
        completion?(nil)
      }
    } failure: { [weak self] error in
      let nsError = error.nserror as NSError
      Task { @MainActor in
        NSLog("[NEAuthStore] login failed: \(nsError.code) \(nsError.localizedDescription)")
        if offline, nsError.code == 191008 {
          // Offline mode allows the SDK to read local data, so treat this as a successful login.
          NEAccountContext.accountId = accountId
          self?.state = .loggedIn(accountId: accountId)
          completion?(nil)
          return
        }
        self?.state = .failed(nsError.localizedDescription)
        completion?(nsError)
      }
    }
  }

  public func logout(completion: (() -> Void)? = nil) {
    NEAccountContext.accountId = nil
    NIMSDK.shared().v2LoginService.logout { [weak self] in
      Task { @MainActor in
        self?.state = .loggedOut
        completion?()
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        self?.state = .loggedOut
        completion?()
      }
    }
  }
}

extension NEAuthStore: V2NIMLoginListener {
  public func onKickedOffline(_ detail: V2NIMKickedOfflineDetail) {
    NEAccountContext.accountId = nil
    state = .loggedOut
    NotificationCenter.default.post(name: .NELoginKicked, object: nil)
  }
}

public extension Notification.Name {
  static let NELoginKicked = Notification.Name("NELoginKicked")
}
