import Foundation
import SwiftUI

/// Five languages are supported in this release. Overseas builds start in English and then use the user's selection.
public enum NEAppLanguage: String, CaseIterable, Codable, Identifiable {
  case zhHans = "zh-Hans"
  case en
  case fr
  case ja
  case ar

  public var id: String { rawValue }

  public var locale: Locale {
    Locale(identifier: rawValue)
  }

  public var layoutDirection: LayoutDirection {
    self == .ar ? .rightToLeft : .leftToRight
  }

  /// Display each language name in its own script so the Settings page remains recognizable.
  public var nativeName: String {
    switch self {
    case .zhHans: return "简体中文"
    case .en: return "English"
    case .fr: return "Français"
    case .ja: return "日本語"
    case .ar: return "العربية"
    }
  }

  public var englishName: String {
    switch self {
    case .zhHans: return "Simplified Chinese"
    case .en: return "English"
    case .fr: return "French"
    case .ja: return "Japanese"
    case .ar: return "Arabic"
    }
  }

  public static func systemDefault() -> NEAppLanguage {
    let preferred = Locale.preferredLanguages.first ?? "en"
    let lower = preferred.lowercased()
    if lower.hasPrefix("zh") { return .zhHans }
    if lower.hasPrefix("fr") { return .fr }
    if lower.hasPrefix("ja") { return .ja }
    if lower.hasPrefix("ar") { return .ar }
    return .en
  }
}
