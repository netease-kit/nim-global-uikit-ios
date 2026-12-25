import Combine
import Foundation
import SwiftUI

/// Runtime language state and bundle resolution.
@MainActor
public final class NELocalizationManager: ObservableObject {
  public static let shared = NELocalizationManager()

  @Published public private(set) var language: NEAppLanguage

  private let store: NEUserDefaultsStore
  private let resourceBundle: Bundle

  public init(
    store: NEUserDefaultsStore = .shared,
    resourceBundle: Bundle = NEResourceBundle.bundle(for: NELocalizationManager.self, name: "NEChatCoreKitOS")
  ) {
    self.store = store
    self.resourceBundle = resourceBundle
    if let raw = store.string(forKey: NEStorageKey.language), let value = NEAppLanguage(rawValue: raw) {
      language = value
    } else {
      // Overseas builds always start in English.  Keep an explicit user choice
      // when one exists, but do not derive the initial UI language from the
      // host device (which is commonly configured in Chinese for development
      // and devices).
      language = .en
      store.set(NEAppLanguage.en.rawValue, forKey: NEStorageKey.language)
    }
  }

  public func setLanguage(_ newLanguage: NEAppLanguage) {
    guard newLanguage != language else { return }
    language = newLanguage
    store.set(newLanguage.rawValue, forKey: NEStorageKey.language)
  }

  /// The lproj bundle for the current language, falling back to English and then the main bundle.
  public var bundle: Bundle {
    if let path = resourceBundle.path(forResource: language.rawValue, ofType: "lproj"),
       let bundle = Bundle(path: path) {
      return bundle
    }
    if let path = resourceBundle.path(forResource: NEAppLanguage.en.rawValue, ofType: "lproj"),
       let bundle = Bundle(path: path) {
      return bundle
    }
    // Fallback for direct source integration without a resource bundle.
    if let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
       let bundle = Bundle(path: path) {
      return bundle
    }
    if let path = Bundle.main.path(forResource: NEAppLanguage.en.rawValue, ofType: "lproj"),
       let bundle = Bundle(path: path) {
      return bundle
    }
    return resourceBundle
  }

  public func string(_ key: String, table: String = "Localizable") -> String {
    let value = bundle.localizedString(forKey: key, value: nil, table: table)
    if value != key { return value }
    // Fall back to English so missing translations do not expose raw keys.
    if let path = resourceBundle.path(forResource: NEAppLanguage.en.rawValue, ofType: "lproj"),
       let enBundle = Bundle(path: path) {
      return enBundle.localizedString(forKey: key, value: key, table: table)
    }
    return key
  }
}

/// Business code obtains localized copy through this manager.
public enum NEL10n {
  @MainActor
  public static func text(_ key: String, table: String = "Localizable") -> String {
    NELocalizationManager.shared.string(key, table: table)
  }

  @MainActor
  public static func format(_ key: String, _ args: CVarArg..., table: String = "Localizable") -> String {
    let template = NELocalizationManager.shared.string(key, table: table)
    return String(format: template, locale: NELocalizationManager.shared.language.locale, arguments: args)
  }

  /// stringsdict pluralization: templates use %d and the system selects the language-specific form.
  @MainActor
  public static func plural(_ key: String, count: Int, table: String = "Localizable") -> String {
    let template = NELocalizationManager.shared.string(key, table: table)
    return String(format: template, locale: NELocalizationManager.shared.language.locale, count)
  }
}
