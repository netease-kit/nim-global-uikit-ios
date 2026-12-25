import SwiftUI
import UIKit

public extension View {
  /// Opt a source page in a standalone SwiftUI navigation stack into icon-only native Back.
  func neIconOnlyNavigationBack() -> some View {
    background(NEIconOnlyNavigationBackInstaller()
      .frame(width: 0, height: 0)
      .allowsHitTesting(false)
      .accessibilityHidden(true))
  }
}

private struct NEIconOnlyNavigationBackInstaller: UIViewControllerRepresentable {
  func makeUIViewController(context: Context) -> Controller { Controller() }
  func updateUIViewController(_ controller: Controller, context: Context) { controller.apply() }

  final class Controller: UIViewController {
    override func loadView() {
      view = UIView()
      view.backgroundColor = .clear
      view.isUserInteractionEnabled = false
    }

    override func didMove(toParent parent: UIViewController?) {
      super.didMove(toParent: parent)
      if parent != nil { apply() }
    }

    override func viewWillAppear(_ animated: Bool) {
      super.viewWillAppear(animated)
      apply()
    }

    func apply() {
      var owner: UIViewController = self
      while let parent = owner.parent {
        if let navigation = parent as? UINavigationController {
          guard navigation.viewControllers.contains(where: { $0 === owner }) else { return }
          if owner.navigationItem.backButtonDisplayMode != .minimal {
            owner.navigationItem.backButtonDisplayMode = .minimal
          }
          return
        }
        owner = parent
      }
    }
  }
}

/// Custom navigation bar with 56pt height, 40pt circular back button, title, and trailing actions.
public struct NENavigationBar<Trailing: View>: View {
  private let title: String
  private let onBack: (() -> Void)?
  private let trailing: Trailing
  private let titleFont: UIFont?
  private let centeredTitle: Bool
  private let backAccessibilityIdentifier: String?

  @Environment(\.neSkin) private var skin

  public init(title: String, onBack: (() -> Void)? = nil, titleFont: UIFont? = nil, centeredTitle: Bool = false,
              backAccessibilityIdentifier: String? = nil,
              @ViewBuilder trailing: () -> Trailing) {
    self.title = title
    self.onBack = onBack
    self.trailing = trailing()
    self.titleFont = titleFont
    self.centeredTitle = centeredTitle
    self.backAccessibilityIdentifier = backAccessibilityIdentifier
  }

  public var body: some View {
    HStack(spacing: skin.spacing.s) {
      if let onBack {
        Button(action: onBack) {
          NEIconView(skin.icons.back, size: 24, color: skin.colors.textPrimary)
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(skin.colors.textPrimary)
            .frame(width: 40, height: 40)
            .modifier(NEGlassCircleControl())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(backAccessibilityIdentifier ?? "navigation.back")
      } else {
        Color.clear.frame(width: 40, height: 40)
      }

      if centeredTitle { Spacer(minLength: 0) }
      else { titleLabel }

      trailing
        .frame(minWidth: 40)
    }
    .padding(.horizontal, skin.spacing.m)
    .frame(height: 56)
    .overlay {
      if centeredTitle {
        titleLabel.padding(.horizontal, 88).allowsHitTesting(false)
      }
    }
    .background(skin.colors.canvas)
  }

  private var titleLabel: some View {
    Text(title)
      .font(Font(ne: titleFont ?? skin.fonts.headline))
      .foregroundColor(skin.colors.textTitle)
      .lineLimit(1)
      .frame(maxWidth: .infinity)
  }
}

public extension NENavigationBar where Trailing == EmptyView {
  init(title: String, onBack: (() -> Void)? = nil) {
    self.init(title: title, onBack: onBack) { EmptyView() }
  }
}

/// Native glass for floating navigation and input surfaces. Content supplies its own
/// geometry; the system owns the live material without an opaque tint overlay.
public struct NEGlassSurface<S: Shape>: ViewModifier {
  private let shape: S
  private let isInteractive: Bool
  @Environment(\.neSkin) private var skin
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  public init(in shape: S, isInteractive: Bool = false) {
    self.shape = shape
    self.isInteractive = isInteractive
  }

  @ViewBuilder public func body(content: Content) -> some View {
    if reduceTransparency {
      content.background(shape.fill(skin.colors.surface))
    } else if #available(iOS 26.0, *) {
      content.glassEffect(.regular.interactive(isInteractive), in: shape)
    } else {
      content.background(shape.fill(.thinMaterial))
    }
  }
}

/// Shared circular chrome for the chat header and inline search navigation.
public struct NEGlassCircleControl: ViewModifier {
  public enum Placement {
    case floating, nativeToolbar
  }

  private let placement: Placement

  public init(placement: Placement = .floating) {
    self.placement = placement
  }

  @ViewBuilder public func body(content: Content) -> some View {
    if placement == .nativeToolbar {
      if #available(iOS 26.0, *) {
        // The native toolbar owns its glass background on these systems.
        content
      } else {
        content
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
          .modifier(NEGlassSurface(in: Circle(), isInteractive: true))
      }
    } else {
      content.modifier(NEGlassSurface(in: Circle(), isInteractive: true))
    }
  }
}
