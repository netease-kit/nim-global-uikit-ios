import UIKit

/// Geometry only: all visible viewports stay inside one usable region. Their content keeps its
/// original size and scrolls independently, including when a message exceeds the window height.
struct NEMessageMenuLayout {
  struct Frames {
    let preview: CGRect
    let reactions: CGRect
    let actions: CGRect
  }

  static func availableRect(in bounds: CGRect, safeInsets: UIEdgeInsets, keyboard: CGRect?) -> CGRect {
    let safe = bounds.inset(by: UIEdgeInsets(
      top: safeInsets.top + 8, left: safeInsets.left + 8,
      bottom: safeInsets.bottom + 8, right: safeInsets.right + 8
    ))
    guard safe.width > 0, safe.height > 0 else { return CGRect(origin: bounds.origin, size: .zero) }
    guard let keyboard, !keyboard.isNull, !keyboard.isEmpty else { return safe }
    let blocked = safe.intersection(keyboard)
    guard !blocked.isNull, !blocked.isEmpty else { return safe }
    // A floating keyboard can leave usable space on either side or below it. Choose a real
    // unobscured region instead of subtracting its top edge from the entire window.
    let candidates = [
      CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: blocked.minY - safe.minY),
      CGRect(x: safe.minX, y: blocked.maxY, width: safe.width, height: safe.maxY - blocked.maxY),
      CGRect(x: safe.minX, y: safe.minY, width: blocked.minX - safe.minX, height: safe.height),
      CGRect(x: blocked.maxX, y: safe.minY, width: safe.maxX - blocked.maxX, height: safe.height),
    ].filter { $0.width > 0 && $0.height > 0 }
    let wide = candidates.filter { $0.width >= min(280, safe.width) }
    return (wide.isEmpty ? candidates : wide).max { $0.width * $0.height < $1.width * $1.height }
      ?? CGRect(origin: safe.origin, size: .zero)
  }

  static func compact(in allowed: CGRect, source: CGRect, anchorX: CGFloat,
                      actionHeight: CGFloat, isOutgoing: Bool, actionWidth: CGFloat = 180,
                      reactionHeight requestedReactionHeight: CGFloat = 44,
                      reactionWidth requestedReactionWidth: CGFloat = 340) -> Frames {
    guard allowed.width > 0, allowed.height > 0 else { return empty(at: allowed.origin) }
    let reactionHeight = min(requestedReactionHeight, allowed.height * (requestedReactionHeight > 44 ? 0.4 : 0.25))
    let gap = min(8, allowed.height * 0.04)
    let remainder = max(0, allowed.height - reactionHeight - gap * 2)
    let naturalPreview = max(1, source.height)
    let previewReserve = min(naturalPreview, remainder * 0.4)
    let actionsHeight = min(max(0, actionHeight), max(0, remainder - previewReserve))
    let previewHeight = min(naturalPreview, max(0, remainder - actionsHeight))
    let total = reactionHeight + gap * 2 + previewHeight + actionsHeight
    let minTop = allowed.minY
    let maxTop = max(minTop, allowed.maxY - total)
    let afterOffset = reactionHeight + gap
    let beforeOffset = actionsHeight + gap * 2 + reactionHeight
    let afterTop = clamp(source.minY - afterOffset, minTop, maxTop)
    let beforeTop = clamp(source.minY - beforeOffset, minTop, maxTop)
    // Preserve a short message's position whenever either menu ordering can fit there.
    let actionsBefore = abs(beforeTop + beforeOffset - source.minY) < abs(afterTop + afterOffset - source.minY)
    let top = actionsBefore ? beforeTop : afterTop
    let previewY = top + (actionsBefore ? beforeOffset : afterOffset)
    let reactionY = actionsBefore ? top + actionsHeight + gap : top
    let actionY = actionsBefore ? top : previewY + previewHeight + gap
    let previewWidth = min(max(1, source.width), allowed.width)
    let reactionWidth = min(requestedReactionWidth, allowed.width)
    let actionWidth = min(actionWidth, allowed.width)
    return Frames(
      preview: CGRect(x: clamp(source.minX, allowed.minX, allowed.maxX - previewWidth), y: previewY,
                      width: previewWidth, height: previewHeight),
      reactions: CGRect(x: clamp(anchorX - reactionWidth / 2, allowed.minX, allowed.maxX - reactionWidth),
                        y: reactionY, width: reactionWidth, height: reactionHeight),
      actions: CGRect(x: isOutgoing ? allowed.maxX - actionWidth : clamp(source.minX, allowed.minX, allowed.maxX - actionWidth),
                      y: actionY, width: actionWidth, height: actionsHeight)
    )
  }

  /// Uses 40pt cells, 32pt glyphs, and 12pt grid gaps,
  /// 12pt side padding and 8pt vertical padding. Only narrow safe regions scale
  /// the seven columns; the ordinary action menu retains its own width.
  struct ReactionGrid {
    let itemSide: CGFloat
    let pitch: CGFloat
    let left: CGFloat
    let headerHeight: CGFloat
    let contentHeight: CGFloat
    var glyphScale: CGFloat { itemSide / 40 }

    func itemFrame(at slot: Int) -> CGRect {
      CGRect(x: left + CGFloat(slot % 7) * pitch, y: CGFloat(slot / 7) * pitch,
             width: itemSide, height: itemSide)
    }
  }

  static func reactionGrid(width: CGFloat, count: Int) -> ReactionGrid {
    let innerWidth = max(0, width - 24)
    let scale = min(1, innerWidth / (7 * 40 + 6 * 12))
    let side = 40 * scale
    let pitch = 52 * scale
    let rows = ceil(CGFloat(count) / 7)
    let totalWidth = 7 * side + 6 * 12 * scale
    return ReactionGrid(itemSide: side, pitch: pitch,
      // The design's 12pt leading inset is fixed; the remaining fractional
      // point is left at the trailing edge after the seven columns fit.
      left: min(12, max(0, (width - totalWidth) / 2)),
      headerHeight: 8 + side + 16,
      contentHeight: max(0, rows * side + max(0, rows - 1) * 12 * scale))
  }

  static func expanded(in allowed: CGRect, source: CGRect, preferredTop: CGFloat? = nil, panelHeight: CGFloat) -> Frames {
    guard allowed.width > 0, allowed.height > 0 else { return empty(at: allowed.origin) }
    let gap = min(8, allowed.height * 0.04)
    let reactionsHeight = min(max(0, panelHeight), allowed.height * 0.55)
    let previewHeight = min(max(1, source.height), max(0, allowed.height - reactionsHeight - gap))
    let total = reactionsHeight + gap + previewHeight
    let top = clamp(preferredTop ?? (source.minY - reactionsHeight - gap),
                    allowed.minY, max(allowed.minY, allowed.maxY - total))
    let panelWidth = min(378, allowed.width)
    let previewWidth = min(max(1, source.width), allowed.width)
    return Frames(
      preview: CGRect(x: clamp(source.minX, allowed.minX, allowed.maxX - previewWidth),
                      y: top + reactionsHeight + gap, width: previewWidth, height: previewHeight),
      reactions: CGRect(x: allowed.midX - panelWidth / 2, y: top, width: panelWidth, height: reactionsHeight),
      actions: CGRect(origin: allowed.origin, size: .zero)
    )
  }

  private static func empty(at point: CGPoint) -> Frames {
    let rect = CGRect(origin: point, size: .zero)
    return Frames(preview: rect, reactions: rect, actions: rect)
  }

  private static func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
    min(max(value, lower), max(lower, upper))
  }
}

/// Owns presentation geometry and keyboard observation only; the controller owns message actions.
final class NEMessageMenuOverlay: UIView {
  enum Presentation {
    case messageActions
    case reactionsOnly
  }

  var presentation: Presentation = .messageActions
  var relayout: ((CGRect) -> Void)?
  var showsSecondaryActions = false
  var showsExpandedReactions = false
  var expandedContentHeight: CGFloat = 0
  private var lastAllowed: CGRect?

  override init(frame: CGRect) {
    super.init(frame: frame)
    // Create the guide before attachment so the first layout includes a keyboard
    // that was already visible when the menu opened. Its frame is in our space.
    keyboardLayoutGuide.followsUndockedKeyboard = true
    for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardDidChangeFrameNotification,
                 UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged), name: name, object: nil)
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  deinit { NotificationCenter.default.removeObserver(self) }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    lastAllowed = nil
    setNeedsLayout()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    updateMenuLayout()
  }

  func updateMenuLayout(force: Bool = false) {
    guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
    let keyboard = keyboardLayoutGuide.layoutFrame
    guard keyboard.origin.x.isFinite, keyboard.origin.y.isFinite,
          keyboard.width.isFinite, keyboard.height.isFinite else { return }
    let allowed = NEMessageMenuLayout.availableRect(in: bounds, safeInsets: safeAreaInsets, keyboard: keyboard)
    guard force || allowed != lastAllowed else { return }
    lastAllowed = allowed
    relayout?(allowed)
  }

  @objc private func keyboardChanged() {
    // Notifications may originate in another scene. Only our attached guide
    // supplies geometry; a notification merely invalidates the current layout.
    setNeedsLayout()
  }
}
