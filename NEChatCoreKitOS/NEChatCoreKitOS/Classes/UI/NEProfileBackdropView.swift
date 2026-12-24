import SwiftUI

/// The shared profile artwork and skin tint used by friend and group cards.
public struct NEProfileBackdropView: View {
  @Environment(\.neSkin) private var skin
  private let background: Color?
  private let artworkAsset: String
  private let artworkHeight: CGFloat?

  public init(background: Color? = nil, artworkAsset: String = "profile_backdrop", artworkHeight: CGFloat? = nil) {
    self.background = background
    self.artworkAsset = artworkAsset
    self.artworkHeight = artworkHeight
  }

  public var body: some View {
    GeometryReader { geometry in
      (background ?? skin.colors.canvas)
        .overlay(alignment: .top) {
          Image(artworkAsset, bundle: NEAssets.bundle)
            .resizable()
            .scaledToFill()
            .frame(width: geometry.size.width, height: artworkHeight ?? skin.contactProfileBackdropHeight)
            .clipped()
            .overlay(skin.contactProfileBackdropTint)
            .overlay(alignment: .bottom) {
              // Explicit artwork can end in a different color after skin tinting.
              // Blend that edge into the actual page, keeping existing defaults intact.
              if let artworkHeight {
                LinearGradient(colors: [.clear, background ?? skin.colors.canvas],
                               startPoint: .top, endPoint: .bottom)
                  .frame(height: min(72, artworkHeight))
              }
            }
            .accessibilityHidden(true)
        }
    }
    .ignoresSafeArea(.container)
    .allowsHitTesting(false)
  }
}
