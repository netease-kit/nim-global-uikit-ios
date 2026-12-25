import SwiftUI

/// Avatar rules: without an image, show the last two characters of the nickname (or account) and a stable account color; place presence at trailing.
public struct NEAvatarView: View {
  public enum Kind {
    case person
    case team
  }

  public enum OnlineIndicatorStyle: Equatable {
    case standard
    case profile
    case chatHeader
  }

  private static let profileOnlineIndicatorInset: CGFloat = 6

  public let url: URL?
  public let name: String
  public let accountId: String
  public let kind: Kind
  public let size: CGFloat
  public let isOnline: Bool?
  public let showOnlineDot: Bool
  public let onlineIndicatorStyle: OnlineIndicatorStyle

  @Environment(\.neSkin) private var skin
  @Environment(\.layoutDirection) private var direction

  public init(
    url: URL? = nil,
    name: String,
    accountId: String,
    kind: Kind = .person,
    size: CGFloat? = nil,
    isOnline: Bool? = nil,
    showOnlineDot: Bool = false,
    onlineIndicatorStyle: OnlineIndicatorStyle = .standard
  ) {
    self.url = url
    self.name = name
    self.accountId = accountId
    self.kind = kind
    self.size = size ?? 40
    self.isOnline = isOnline
    self.showOnlineDot = showOnlineDot
    self.onlineIndicatorStyle = onlineIndicatorStyle
  }

  public var body: some View {
    ZStack(alignment: .bottomTrailing) {
      avatarContent
        .frame(width: size, height: size)
        .clipShape(Circle())

      if showOnlineDot, let isOnline {
        indicator(isOnline: isOnline)
      }
    }
    .frame(width: size, height: size)
  }

  @ViewBuilder
  private func indicator(isOnline: Bool) -> some View {
    if onlineIndicatorStyle == .standard {
      // Preserve the existing list/avatar presentation for all default callers.
      Circle()
        .fill(isOnline ? skin.colors.onlineDot : skin.colors.textPlaceholder)
        .overlay(Circle().stroke(skin.colors.onlineDotBorder, lineWidth: skin.size.onlineDotBorder))
        .frame(width: skin.size.onlineDot, height: skin.size.onlineDot)
        .offset(x: direction == .rightToLeft ? -size * 0.04 : size * 0.04, y: size * 0.04)
    } else if isOnline {
      let diameter = onlineIndicatorStyle == .profile ? skin.profileOnlineDotSize : skin.chatHeaderOnlineDotSize
      let border = onlineIndicatorStyle == .profile ? skin.profileOnlineDotBorder : skin.chatHeaderOnlineDotBorder
      let inset = onlineIndicatorStyle == .profile ? Self.profileOnlineIndicatorInset : 0
      Circle()
        .fill(skin.profileOnlineFill)
        .overlay(Circle().strokeBorder(skin.colors.onlineDotBorder, lineWidth: border))
        .frame(width: diameter, height: diameter)
        .offset(x: -inset, y: -inset)
    }
  }

  @ViewBuilder
  private var avatarContent: some View {
    if let url {
      NERemoteImage(url: url, cacheScope: .avatar) { placeholder }
    } else {
      placeholder
    }
  }

  private var placeholder: some View {
    ZStack {
      backgroundColor
      Text(NEAvatarRules.text(name: name, accountId: accountId))
        .font(.system(size: size * 0.4, weight: .semibold))
        .foregroundColor(.white)
    }
  }

  private var backgroundColor: Color {
    Color(uiColor: NEAvatarRules.backgroundColor(accountId: accountId))
  }
}
