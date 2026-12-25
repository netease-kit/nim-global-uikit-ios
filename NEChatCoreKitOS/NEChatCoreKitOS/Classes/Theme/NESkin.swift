import UIKit

/// The available appearance skins, including the shared dark palette.
public enum NESkin: String, CaseIterable, Codable {
  case `default`
  case warmSand
  case dark

  public var displayNameKey: String {
    switch self {
    case .default: return "skin_default"
    case .warmSand: return "skin_warm_sand"
    case .dark: return "dark_mode"
    }
  }

  public var token: NESkinToken {
    switch self {
    case .default: return NESkin.defaultToken
    case .warmSand: return NESkin.warmSandToken
    case .dark: return NEDarkSkin.token
    }
  }

  public static let allCasesSorted: [NESkin] = [.default, .warmSand, .dark]
}

// MARK: - Default (cool white with light-green bubbles)


extension NESkin {
  static let defaultToken = NESkinToken(
    name: "default",
    isDark: false,
    colors: NESkinToken.Colors(
      canvas: UIColor(neHex: 0xFFFFFF),
      surface: UIColor(neHex: 0xFFFFFF),
      surfaceAlt: UIColor(neHex: 0xF0F2F5),
      surfaceElevated: UIColor(neHex: 0xFFFFFF),
      separator: UIColor(neHex: 0xE5E5EA),
      separatorBand: UIColor(neHex: 0xF7F7FA),
      textTitle: UIColor(neHex: 0x333333),
      textPrimary: UIColor(neHex: 0x111111),
      textSecondary: UIColor(neHex: 0x999999),
      textPlaceholder: UIColor(neHex: 0x999999),
      textInverse: UIColor(neHex: 0xFFFFFF),
      accent: UIColor(neHex: 0x0078FF),
      onAccent: UIColor(neHex: 0xFFFFFF),
      accentPressed: UIColor(neHex: 0x0066DB),
      danger: UIColor(neHex: 0xF24957),
      onDanger: UIColor(neHex: 0xFFFFFF),
      dangerInk: UIColor(neHex: 0xC9303F),
      success: UIColor(neHex: 0x1B7A5A),
      warning: UIColor(neHex: 0xD97706),
      warningInk: UIColor(neHex: 0xB45309),
      online: UIColor(neHex: 0x1B7A5A),
      unread: UIColor(neHex: 0xF24957),
      onlineDot: UIColor(neHex: 0x34C759),
      onlineDotBorder: UIColor(neHex: 0xFFFFFF),
      bubbleIn: UIColor(neHex: 0xF0F2F5),
      bubbleInText: UIColor(neHex: 0x111111),
      bubbleOut: UIColor(neHex: 0x0078FF),
      bubbleOutText: UIColor(neHex: 0xFFFFFF),
      bubbleOutMeta: UIColor(neHex: 0xFFFFFF, alpha: 0.60),
      bubbleQuote: UIColor(neHex: 0x111111, alpha: 0.18),
      inputBackground: UIColor(neHex: 0xEDF0F6),
      navBackground: UIColor(neHex: 0xFFFFFF),
      tabBackground: UIColor(neHex: 0xFFFFFF),
      tabSelectedBackground: UIColor(neHex: 0xEEF0F6),
      skeleton: UIColor(neHex: 0xEEEEEE),
      shadow: UIColor(neHex: 0x000000, alpha: 0.08),
      scrim: UIColor(neHex: 0x000000, alpha: 0.4),
      ripple: UIColor(neHex: 0x000000, alpha: 0.06),
      switchKnob: UIColor(neHex: 0xFFFFFF),
      mentionBackground: UIColor(neHex: 0xF24957, alpha: 0.10)
    )
  )
}

// MARK: - Warm Sand (warm ivory with apricot bubbles)


extension NESkin {
  static let warmSandToken = NESkinToken(
    name: "warmSand",
    isDark: false,
    colors: NESkinToken.Colors(
      canvas: UIColor(neHex: 0xFAF6F0),
      surface: UIColor(neHex: 0xFFFFFF),
      surfaceAlt: UIColor(neHex: 0xEFE7DA),
      surfaceElevated: UIColor(neHex: 0xFFFFFF),
      separator: UIColor(neHex: 0xDDD1BF),
      separatorBand: UIColor(neHex: 0xEFE7DA),
      textTitle: UIColor(neHex: 0x3D3229),
      textPrimary: UIColor(neHex: 0x2A211A),
      textSecondary: UIColor(neHex: 0x7D6B59),
      textPlaceholder: UIColor(neHex: 0x6B5B4C),
      textInverse: UIColor(neHex: 0xFFFFFF),
      accent: UIColor(neHex: 0x2A211A),
      onAccent: UIColor(neHex: 0xFFFFFF),
      accentPressed: UIColor(neHex: 0x4A3E33),
      danger: UIColor(neHex: 0xD23840),
      onDanger: UIColor(neHex: 0xFFFFFF),
      dangerInk: UIColor(neHex: 0xA82F35),
      success: UIColor(neHex: 0x1B7A5A),
      warning: UIColor(neHex: 0xC2740A),
      warningInk: UIColor(neHex: 0xA65F08),
      online: UIColor(neHex: 0x1B7A5A),
      unread: UIColor(neHex: 0xD23840),
      onlineDot: UIColor(neHex: 0x34C759),
      onlineDotBorder: UIColor(neHex: 0xFFFFFF),
      bubbleIn: UIColor(neHex: 0xEFE7DA),
      bubbleInText: UIColor(neHex: 0x2A211A),
      bubbleOut: UIColor(neHex: 0xF0DCC4),
      bubbleOutText: UIColor(neHex: 0x2A211A),
      bubbleOutMeta: UIColor(neHex: 0x2A211A, alpha: 0.65),
      bubbleQuote: UIColor(neHex: 0x2A211A, alpha: 0.18),
      inputBackground: UIColor(neHex: 0xEFE7DA),
      navBackground: UIColor(neHex: 0xFAF6F0),
      tabBackground: UIColor(neHex: 0xFAF6F0),
      tabSelectedBackground: UIColor(neHex: 0xE8DDCC),
      skeleton: UIColor(neHex: 0xEFE7DA),
      shadow: UIColor(neHex: 0x3C2D1E, alpha: 0.10),
      scrim: UIColor(neHex: 0x3C2D1E, alpha: 0.4),
      ripple: UIColor(neHex: 0x3C2D1E, alpha: 0.07),
      switchKnob: UIColor(neHex: 0xFFFFFF),
      mentionBackground: UIColor(neHex: 0xD23840, alpha: 0.10)
    )
  )
}

// MARK: - Dark (shared by both skins)


public enum NEDarkSkin {
  public static let token = NESkinToken(
    name: "dark",
    isDark: true,
    colors: NESkinToken.Colors(
      canvas: UIColor(neHex: 0x0B141A),
      surface: UIColor(neHex: 0x202C33),
      surfaceAlt: UIColor(neHex: 0x2A3942),
      surfaceElevated: UIColor(neHex: 0x233138),
      separator: UIColor(neHex: 0x35454F),
      separatorBand: UIColor(neHex: 0x05080A),
      textTitle: UIColor(neHex: 0xE9EDEF),
      textPrimary: UIColor(neHex: 0xE9EDEF),
      textSecondary: UIColor(neHex: 0x8696A0),
      textPlaceholder: UIColor(neHex: 0xA3B0BA),
      textInverse: UIColor(neHex: 0x0B141A),
      accent: UIColor(neHex: 0x0A84FF),
      onAccent: UIColor(neHex: 0x0B141A),
      accentPressed: UIColor(neHex: 0xC3CCD0),
      danger: UIColor(neHex: 0xFF6B78),
      onDanger: UIColor(neHex: 0x0B141A),
      dangerInk: UIColor(neHex: 0xFF6B78),
      success: UIColor(neHex: 0x4ADE80),
      warning: UIColor(neHex: 0xFBBF24),
      warningInk: UIColor(neHex: 0xFBBF24),
      online: UIColor(neHex: 0x4ADE80),
      unread: UIColor(neHex: 0xFF6B78),
      onlineDot: UIColor(neHex: 0x4ADE80),
      onlineDotBorder: UIColor(neHex: 0x0B141A),
      bubbleIn: UIColor(neHex: 0x2A3942),
      bubbleInText: UIColor(neHex: 0xE9EDEF),
      bubbleOut: UIColor(neHex: 0x0A84FF),
      bubbleOutText: UIColor(neHex: 0xFFFFFF),
      bubbleOutMeta: UIColor(neHex: 0xE9EDEF, alpha: 0.60),
      bubbleQuote: UIColor(neHex: 0xE9EDEF, alpha: 0.22),
      inputBackground: UIColor(neHex: 0x2A3942),
      navBackground: UIColor(neHex: 0x0B141A),
      tabBackground: UIColor(neHex: 0x0B141A),
      tabSelectedBackground: UIColor(neHex: 0x2A3942),
      skeleton: UIColor(neHex: 0x233138),
      shadow: UIColor(neHex: 0x000000, alpha: 0.45),
      scrim: UIColor(neHex: 0x000000, alpha: 0.5),
      ripple: UIColor(neHex: 0xFFFFFF, alpha: 0.10),
      switchKnob: UIColor(neHex: 0xE9EDEF),
      mentionBackground: UIColor(neHex: 0xFF6B78, alpha: 0.16)
    )
  )
}
