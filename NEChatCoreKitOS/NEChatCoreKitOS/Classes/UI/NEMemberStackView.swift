import SwiftUI

/// Overlapping team-member avatars with a +N overflow indicator.
public struct NEMemberStackView: View {
  private let members: [NEContactItem]
  private let maxVisible: Int
  private let avatarSize: CGFloat

  @Environment(\.neSkin) private var skin

  public init(members: [NEContactItem], maxVisible: Int = 4, avatarSize: CGFloat = 28) {
    self.members = members
    self.maxVisible = maxVisible
    self.avatarSize = avatarSize
  }

  private var visible: [NEContactItem] {
    Array(members.prefix(maxVisible))
  }

  public var body: some View {
    HStack(spacing: -avatarSize * 0.3) {
      ForEach(visible) { member in
        NEAvatarView(
          url: member.avatarURL,
          name: member.name,
          accountId: member.accountId,
          size: avatarSize
        )
        .overlay(Circle().stroke(skin.colors.canvas, lineWidth: 2))
      }
      if members.count > maxVisible {
        Text("+\(members.count - maxVisible)")
          .font(Font(ne: skin.fonts.tiny))
          .foregroundColor(skin.colors.textSecondary)
          .frame(width: avatarSize, height: avatarSize)
          .background(Circle().fill(skin.colors.inputBackground))
          .overlay(Circle().stroke(skin.colors.canvas, lineWidth: 2))
      }
    }
  }
}
