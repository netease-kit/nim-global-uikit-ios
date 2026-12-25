import SwiftUI

private struct NESkinTokenKey: EnvironmentKey {
  static let defaultValue: NESkinToken = NESkin.defaultToken
}

public extension EnvironmentValues {
  var neSkin: NESkinToken {
    get { self[NESkinTokenKey.self] }
    set { self[NESkinTokenKey.self] = newValue }
  }
}

/// Observes skin and language changes so the root and login views can reload live.
private struct NEThemeModifier: ViewModifier {
  @ObservedObject var manager: NESkinManager

  func body(content: Content) -> some View {
    content
      .environment(\.neSkin, manager.current)
      .environmentObject(manager)
      .preferredColorScheme(manager.isDark ? .dark : .light)
  }
}

private struct NELocalizationModifier: ViewModifier {
  @ObservedObject var manager: NELocalizationManager

  func body(content: Content) -> some View {
    content
      .environmentObject(manager)
      .environment(\.locale, manager.language.locale)
      .environment(\.layoutDirection, manager.language.layoutDirection)
  }
}

public extension View {
  func neInjectTheme(_ manager: NESkinManager = .shared) -> some View {
    modifier(NEThemeModifier(manager: manager))
  }

  func neInjectLocalization(_ manager: NELocalizationManager = .shared) -> some View {
    modifier(NELocalizationModifier(manager: manager))
  }
}
