import UIKit
import NEChatCoreKitOS

enum NEChatMessageReceiptState: Equatable {
  case unread
  case partial(read: Int, total: Int)
  case read
}

/// Sixteen-point receipt: ring/progress for unread or partial state, and an exported check for read state.
/// The invisible group hit area expands away from the bubble without consuming layout width.
final class NEChatMessageReceiptView: UIControl {
  private let ring = CAShapeLayer()
  private let progress = CAShapeLayer()
  private let progressMask = CAShapeLayer()
  private let check = UIImageView(image: UIImage(named: "receipt_read", in: NEAssets.bundle, compatibleWith: nil)?.withRenderingMode(.alwaysTemplate))
  private var receiptState: NEChatMessageReceiptState = .unread
  private var isGroup = false
  var onTap: (() -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    layer.addSublayer(ring)
    layer.addSublayer(progress)
    check.contentMode = .scaleAspectFit
    check.isUserInteractionEnabled = false
    addSubview(check)
    isAccessibilityElement = true
    addTarget(self, action: #selector(tapped), for: .touchUpInside)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override var intrinsicContentSize: CGSize { CGSize(width: 16, height: 16) }

  func configure(state: NEChatMessageReceiptState?, color: UIColor, track: UIColor, isGroup: Bool,
                 progressFill: UIColor? = nil) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    isHidden = state == nil
    self.receiptState = state ?? .unread
    self.isGroup = isGroup
    isUserInteractionEnabled = isGroup && state != nil && receiptState != .read
    accessibilityTraits = isUserInteractionEnabled ? .button : .image
    ring.strokeColor = color.cgColor
    ring.fillColor = track.cgColor
    ring.lineWidth = 1
    progress.fillColor = (progressFill ?? color).cgColor
    progress.strokeColor = color.cgColor
    progress.lineWidth = 4
    progressMask.fillColor = UIColor.white.cgColor
    progressMask.strokeColor = nil
    clearProgress()
    ring.isHidden = state == nil || receiptState == .read
    check.isHidden = state == nil || receiptState != .read
    check.tintColor = color
    switch self.receiptState {
    case .read:
      accessibilityLabel = NEL10n.text("chat_read")
    case let .partial(read, total):
      accessibilityLabel = NEL10n.format("read_members", read) + ", " + NEL10n.format("unread_members", max(0, total - read))
    case .unread:
      accessibilityLabel = NEL10n.text("chat_unread")
    }
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let canvas = CGRect(origin: .zero, size: bounds.size)
    let center = CGPoint(x: canvas.midX, y: canvas.midY)
    ring.frame = bounds
    progress.frame = bounds
    progressMask.frame = canvas
    ring.path = UIBezierPath(ovalIn: CGRect(x: center.x - 5.5, y: center.y - 5.5, width: 11, height: 11)).cgPath
    ring.isHidden = receiptState == .read
    check.isHidden = receiptState != .read
    check.frame = bounds
    if case let .partial(read, total) = receiptState, total > 0 {
      let fraction = min(1, max(0, CGFloat(read) / CGFloat(total)))
      let path = UIBezierPath()
      path.move(to: center)
      path.addArc(withCenter: center, radius: 4, startAngle: -.pi / 2,
                  endAngle: -.pi / 2 + 2 * .pi * fraction, clockwise: true)
      path.close()
      progress.path = path.cgPath
      // SVG inside stroke: clip the centered four-point stroke to the same
      // sector, retaining exactly its inner two points without growing the wedge.
      progressMask.path = path.cgPath
      progress.mask = progressMask
      progress.isHidden = false
    } else {
      clearProgress()
    }
  }

  private func clearProgress() {
    progress.path = nil
    progress.mask = nil
    progress.isHidden = true
    progressMask.path = nil
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    guard !isHidden, isGroup else { return super.point(inside: point, with: event) }
    let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
    let target = CGRect(x: rtl ? 0 : -28, y: -14, width: 44, height: 44)
    return target.contains(point)
  }

  @objc private func tapped() { if isUserInteractionEnabled { onTap?() } }
}
