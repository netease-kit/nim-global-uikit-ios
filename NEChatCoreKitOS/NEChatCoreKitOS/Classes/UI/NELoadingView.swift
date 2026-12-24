import SwiftUI

public struct NELoadingView: View {
  public enum Style {
    case fullScreen
    case skeleton(rows: Int)
  }

  private let style: Style
  @Environment(\.neSkin) private var skin

  public init(style: Style = .fullScreen) {
    self.style = style
  }

  public var body: some View {
    switch style {
    case .fullScreen:
      ProgressView()
        .progressViewStyle(.circular)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(skin.colors.canvas)
    case .skeleton(let rows):
      VStack(spacing: skin.spacing.m) {
        ForEach(0..<rows, id: \.self) { _ in
          HStack(spacing: skin.spacing.m) {
            Circle()
              .fill(skin.colors.skeleton)
              .frame(width: skin.size.avatar, height: skin.size.avatar)
            VStack(alignment: .leading, spacing: skin.spacing.s) {
              RoundedRectangle(cornerRadius: 4)
                .fill(skin.colors.skeleton)
                .frame(height: 12)
              RoundedRectangle(cornerRadius: 4)
                .fill(skin.colors.skeleton)
                .frame(width: 120, height: 10)
            }
          }
          .padding(.horizontal, skin.spacing.l)
        }
      }
      .padding(.vertical, skin.spacing.m)
      .background(skin.colors.canvas)
    }
  }
}
