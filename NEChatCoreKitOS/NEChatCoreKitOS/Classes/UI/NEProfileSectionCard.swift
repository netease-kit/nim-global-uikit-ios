import SwiftUI

/// Shared profile card insets and shape used by friend and group information.
public struct NEProfileSectionCard: ViewModifier {
  @Environment(\.neSkin) private var skin

  public init() {}

  public func body(content: Content) -> some View {
    content
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(skin.colors.surface))
  }
}
