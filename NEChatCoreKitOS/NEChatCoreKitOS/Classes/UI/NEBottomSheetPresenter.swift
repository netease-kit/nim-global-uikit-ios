import SwiftUI
import UIKit

/// A bounded bottom sheet with the same presentation geometry on iOS 15 and later.
/// The binding is the sole presentation intent; UIKit owns the transition lifecycle.
public struct NEBottomSheetPresenter<Content: View>: UIViewControllerRepresentable {
  @Binding private var isPresented: Bool
  @Environment(\.neSkin) private var skin
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.legibilityWeight) private var legibilityWeight
  private let allowsDismissal: Bool
  private let preferredHeight: CGFloat
  private let cornerRadius: CGFloat
  private let backgroundColor: UIColor
  private let onDismiss: () -> Void
  private let content: Content

  public init(isPresented: Binding<Bool>, preferredHeight: CGFloat = 640,
              cornerRadius: CGFloat = 20, backgroundColor: UIColor,
              allowsDismissal: Bool = true,
              onDismiss: @escaping () -> Void = {}, @ViewBuilder content: () -> Content) {
    _isPresented = isPresented
    self.allowsDismissal = allowsDismissal
    self.preferredHeight = preferredHeight
    self.cornerRadius = cornerRadius
    self.backgroundColor = backgroundColor
    self.onDismiss = onDismiss
    self.content = content()
  }

  public func makeUIViewController(context: Context) -> UIViewController {
    NEBottomSheetAnchorController<AnyView>()
  }

  public func updateUIViewController(_ controller: UIViewController, context: Context) {
    (controller as? NEBottomSheetAnchorController<AnyView>)?.configure(
      // Copy presentation styling, never the representable's entire environment.
      // A SwiftUI background can carry hidden/noninteractive accessibility state
      // that must not become the state of a separately presented hosting view.
      presented: isPresented, content: AnyView(content
        .environment(\.neSkin, skin)
        .environment(\.colorScheme, colorScheme)
        .environment(\.layoutDirection, layoutDirection)
        .environment(\.locale, locale)
        .environment(\.dynamicTypeSize, dynamicTypeSize)
        .environment(\.legibilityWeight, legibilityWeight)), height: preferredHeight, radius: cornerRadius,
      background: backgroundColor, allowsDismissal: allowsDismissal, setPresented: { isPresented = $0 }, onDismiss: onDismiss)
  }

  public static func dismantleUIViewController(_ controller: UIViewController, coordinator: ()) {
    (controller as? NEBottomSheetAnchorController<AnyView>)?.invalidate()
  }
}

struct NEBottomSheetLayout {
  static func frame(in bounds: CGRect, safeArea: UIEdgeInsets, preferredHeight: CGFloat,
                    keyboardOverlap: CGFloat) -> CGRect {
    let height = preferredHeight.isFinite ? max(0, preferredHeight) : 0
    let overlap = keyboardOverlap.isFinite ? min(bounds.height, max(0, keyboardOverlap)) : 0
    let top = bounds.minY + max(0, safeArea.top) + 12
    let bottom = bounds.maxY - overlap
    let available = max(0, bottom - top)
    let resolved = min(height, available)
    return CGRect(x: bounds.minX, y: bottom - resolved, width: max(0, bounds.width), height: resolved)
  }
}

/// One completion for one real presentation, including interactive and owner removal paths.
final class NEBottomSheetDismissal {
  private var completion: (() -> Void)?
  func begin(_ completion: @escaping () -> Void) { self.completion = completion }
  func finish() {
    let callback = completion
    completion = nil
    callback?()
  }
}

private final class NEBottomSheetAnchorController<Content: View>: UIViewController {
  private var desired = false
  private var allowsDismissal = true
  private var requestVersion = 0
  private var cycleVersion = 0
  private var visible = false
  private var invalidated = false
  private var scheduled = false
  private var presentingSheet = false
  private var dismissingSheet = false
  private var content: Content?
  private var height: CGFloat = 640
  private var radius: CGFloat = 20
  private var fill = UIColor.systemBackground
  private var setPresented: ((Bool) -> Void)?
  private var onDismiss: (() -> Void)?
  private var host: NEBottomSheetHostingController<Content>?
  private var transition: NEBottomSheetTransition?
  private var completion: NEBottomSheetDismissal?

  override func loadView() {
    view = NEBottomSheetAnchorView()
    view.backgroundColor = .clear
    view.isAccessibilityElement = false
  }

  func configure(presented: Bool, content: Content, height: CGFloat, radius: CGFloat,
                 background: UIColor, allowsDismissal: Bool, setPresented: @escaping (Bool) -> Void,
                 onDismiss: @escaping () -> Void) {
    guard !invalidated else { return }
    if desired != presented { requestVersion += 1 }
    desired = presented
    self.content = content
    self.height = height
    self.radius = radius
    fill = background
    self.allowsDismissal = allowsDismissal
    transition?.allowsDismissal = allowsDismissal
    self.setPresented = setPresented
    self.onDismiss = onDismiss
    host?.rootView = content
    host?.isModalInPresentation = !allowsDismissal
    host?.view.backgroundColor = background
    transition?.height = height
    transition?.radius = radius
    host?.presentationController?.containerView?.setNeedsLayout()
    schedule()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    visible = true
    schedule()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    visible = false
    // This custom presentation keeps its presenting view visible. A disappearance
    // outside that transition means the owner navigated away.
    if !presentingSheet { dismissForOwnerRemoval() }
  }

  private func schedule() {
    guard !scheduled, !invalidated else { return }
    scheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.scheduled = false
      self.reconcile()
    }
  }

  private var ancestorIsPresentingAnotherModal: Bool {
    var controller: UIViewController? = self
    while let current = controller {
      if let presented = current.presentedViewController, presented !== host { return true }
      controller = current.parent
    }
    return false
  }

  private func reconcile() {
    guard !invalidated else { return }
    if !desired {
      dismissSheet(animated: true)
      return
    }
    guard visible, viewIfLoaded?.window != nil, host == nil,
          !ancestorIsPresentingAnotherModal, let content else { return }
    let controller = NEBottomSheetHostingController(rootView: content)
    controller.view.backgroundColor = fill
    controller.modalPresentationStyle = .custom
    controller.isModalInPresentation = !allowsDismissal
    controller.onEscape = { [weak self] in self?.requestDismiss() }
    let dismissal = NEBottomSheetDismissal()
    completion = dismissal
    let transition = NEBottomSheetTransition(height: height, radius: radius, allowsDismissal: allowsDismissal,
      onCancel: { [weak self] in self?.requestDismiss() },
      onDismissed: { dismissal.finish() })
    controller.transitioningDelegate = transition
    self.transition = transition
    host = controller
    cycleVersion = requestVersion
    let version = cycleVersion
    dismissal.begin { [weak self] in self?.completed(version: version) }
    presentingSheet = true
    view.window?.endEditing(true)
    // Present from the owning UIKit hierarchy, not the SwiftUI background child.
    // The latter is omitted from SwiftUI's accessibility tree by design.
    var owner: UIViewController = self
    while let parent = owner.parent { owner = parent }
    owner.present(controller, animated: true) { [weak self, weak controller] in
      guard let self else { controller?.dismiss(animated: false); return }
      self.presentingSheet = false
      if self.invalidated || !self.desired { self.dismissSheet(animated: !self.invalidated) }
    }
  }

  private func requestDismiss() {
    guard !invalidated, allowsDismissal else { return }
    if desired { requestVersion += 1 }
    desired = false
    setPresented?(false)
    dismissSheet(animated: true)
  }

  private func dismissSheet(animated: Bool) {
    guard let host, !presentingSheet, !dismissingSheet else { return }
    dismissingSheet = true
    let dismissal = completion
    host.dismiss(animated: animated) { dismissal?.finish() }
  }

  private func completed(version: Int) {
    host = nil
    transition = nil
    completion = nil
    presentingSheet = false
    dismissingSheet = false
    let pendingNewRequest = desired && requestVersion > version
    if !pendingNewRequest {
      desired = false
      setPresented?(false)
    }
    let callback = onDismiss
    callback?()
    if pendingNewRequest { schedule() }
  }

  private func dismissForOwnerRemoval() {
    desired = false
    setPresented?(false)
    // A presentation in progress must finish before UIKit can dismiss it.
    // Its completion checks desired again, so removal cannot leave an orphan sheet.
    dismissSheet(animated: false)
  }

  func invalidate() {
    guard !invalidated else { return }
    invalidated = true
    desired = false
    // The SwiftUI owner is already leaving. Do not mutate its binding or restore
    // its keyboard from inside dismantleUIViewController.
    setPresented = nil
    onDismiss = nil
    content = nil
    dismissSheet(animated: false)
  }
}

private final class NEBottomSheetAnchorView: UIView {
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

private final class NEBottomSheetHostingController<Content: View>: UIHostingController<Content> {
  var onEscape: (() -> Void)?
  override func accessibilityPerformEscape() -> Bool {
    onEscape?()
    return true
  }
}

private final class NEBottomSheetTransition: NSObject, UIViewControllerTransitioningDelegate {
  var height: CGFloat
  var radius: CGFloat
  var allowsDismissal: Bool
  let onCancel: () -> Void
  let onDismissed: () -> Void

  init(height: CGFloat, radius: CGFloat, allowsDismissal: Bool, onCancel: @escaping () -> Void,
       onDismissed: @escaping () -> Void) {
    self.height = height
    self.radius = radius
    self.allowsDismissal = allowsDismissal
    self.onCancel = onCancel
    self.onDismissed = onDismissed
  }

  func presentationController(forPresented presented: UIViewController, presenting: UIViewController?,
                              source: UIViewController) -> UIPresentationController? {
    NEBottomSheetPresentationController(presentedViewController: presented, presenting: presenting,
      settings: self, onCancel: onCancel, onDismissed: onDismissed)
  }

  func animationController(forPresented presented: UIViewController, presenting: UIViewController,
                           source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
    NEBottomSheetAnimator(presenting: true)
  }

  func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
    NEBottomSheetAnimator(presenting: false)
  }
}

private final class NEBottomSheetPresentationController: UIPresentationController, UIGestureRecognizerDelegate {
  private let settings: NEBottomSheetTransition
  private let onCancel: () -> Void
  private let onDismissed: () -> Void
  private let dim = UIButton(type: .custom)
  private var keyboardOverlap: CGFloat = 0
  private var observers: [NSObjectProtocol] = []
  private weak var touchedScrollView: UIScrollView?

  init(presentedViewController: UIViewController, presenting: UIViewController?,
       settings: NEBottomSheetTransition, onCancel: @escaping () -> Void,
       onDismissed: @escaping () -> Void) {
    self.settings = settings
    self.onCancel = onCancel
    self.onDismissed = onDismissed
    super.init(presentedViewController: presentedViewController, presenting: presenting)
    for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardWillHideNotification] {
      observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
        self?.keyboardChanged(note)
      })
    }
  }

  deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
  override var shouldRemovePresentersView: Bool { false }
  override var shouldPresentInFullscreen: Bool { false }

  override var frameOfPresentedViewInContainerView: CGRect {
    guard let containerView else { return .zero }
    return NEBottomSheetLayout.frame(in: containerView.bounds, safeArea: containerView.safeAreaInsets,
      preferredHeight: settings.height, keyboardOverlap: keyboardOverlap)
  }

  override func presentationTransitionWillBegin() {
    guard let containerView else { return }
    // The modal scope contains both the SwiftUI content and its UIKit close
    // control. Declaring only the hosting view modal would exclude the dim.
    containerView.isAccessibilityElement = false
    containerView.accessibilityElementsHidden = false
    containerView.accessibilityViewIsModal = true
    dim.frame = containerView.bounds
    dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    dim.backgroundColor = UIColor.black.withAlphaComponent(0.4)
    dim.alpha = 0
    dim.isAccessibilityElement = true
    dim.accessibilityTraits = .button
    dim.accessibilityLabel = NEL10n.text("common_cancel")
    dim.accessibilityIdentifier = "bottomSheet.dismiss"
    dim.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    containerView.insertSubview(dim, at: 0)
    let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
    pan.cancelsTouchesInView = false
    pan.delegate = self
    presentedView?.addGestureRecognizer(pan)
    presentedView?.layer.cornerRadius = settings.radius
    presentedView?.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    presentedView?.clipsToBounds = true
    presentedViewController.transitionCoordinator?.animate(alongsideTransition: { [weak self] _ in self?.dim.alpha = 1 })
  }

  override func dismissalTransitionWillBegin() {
    presentedViewController.transitionCoordinator?.animate(alongsideTransition: { [weak self] _ in self?.dim.alpha = 0 })
  }

  override func dismissalTransitionDidEnd(_ completed: Bool) {
    if completed {
      containerView?.accessibilityViewIsModal = false
      dim.removeFromSuperview()
      onDismissed()
      UIAccessibility.post(notification: .screenChanged, argument: nil)
    }
  }

  override func presentationTransitionDidEnd(_ completed: Bool) {
    if completed {
      UIAccessibility.post(notification: .screenChanged, argument: nil)
    } else {
      containerView?.accessibilityViewIsModal = false
      dim.removeFromSuperview()
      onDismissed()
    }
  }

  override func containerViewWillLayoutSubviews() {
    super.containerViewWillLayoutSubviews()
    guard let containerView else { return }
    dim.frame = containerView.bounds
    dim.isEnabled = settings.allowsDismissal
    dim.accessibilityTraits = settings.allowsDismissal ? .button : [.button, .notEnabled]
    let frame = frameOfPresentedViewInContainerView
    presentedView?.frame = frame
    presentedView?.layer.cornerRadius = settings.radius
    let closeFrame = CGRect(x: containerView.bounds.minX, y: containerView.bounds.minY,
                            width: containerView.bounds.width, height: max(0, frame.minY - containerView.bounds.minY))
    if let screen = containerView.window?.screen.coordinateSpace {
      dim.accessibilityFrame = containerView.convert(closeFrame, to: screen)
    }
  }

  private func keyboardChanged(_ note: Notification) {
    guard let containerView else { return }
    let raw = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
    let converted = containerView.window?.screen.coordinateSpace.convert(raw, to: containerView) ?? .zero
    let intersection = converted.intersection(containerView.bounds)
    keyboardOverlap = converted.maxY >= containerView.bounds.maxY - 1 && !intersection.isNull ? intersection.height : 0
    let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0
    let curve = (note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.uintValue ?? 0
    containerView.setNeedsLayout()
    UIView.animate(withDuration: duration, delay: 0,
      options: [UIView.AnimationOptions(rawValue: curve << 16), .beginFromCurrentState]) { containerView.layoutIfNeeded() }
  }

  @objc private func cancel() { onCancel() }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    touchedScrollView = nil
    var view = touch.view
    while let current = view, current !== presentedView {
      if current is UITextField || current is UITextView { return false }
      if let scroll = current as? UIScrollView { touchedScrollView = scroll; break }
      view = current.superview
    }
    return true
  }

  func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    guard settings.allowsDismissal else { return false }
    guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
    let velocity = pan.velocity(in: presentedView)
    guard velocity.y > abs(velocity.x) else { return false }
    if let scroll = touchedScrollView { return scroll.contentOffset.y <= -scroll.adjustedContentInset.top + 1 }
    return true
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                         shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

  @objc private func panned(_ pan: UIPanGestureRecognizer) {
    guard let sheet = presentedView, sheet.bounds.height > 0 else { return }
    guard settings.allowsDismissal else { restorePosition(sheet); return }
    let distance = max(0, pan.translation(in: sheet).y)
    switch pan.state {
    case .changed:
      sheet.transform = CGAffineTransform(translationX: 0, y: distance)
      dim.alpha = max(0, 1 - distance / sheet.bounds.height)
    case .ended:
      if distance > sheet.bounds.height * 0.18 || pan.velocity(in: sheet).y > 800 { onCancel() }
      else { restorePosition(sheet) }
    case .cancelled, .failed: restorePosition(sheet)
    default: break
    }
  }

  private func restorePosition(_ sheet: UIView) {
    UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
      sheet.transform = .identity
      self.dim.alpha = 1
    }
  }
}

private final class NEBottomSheetAnimator: NSObject, UIViewControllerAnimatedTransitioning {
  private let presenting: Bool
  init(presenting: Bool) { self.presenting = presenting }
  func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval { 0.28 }
  func animateTransition(using context: UIViewControllerContextTransitioning) {
    let key: UITransitionContextViewControllerKey = presenting ? .to : .from
    guard let controller = context.viewController(forKey: key) else { context.completeTransition(false); return }
    let view = controller.view!
    if presenting {
      context.containerView.addSubview(view)
      view.frame = context.finalFrame(for: controller)
      view.transform = CGAffineTransform(translationX: 0, y: view.bounds.height)
    }
    UIView.animate(withDuration: transitionDuration(using: context), delay: 0,
      options: [.beginFromCurrentState, .curveEaseOut]) {
      view.transform = self.presenting ? .identity : CGAffineTransform(translationX: 0, y: view.bounds.height)
    } completion: { _ in context.completeTransition(!context.transitionWasCancelled) }
  }
}
