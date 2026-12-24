import Foundation

/// Lightweight context for the current account, used by pure data mapping.
public enum NEAccountContext {
  /// Changes on every account transition, including logout and a later login
  /// to the same ID. Async work must not cross that session boundary.
  public private(set) static var generation = UUID()
  public static var accountId: String? {
    didSet {
      if oldValue != accountId {
        generation = UUID()
        NEImageLoader.shared.clearCache()
      }
    }
  }
}
