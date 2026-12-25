import CoreGraphics
import Foundation

/// Restores page state such as scroll positions, input drafts, expansion state, and pagination cursors.

/// Language and skin changes do not rebuild the page stack, but lists may rebuild and must restore state by stable key.
public protocol NEViewStateStore: AnyObject {
  func scrollOffset(for key: String) -> CGFloat
  func setScrollOffset(_ value: CGFloat, for key: String)

  func draft(for key: String) -> String?
  func setDraft(_ value: String?, for key: String)

  func bool(for key: String) -> Bool
  func setBool(_ value: Bool, for key: String)

  func integer(for key: String) -> Int
  func setInteger(_ value: Int, for key: String)

  func clear(for key: String)
}

public final class NEDefaultViewStateStore: NEViewStateStore {
  public static let shared = NEDefaultViewStateStore()

  private let store: NEUserDefaultsStore

  public init(store: NEUserDefaultsStore = .shared) {
    self.store = store
  }

  private func namespaced(_ key: String) -> String {
    "\(NEStorageKey.draftPrefix)\(key)"
  }

  public func scrollOffset(for key: String) -> CGFloat {
    CGFloat(store.object(forKey: namespaced(key) + ".offset") as? Double ?? 0)
  }

  public func setScrollOffset(_ value: CGFloat, for key: String) {
    store.set(Double(value), forKey: namespaced(key) + ".offset")
  }

  public func draft(for key: String) -> String? {
    store.string(forKey: namespaced(key) + ".draft")
  }

  public func setDraft(_ value: String?, for key: String) {
    store.set(value, forKey: namespaced(key) + ".draft")
  }

  public func bool(for key: String) -> Bool {
    store.bool(forKey: namespaced(key) + ".bool")
  }

  public func setBool(_ value: Bool, for key: String) {
    store.set(value, forKey: namespaced(key) + ".bool")
  }

  public func integer(for key: String) -> Int {
    store.integer(forKey: namespaced(key) + ".int")
  }

  public func setInteger(_ value: Int, for key: String) {
    store.set(value, forKey: namespaced(key) + ".int")
  }

  public func clear(for key: String) {
    let prefix = namespaced(key)
    ["offset", "draft", "bool", "int"].forEach { store.remove(forKey: "\(prefix).\($0)") }
  }
}
