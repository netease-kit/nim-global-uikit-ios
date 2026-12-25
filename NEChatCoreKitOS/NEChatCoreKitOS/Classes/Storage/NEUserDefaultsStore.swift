import Foundation

/// Lightweight local key-value storage. Business code uses semantic keys instead of scattered `UserDefaults.standard` access.
public final class NEUserDefaultsStore {
  public static let shared = NEUserDefaultsStore()

  private let defaults: UserDefaults

  public init(suiteName: String? = nil) {
    if let suiteName, let suite = UserDefaults(suiteName: suiteName) {
      defaults = suite
    } else {
      defaults = .standard
    }
  }

  public func string(forKey key: String) -> String? {
    defaults.string(forKey: key)
  }

  public func bool(forKey key: String) -> Bool {
    defaults.bool(forKey: key)
  }

  public func integer(forKey key: String) -> Int {
    defaults.integer(forKey: key)
  }

  public func object(forKey key: String) -> Any? {
    defaults.object(forKey: key)
  }

  public func set(_ value: Any?, forKey key: String) {
    if let value {
      defaults.set(value, forKey: key)
    } else {
      defaults.removeObject(forKey: key)
    }
  }

  public func remove(forKey key: String) {
    defaults.removeObject(forKey: key)
  }
}

/// Central entry point for local-storage keys to avoid scattered string literals.
public enum NEStorageKey {
  public static let skin = "ne.skin"
  public static let isDark = "ne.isDark"
  public static let language = "ne.language"
  public static let lastAccountId = "ne.lastAccountId"
  public static let draftPrefix = "ne.draft."
  public static let deviceId = "ne.deviceId"
  public static let readReceipts = "ne.settings.readReceipts"
  public static let onlineStatus = "ne.settings.onlineStatus"
  public static let autoTranslate = "ne.settings.autoTranslate"
  public static let translationTarget = "ne.settings.translationTarget"
  public static let fontScale = "ne.settings.fontScale"
  public static let autoDownload = "ne.settings.autoDownload"
  public static let notificationsEnabled = "ne.settings.notificationsEnabled"
  public static let notificationSound = "ne.settings.notificationSound"
  public static let notificationVibration = "ne.settings.notificationVibration"
  public static let notificationPreview = "ne.settings.notificationPreview"
  public static let dndEnabled = "ne.settings.dndEnabled"
}

/// Global conversation search records only a keyword whose result the user opened.
/// History is isolated by signed-in account, newest first, with a bounded MRU list.
public final class NEGlobalSearchHistoryStore {
  public static let limit = 10
  private let store: NEUserDefaultsStore

  public init(store: NEUserDefaultsStore = .shared) { self.store = store }

  private func key(for accountId: String) -> String { "ne.globalSearch.history.\(accountId)" }

  public func keywords(for accountId: String) -> [String] {
    guard !accountId.isEmpty else { return [] }
    let values = store.object(forKey: key(for: accountId)) as? [String] ?? []
    return Self.merging(nil, with: values)
  }

  @discardableResult
  public func recordSelectedKeyword(_ keyword: String, for accountId: String) -> [String] {
    guard !accountId.isEmpty else { return [] }
    let result = Self.merging(keyword, with: keywords(for: accountId))
    store.set(result, forKey: key(for: accountId))
    return result
  }

  /// Removing one visible row does not promote other keywords or affect another account.
  @discardableResult
  public func removeKeyword(_ keyword: String, for accountId: String) -> [String] {
    guard !accountId.isEmpty else { return [] }
    let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    let result = keywords(for: accountId).filter { $0 != normalized }
    store.set(result, forKey: key(for: accountId))
    return result
  }

  public static func merging(_ keyword: String?, with previous: [String]) -> [String] {
    var seen = Set<String>()
    return Array(((keyword.map { [$0] } ?? []) + previous).compactMap { value -> String? in
      let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return nil }
      return trimmed
    }.prefix(limit))
  }
}
