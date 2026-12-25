import UIKit

/// Toast presentation: one window per scene, auto-dismissed after two seconds, replacing the previous toast in the same scene.
@MainActor
public final class NEToast {
  public enum Style {
    case info
    case success
    case error
  }

  public static let shared = NEToast()

  private final class Entry {
    let window: UIWindow
    var dismissWorkItem: DispatchWorkItem?

    init(window: UIWindow) { self.window = window }
  }

  private var entries: [ObjectIdentifier: Entry] = [:]
  private var sceneObservers: [NSObjectProtocol] = []

  private init() {
    for name in [UIScene.didEnterBackgroundNotification, UIScene.didDisconnectNotification] {
      sceneObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil,
        queue: .main) { [weak self] note in
        guard let scene = note.object as? UIWindowScene else { return }
        MainActor.assumeIsolated { self?.dismiss(scene: scene, animated: false) }
      })
    }
  }

  deinit {
    sceneObservers.forEach { NotificationCenter.default.removeObserver($0) }
  }

  public static func show(_ message: String, style: Style = .info, duration: TimeInterval = 2) {
    let activeScenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive }
    // Store-level callers do not own a view. Once more than one scene is
    // active, guessing a scene can put feedback in a sibling window.
    guard let scene = scene(for: nil, activeScenes: activeScenes) else { return }
    shared.show(message, style: style, duration: duration, in: scene)
  }

  /// Shows a toast in the scene owned by an attached UIKit source view.
  ///
  /// Use this overload from page-level UI callbacks. It keeps the feedback in
  /// the same scene even when multiple windows are simultaneously active.
  public static func show(_ message: String, style: Style = .info, duration: TimeInterval = 2,
                          from source: UIView) {
    guard let scene = scene(for: source, activeScenes: []),
          scene.activationState == .foregroundActive else { return }
    shared.show(message, style: style, duration: duration, in: scene)
  }

  /// Explicit scene owner for hosts that do not have a source view.
  public static func show(_ message: String, style: Style = .info, duration: TimeInterval = 2,
                          in scene: UIWindowScene) {
    guard scene.activationState == .foregroundActive else { return }
    shared.show(message, style: style, duration: duration, in: scene)
  }

  private func show(_ message: String, style: Style, duration: TimeInterval, in scene: UIWindowScene) {
    dismiss(scene: scene, animated: false)

    let window = UIWindow(windowScene: scene)
    window.windowLevel = .alert + 1
    window.backgroundColor = .clear
    window.isUserInteractionEnabled = false
    window.rootViewController = UIViewController()

    let label = UILabel()
    label.text = message
    label.numberOfLines = 0
    label.textAlignment = .center
    label.font = .systemFont(ofSize: 14, weight: .medium)
    label.textColor = .white
    label.translatesAutoresizingMaskIntoConstraints = false

    let container = UIView()
    container.backgroundColor = UIColor.black.withAlphaComponent(0.82)
    container.layer.cornerRadius = 10
    container.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(label)
    window.rootViewController?.view.addSubview(container)

    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
      label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
      label.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
      label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
      container.centerXAnchor.constraint(equalTo: window.rootViewController!.view.centerXAnchor),
      container.centerYAnchor.constraint(equalTo: window.rootViewController!.view.centerYAnchor),
      container.widthAnchor.constraint(lessThanOrEqualToConstant: 280),
    ])

    window.isHidden = false
    let entry = Entry(window: window)
    entries[ObjectIdentifier(scene)] = entry
    container.alpha = 0
    UIView.animate(withDuration: 0.18) {
      container.alpha = 1
    }

    let workItem = DispatchWorkItem { [weak self, weak scene, weak entry] in
      guard let self, let scene, let entry,
            self.entries[ObjectIdentifier(scene)] === entry else { return }
      self.dismiss(scene: scene, animated: true)
    }
    entry.dismissWorkItem = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: workItem)
  }

  /// Selects an explicit source scene, or the sole active scene for ownerless
  /// store feedback. A multi-scene ownerless call intentionally returns nil.
  static func scene(for source: UIView?, activeScenes: [UIWindowScene]) -> UIWindowScene? {
    if let source { return source.window?.windowScene }
    return activeScenes.count == 1 ? activeScenes[0] : nil
  }

  private func dismiss(scene: UIWindowScene, animated: Bool) {
    let key = ObjectIdentifier(scene)
    guard let entry = entries.removeValue(forKey: key) else { return }
    entry.dismissWorkItem?.cancel()
    let window = entry.window
    if animated {
      UIView.animate(withDuration: 0.18, animations: {
        window.rootViewController?.view.alpha = 0
      }, completion: { _ in
        window.isHidden = true
      })
    } else {
      window.isHidden = true
    }
  }
}
