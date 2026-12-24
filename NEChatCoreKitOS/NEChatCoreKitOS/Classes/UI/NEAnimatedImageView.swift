import SDWebImage
import SwiftUI
import UIKit

/// Shared static/animated image renderer. Hosts own list/page visibility; this
/// class adds window and application lifecycle gates without a polling timer.
public final class NEAnimatedImageView: SDAnimatedImageView {
  public var playbackEnabled = true {
    didSet { updatePlayback() }
  }
  private var applicationActive = true
  private var observers: [NSObjectProtocol] = []
  private var visibilityObservations: [NSKeyValueObservation] = []
  private var observedAncestorIds: [ObjectIdentifier] = []
  private var playbackRequested = false

  public override init(frame: CGRect = .zero) {
    super.init(frame: frame)
    configurePlayback()
  }

  public required init?(coder: NSCoder) {
    super.init(coder: coder)
    configurePlayback()
  }

  deinit {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    visibilityObservations.forEach { $0.invalidate() }
  }

  // The parent's frame/constraints determine size, never the source pixel size.
  public override var intrinsicContentSize: CGSize {
    CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
  }

  public override var image: UIImage? {
    get { super.image }
    set {
      guard super.image !== newValue else { return }
      super.image = newValue
      playbackRequested = false
      updatePlayback()
    }
  }

  public override var isHidden: Bool {
    didSet { updatePlayback() }
  }

  public override var alpha: CGFloat {
    didSet { updatePlayback() }
  }

  public override func didMoveToWindow() {
    super.didMoveToWindow()
    updatePlayback()
  }

  public override func didMoveToSuperview() {
    super.didMoveToSuperview()
    updatePlayback()
  }

  public override func layoutSubviews() {
    super.layoutSubviews()
    updatePlayback()
  }

  public static func setPlaybackEnabled(_ enabled: Bool, in root: UIView) {
    if let image = root as? NEAnimatedImageView { image.playbackEnabled = enabled }
    for child in root.subviews { setPlaybackEnabled(enabled, in: child) }
  }

  private func configurePlayback() {
    autoPlayAnimatedImage = false
    maxBufferSize = 2 * 1024 * 1024
    clearBufferWhenStopped = true
    resetFrameIndexWhenStopped = false
    clipsToBounds = true
    applicationActive = UIApplication.shared.applicationState == .active
    let center = NotificationCenter.default
    for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
      observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.applicationActive = false; self?.updatePlayback() }
      })
    }
    observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.applicationActive = true; self?.updatePlayback() }
    })
  }

  /// Observe only the current attached ancestor chain. Non-lazy SwiftUI stacks
  /// keep offscreen views in their window, so scroll movement is a visibility
  /// event even when no SwiftUI disappear callback is delivered.
  private func updateVisibilityObservations() {
    var ancestors: [UIView] = []
    if window != nil {
      var parent = superview
      while let view = parent {
        ancestors.append(view)
        parent = view.superview
      }
    }
    let identities = ancestors.map(ObjectIdentifier.init)
    guard identities != observedAncestorIds else { return }
    visibilityObservations.forEach { $0.invalidate() }
    visibilityObservations.removeAll()
    observedAncestorIds = identities
    for ancestor in ancestors {
      visibilityObservations.append(ancestor.observe(\.isHidden, options: [.new]) { [weak self] _, _ in
        MainActor.assumeIsolated { self?.updatePlayback() }
      })
      visibilityObservations.append(ancestor.observe(\.alpha, options: [.new]) { [weak self] _, _ in
        MainActor.assumeIsolated { self?.updatePlayback() }
      })
      visibilityObservations.append(ancestor.observe(\.clipsToBounds, options: [.new]) { [weak self] _, _ in
        MainActor.assumeIsolated { self?.updatePlayback() }
      })
      visibilityObservations.append(ancestor.observe(\.bounds, options: [.new]) { [weak self] _, _ in
        MainActor.assumeIsolated { self?.updatePlayback() }
      })
      visibilityObservations.append(ancestor.observe(\.frame, options: [.new]) { [weak self] _, _ in
        MainActor.assumeIsolated { self?.updatePlayback() }
      })
      if let scroll = ancestor as? UIScrollView {
        visibilityObservations.append(scroll.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
          MainActor.assumeIsolated { self?.updatePlayback() }
        })
      }
    }
  }

  private func isPlaybackVisible() -> Bool {
    guard playbackEnabled, applicationActive, let window, !bounds.isEmpty else { return false }
    var visibleRect = convert(bounds, to: window).intersection(window.bounds)
    guard !visibleRect.isEmpty, !visibleRect.isNull else { return false }
    var ancestor: UIView? = self
    while let view = ancestor {
      guard !view.isHidden, view.alpha > 0.01 else { return false }
      if view.clipsToBounds {
        visibleRect = visibleRect.intersection(view.convert(view.bounds, to: window))
        guard !visibleRect.isEmpty, !visibleRect.isNull else { return false }
      }
      ancestor = view.superview
    }
    return true
  }

  private func updatePlayback() {
    updateVisibilityObservations()
    let visible = isPlaybackVisible()
    guard visible != playbackRequested else { return }
    playbackRequested = visible
    if visible {
      // SD's natural finite-loop stop resets its player's counters; the view's
      // last completed loop count remains available. Do not replay on layout,
      // scrolling or a visibility round trip after the declared loop limit.
      if let player, player.totalLoopCount > 0, currentLoopCount >= player.totalLoopCount { return }
      if !isAnimating { super.startAnimating() }
    } else if isAnimating {
      super.stopAnimating()
    }
  }

}

/// SwiftUI image surface preserving the underlying animated image object.
public struct NEAnimatedImage: UIViewRepresentable {
  public let image: UIImage?
  public var contentMode: UIView.ContentMode
  public var playbackEnabled: Bool

  public init(image: UIImage?, contentMode: UIView.ContentMode = .scaleAspectFit, playbackEnabled: Bool = true) {
    self.image = image
    self.contentMode = contentMode
    self.playbackEnabled = playbackEnabled
  }

  public func makeUIView(context: Context) -> NEAnimatedImageView {
    let view = NEAnimatedImageView(frame: .zero)
    view.setContentHuggingPriority(.defaultLow, for: .horizontal)
    view.setContentHuggingPriority(.defaultLow, for: .vertical)
    return view
  }

  public func updateUIView(_ view: NEAnimatedImageView, context: Context) {
    view.contentMode = contentMode
    view.playbackEnabled = playbackEnabled
    view.image = image
  }

  public static func dismantleUIView(_ view: NEAnimatedImageView, coordinator: ()) {
    view.playbackEnabled = false
    view.image = nil
  }
}

/// URL loading shared by avatar and attachment thumbnails. Existing callers
/// keep ownership of their themed placeholder and fixed sizing.
public struct NERemoteImage<Placeholder: View>: View {
  public let url: URL
  public var contentMode: UIView.ContentMode
  public let cacheScope: NEImageLoader.CacheScope
  private let placeholder: Placeholder
  @State private var image: UIImage?
  @State private var loadedIdentity: Identity?
  @State private var visible = false

  private struct Identity: Equatable {
    let url: URL
    let accountId: String?
    let scope: NEImageLoader.CacheScope
  }

  public init(url: URL, contentMode: UIView.ContentMode = .scaleAspectFill,
              cacheScope: NEImageLoader.CacheScope = .shared,
              @ViewBuilder placeholder: () -> Placeholder) {
    self.url = url
    self.contentMode = contentMode
    self.cacheScope = cacheScope
    self.placeholder = placeholder()
  }

  public var body: some View {
    let identity = Identity(url: url, accountId: NEAccountContext.accountId, scope: cacheScope)
    // Lazy containers may recreate the view after scrolling. A warm cache must
    // supply the first frame, before the asynchronous task gets a turn to run.
    let displayedImage = (loadedIdentity == identity ? image : nil)
      ?? NEImageLoader.shared.cachedImage(for: identity.url, scope: cacheScope)
    ZStack {
      if let displayedImage {
        NEAnimatedImage(image: displayedImage, contentMode: contentMode, playbackEnabled: visible)
      } else {
        placeholder
      }
    }
    .onAppear { visible = true }
    .onDisappear { visible = false }
    .task(id: identity) {
      if loadedIdentity == identity, image != nil { return }
      if let cached = NEImageLoader.shared.cachedImage(for: identity.url, scope: cacheScope, allowPoster: false) {
        // Retain the same object while this view lives, even if the bounded
        // shared cache later evicts it. Adoption keeps the rendering branch.
        loadedIdentity = identity
        image = cached
        return
      }
      image = nil
      let loaded = await NEImageLoader.shared.load(identity.url, scope: cacheScope)
      guard !Task.isCancelled, NEAccountContext.accountId == identity.accountId else { return }
      loadedIdentity = identity
      image = loaded
    }
  }
}
