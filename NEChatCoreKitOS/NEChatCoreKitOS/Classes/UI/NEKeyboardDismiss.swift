import SwiftUI
import UIKit

public enum NEKeyboard {
  public static func dismiss() {
    UIApplication.shared.sendAction(
      #selector(UIResponder.resignFirstResponder),
      to: nil, from: nil, for: nil
    )
  }
}

/// Scroll surfaces opt out of the global drag policy when their interaction
/// requires keeping the composer visible while reading message history.
public protocol NEKeyboardScrollDismissPolicy: AnyObject {
  var dismissesKeyboardOnScroll: Bool { get }
}

/// Dismiss the keyboard when tapping outside the input field without intercepting button taps.
public struct NEKeyboardDismissInstaller: UIViewControllerRepresentable {
  public init() {}

  public func makeUIViewController(context: Context) -> Controller { Controller() }
  public func updateUIViewController(_ uiViewController: Controller, context: Context) {}

  public final class Controller: UIViewController, UIGestureRecognizerDelegate {
    private var installed = false
    private let windows = NSHashTable<UIWindow>.weakObjects()

    public override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      guard !installed, let window = view.window else { return }
      installed = true
      install(on: window)
      NotificationCenter.default.addObserver(
        self, selector: #selector(windowDidBecomeVisible(_:)),
        name: UIWindow.didBecomeVisibleNotification, object: nil
      )
    }

    @objc private func windowDidBecomeVisible(_ note: Notification) {
      guard let window = note.object as? UIWindow else { return }
      install(on: window)
    }

    private func install(on window: UIWindow) {
      guard !windows.contains(window) else {
        configureScrollViews(in: window)
        return
      }
      windows.add(window)
      let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
      tap.cancelsTouchesInView = false
      tap.delegate = self
      window.addGestureRecognizer(tap)

      let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
      pan.cancelsTouchesInView = false
      pan.delegate = self
      window.addGestureRecognizer(pan)

      configureScrollViews(in: window)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, weak window] in
        guard let self, let window else { return }
        self.configureScrollViews(in: window)
      }
      NotificationCenter.default.addObserver(
        self, selector: #selector(keyboardWillShow),
        name: UIResponder.keyboardWillShowNotification, object: nil
      )
    }

    @objc private func keyboardWillShow() {
      for window in windows.allObjects {
        configureScrollViews(in: window)
      }
    }

    private func configureScrollViews(in view: UIView) {
      if let scrollView = view as? UIScrollView {
        scrollView.keyboardDismissMode = (scrollView as? NEKeyboardScrollDismissPolicy)?.dismissesKeyboardOnScroll == false ? .none : .onDrag
      }
      for subview in view.subviews {
        configureScrollViews(in: subview)
      }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
      guard gesture.state == .began || gesture.state == .changed else { return }
      #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-NEMentionFocusDiagnostics") {
        NSLog("[MentionFocus] globalDismiss pan state=%d", gesture.state.rawValue)
      }
      #endif
      let window = (gesture.view as? UIWindow) ?? gesture.view?.window
      window?.endEditing(true)
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
      #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-NEMentionFocusDiagnostics") {
        NSLog("[MentionFocus] globalDismiss tap state=%d", gesture.state.rawValue)
      }
      #endif
      let window = (gesture.view as? UIWindow) ?? gesture.view?.window
      window?.endEditing(true)
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
      true
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {
      // A successful avatar/message long press owns its touch through touch-up. The
      // window-wide dismiss tap must not subsequently hide the composer's keyboard.
      gestureRecognizer is UITapGestureRecognizer && otherGestureRecognizer is UILongPressGestureRecognizer
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      if gestureRecognizer is UIPanGestureRecognizer,
         !Self.shouldDismissKeyboardOnScroll(in: touch.view) { return false }
      return Self.shouldReceiveKeyboardDismissTouch(in: touch.view)
    }

    public static func shouldDismissKeyboardOnScroll(in touchedView: UIView?) -> Bool {
      var view = touchedView
      while let current = view {
        if (current as? NEKeyboardScrollDismissPolicy)?.dismissesKeyboardOnScroll == false { return false }
        view = current.superview
      }
      return true
    }

    public static func shouldReceiveKeyboardDismissTouch(in touchedView: UIView?) -> Bool {
      var view = touchedView
      while let current = view {
        // SwiftUI buttons and the UIKit avatar bridge expose the button trait even
        // when their backing view is not a UIControl. Check ancestors for labels/icons.
        if current is UIControl || current is UITextView || current.accessibilityTraits.contains(.button) { return false }
        view = current.superview
      }
      return true
    }
  }
}

public extension View {
  /// Dismiss the keyboard while scrolling (native on iOS 16+, with a global UIScrollView appearance fallback on iOS 15).
  @ViewBuilder
  func neDismissKeyboardOnScroll(enabled: Bool = true) -> some View {
    if #available(iOS 16.0, *) {
      scrollDismissesKeyboard(enabled ? .immediately : .never)
    } else {
      self
    }
  }
}
