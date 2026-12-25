import SwiftUI

/// Shared list row with leading slot, title/subtitle, trailing slot, and optional chevron.

/// Row height is a minimum; Dynamic Type wrapping is not clipped.
public struct NEListRow<Leading: View, Trailing: View>: View {
  private let title: String
  private let subtitle: String?
  private let leading: Leading
  private let trailing: Trailing
  private let showsChevron: Bool
  private let minHeight: CGFloat
  private let action: (() -> Void)?
  private let background: Color?

  @Environment(\.neSkin) private var skin
  @Environment(\.layoutDirection) private var direction

  public init(
    title: String,
    subtitle: String? = nil,
    minHeight: CGFloat? = nil,
    showsChevron: Bool = false,
    action: (() -> Void)? = nil,
    background: Color? = nil,
    @ViewBuilder leading: () -> Leading,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.title = title
    self.subtitle = subtitle
    self.minHeight = minHeight ?? 56
    self.showsChevron = showsChevron
    self.action = action
    self.background = background
    self.leading = leading()
    self.trailing = trailing()
  }

  public var body: some View {
    Button {
      action?()
    } label: {
      HStack(spacing: skin.spacing.m) {
        leading
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .font(Font(ne: skin.fonts.body))
            .foregroundColor(skin.colors.textPrimary)
            .multilineTextAlignment(.leading)
          if let subtitle {
            Text(subtitle)
              .font(Font(ne: skin.fonts.caption))
              .foregroundColor(skin.colors.textSecondary)
              .multilineTextAlignment(.leading)
          }
        }
        Spacer(minLength: skin.spacing.s)
        trailing
        if showsChevron {
          NEIconView(skin.icons.chevron, size: 18, color: skin.colors.textPlaceholder)
        }
      }
      .padding(.horizontal, 12)
      .frame(minHeight: minHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .background(background ?? skin.colors.surface)
  }
}

public extension NEListRow where Leading == EmptyView {
  init(
    title: String,
    subtitle: String? = nil,
    minHeight: CGFloat? = nil,
    showsChevron: Bool = false,
    action: (() -> Void)? = nil,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.init(
      title: title,
      subtitle: subtitle,
      minHeight: minHeight,
      showsChevron: showsChevron,
      action: action,
      leading: { EmptyView() },
      trailing: trailing
    )
  }
}

public extension NEListRow where Leading == EmptyView, Trailing == EmptyView {
  init(
    title: String,
    subtitle: String? = nil,
    minHeight: CGFloat? = nil,
    showsChevron: Bool = false,
    action: (() -> Void)? = nil
  ) {
    self.init(
      title: title,
      subtitle: subtitle,
      minHeight: minHeight,
      showsChevron: showsChevron,
      action: action,
      leading: { EmptyView() },
      trailing: { EmptyView() }
    )
  }
}
