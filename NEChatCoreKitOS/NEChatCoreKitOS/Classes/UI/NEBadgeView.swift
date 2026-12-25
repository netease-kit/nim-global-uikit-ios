import SwiftUI

/// Unread badge: values of 100 or more display as 99+; dot-only badges are supported.
public struct NEBadgeView: View {
  public let count: Int
  public let showsDot: Bool

  @Environment(\.neSkin) private var skin

  public init(count: Int, showsDot: Bool = false) {
    self.count = count
    self.showsDot = showsDot
  }

  public var body: some View {
    Group {
      if showsDot {
        Circle()
          .fill(skin.colors.unread)
          .frame(width: skin.unreadDotSize, height: skin.unreadDotSize)
      } else if count > 0 {
        Text(count > 99 ? "99+" : "\(count)")
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(.white)
          .padding(.horizontal, 5)
          .frame(minWidth: 18, minHeight: 18)
          .background(Capsule().fill(skin.colors.unread))
      }
    }
  }
}
