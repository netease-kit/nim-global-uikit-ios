import SwiftUI

/// Shared empty, error, and permission state: illustration, title, message, and primary action.
public struct NEEmptyStateView: View {
  public let icon: String
  public let assetIcon: String?
  public let title: String
  public let message: String
  public let actionTitle: String?
  public let action: (() -> Void)?

  @Environment(\.neSkin) private var skin

  public init(
    icon: String = "tray",
    title: String,
    message: String,
    actionTitle: String? = nil,
    action: (() -> Void)? = nil
  ) {
    self.icon = icon
    self.assetIcon = nil
    self.title = title
    self.message = message
    self.actionTitle = actionTitle
    self.action = action
  }

  /// Uses an icon asset exported from the design.
  public init(
    assetIcon: String,
    title: String,
    message: String,
    actionTitle: String? = nil,
    action: (() -> Void)? = nil
  ) {
    self.icon = "tray"
    self.assetIcon = assetIcon
    self.title = title
    self.message = message
    self.actionTitle = actionTitle
    self.action = action
  }

  public var body: some View {
    VStack(spacing: skin.spacing.m) {
      if let assetIcon {
        NEIconView(NESkinToken.NEIcon(asset: assetIcon), size: 44, color: skin.colors.textPlaceholder)
      } else {
        Image(systemName: icon)
          .font(.system(size: 44, weight: .regular))
          .foregroundColor(skin.colors.textPlaceholder)
      }
      Text(title)
        .font(Font(ne: skin.fonts.headline))
        .foregroundColor(skin.colors.textPrimary)
        .multilineTextAlignment(.center)
      Text(message)
        .font(Font(ne: skin.fonts.caption))
        .foregroundColor(skin.colors.textSecondary)
        .multilineTextAlignment(.center)
      if let actionTitle, let action {
        Button(action: action) {
          Text(actionTitle)
            .font(Font(ne: skin.fonts.headline))
            .foregroundColor(skin.colors.onAccent)
            .padding(.horizontal, skin.spacing.xl)
            .frame(height: 44)
            .background(Capsule().fill(skin.colors.accent))
        }
        .padding(.top, skin.spacing.s)
      }
    }
    .padding(skin.spacing.xl)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(skin.colors.canvas)
  }
}
