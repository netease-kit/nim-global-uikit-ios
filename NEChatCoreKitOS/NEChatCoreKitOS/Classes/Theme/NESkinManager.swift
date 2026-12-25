import Combine
import UIKit

/// Single source of truth for skin and light/dark mode.

/// The selected skin owns both the palette and the light/dark presentation.
@MainActor
public final class NESkinManager: ObservableObject {
  public static let shared = NESkinManager()

  @Published public private(set) var skin: NESkin
  @Published public private(set) var isDark: Bool

  private let store: NEUserDefaultsStore
  private var lastLightSkin: NESkin

  public init(store: NEUserDefaultsStore = .shared) {
    self.store = store
    let storedSkin = store.string(forKey: NEStorageKey.skin)
    if let raw = storedSkin, let value = NESkin(rawValue: raw), value != .dark {
      skin = value
      lastLightSkin = value
    } else {
      skin = .default
      lastLightSkin = .default
      if storedSkin == "ocean" {
        // Retired skin selections migrate to the default palette.
        store.set(NESkin.default.rawValue, forKey: NEStorageKey.skin)
      }
    }
    // Migrate the previous independent dark-mode flag to the dark skin.
    if storedSkin == NESkin.dark.rawValue || store.bool(forKey: NEStorageKey.isDark) {
      skin = .dark
      isDark = true
      store.set(NESkin.dark.rawValue, forKey: NEStorageKey.skin)
    } else {
      isDark = false
      store.set(false, forKey: NEStorageKey.isDark)
    }
  }

  public var current: NESkinToken { skin.token }

  public var canSelectSkin: Bool { true }

  public func select(_ newSkin: NESkin) {
    guard newSkin != skin else { return }
    skin = newSkin
    isDark = newSkin == .dark
    if !isDark { lastLightSkin = newSkin }
    store.set(newSkin.rawValue, forKey: NEStorageKey.skin)
    store.set(isDark, forKey: NEStorageKey.isDark)
  }

  public func setDark(_ dark: Bool) {
    if dark {
      select(.dark)
    } else if skin == .dark {
      select(lastLightSkin)
    }
  }

  public func toggleDark() {
    setDark(!isDark)
  }
}
