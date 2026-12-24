import SwiftUI
import NEChatCoreKitOS
import UIKit
import Combine

/// A UIKit projection of the same semantic tokens used by the surrounding SwiftUI page.
fileprivate struct NEUIKitMessagePalette: Equatable {
  let incoming: UIColor
  let incomingText: UIColor
  let outgoing: UIColor
  let outgoingText: UIColor
  let secondary: UIColor
  let surface: UIColor
  let separator: UIColor
  let accent: UIColor
  let danger: UIColor
  let readReceipt: UIColor
  let readReceiptFill: UIColor
  let readReceiptTrack: UIColor
  let quote: UIColor
  let mergedForwardAccent: UIColor
  let messageFont: UIFont
  let messageQuoteFont: UIFont
  let replyPlayIcon: NESkinToken.NEIcon
  let sendFailureIcon: NESkinToken.NEIcon
  let menuIcons: NESkinToken.Icons
  let noticeFont: UIFont
  let reactionSelectionBorder: UIColor
  let reactionIcon: UIColor
  let mentionIncomingFill: UIColor
  let mentionIncomingText: UIColor
  let mentionOutgoingFill: UIColor
  let mentionOutgoingText: UIColor

  init(_ skin: NESkinToken = NESkin.default.token) {
    incoming = UIColor(skin.colors.bubbleIn)
    incomingText = UIColor(skin.colors.bubbleInText)
    outgoing = UIColor(skin.colors.bubbleOut)
    outgoingText = UIColor(skin.colors.bubbleOutText)
    secondary = UIColor(skin.colors.textSecondary)
    surface = UIColor(skin.colors.surface)
    separator = UIColor(skin.colors.separator)
    accent = UIColor(skin.colors.accent)
    danger = UIColor(skin.colors.danger)
    readReceipt = UIColor(skin.messageReceiptStroke)
    readReceiptFill = UIColor(skin.colors.readReceipt)
    readReceiptTrack = UIColor(skin.colors.readReceiptTrack)
    quote = UIColor(skin.colors.bubbleQuote)
    mergedForwardAccent = UIColor(skin.mergedForwardAccent)
    messageFont = skin.fonts.message
    messageQuoteFont = skin.fonts.messageQuote
    replyPlayIcon = skin.icons.play
    sendFailureIcon = skin.icons.messageSendFailure
    menuIcons = skin.icons
    noticeFont = skin.messageNoticeFont
    reactionSelectionBorder = UIColor(skin.reactionSelectionBorder)
    reactionIcon = UIColor(skin.reactionIcon)
    mentionIncomingFill = UIColor(skin.mentionIncomingFill)
    mentionIncomingText = UIColor(skin.mentionIncomingText)
    mentionOutgoingFill = UIColor(skin.mentionOutgoingFill)
    mentionOutgoingText = UIColor(skin.mentionOutgoingText)
  }
}

/// One send-state surface for text and attachments. It never consumes a table
/// accessory column or contributes a footer row to the message's height.
final class NEMessageSendingStatusView: UIButton {
  private let indicator = UIActivityIndicatorView(style: .medium)
  private var anchorConstraints: [NSLayoutConstraint] = []
  private weak var bodyAnchor: UIView?
  private var anchorsSelection = false
  private(set) var sendState = NEChatMessageSendState.sent
  var onRetry: (() -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    translatesAutoresizingMaskIntoConstraints = false
    isHidden = true
    adjustsImageWhenDisabled = false
    imageView?.contentMode = .scaleAspectFit
    indicator.translatesAutoresizingMaskIntoConstraints = false
    indicator.isUserInteractionEnabled = false
    addSubview(indicator)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: 22),
      heightAnchor.constraint(equalToConstant: 22),
      indicator.centerXAnchor.constraint(equalTo: centerXAnchor),
      indicator.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
    addTarget(self, action: #selector(retry), for: .touchUpInside)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func anchor(to body: UIView, isSelecting: Bool) {
    guard bodyAnchor !== body || anchorsSelection != isSelecting else { return }
    NSLayoutConstraint.deactivate(anchorConstraints)
    bodyAnchor = body
    anchorsSelection = isSelecting
    anchorConstraints = [
      trailingAnchor.constraint(equalTo: body.leadingAnchor, constant: -8),
      isSelecting ? centerYAnchor.constraint(equalTo: body.bottomAnchor, constant: -12)
        : centerYAnchor.constraint(equalTo: body.centerYAnchor),
    ]
    NSLayoutConstraint.activate(anchorConstraints)
  }

  fileprivate func configure(_ message: NEChatMessageItem, isSelecting: Bool,
                             allowsStatus: Bool, palette: NEUIKitMessagePalette) {
    sendState = message.sendState
    accessibilityIdentifier = "message.sendStatus.\(message.id)"
    indicator.accessibilityIdentifier = "message.sending.\(message.id)"
    indicator.stopAnimating()
    setImage(nil, for: .normal)
    isEnabled = false
    isHidden = !allowsStatus || !message.isSelf || message.kind == .call
      || message.kind == .tip || message.kind == .notification || sendState == .sent
    accessibilityLabel = nil
    guard !isHidden else { return }
    switch sendState {
    case .sending:
      indicator.color = palette.secondary
      indicator.startAnimating()
      accessibilityLabel = NEL10n.text("chat_sending")
    case .failed, .rejected:
      let image = NEAssets.templateImage(for: palette.sendFailureIcon, size: 21,
        displayScale: window?.screen.scale ?? traitCollection.displayScale)
      setImage(image, for: .normal)
      // A failed result always uses the danger-colored exclamation mark.
      // Retry eligibility remains distinct for local failures and rejection.
      tintColor = palette.danger
      isEnabled = sendState == .failed && !isSelecting
      accessibilityLabel = NEL10n.text(sendState == .failed ? "action_resend" : "common_failed")
    case .sent: break
    }
  }

  func reset() {
    indicator.stopAnimating()
    setImage(nil, for: .normal)
    isHidden = true
    isEnabled = false
    sendState = .sent
    onRetry = nil
  }

  @objc private func retry() {
    guard !isHidden, isEnabled, sendState == .failed, let onRetry else { return }
    // The Store synchronously changes failed -> sending before dispatching.
    // A permission check may decline the action without a new snapshot, so the
    // view must not create its own permanent disabled state on a no-op.
    onRetry()
  }
}

fileprivate enum NEUIKitNoticeTextStyle {
  static func attributes(font: UIFont, color: UIColor,
                         lineBreakMode: NSLineBreakMode = .byWordWrapping) -> [NSAttributedString.Key: Any] {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    paragraph.minimumLineHeight = NEMessageNoticeMetrics.lineHeight
    // The design sets a minimum rhythm; fallback Emoji and RTL glyphs may
    // require taller natural line fragments and must not be clipped to it.
    paragraph.lineBreakMode = lineBreakMode
    return [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
  }
}

/// Measured, shared reaction surface for text and attachment cells. Its only
/// state is the rendered snapshot; all SDK mutation stays in the existing store.
@MainActor
final class NEMessageReactionView: UIView {
  private var buttons: [NEMessageReactionButton] = []
  private var maximumWidth: CGFloat = 271 // 279pt content width minus 4pt side padding.

  fileprivate func containsButton(at point: CGPoint, in cell: UIView) -> Bool {
    buttons.contains { NEMessageHitGeometry.contains(point, in: cell, view: $0) }
  }

  func setAvailableWidth(_ width: CGFloat) {
    let resolved = min(271, max(32, width))
    guard abs(resolved - maximumWidth) > 0.5 else { return }
    maximumWidth = resolved
    invalidateIntrinsicContentSize()
    setNeedsLayout()
  }

  fileprivate func configure(indices: [Int], selected: Set<Int>,
                             receivedGroups: [NEUnicodeReactionGroup] = [], accountId: String? = NEAccountContext.accountId,
                             palette: NEUIKitMessagePalette,
                             onReact: @escaping (Int) -> Void, onAdd: @escaping () -> Void) {
    buttons.forEach { $0.removeFromSuperview() }
    buttons.removeAll()
    isHidden = indices.isEmpty && receivedGroups.isEmpty
    guard !isHidden else { invalidateIntrinsicContentSize(); return }
    let counts = Dictionary(grouping: indices, by: { $0 }).mapValues(\.count)
    // The store supplies earliest-comment ordering; retain first-seen order.
    var seen: Set<Int> = []
    let ordered = indices.filter { seen.insert($0).inserted }
    for index in ordered {
      let button = NEMessageReactionButton(index: index, count: counts[index] ?? 0,
                                           selected: selected.contains(index), palette: palette)
      button.addAction(UIAction { _ in onReact(index) }, for: .touchUpInside)
      buttons.append(button)
    }
    for group in receivedGroups {
      let button = NEMessageReactionButton(index: nil, count: group.count,
        selected: accountId.map { group.isSelected(by: $0) } ?? false,
        palette: palette, receivedGroup: group)
      buttons.append(button)
    }
    let add = NEMessageReactionButton(index: nil, count: 0, selected: false, palette: palette)
    add.addAction(UIAction { _ in onAdd() }, for: .touchUpInside)
    // Add is always the first item, regardless of the message's sending side.
    buttons.insert(add, at: 0)
    buttons.forEach { addSubview($0) }
    invalidateIntrinsicContentSize()
    setNeedsLayout()
  }

  private func rows(for width: CGFloat) -> [[NEMessageReactionButton]] {
    var result: [[NEMessageReactionButton]] = []
    var current: [NEMessageReactionButton] = []
    var used: CGFloat = 0
    for button in buttons {
      let itemWidth = min(button.measuredWidth, width)
      let next = used + (current.isEmpty ? 0 : 4) + itemWidth
      if !current.isEmpty, next > width + 0.001 {
        result.append(current)
        current = []
        used = 0
      }
      used += (current.isEmpty ? 0 : 4) + itemWidth
      current.append(button)
    }
    if !current.isEmpty { result.append(current) }
    return result
  }

  private func rowWidth(_ row: [NEMessageReactionButton], available: CGFloat) -> CGFloat {
    row.reduce(0) { $0 + min($1.measuredWidth, available) } + CGFloat(max(0, row.count - 1)) * 4
  }

  override var intrinsicContentSize: CGSize {
    guard !isHidden, !buttons.isEmpty else { return .zero }
    let lines = rows(for: maximumWidth)
    let width = lines.map { rowWidth($0, available: maximumWidth) }.max() ?? 0
    return CGSize(width: width, height: CGFloat(lines.count) * 32 + CGFloat(max(0, lines.count - 1)) * 4)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 0 else { return }
    let available = min(maximumWidth, bounds.width)
    for (line, row) in rows(for: available).enumerated() {
      // Every wrapped row shares the physical left edge. Each button retains
      // its own localized glyph/count layout in RTL.
      var x: CGFloat = 0
      for button in row {
        let itemWidth = min(button.measuredWidth, available)
        button.frame = CGRect(x: x, y: CGFloat(line) * 36, width: itemWidth, height: 32)
        x += itemWidth + 4
      }
    }
  }
}

/// UIButton remains the accessibility and interaction surface, while separate
/// glyph/count labels avoid the system button's selected tint and title compression.
@MainActor
private final class NEMessageReactionButton: UIButton {
  private let emojiImage = UIImageView()
  private let countLabel = UILabel()
  private let addGlyph = UIImageView()
  private let selectionRing = CALayer()
  let measuredWidth: CGFloat

  fileprivate init(index: Int?, count: Int, selected: Bool, palette: NEUIKitMessagePalette,
                   receivedGroup: NEUnicodeReactionGroup? = nil) {
    let countText: String
    if count <= 1 { countText = "" }
    else if count >= 1_000_000 { countText = "\(count / 1_000_000)m" }
    else if count >= 1_000 { countText = "\(count / 1_000)k" }
    else { countText = "\(count)" }
    let countFont = UIFont(name: "PingFangSC-Semibold", size: 13) ?? .systemFont(ofSize: 13, weight: .semibold)
    let countWidth = (countText as NSString).size(withAttributes: [.font: countFont]).width.rounded()
    measuredWidth = countText.isEmpty ? 32 : 7 + 18 + 4 + countWidth + 7
    super.init(frame: .zero)
    backgroundColor = palette.incoming
    layer.cornerRadius = 16
    layer.borderWidth = selected ? 1 : 3
    layer.borderColor = palette.surface.cgColor
    isSelected = selected
    adjustsImageWhenHighlighted = false
    selectionRing.cornerRadius = 15
    selectionRing.borderWidth = 2
    selectionRing.borderColor = palette.reactionSelectionBorder.cgColor
    selectionRing.isHidden = !selected
    layer.addSublayer(selectionRing)
    emojiImage.contentMode = .scaleAspectFit
    emojiImage.accessibilityIdentifier = "message.reaction.glyph"
    countLabel.font = countFont
    countLabel.lineBreakMode = .byClipping
    countLabel.textColor = palette.incomingText
    countLabel.text = countText
    addGlyph.tintColor = palette.reactionIcon
    addGlyph.contentMode = .scaleAspectFit
    for view in [emojiImage, countLabel, addGlyph] {
      view.isUserInteractionEnabled = false
      view.isAccessibilityElement = false
      addSubview(view)
    }
    if let group = receivedGroup {
      let glyph = group.emoji ?? "?"
      let rendered = NEUnicodeEmojiRenderer.image(for: glyph)
      emojiImage.image = group.emoji == nil ? rendered.withRenderingMode(.alwaysTemplate) : rendered
      emojiImage.tintColor = palette.incomingText
      accessibilityIdentifier = "message.reaction.received.\(group.id)"
      accessibilityLabel = "\(group.emoji ?? NEL10n.text("reaction_unknown")), \(count)"
      // No action is installed. Keep the same full-color selected appearance
      // while exposing the read-only state to accessibility.
      isEnabled = false
      adjustsImageWhenDisabled = false
      accessibilityTraits.insert(.notEnabled)
    } else if let index {
      let emoji = NEUIKitMessageListController.emoji(index)
      emojiImage.image = NEEmojiCatalog.image(forReactionIndex: index)
      let title = NSMutableAttributedString(string: emoji, attributes: [.font: UIFont.systemFont(ofSize: 18)])
      if !countText.isEmpty {
        title.append(NSAttributedString(string: " \(countText)", attributes: [.font: countFont, .foregroundColor: palette.incomingText]))
      }
      setAttributedTitle(title, for: .normal)
      accessibilityIdentifier = "message.reaction.\(index)"
      accessibilityLabel = "\(emoji), \(count)"
    } else {
      addGlyph.image = Self.addReactionImage
      accessibilityIdentifier = "message.reaction.add"
      accessibilityLabel = NEL10n.text("chat_emoji_all")
    }
    if selected { accessibilityTraits.insert(.selected) }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  /// Reuse the current skin's smile outline, adding the small stroke badge from
  /// the design. `face.smiling.badge.plus` is not a valid SF Symbol on iOS.
  private static let addReactionImage: UIImage = {
    let smile = UIImage(named: "input_emoji", in: NEAssets.bundle, compatibleWith: nil)
      ?? UIImage(systemName: "face.smiling")
    let image = UIGraphicsImageRenderer(size: CGSize(width: 18, height: 18)).image { context in
      smile?.draw(in: CGRect(x: 0, y: 0, width: 18, height: 18))
      context.cgContext.clear(CGRect(x: 10.5, y: 0, width: 7.5, height: 7))
      UIColor.black.setStroke()
      let plus = UIBezierPath()
      plus.lineWidth = 1.5
      plus.lineCapStyle = .round
      plus.move(to: CGPoint(x: 11.5, y: 3.5))
      plus.addLine(to: CGPoint(x: 16.5, y: 3.5))
      plus.move(to: CGPoint(x: 14, y: 1))
      plus.addLine(to: CGPoint(x: 14, y: 6))
      plus.stroke()
    }
    return image.withRenderingMode(.alwaysTemplate)
  }()

  override func layoutSubviews() {
    super.layoutSubviews()
    titleLabel?.isHidden = true
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    selectionRing.frame = bounds.insetBy(dx: 1, dy: 1)
    CATransaction.commit()
    let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
    let emojiX: CGFloat = countLabel.text?.isEmpty == false ? 7 : (bounds.width - 18) / 2
    emojiImage.frame = CGRect(x: rtl ? bounds.width - emojiX - 18 : emojiX, y: 7, width: 18, height: 18)
    let countWidth = max(0, bounds.width - 36)
    countLabel.frame = CGRect(x: rtl ? 7 : 29, y: 7, width: countWidth, height: 18)
    addGlyph.frame = CGRect(x: (bounds.width - 18) / 2, y: 7, width: 18, height: 18)
  }
}

fileprivate protocol NEUIKitThemedMessageCell: AnyObject {
  var palette: NEUIKitMessagePalette { get set }
}

fileprivate protocol NEUIKitAvatarMessageCell: AnyObject {
  var avatar: UIImageView { get }
}

@MainActor
fileprivate protocol NEUIKitMessageHitCell: AnyObject {
  func containsMessageContent(at point: CGPoint) -> Bool
}

/// Message actions use visible content geometry, independently of the full-width
/// row and of contentView interaction being disabled during native selection.
@MainActor
fileprivate enum NEMessageHitGeometry {
  static func contains(_ point: CGPoint, in cell: UIView, view: UIView) -> Bool {
    var current: UIView? = view
    while let candidate = current, candidate !== cell {
      guard !candidate.isHidden, candidate.alpha > 0.01 else { return false }
      current = candidate.superview
    }
    guard current === cell, !cell.isHidden, cell.alpha > 0.01 else { return false }
    return view.bounds.contains(view.convert(point, from: cell))
  }

  static func isControl(_ view: UIView?, before ancestor: UIView) -> Bool {
    var current = view
    while let candidate = current, candidate !== ancestor {
      if candidate is UIControl { return true }
      current = candidate.superview
    }
    return false
  }

  static func isNativeEditingControl(at point: CGPoint, in cell: UITableViewCell) -> Bool {
    // UIKit's visible editing control can disable its own interaction while the
    // cell handles selection. Hit-testing then returns the cell, so use the
    // control's actual visible bounds rather than treating the editing gutter
    // as a message target.
    func containsEditingControl(_ view: UIView) -> Bool {
      guard view !== cell.contentView else { return false }
      if let accessory = cell.accessoryView,
         view === accessory || view.isDescendant(of: accessory) { return false }
      if view is UIControl, contains(point, in: cell, view: view) {
        return true
      }
      return view.subviews.contains(where: containsEditingControl)
    }
    return cell.subviews.contains(where: containsEditingControl)
  }
}

fileprivate protocol NEUIKitTransferMessageCell: AnyObject {
  func updateTransferProgress(upload: Double?, download: Double?)
}

fileprivate extension UILabel {
  func displayTransferProgress(_ progress: Double?) {
    guard let progress, progress.isFinite, progress >= 0, progress < 1 else {
      text = nil
      isHidden = true
      return
    }
    text = "\(Int(progress * 100))%"
    isHidden = false
  }
}

/// One reusable gesture per avatar; configuring a reused cell replaces its target account.
@MainActor
final class NEMentionAvatarPress: UILongPressGestureRecognizer {
  var onMention: (() -> Void)?
  init(mentionHandler: (() -> Void)? = nil) {
    onMention = mentionHandler
    super.init(target: nil, action: nil)
    minimumPressDuration = 0.5
    addTarget(self, action: #selector(pressed))
  }
  @objc private func pressed() {
    guard state == .began else { return }
    onMention?()
  }
}

enum NEMessageMenuAction: String {
  case reply, forward, delete, unsend, more, back, copy, pin, unpin, select, collect
  case translate, hideTranslation, forwardTranslation, voiceToText, resend

  var titleKey: String {
    switch self {
    case .reply: return "action_reply"
    case .forward: return "action_forward"
    case .delete: return "action_delete"
    case .unsend: return "action_unsend"
    case .more: return "chat_input_more"
    case .back: return "common_back"
    case .copy: return "common_copy"
    case .pin: return "action_pin"
    case .unpin: return "action_unpin"
    case .select: return "common_select"
    case .collect: return "action_collect"
    case .translate: return "action_translate"
    case .hideTranslation: return "action_hide_translation"
    case .forwardTranslation: return "action_forward_translation"
    case .voiceToText: return "action_voice_to_text"
    case .resend: return "action_resend"
    }
  }

  func icon(in icons: NESkinToken.Icons) -> NESkinToken.NEIcon {
    switch self {
    case .reply: return icons.reply
    case .forward, .forwardTranslation: return icons.forward
    case .delete: return icons.delete
    case .unsend: return icons.unsend
    case .more: return icons.messageMore
    case .back: return icons.back
    case .copy: return icons.copy
    case .pin, .unpin: return icons.messageMark
    case .select: return icons.messageSelect
    case .collect: return NESkinToken.NEIcon(system: "bookmark")
    case .translate, .hideTranslation: return icons.translate
    case .voiceToText: return NESkinToken.NEIcon(system: "text.bubble")
    case .resend: return NESkinToken.NEIcon(system: "arrow.clockwise")
    }
  }
}

enum NEMessageMenuProjection {
  /// The first level has fixed semantic slots. Unsupported actions disappear;
  /// secondary capabilities never move up to fill the missing slots.
  static func primary(for message: NEChatMessageItem) -> [NEMessageMenuAction] {
    guard message.kind != .notification, message.kind != .tip else { return [] }
    let ready = message.sendState == .sent
    let canCopy = message.kind == .text && !message.text.isEmpty
    return [.reply, .forward, .copy, .unsend, .more].filter { action in
      switch action {
      case .reply: return ready && message.kind != .call
      case .forward: return ready && message.kind != .audio && message.kind != .call
      case .copy: return canCopy
      case .unsend: return ready && message.isSelf && message.kind != .call
      case .more: return true
      default: return false
      }
    }
  }

  static func initial(for message: NEChatMessageItem, pinned: Bool, translated: Bool) -> [NEMessageMenuAction] {
    let entries = primary(for: message)
    return entries == [.more] ? secondary(for: message, pinned: pinned, translated: translated) : entries
  }

  static func secondary(for message: NEChatMessageItem, pinned: Bool, translated: Bool) -> [NEMessageMenuAction] {
    guard message.kind != .notification, message.kind != .tip else { return [] }
    if message.sendState != .sent {
      var entries: [NEMessageMenuAction] = message.sendState == .failed ? [.resend] : []
      entries += [.delete, .select]
      return entries
    }
    if message.kind == .call { return [.delete, .select] }
    // Translation and transcription are deferred for this release, including
    // when a retained Store or embedding caller supplies an older result.
    return [.delete, pinned ? .unpin : .pin, .select, .collect]
  }
}

struct NEUIKitMessageActions {
  var react: (NEChatMessageItem, Int) -> Void
  var reply: (NEChatMessageItem) -> Void
  var forward: (NEChatMessageItem) -> Void
  var copy: (NEChatMessageItem) -> Void
  var delete: (NEChatMessageItem) -> Void
  var revoke: (NEChatMessageItem) -> Void
  var previewImages: ([URL], Int) -> Void
  var playAudio: (NEChatMessageItem) -> Void
  var playVideo: (NEChatMessageItem) -> Void
  var openFile: (NEChatMessageItem) -> Void
  var openMerged: (NEChatMessageItem) -> Void
  var openProfile: (String) -> Void
  var copyMessage: (NEChatMessageItem) -> Void
  var selectMessage: (NEChatMessageItem) -> Void
  var openEmojiPicker: () -> Void
  var pin: (NEChatMessageItem) -> Void
  var unpin: (NEChatMessageItem) -> Void
  var collect: (NEChatMessageItem) -> Void
  var translate: ((NEChatMessageItem) -> Void)? = nil
  var hideTranslation: ((NEChatMessageItem) -> Void)? = nil
  var forwardTranslation: ((NEChatMessageItem) -> Void)? = nil
  var voiceToText: ((NEChatMessageItem) -> Void)? = nil
  var resend: (NEChatMessageItem) -> Void
  var call: (NEChatMessageItem) -> Void
  var jumpToReply: (String) -> Void
  var readDetail: (NEChatMessageItem) -> Void
  var mentionUser: ((String) -> Void)? = nil
  var reedit: ((NEChatMessageItem) -> Void)? = nil
  var backgroundTap: (() -> Void)? = nil
  var audioWaveform: ((NEChatMessageItem) async -> [CGFloat]?)? = nil
}

struct NEUIKitMessageList: UIViewControllerRepresentable {
  @Environment(\.neSkin) private var skin
  @Environment(\.locale) private var locale
  @Environment(\.layoutDirection) private var layoutDirection
  let messages: [NEChatMessageItem]
  let reactions: [String: [Int]]
  var ownReactions: [String: Set<Int>] = [:]
  var receivedReactionGroups: [String: [NEUnicodeReactionGroup]] = [:]
  let showsAvatars: Bool
  let avatars: [String: URL]
  let names: [String: String]
  let isSelecting: Bool
  let selectedIds: Set<String>
  let hasMore: Bool
  let hasMoreNewer: Bool
  let playingMessageId: String?
  let scrollTarget: String?
  let pinnedIds: Set<String>
  var pinnedOperators: [String: String] = [:]
  let translations: [String: String]
  let readMap: [String: Bool]
  let readCounts: [String: Int]
  let readTotals: [String: Int]
  let readReceiptsEnabled: Bool
  var showP2PMessageStatus = true
  var showTeamMessageStatus = true
  var maxReadingNum = 200
  var teamMemberCount = 0
  let fontScale: CGFloat
  let bottomObstruction: CGFloat
  let uploadProgress: [String: Double]
  let downloadProgress: [String: Double]
  let onLoadMore: () -> Void
  let onLoadMoreNewer: () -> Void
  let onScrolled: (Bool) -> Void
  let onToggleSelection: (String) -> Void
  var actions: NEUIKitMessageActions? = nil
  var isReadOnly = false
  var allowsMessageInteractions = true
  var audioPlayback: NEAudioPlaybackMeter? = nil

  init(messages: [NEChatMessageItem], reactions: [String: [Int]],
       ownReactions: [String: Set<Int>] = [:],
       receivedReactionGroups: [String: [NEUnicodeReactionGroup]] = [:],
       showsAvatars: Bool, avatars: [String: URL], names: [String: String],
       isSelecting: Bool, selectedIds: Set<String>, hasMore: Bool,
       hasMoreNewer: Bool = false, playingMessageId: String?, scrollTarget: String?,
       pinnedIds: Set<String>, pinnedOperators: [String: String] = [:],
       translations: [String: String], readMap: [String: Bool], readCounts: [String: Int],
       readTotals: [String: Int], readReceiptsEnabled: Bool,
       showP2PMessageStatus: Bool = true, showTeamMessageStatus: Bool = true,
       maxReadingNum: Int = 200, teamMemberCount: Int = 0, fontScale: CGFloat,
       bottomObstruction: CGFloat, uploadProgress: [String: Double],
       downloadProgress: [String: Double], onLoadMore: @escaping () -> Void,
       onLoadMoreNewer: @escaping () -> Void = {}, onScrolled: @escaping (Bool) -> Void,
       onToggleSelection: @escaping (String) -> Void, actions: NEUIKitMessageActions? = nil,
       isReadOnly: Bool = false, allowsMessageInteractions: Bool = true,
       audioPlayback: NEAudioPlaybackMeter? = nil) {
    self.messages = messages
    self.reactions = reactions
    self.ownReactions = ownReactions
    self.receivedReactionGroups = receivedReactionGroups
    self.showsAvatars = showsAvatars
    self.avatars = avatars
    self.names = names
    self.isSelecting = isSelecting
    self.selectedIds = selectedIds
    self.hasMore = hasMore
    self.hasMoreNewer = hasMoreNewer
    self.playingMessageId = playingMessageId
    self.scrollTarget = scrollTarget
    self.pinnedIds = pinnedIds
    self.pinnedOperators = pinnedOperators
    self.translations = translations
    self.readMap = readMap
    self.readCounts = readCounts
    self.readTotals = readTotals
    self.readReceiptsEnabled = readReceiptsEnabled
    self.showP2PMessageStatus = showP2PMessageStatus
    self.showTeamMessageStatus = showTeamMessageStatus
    self.maxReadingNum = maxReadingNum
    self.teamMemberCount = teamMemberCount
    self.fontScale = fontScale
    self.bottomObstruction = bottomObstruction
    self.uploadProgress = uploadProgress
    self.downloadProgress = downloadProgress
    self.onLoadMore = onLoadMore
    self.onLoadMoreNewer = onLoadMoreNewer
    self.onScrolled = onScrolled
    self.onToggleSelection = onToggleSelection
    self.actions = actions
    self.isReadOnly = isReadOnly
    self.allowsMessageInteractions = allowsMessageInteractions
    self.audioPlayback = audioPlayback
  }

  func makeUIViewController(context: Context) -> NEUIKitMessageListController {
    let controller = NEUIKitMessageListController()
    controller.setLayoutDirection(isRTL: layoutDirection == .rightToLeft)
    controller.palette = NEUIKitMessagePalette(skin)
    controller.localeIdentifier = locale.identifier
    controller.actions = actions
    controller.isReadOnly = isReadOnly
    controller.allowsMessageInteractions = allowsMessageInteractions
    controller.ownReactions = ownReactions
    controller.reactions = reactions
    controller.receivedReactionGroups = receivedReactionGroups
    controller.showsAvatars = showsAvatars
    controller.avatars = avatars
    controller.names = names
    controller.isSelecting = isSelecting
    controller.selectedIds = selectedIds
    controller.hasMore = hasMore
    controller.hasMoreNewer = hasMoreNewer
    controller.playingMessageId = playingMessageId
    controller.audioPlayback = audioPlayback
    controller.pinnedIds = pinnedIds
    controller.pinnedOperators = pinnedOperators
    controller.translations = translations
    controller.readMap = readMap
    controller.readCounts = readCounts
    controller.readTotals = readTotals
    controller.readReceiptsEnabled = readReceiptsEnabled
    controller.showP2PMessageStatus = showP2PMessageStatus
    controller.showTeamMessageStatus = showTeamMessageStatus
    controller.maxReadingNum = maxReadingNum
    controller.teamMemberCount = teamMemberCount
    controller.fontScale = fontScale
    controller.setBottomObstruction(bottomObstruction)
    controller.uploadProgress = uploadProgress
    controller.downloadProgress = downloadProgress
    controller.onLoadMore = onLoadMore
    controller.onLoadMoreNewer = onLoadMoreNewer
    controller.onScrolled = onScrolled
    controller.onToggleSelection = onToggleSelection
    controller.messages = messages
    controller.setLayoutDirection(isRTL: layoutDirection == .rightToLeft)
    controller.scroll(to: scrollTarget)
    return controller
  }

  func updateUIViewController(_ controller: NEUIKitMessageListController, context: Context) {
    let palette = NEUIKitMessagePalette(skin)
    let structureChanged = controller.isRightToLeft != (layoutDirection == .rightToLeft)
      || controller.palette != palette || controller.localeIdentifier != locale.identifier
      || controller.isReadOnly != isReadOnly || controller.allowsMessageInteractions != allowsMessageInteractions
      || controller.showsAvatars != showsAvatars
      || controller.hasMore != hasMore || controller.hasMoreNewer != hasMoreNewer || controller.isSelecting != isSelecting
      || controller.fontScale != fontScale
    func changedKeys<T: Equatable>(_ old: [String: T], _ new: [String: T]) -> Set<String> {
      Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }
    }
    let changedPeople = changedKeys(controller.avatars, avatars).union(changedKeys(controller.names, names))
    var changedMessages = changedKeys(controller.reactions, reactions)
      .union(changedKeys(controller.ownReactions, ownReactions))
      .union(changedKeys(controller.receivedReactionGroups, receivedReactionGroups))
      .union(changedKeys(controller.translations, translations))
      .union(changedKeys(controller.pinnedOperators, pinnedOperators))
      .union(controller.pinnedIds.symmetricDifference(pinnedIds))
      .union(changedKeys(controller.readMap, readMap))
      .union(changedKeys(controller.readCounts, readCounts))
      .union(changedKeys(controller.readTotals, readTotals))
    let receiptRulesChanged = controller.readReceiptsEnabled != readReceiptsEnabled
      || controller.showP2PMessageStatus != showP2PMessageStatus
      || controller.showTeamMessageStatus != showTeamMessageStatus
      || controller.maxReadingNum != maxReadingNum || controller.teamMemberCount != teamMemberCount
    for message in messages where changedPeople.contains(message.senderId)
      || changedPeople.contains(message.replySenderId) || (receiptRulesChanged && message.isSelf) {
      changedMessages.insert(message.id)
    }
    let previousPlayingId = controller.playingMessageId
    let playingChanged = previousPlayingId != playingMessageId
    let selectionChanged = controller.selectedIds != selectedIds
    controller.palette = palette
    controller.localeIdentifier = locale.identifier
    controller.setLayoutDirection(isRTL: layoutDirection == .rightToLeft)
    controller.actions = actions
    controller.isReadOnly = isReadOnly
    controller.allowsMessageInteractions = allowsMessageInteractions
    controller.ownReactions = ownReactions
    controller.reactions = reactions
    controller.receivedReactionGroups = receivedReactionGroups
    controller.showsAvatars = showsAvatars
    controller.avatars = avatars
    controller.names = names
    controller.isSelecting = isSelecting
    controller.selectedIds = selectedIds
    controller.hasMore = hasMore
    controller.hasMoreNewer = hasMoreNewer
    controller.playingMessageId = playingMessageId
    controller.audioPlayback = audioPlayback
    controller.pinnedIds = pinnedIds
    controller.pinnedOperators = pinnedOperators
    controller.translations = translations
    controller.readMap = readMap
    controller.readCounts = readCounts
    controller.readTotals = readTotals
    controller.readReceiptsEnabled = readReceiptsEnabled
    controller.showP2PMessageStatus = showP2PMessageStatus
    controller.showTeamMessageStatus = showTeamMessageStatus
    controller.maxReadingNum = maxReadingNum
    controller.teamMemberCount = teamMemberCount
    controller.fontScale = fontScale
    controller.setBottomObstruction(bottomObstruction)
    controller.updateTransferProgress(upload: uploadProgress, download: downloadProgress)
    controller.onLoadMore = onLoadMore
    controller.onLoadMoreNewer = onLoadMoreNewer
    controller.onScrolled = onScrolled
    controller.onToggleSelection = onToggleSelection
    if controller.messages != messages {
      controller.update(messages, additionalMessageIds: changedMessages, reconfigureAll: structureChanged,
                        replacingScrollTarget: scrollTarget)
    } else if structureChanged {
      controller.refresh()
    } else {
      if !changedMessages.isEmpty { controller.refresh(messageIds: changedMessages) }
      if selectionChanged { controller.synchronizeSelection() }
    }
    if playingChanged { controller.updatePlayback(from: previousPlayingId) }
    // Resolve an anchor after rebuilding rows; a result can arrive in the same update.
    controller.scroll(to: scrollTarget)
  }
}

private final class NEChatMessageTableView: UITableView, NEKeyboardScrollDismissPolicy {
  var dismissesKeyboardOnScroll: Bool { false }
}

final class NEUIKitMessageListController: UIViewController, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
  fileprivate var palette = NEUIKitMessagePalette()
  var localeIdentifier = ""
  var messages: [NEChatMessageItem] = []
  var actions: NEUIKitMessageActions?
  var isReadOnly = false
  var allowsMessageInteractions = true {
    didSet {
      if !allowsMessageInteractions, oldValue != allowsMessageInteractions, isViewLoaded { dismissMenu() }
    }
  }
  private var effectiveMessageActions: NEUIKitMessageActions? { allowsMessageInteractions ? actions : nil }
  var reactions: [String: [Int]] = [:]
  var ownReactions: [String: Set<Int>] = [:]
  var receivedReactionGroups: [String: [NEUnicodeReactionGroup]] = [:]
  var showsAvatars = false
  var avatars: [String: URL] = [:]
  var names: [String: String] = [:]
  var isSelecting = false {
    didSet {
      guard oldValue != isSelecting, isViewLoaded else { return }
      guard imageGroupTransition == nil else {
        deferImageGroupRender(reconfigureAll: true)
        return
      }
      table.setEditing(isSelecting, animated: false)
    }
  }
  var selectedIds: Set<String> = []
  var hasMore = false
  var hasMoreNewer = false
  var playingMessageId: String?
  var audioPlayback: NEAudioPlaybackMeter? {
    didSet {
      guard oldValue !== audioPlayback else { return }
      audioPlaybackSubscription = nil
      let previousId = audioPlaybackMessageId
      audioPlaybackMessageId = nil
      audioPlaybackLevels = []
      updatePlayback(from: previousId)
      audioPlaybackSubscription = audioPlayback?.publisher.sink { [weak self] snapshot in
        guard let self else { return }
        let previousId = self.audioPlaybackMessageId
        self.audioPlaybackMessageId = snapshot.messageId
        self.audioPlaybackLevels = snapshot.levels
        self.updatePlayback(from: previousId)
      }
    }
  }
  private var audioPlaybackSubscription: AnyCancellable?
  private var audioPlaybackMessageId: String?
  private var audioPlaybackLevels: [CGFloat] = []
  private var activeAudioMessageId: String? {
    audioPlayback == nil ? playingMessageId : audioPlaybackMessageId
  }
  var pinnedIds: Set<String> = []
  var pinnedOperators: [String: String] = [:]
  var translations: [String: String] = [:]
  var readMap: [String: Bool] = [:]
  var readCounts: [String: Int] = [:]
  var readTotals: [String: Int] = [:]
  var readReceiptsEnabled = true
  var showP2PMessageStatus = true
  var showTeamMessageStatus = true
  var maxReadingNum = 200
  var teamMemberCount = 0
  var fontScale: CGFloat = 1
  private(set) var bottomObstruction: CGFloat = 0
  private var bottomContentInset: CGFloat {
    // The last text row already has 2pt below its bubble. Supply the next row's
    // 2pt top edge so the composer keeps the same 4pt gap as consecutive bubbles.
    bottomObstruction > 0 ? bottomObstruction + 2 : 0
  }
  var uploadProgress: [String: Double] = [:]
  var downloadProgress: [String: Double] = [:]
  var isLoadingMore = false
  private var didInitialScroll = false
  private var isPositioningInitial = false
  private var followsLatest = true
  private var viewportIntentGeneration: UInt64 = 0
  private var bottomPositionScheduled = false
  private var followsLatestBeforeMenu: Bool?
  private var hasAppeared = false
  private var animatedImagesVisible = false
  private weak var animatedMenuPreview: UIView?
  var lastScrollTarget: String?
  /// The target may be received before history has rendered its row. Keep it
  /// pending until a rebuilt row can accept the scroll request.
  private var pendingScrollTarget: String?
  /// Prevent duplicate delayed scrolls while retaining the pending target.
  /// Keeping the target pending until the UIKit scroll is issued also blocks
  /// near-bottom updates from scheduling a competing scroll-to-bottom pass.
  private var scheduledScrollTarget: String?
  var onLoadMore: (() -> Void)?
  var onLoadMoreNewer: (() -> Void)?
  var onScrolled: ((Bool) -> Void)?
  private var lastScrolledState = false
  var onToggleSelection: ((String) -> Void)?
  private var expandedGroups: [String: [String]] = [:]
  private final class ImageGroupTransition {
    var cleanup: (@MainActor () -> Void)?

    deinit {
      let cleanup = cleanup
      DispatchQueue.main.async { cleanup?() }
    }
  }
  private var imageGroupTransition: ImageGroupTransition?
  private enum PendingImageGroupScroll {
    case target(String?)
    case latest(String?)
  }
  private struct PendingImageGroupRender {
    var messages: [NEChatMessageItem]?
    var messageIds: Set<String> = []
    var reconfigureAll = false
    var bottomObstruction: CGFloat?
    var scroll: PendingImageGroupScroll?
  }
  private var pendingImageGroupRender: PendingImageGroupRender?
  private var lastLayoutHeight: CGFloat = 0
  private var rows: [Row] = []

  enum Row {
    case loadMore
    case loadMoreNewer
    case date(String)
    case message(NEChatMessageItem)
    case imageGroup([NEChatMessageItem])
    case collapseImageGroup(key: String, outgoing: Bool)
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    animatedImagesVisible = true
    for cell in table.visibleCells { updateAnimatedImagePlayback(in: cell) }
    if let preview = animatedMenuPreview {
      NEAnimatedImageView.setPlaybackEnabled(true, in: preview)
    }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    animatedImagesVisible = false
    NEAnimatedImageView.setPlaybackEnabled(false, in: view)
    if let preview = animatedMenuPreview {
      NEAnimatedImageView.setPlaybackEnabled(false, in: preview)
    }
  }

  private func updateAnimatedImagePlayback(in cell: UITableViewCell) {
    let visible = animatedImagesVisible && cell.alpha > 0
      && table.indexPath(for: cell).map { table.indexPathsForVisibleRows?.contains($0) == true } == true
    NEAnimatedImageView.setPlaybackEnabled(visible, in: cell)
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !hasAppeared else { return }
    hasAppeared = true
    guard !messages.isEmpty else { return }
    if !isReadOnly { scheduleBottomPosition() }
  }

  func update(_ newMessages: [NEChatMessageItem], additionalMessageIds: Set<String> = [],
              reconfigureAll: Bool = false, preservingViewport: Bool = false,
              replacingScrollTarget: String? = nil) {
    let oldMessages = messages
    let outgoingLocalMessageAdded = !isReadOnly && newMessages.contains { item in
      guard item.isSelf, item.isSending, item.id.hasPrefix("local-") else { return false }
      guard let old = oldMessages.first(where: { $0.id == item.id }) else { return true }
      return !old.isSending
    }
    guard imageGroupTransition == nil else {
      deferImageGroupRender(messages: newMessages, messageIds: additionalMessageIds, reconfigureAll: reconfigureAll,
                            scroll: outgoingLocalMessageAdded ? .latest(replacingScrollTarget) : nil)
      return
    }
    let previousRows = rows.map(rowIdentity)
    let oldFirst = messages.first?.id
    let prepended = oldFirst != nil
      && newMessages.first?.id != oldFirst
      && newMessages.contains(where: { $0.id == oldFirst })
    let oldHeight = table.contentSize.height
    let oldOffset = table.contentOffset.y
    let wasNearBottom = oldOffset + table.bounds.height - table.adjustedContentInset.bottom >= oldHeight - 80
    var anchorId: String?
    var anchorTop: CGFloat = 0
    if let visible = table.indexPathsForVisibleRows?.sorted().first {
      for row in visible.row..<min(rows.count, visible.row + 3) {
        if let id = messageId(for: rows[row]) {
          anchorId = id
          anchorTop = table.rectForRow(at: IndexPath(row: row, section: 0)).minY - oldOffset
          break
        }
      }
    }
    let initialPosition = !didInitialScroll && !newMessages.isEmpty
    if initialPosition {
      isPositioningInitial = true
      followsLatest = !isReadOnly && lastScrollTarget == nil
    } else if !isReadOnly, pendingScrollTarget == nil, !prepended, wasNearBottom, !preservingViewport {
      followsLatest = true
    }
    messages = newMessages
    rebuildRows()
    if isViewLoaded, !initialPosition, previousRows == rows.map(rowIdentity),
       table.numberOfRows(inSection: 0) == rows.count, imageGroupTransition == nil {
      let oldById = Dictionary(oldMessages.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
      let changedBodies = Set(newMessages.filter { oldById[$0.id] != $0 }.map(\.id))
      var changed = changedBodies.union(additionalMessageIds)
      // A sender, direction or timestamp change can also change neighbouring identity headers.
      for (index, item) in newMessages.enumerated() where changedBodies.contains(item.id) {
        if index > 0 { changed.insert(newMessages[index - 1].id) }
        if index + 1 < newMessages.count { changed.insert(newMessages[index + 1].id) }
      }
      reconfigureVisibleRows(messageIds: reconfigureAll ? nil : changed)
    } else { reload() }
    table.layoutIfNeeded()
    // Resolve an anchor after rows have been rebuilt. The initial view-load
    // pass can receive its scroll request before the table has any rows.
    attemptPendingScroll()
    if initialPosition {
      didInitialScroll = true
      if isReadOnly {
        isPositioningInitial = false
        table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: false)
      } else { scheduleBottomPosition() }
      return
    }
    if outgoingLocalMessageAdded {
      // An explicit local send takes the viewport to the newest row even when
      // the user was reading older history. Incoming/history updates retain the
      // existing near-bottom behavior below.
      viewportIntentGeneration &+= 1
      lastScrollTarget = replacingScrollTarget
      pendingScrollTarget = nil
      scheduledScrollTarget = nil
      followsLatest = true
      isPositioningInitial = false
      if followsLatestBeforeMenu != nil { followsLatestBeforeMenu = true }
      bottomPositionScheduled = false
      table.layoutIfNeeded()
      scrollToBottom()
      scheduleBottomPosition()
    } else if preservingViewport {
      if let anchorId, let row = rows.firstIndex(where: { rowContainsMessage($0, id: anchorId) }) {
        let rect = table.rectForRow(at: IndexPath(row: row, section: 0))
        table.contentOffset = CGPoint(x: 0, y: boundedOffset(rect.minY - anchorTop))
      } else {
        table.contentOffset = CGPoint(x: 0, y: boundedOffset(oldOffset))
      }
    } else if prepended {
      if let anchorId, let row = rows.firstIndex(where: { messageId(for: $0) == anchorId }) {
        let rect = table.rectForRow(at: IndexPath(row: row, section: 0))
        table.contentOffset = CGPoint(x: 0, y: max(0, rect.minY - anchorTop))
      } else {
        let delta = table.contentSize.height - oldHeight
        if delta > 0 {
          table.contentOffset = CGPoint(x: 0, y: oldOffset + delta)
        }
      }
    } else if !isReadOnly, wasNearBottom {
      scrollToBottom()
    }
  }

  private func messageId(for row: Row) -> String? {
    switch row {
    case .message(let message): return message.id
    case .imageGroup(let group): return group.first?.id
    default: return nil
    }
  }

  private func rowContainsMessage(_ row: Row, id: String) -> Bool {
    switch row {
    case .message(let message): return message.id == id
    case .imageGroup(let group): return group.contains { $0.id == id }
    default: return false
    }
  }

  private func boundedOffset(_ offset: CGFloat) -> CGFloat {
    let minimum = -table.adjustedContentInset.top
    let maximum = max(minimum, table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom)
    return min(maximum, max(minimum, offset))
  }

  /// Keep only the latest message snapshot, but retain every dirty metadata identity.
  /// Rows and their message mapping remain unchanged until the native transaction ends.
  private func deferImageGroupRender(messages: [NEChatMessageItem]? = nil, messageIds: Set<String> = [],
                                     reconfigureAll: Bool = false, bottomObstruction: CGFloat? = nil,
                                     scroll: PendingImageGroupScroll? = nil) {
    var pending = pendingImageGroupRender ?? PendingImageGroupRender()
    if let messages { pending.messages = messages }
    pending.messageIds.formUnion(messageIds)
    pending.reconfigureAll = pending.reconfigureAll || reconfigureAll
    if let bottomObstruction { pending.bottomObstruction = bottomObstruction }
    if let scroll { pending.scroll = scroll }
    pendingImageGroupRender = pending
  }

  private func flushImageGroupRender() {
    let pending = pendingImageGroupRender
    pendingImageGroupRender = nil
    UIView.performWithoutAnimation {
      setLayoutDirection(isRTL: isRightToLeft)
      if let height = pending?.bottomObstruction { setBottomObstruction(height) }
      if let messages = pending?.messages {
        let replacingTarget: String?
        if case .latest(let target) = pending?.scroll { replacingTarget = target } else { replacingTarget = nil }
        update(messages, additionalMessageIds: pending?.messageIds ?? [],
               reconfigureAll: pending?.reconfigureAll ?? false, preservingViewport: true,
               replacingScrollTarget: replacingTarget)
      } else if let pending, pending.reconfigureAll || !pending.messageIds.isEmpty {
        refresh(messageIds: pending.reconfigureAll ? nil : pending.messageIds)
      }
      if table.isEditing != isSelecting { table.setEditing(isSelecting, animated: false) }
      table.layoutIfNeeded()
    }
    if case .target(let target) = pending?.scroll {
      // A queued target has not been consumed yet. Invalidate only its own
      // dedup marker, leaving unrelated navigation requests authoritative.
      if lastScrollTarget == target { lastScrollTarget = nil }
      scroll(to: target)
    } else if case .latest(let target) = pending?.scroll {
      viewportIntentGeneration &+= 1
      lastScrollTarget = target
      followsLatest = true
      isPositioningInitial = false
      if followsLatestBeforeMenu != nil { followsLatestBeforeMenu = true }
      scheduleBottomPosition()
    }
  }

  /// Message identity chooses the starting page; repeated URLs remain distinct messages.
  private func previewImage(messageId: String) {
    let images = messages.compactMap { message -> (id: String, url: URL)? in
      guard message.kind == .image, let url = message.imageURL ?? message.thumbURL else { return nil }
      return (message.id, url)
    }
    guard let index = images.firstIndex(where: { $0.id == messageId }) else { return }
    effectiveMessageActions?.previewImages(images.map(\.url), index)
  }

  private func canGroupImage(_ message: NEChatMessageItem) -> Bool {
    !isReadOnly && message.kind == .image && message.sendState == .sent
      && message.replyMessageId.isEmpty && !pinnedIds.contains(message.id)
      && !(reactions[message.id] ?? []).contains(where: NEEmojiCatalog.supportsReactionIndex)
      && (receivedReactionGroups[message.id] ?? []).isEmpty
  }

  private func rebuildRows() { rows = makeRows() }

  private func makeRows() -> [Row] {
    var result: [Row] = []
    if hasMore { result.append(.loadMore) }
    var lastDay: Date?
    var lastMessageTime: TimeInterval?
    let loadedImageIds = Set(messages.filter { $0.kind == .image }.map(\.id))
    var expandedKeyForMessage: [String: String] = [:]
    var lastExpandedMember: [String: String] = [:]
    for (key, ids) in expandedGroups {
      for id in ids where loadedImageIds.contains(id) {
        expandedKeyForMessage[id] = key
        lastExpandedMember[key] = id
      }
    }
    var index = 0
    while index < messages.count {
      let message = messages[index]
      let date = Date(timeIntervalSince1970: message.createTime)
      let day = Calendar.current.startOfDay(for: date)
      if lastDay != day || lastMessageTime.map({ message.createTime - $0 > 300 }) == true {
        result.append(.date(NEDateFormat.chatTimelineTime(date, language: NELocalizationManager.shared.language)))
        lastDay = day
      }
      if !isSelecting, let key = expandedKeyForMessage[message.id] {
        result.append(.message(message))
        if lastExpandedMember[key] == message.id {
          result.append(.collapseImageGroup(key: key, outgoing: message.isSelf))
        }
        lastMessageTime = message.createTime
        index += 1
        continue
      }
      if canGroupImage(message), !isSelecting {
        var group: [NEChatMessageItem] = [message]
        var next = index + 1
        while next < messages.count,
              canGroupImage(messages[next]),
              expandedKeyForMessage[messages[next].id] == nil,
              messages[next].senderId == message.senderId,
              messages[next].isSelf == message.isSelf,
              abs(messages[next].createTime - message.createTime) < 300,
              Calendar.current.isDate(Date(timeIntervalSince1970: messages[next].createTime), inSameDayAs: date),
              group.count < 9 {
          group.append(messages[next]); next += 1
        }
        if group.count > 1 {
          result.append(.imageGroup(group))
          lastMessageTime = group.last?.createTime
          index = next
          continue
        }
      }
      result.append(.message(message))
      lastMessageTime = message.createTime
      index += 1
    }
    if hasMoreNewer { result.append(.loadMoreNewer) }
    return result
  }
  private func toggleImageGroup(_ key: String) {
    guard imageGroupTransition == nil else { return }
    let collapsedGroup = rows.compactMap { row -> [NEChatMessageItem]? in
      if case let .imageGroup(group) = row, group.first?.id == key { return group }
      return nil
    }.first
    guard let ids = expandedGroups[key] ?? collapsedGroup?.map(\.id) else { return }
    let memberIds = Set(ids)
    let collapsing = expandedGroups[key] != nil
    let oldRows = rows
    let memberRows = rows.indices.filter { messageId(for: rows[$0]).map(memberIds.contains) == true }
    let collapseRow = rows.firstIndex { row in
      if case let .collapseImageGroup(groupKey, _) = row { return groupKey == key }
      return false
    }
    if collapsing { expandedGroups[key] = nil }
    else { expandedGroups[key] = ids }
    followsLatest = false
    isPositioningInitial = false
    let newRows = makeRows()

    let oldIdentities = oldRows.map(rowIdentity)
    let newIdentities = newRows.map(rowIdentity)
    var prefix = 0
    while prefix < min(oldIdentities.count, newIdentities.count),
          oldIdentities[prefix] == newIdentities[prefix] { prefix += 1 }
    var suffix = 0
    while suffix < min(oldIdentities.count - prefix, newIdentities.count - prefix),
          oldIdentities[oldIdentities.count - suffix - 1] == newIdentities[newIdentities.count - suffix - 1] { suffix += 1 }
    let removedRange = prefix..<(oldRows.count - suffix)
    let insertedRange = prefix..<(newRows.count - suffix)
    guard !removedRange.isEmpty || !insertedRange.isEmpty else { return }
    let newMemberRows = newRows.indices.filter { index in
      switch newRows[index] {
      case .message(let item): return memberIds.contains(item.id)
      case .imageGroup(let group): return group.contains { memberIds.contains($0.id) }
      default: return false
      }
    }
    guard let newAnchorRow = collapsing ? newMemberRows.last : newMemberRows.first,
          let oldAnchorRow = collapsing ? removedRange.last : memberRows.first else { return }
    // Keep the end of the entire replaced block. Usually this is the collapse
    // footer; an image appended after it can also be absorbed into the new group.
    // The unchanged following row must retain its original screen position.
    let oldAnchorRect = table.rectForRow(at: IndexPath(row: oldAnchorRow, section: 0))
    let anchor = (collapsing ? oldAnchorRect.maxY : oldAnchorRect.minY) - table.contentOffset.y

    let simpleCollapse = collapsing && insertedRange.count == 1
      && removedRange.count == memberRows.count + 1
      && memberRows == Array(removedRange.lowerBound..<(removedRange.upperBound - 1))
      && collapseRow == removedRange.upperBound - 1
      && { if case .imageGroup = newRows[insertedRange.lowerBound] { return true }; return false }()
    let simpleExpansion = !collapsing && removedRange.count == 1
      && insertedRange.count == ids.count + 1
      && { if case .imageGroup = oldRows[removedRange.lowerBound] { return true }; return false }()
    struct AffectedSnapshot {
      let view: UIView
      let frame: CGRect
      let row: Row
    }
    let transition = ImageGroupTransition()
    imageGroupTransition = transition
    let interactionWasEnabled = table.isUserInteractionEnabled
    table.isUserInteractionEnabled = false
    // A previous navigation scroll must not continue moving the committed table
    // while only this group's visual copies are animating.
    table.setContentOffset(table.contentOffset, animated: false)
    table.layoutIfNeeded()
    let visibleArea = table.convert(table.bounds.inset(by: table.adjustedContentInset), to: view)
      .intersection(view.bounds)
    let firstOldRect = table.rectForRow(at: IndexPath(row: removedRange.lowerBound, section: 0))
    let lastOldRect = table.rectForRow(at: IndexPath(row: removedRange.upperBound - 1, section: 0))
    let oldBlock = table.convert(CGRect(x: firstOldRect.minX, y: firstOldRect.minY,
      width: firstOldRect.width, height: lastOldRect.maxY - firstOldRect.minY), to: view)
    // This transparent clip contains only the old affected block and stops before
    // its unchanged following row. Newly revealed history within this old region
    // can be briefly covered by the departing photos; no unchanged row is copied.
    let clip = oldBlock.intersection(visibleArea)
    var snapshots: [AffectedSnapshot] = []
    var canAnimate = view.window != nil && UIView.areAnimationsEnabled
      && !UIAccessibility.isReduceMotionEnabled && !clip.isNull && !clip.isEmpty
    if canAnimate {
      for index in (table.indexPathsForVisibleRows ?? []).sorted() where removedRange.contains(index.row) {
        guard let cell = table.cellForRow(at: index) else { continue }
        let frame = cell.convert(cell.bounds, to: view)
        guard frame.intersects(clip) else { continue }
        guard let snapshot = cell.snapshotView(afterScreenUpdates: false) else { canAnimate = false; break }
        snapshots.append(AffectedSnapshot(view: snapshot, frame: frame, row: oldRows[index.row]))
      }
      canAnimate = canAnimate && !snapshots.isEmpty
    }
    let overlay: UIView?
    if canAnimate {
      let container = UIView(frame: clip)
      container.backgroundColor = .clear
      container.clipsToBounds = true
      container.isUserInteractionEnabled = false
      container.accessibilityElementsHidden = true
      container.isAccessibilityElement = false
      for item in snapshots {
        item.view.frame = item.frame.offsetBy(dx: -clip.minX, dy: -clip.minY)
        item.view.isUserInteractionEnabled = false
        container.addSubview(item.view)
      }
      view.addSubview(container)
      overlay = container
    } else {
      snapshots.removeAll()
      overlay = nil
    }
    var revealedCells: [(cell: UITableViewCell, alpha: CGFloat)] = []
    transition.cleanup = { [weak self, weak table] in
      overlay?.removeFromSuperview()
      for item in revealedCells {
        item.cell.alpha = item.alpha
        self?.updateAnimatedImagePlayback(in: item.cell)
      }
      table?.isUserInteractionEnabled = interactionWasEnabled
    }
    var batchFinished = false
    var visualFinished = false
    var finished = false
    let finishIfReady: () -> Void = { [weak self, weak transition] in
      guard !finished, batchFinished, visualFinished else { return }
      finished = true
      guard let transition else { return }
      transition.cleanup?()
      transition.cleanup = nil
      guard let self, self.imageGroupTransition === transition else { return }
      self.imageGroupTransition = nil
      self.flushImageGroupRender()
    }

    rows = newRows
    // Commit geometry once, without UIKit's independent row springs or scrolling
    // animator. The retained following cells now keep one fixed presentation Y.
    UIView.performWithoutAnimation {
      table.performBatchUpdates {
        if simpleCollapse, let lastImage = memberRows.last {
          let removed = removedRange.filter { $0 != lastImage }.map { IndexPath(row: $0, section: 0) }
          table.deleteRows(at: removed, with: .none)
          table.reloadRows(at: [IndexPath(row: lastImage, section: 0)], with: .none)
        } else if simpleExpansion {
          table.reloadRows(at: [IndexPath(row: removedRange.lowerBound, section: 0)], with: .none)
          table.insertRows(at: insertedRange.dropFirst().map { IndexPath(row: $0, section: 0) }, with: .none)
        } else {
          table.deleteRows(at: removedRange.map { IndexPath(row: $0, section: 0) }, with: .none)
          table.insertRows(at: insertedRange.map { IndexPath(row: $0, section: 0) }, with: .none)
        }
      } completion: { _ in
        batchFinished = true
        finishIfReady()
      }
      table.layoutIfNeeded()
      let rect = table.rectForRow(at: IndexPath(row: newAnchorRow, section: 0))
      let offset = (collapsing ? rect.maxY : rect.minY) - anchor
      table.contentOffset.y = boundedOffset(offset)
      table.layoutIfNeeded()
      if canAnimate {
        for index in (table.indexPathsForVisibleRows ?? []).sorted() where insertedRange.contains(index.row) {
          guard let cell = table.cellForRow(at: index) else { continue }
          revealedCells.append((cell, cell.alpha))
          cell.alpha = 0
          NEAnimatedImageView.setPlaybackEnabled(false, in: cell)
        }
      }
    }
    guard canAnimate else {
      visualFinished = true
      finishIfReady()
      return
    }

    func destination(for row: Row) -> CGRect {
      let index: Int?
      switch row {
      case .message(let item):
        index = insertedRange.first { rowContainsMessage(rows[$0], id: item.id) }
      case .imageGroup(let group):
        index = insertedRange.first { candidate in group.contains { rowContainsMessage(rows[candidate], id: $0.id) } }
      default:
        index = insertedRange.last
      }
      let rect = table.rectForRow(at: IndexPath(row: index ?? newAnchorRow, section: 0))
      return table.convert(rect, to: view)
    }
    let destinations = snapshots.map { destination(for: $0.row) }
    // Only affected image copies move. Expansion reveals the new normal rows in
    // top-to-bottom order; collapse moves the departing photos toward the block's
    // final bottom. The real table and every unrelated cell remain unanimated.
    UIView.animateKeyframes(withDuration: 0.25, delay: 0, options: [.calculationModeCubic, .beginFromCurrentState]) {
      UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) {
        for (index, item) in snapshots.enumerated() {
          if collapsing {
            item.view.transform = CGAffineTransform(translationX: 0, y: destinations[index].maxY - item.frame.maxY)
          }
          item.view.alpha = 0
        }
      }
      for (index, item) in revealedCells.enumerated() {
        let start = collapsing ? 0.35 : Double(index) / Double(max(1, revealedCells.count)) * 0.5
        UIView.addKeyframe(withRelativeStartTime: start, relativeDuration: 1 - start) {
          item.cell.alpha = item.alpha
        }
      }
    } completion: { _ in
      visualFinished = true
      finishIfReady()
    }
  }

  private(set) var isRightToLeft = false

  func setLayoutDirection(isRTL: Bool) {
    let changed = isRightToLeft != isRTL
    isRightToLeft = isRTL
    guard isViewLoaded else { return }
    guard imageGroupTransition == nil else {
      if changed { deferImageGroupRender(reconfigureAll: true) }
      return
    }
    let semantics: UISemanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
    view.semanticContentAttribute = semantics
    table.semanticContentAttribute = semantics
  }

  private let table = NEChatMessageTableView(frame: .zero, style: .plain)
  private let selectionTap = UITapGestureRecognizer()
  private let selectionPress = UILongPressGestureRecognizer()

  override func viewDidLoad() {
    super.viewDidLoad()
    setLayoutDirection(isRTL: isRightToLeft)
    view.backgroundColor = .clear
    table.backgroundColor = .clear
    table.separatorStyle = .none
    table.dataSource = self
    table.delegate = self
    table.estimatedRowHeight = 120
    table.rowHeight = UITableView.automaticDimension
    let timelinePadding = UIView(frame: CGRect(x: 0, y: 0, width: table.bounds.width,
      height: NEMessageNoticeMetrics.topPadding))
    timelinePadding.backgroundColor = .clear
    timelinePadding.isUserInteractionEnabled = false
    timelinePadding.accessibilityElementsHidden = true
    table.tableHeaderView = timelinePadding
    table.contentInset = UIEdgeInsets(top: isReadOnly ? 0 : 60, left: 0, bottom: bottomContentInset, right: 0)
    table.scrollIndicatorInsets = table.contentInset
    table.keyboardDismissMode = .none
    let backgroundTap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap))
    backgroundTap.cancelsTouchesInView = false
    backgroundTap.delegate = self
    table.addGestureRecognizer(backgroundTap)
    table.delaysContentTouches = false
    // Physical selection has one owner. Consume row whitespace too, so it
    // cannot fall through to UIKit's full-row selection. Accessibility and
    // programmatic selection retain the existing table delegate/sync path.
    selectionTap.name = "message.selection.tap"
    selectionTap.addTarget(self, action: #selector(handleSelectionTap(_:)))
    selectionPress.name = "message.selection.press"
    selectionPress.minimumPressDuration = 0.5
    for gesture in [selectionTap as UIGestureRecognizer, selectionPress] {
      gesture.delegate = self
      gesture.cancelsTouchesInView = true
      gesture.delaysTouchesBegan = true
      table.addGestureRecognizer(gesture)
    }
    selectionTap.require(toFail: selectionPress)
    table.allowsMultipleSelectionDuringEditing = true
    table.setEditing(isSelecting, animated: false)
    table.register(NEUIKitTextCell.self, forCellReuseIdentifier: "text")
    table.register(NEUIKitImageCell.self, forCellReuseIdentifier: "image")
    table.register(NEUIKitAudioCell.self, forCellReuseIdentifier: "audio")
    table.register(NEUIKitVideoCell.self, forCellReuseIdentifier: "video")
    table.register(NEUIKitNoticeCell.self, forCellReuseIdentifier: "notice")
    table.register(NEUIKitFileCell.self, forCellReuseIdentifier: "file")
    table.register(NEUIKitMergedCell.self, forCellReuseIdentifier: "merged")
    table.register(NEUIKitCallCell.self, forCellReuseIdentifier: "call")
    table.register(NEUIKitDateCell.self, forCellReuseIdentifier: "date")
    table.register(NEUIKitLoadMoreCell.self, forCellReuseIdentifier: "loadMore")
    table.register(NEUIKitImageGroupCell.self, forCellReuseIdentifier: "imageGroup")
    table.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(table)
    NSLayoutConstraint.activate([
      table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      table.topAnchor.constraint(equalTo: view.topAnchor),
      table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
    update(messages)
    NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil)
  }

  deinit { NotificationCenter.default.removeObserver(self) }

  @objc private func handleBackgroundTap() { effectiveMessageActions?.backgroundTap?() }

  /// Shared by physical selection and the scene-hosted geometry checks. This
  /// reads the current row/cell, never a cached touch or pre-editing frame.
  func selectionMessage(at point: CGPoint) -> NEChatMessageItem? {
    guard let index = table.indexPathForRow(at: point), rows.indices.contains(index.row),
          tableView(table, canEditRowAt: index), case let .message(item) = rows[index.row],
          let cell = table.cellForRow(at: index), let message = cell as? NEUIKitMessageHitCell else { return nil }
    let local = cell.convert(point, from: table)
    return message.containsMessageContent(at: local)
      || NEMessageHitGeometry.isNativeEditingControl(at: local, in: cell) ? item : nil
  }

  @objc private func handleSelectionTap(_ gesture: UITapGestureRecognizer) {
    guard gesture.state == .ended else { return }
    let point = gesture.location(in: table)
    let message = selectionMessage(at: point)
    if ProcessInfo.processInfo.arguments.contains("-NEMessageHitDiagnostics") {
      NSLog("[NEMessageHit] selection tap allowed=%d x=%.1f y=%.1f", message == nil ? 0 : 1, point.x, point.y)
    }
    if let message { onToggleSelection?(message.id) }
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    guard allowsMessageInteractions else { return false }
    if gestureRecognizer === selectionTap || gestureRecognizer === selectionPress { return isSelecting }
    guard !isSelecting else { return false }
    return NEKeyboardDismissInstaller.Controller.shouldReceiveKeyboardDismissTouch(in: touch.view)
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
    if gestureRecognizer === selectionTap || gestureRecognizer === selectionPress
      || otherGestureRecognizer === selectionTap || otherGestureRecognizer === selectionPress {
      return gestureRecognizer === table.panGestureRecognizer || otherGestureRecognizer === table.panGestureRecognizer
    }
    return true
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {
    if gestureRecognizer === selectionTap || gestureRecognizer === selectionPress { return false }
    return otherGestureRecognizer is UILongPressGestureRecognizer
  }


  func setBottomObstruction(_ height: CGFloat) {
    let height = max(0, height)
    guard imageGroupTransition == nil else {
      if pendingImageGroupRender?.bottomObstruction != nil || abs(bottomObstruction - height) > 0.5 {
        deferImageGroupRender(bottomObstruction: height)
      }
      return
    }
    guard abs(bottomObstruction - height) > 0.5 else { return }
    let wasNearBottom = table.contentOffset.y + table.bounds.height - table.adjustedContentInset.bottom >= table.contentSize.height - 80
    bottomObstruction = height
    guard isViewLoaded else { return }
    table.contentInset.bottom = bottomContentInset
    table.verticalScrollIndicatorInsets.bottom = bottomContentInset
    if wasNearBottom {
      DispatchQueue.main.async { [weak self] in self?.scrollToBottom() }
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    lastLayoutHeight = view.bounds.height
    if followsLatest { scheduleBottomPosition() }
  }

  private func scheduleBottomPosition() {
    guard !isReadOnly, followsLatest, !bottomPositionScheduled, !rows.isEmpty else { return }
    bottomPositionScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.bottomPositionScheduled = false
      guard self.followsLatest else { return }
      self.table.layoutIfNeeded()
      self.scrollToBottom()
      self.isPositioningInitial = false
    }
  }

  @objc private func keyboardWillShow() {
    guard table.contentOffset.y + table.bounds.height - table.adjustedContentInset.bottom >= table.contentSize.height - 80 else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.scrollToBottom() }
  }

  private func scrollToBottom() {
    guard !isReadOnly, followsLatest, imageGroupTransition == nil, !rows.isEmpty, table.bounds.height > 0,
          table.contentSize.height + table.adjustedContentInset.top + table.adjustedContentInset.bottom > table.bounds.height else { return }
    let last = IndexPath(row: rows.count - 1, section: 0)
    let visibleBottom = table.contentOffset.y + table.bounds.height - table.adjustedContentInset.bottom
    let alreadyAtBottom = table.indexPathsForVisibleRows?.contains(last) == true
      && abs(table.rectForRow(at: last).maxY - visibleBottom) < 1
    #if DEBUG
    if NEUIKitTextCell.fittingDiagnostic != nil {
      NSLog("[SentVisibilityBottom] already=%d follows=%d offset=%@ content=%@ assigned=%@ cell=%@",
        alreadyAtBottom ? 1 : 0, followsLatest ? 1 : 0, String(describing: table.contentOffset),
        String(describing: table.contentSize), String(describing: table.rectForRow(at: last)),
        table.cellForRow(at: last).map { String(describing: $0.convert($0.bounds, to: table)) } ?? "nil")
    }
    #endif
    guard !alreadyAtBottom else { return }
    table.scrollToRow(at: last, at: .bottom, animated: false)
  }

  /// Preserve existing cells for metadata/profile updates. A change in grouping or row
  /// identity still uses the ordinary structural reload, with stable avatar bindings.
  func refresh(messageIds: Set<String>? = nil) {
    guard imageGroupTransition == nil else {
      deferImageGroupRender(messageIds: messageIds ?? [], reconfigureAll: messageIds == nil)
      return
    }
    let previous = rows.map(rowIdentity)
    rebuildRows()
    guard isViewLoaded else { return }
    guard previous == rows.map(rowIdentity), imageGroupTransition == nil else { reload(); return }
    reconfigureVisibleRows(messageIds: messageIds)
  }

  private func reconfigureVisibleRows(messageIds: Set<String>?) {
    let anchor = table.indexPathsForVisibleRows?.sorted().first
    let anchorY = anchor.map { table.rectForRow(at: $0).minY - table.contentOffset.y }
    UIView.performWithoutAnimation {
      for index in table.indexPathsForVisibleRows ?? [] where rows.indices.contains(index.row) {
        let affected: Bool
        switch rows[index.row] {
        case .message(let message): affected = messageIds?.contains(message.id) ?? true
        case .imageGroup(let group): affected = messageIds.map { !Set(group.map(\.id)).isDisjoint(with: $0) } ?? true
        default: affected = messageIds == nil
        }
        guard affected, let cell = table.cellForRow(at: index) else { continue }
        _ = makeMessageCell(at: index, reusing: cell)
        updateAnimatedImagePlayback(in: cell)
        synchronizeSelection(of: cell, at: index)
      }
      table.beginUpdates()
      table.endUpdates()
      table.layoutIfNeeded()
      if let anchor, let anchorY, rows.indices.contains(anchor.row), !followsLatest {
        let desired = table.rectForRow(at: anchor).minY - anchorY
        let minimum = -table.adjustedContentInset.top
        let maximum = max(minimum, table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom)
        table.contentOffset.y = min(maximum, max(minimum, desired))
      }
    }
    if followsLatest { scheduleBottomPosition() }
  }

  private enum RowIdentity: Equatable {
    case loadMore, loadMoreNewer, date(String), message(NEChatMessageKind, String), images([String]), collapse(String, Bool)
  }

  private func rowIdentity(_ row: Row) -> RowIdentity {
    switch row {
    case .loadMore: return .loadMore
    case .loadMoreNewer: return .loadMoreNewer
    case .date(let text): return .date(text)
    case .message(let item): return .message(item.kind, item.id)
    case .imageGroup(let group): return .images(group.map(\.id))
    case .collapseImageGroup(let key, let outgoing): return .collapse(key, outgoing)
    }
  }

  /// Playback has no effect on message content, identity, geometry or other rows.
  func updatePlayback(from previousId: String?) {
    let affected = Set([previousId, activeAudioMessageId].compactMap { $0 })
    guard isViewLoaded, !affected.isEmpty else { return }
    for index in table.indexPathsForVisibleRows ?? [] {
      guard rows.indices.contains(index.row), case let .message(message) = rows[index.row],
            affected.contains(message.id), let cell = table.cellForRow(at: index) as? NEUIKitAudioCell else { continue }
      cell.setPlaying(message.id == activeAudioMessageId)
      if message.id == activeAudioMessageId { cell.setPlaybackLevels(audioPlaybackLevels) }
    }
  }

  /// Transfer ticks do not change row geometry or message content. Updating their labels
  /// in place preserves every visible avatar/media request and the current scroll anchor.
  func updateTransferProgress(upload: [String: Double], download: [String: Double]) {
    guard uploadProgress != upload || downloadProgress != download else { return }
    uploadProgress = upload
    downloadProgress = download
    guard isViewLoaded else { return }
    for index in table.indexPathsForVisibleRows ?? [] {
      guard index.row < rows.count, case let .message(message) = rows[index.row],
            let cell = table.cellForRow(at: index) as? NEUIKitTransferMessageCell else { continue }
      cell.updateTransferProgress(upload: upload[message.id], download: download[message.id])
    }
  }

  private func receiptState(for message: NEChatMessageItem) -> NEChatMessageReceiptState? {
    guard NEMessageReceiptPolicy.shouldDisplay(message, isGroup: showsAvatars,
                                               globalEnabled: readReceiptsEnabled, isSelecting: isSelecting,
                                               showP2P: showP2PMessageStatus, showTeam: showTeamMessageStatus,
                                               recipientTotal: readTotals[message.id] ?? 0, teamMemberCount: teamMemberCount,
                                               maximumTeamSize: maxReadingNum) else { return nil }
    if showsAvatars {
      let read = max(0, readCounts[message.id] ?? 0)
      let total = max(0, readTotals[message.id] ?? 0)
      if total > 0, read >= total { return .read }
      return read > 0 && total > 0 ? .partial(read: read, total: total) : .unread
    }
    return readMap[message.id] == true ? .read : .unread
  }

  /// Receipt and send status use their own bubble anchors, never a table accessory.
  private func applyMessageStatus(to cell: UITableViewCell, message: NEChatMessageItem?) {
    guard let media = cell as? NEUIKitMediaCell else { return }
    media.configureReceipt(
      state: message.flatMap { receiptState(for: $0) },
      isGroup: showsAvatars,
      onTap: { [weak self] in
        guard let message else { return }
        self?.effectiveMessageActions?.readDetail(message)
      }
    )
    guard let message else { media.resetSendingStatus(); return }
    media.configureSendingStatus(message, isSelecting: isSelecting, allowsStatus: !isReadOnly,
      onRetry: { [weak self] in self?.effectiveMessageActions?.resend(message) })
  }

  func reload() {
    guard imageGroupTransition == nil else {
      deferImageGroupRender(reconfigureAll: true)
      return
    }
    // Clear indices against the old table before rows are reloaded. A selected message may
    // move when history is prepended or image groups expand into individual editing rows.
    for index in table.indexPathsForSelectedRows ?? [] { table.deselectRow(at: index, animated: false) }
    table.reloadData()
    synchronizeSelection()
  }

  /// A checkbox toggle changes only native editing controls. Keep loaded avatars and message
  /// content intact, and derive selection from stable message IDs rather than reused cells.
  func synchronizeSelection() {
    guard isViewLoaded else { return }
    var desired = Set<IndexPath>()
    for (index, row) in rows.enumerated() {
      if isSelecting, case let .message(message) = row,
         NEMessageSelectionPolicy.canSelect(message), selectedIds.contains(message.id) {
        desired.insert(IndexPath(row: index, section: 0))
      }
    }
    let current = Set(table.indexPathsForSelectedRows ?? [])
    for index in current.subtracting(desired) { table.deselectRow(at: index, animated: false) }
    for index in desired.subtracting(current) {
      table.selectRow(at: index, animated: false, scrollPosition: .none)
    }
    for index in table.indexPathsForVisibleRows ?? [] {
      if let cell = table.cellForRow(at: index) { synchronizeSelection(of: cell, at: index) }
    }
  }

  private func synchronizeSelection(of cell: UITableViewCell, at index: IndexPath) {
    let selected: Bool
    if isSelecting, rows.indices.contains(index.row), case let .message(message) = rows[index.row] {
      selected = NEMessageSelectionPolicy.canSelect(message) && selectedIds.contains(message.id)
    } else {
      selected = false
    }
    cell.setSelected(selected, animated: false)
    cell.accessibilityValue = selected ? NEL10n.text("common_select") : nil
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

  func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
    switch rows[indexPath.row] {
    case .loadMore, .loadMoreNewer:
      return 44
    case .date:
      return NEMessageNoticeMetrics.contentMinHeight + NEMessageNoticeMetrics.itemSpacing
    case .collapseImageGroup:
      return 34
    case .imageGroup, .message:
      return UITableView.automaticDimension
    }
  }

  private func prepare(_ cell: UITableViewCell, message: NEChatMessageItem? = nil) {
    let semantics: UISemanticContentAttribute = isRightToLeft ? .forceRightToLeft : .forceLeftToRight
    cell.semanticContentAttribute = semantics
    cell.contentView.semanticContentAttribute = semantics
    (cell as? NEUIKitMediaCell)?.applyLayoutDirection(semantics)
    (cell as? NEUIKitThemedMessageCell)?.palette = palette
    cell.accessoryView = nil
    cell.imageView?.image = nil
    cell.isUserInteractionEnabled = allowsMessageInteractions
    cell.contentView.isUserInteractionEnabled = allowsMessageInteractions && !isSelecting
    let selectable = isSelecting && message.map { NEMessageSelectionPolicy.canSelect($0) } == true
    cell.selectionStyle = selectable ? .default : .none
    if selectable {
      if cell.selectedBackgroundView == nil {
        let background = UIView()
        background.backgroundColor = .clear
        cell.selectedBackgroundView = background
      }
      let multipleBackground = UIView()
      multipleBackground.backgroundColor = .clear
      cell.multipleSelectionBackgroundView = multipleBackground
    } else {
      cell.selectedBackgroundView = nil
      cell.multipleSelectionBackgroundView = nil
    }
    cell.accessoryType = .none
    cell.accessibilityValue = nil
    if let avatarCell = cell as? NEUIKitAvatarMessageCell {
      let avatar = avatarCell.avatar
      let press: NEMentionAvatarPress
      if let existing = avatar.gestureRecognizers?.compactMap({ $0 as? NEMentionAvatarPress }).first {
        press = existing
      } else {
        press = NEMentionAvatarPress()
        avatar.addGestureRecognizer(press)
        for tap in avatar.gestureRecognizers?.compactMap({ $0 as? UITapGestureRecognizer }) ?? [] {
          tap.require(toFail: press)
        }
        for longPress in cell.contentView.gestureRecognizers?.compactMap({ $0 as? UILongPressGestureRecognizer }) ?? [] {
          longPress.require(toFail: press)
        }
      }
      let enabled = showsAvatars && message?.isSelf == false && !isSelecting && effectiveMessageActions?.mentionUser != nil
      press.isEnabled = enabled
      let accountId = message?.senderId ?? ""
      press.onMention = { [weak self] in self?.effectiveMessageActions?.mentionUser?(accountId) }
      avatar.isAccessibilityElement = true
      avatar.accessibilityIdentifier = message.map { "message.avatar.\($0.id)" }
      avatar.accessibilityLabel = names[accountId] ?? accountId
      avatar.accessibilityTraits = .button
      avatar.accessibilityCustomActions = enabled ? [UIAccessibilityCustomAction(name: NEL10n.text("chat_mention")) { [weak self] _ in
        self?.effectiveMessageActions?.mentionUser?(accountId)
        return true
      }] : nil
    }
    if let media = cell as? NEUIKitMediaCell, let message {
      media.selectedReactions = ownReactions[message.id] ?? []
      media.receivedReactionGroups = receivedReactionGroups[message.id] ?? []
      media.configureMetadata(
        message,
        replyName: names[message.replySenderId] ?? message.replySenderId,
        reactions: (reactions[message.id] ?? []).filter(NEEmojiCatalog.supportsReactionIndex),
        isPinned: pinnedIds.contains(message.id),
        pinnedBy: pinnedOperators[message.id],
        showsAvatar: showsAvatars && !message.isSelf,
        senderName: names[message.senderId] ?? message.senderId,
        groupStart: NEChatGrouping.isGroupStart(messages, at: messages.firstIndex(where: { $0.id == message.id }) ?? 0)
      )
      media.onReplyTap = { [weak self] id in self?.effectiveMessageActions?.jumpToReply(id) }
      media.onReact = { [weak self] index in self?.effectiveMessageActions?.react(message, index) }
      media.onAddReaction = { [weak self, weak media] in
        guard let self, let media else { return }
        let point = media.convert(CGPoint(x: media.bounds.midX, y: media.bounds.midY), to: self.view.window)
        self.showMenu(for: message, at: point, presentation: .reactionsOnly)
      }
    }
    guard isSelecting, let message, NEMessageSelectionPolicy.canSelect(message) else { return }
    cell.tintColor = palette.accent
    cell.accessibilityValue = selectedIds.contains(message.id) ? NEL10n.text("common_select") : nil
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = makeMessageCell(at: indexPath)
    NEAnimatedImageView.setPlaybackEnabled(animatedImagesVisible, in: cell)
    return cell
  }

  /// The menu fallback uses the same production cells and configuration as the table. A preview
  /// owns its own cell, so it cannot remove or reconfigure a cell still managed by UITableView.
  private func makeMessageCell(at indexPath: IndexPath, forPreview: Bool = false, reusing existing: UITableViewCell? = nil) -> UITableViewCell {
    func configuredCell<T: UITableViewCell>(_ identifier: String, create: () -> T) -> T {
      if let existing = existing as? T { return existing }
      if forPreview { return create() }
      return table.dequeueReusableCell(withIdentifier: identifier, for: indexPath) as! T
    }
    if case .loadMore = rows[indexPath.row] {
      let cell = configuredCell("loadMore") { NEUIKitLoadMoreCell(style: .default, reuseIdentifier: nil) }
      prepare(cell)
      cell.configure()
      return cell
    }
    if case .loadMoreNewer = rows[indexPath.row] {
      let cell = configuredCell("loadMore") { NEUIKitLoadMoreCell(style: .default, reuseIdentifier: nil) }
      prepare(cell)
      cell.configure()
      return cell
    }
    if case let .imageGroup(group) = rows[indexPath.row] {
      let cell = configuredCell("imageGroup") { NEUIKitImageGroupCell(style: .default, reuseIdentifier: nil) }
      prepare(cell, message: group[0])
      let key = group[0].id
      let first = group[0]
      let index = messages.firstIndex(where: { $0.id == first.id }) ?? 0
      let groupStart = NEChatGrouping.isGroupStart(messages, at: index)
      cell.configure(
        group,
        showsAvatar: showsAvatars && !first.isSelf,
        avatarURL: avatars[first.senderId],
        groupStart: groupStart,
        avatarName: names[first.senderId] ?? first.senderId
      )
      // A collapsed stack represents multiple messages, so it has no message menu.
      cell.onAddReaction = nil
      cell.onAvatarTap = { [weak self] id in self?.effectiveMessageActions?.openProfile(id) }
      cell.onTap = { [weak self] _, index in
        // The image-group grid omits messages with no displayable URL.
        let displayable = group.filter { $0.imageURL != nil || $0.thumbURL != nil }
        guard displayable.indices.contains(index) else { return }
        self?.previewImage(messageId: displayable[index].id)
      }
      cell.onToggleExpand = { [weak self] in self?.toggleImageGroup(key) }
      applyMessageStatus(to: cell, message: group.last)
      return cell
    }
    if case let .collapseImageGroup(key, outgoing) = rows[indexPath.row] {
      let cell = (existing as? NEUIKitImageGroupCollapseCell) ?? NEUIKitImageGroupCollapseCell(style: .default, reuseIdentifier: nil)
      prepare(cell)
      cell.configure(outgoing: outgoing, incomingIndent: showsAvatars ? 48 : 12, palette: palette)
      cell.onCollapse = { [weak self] in self?.toggleImageGroup(key) }
      return cell
    }
    if case let .date(text) = rows[indexPath.row] {
      let cell = configuredCell("date") { NEUIKitDateCell(style: .default, reuseIdentifier: nil) }
      prepare(cell)
      cell.configure(text)
      return cell
    }
    guard case let .message(message) = rows[indexPath.row] else { return UITableViewCell() }
    if message.kind == .image {
      let cell = configuredCell("image") { NEUIKitImageCell(style: .default, reuseIdentifier: nil) }
      prepare(cell, message: message)
      cell.configure(
        message,
        showsAvatar: showsAvatars && !message.isSelf,
        avatarURL: avatars[message.senderId],
        avatarName: names[message.senderId] ?? "",
        uploadProgress: uploadProgress[message.id]
      )
      cell.onLongPress = { [weak self] point in self?.showMenu(for: message, at: point) }
      cell.onAvatarTap = { [weak self] id in self?.effectiveMessageActions?.openProfile(id) }
      cell.onTap = { [weak self] _ in self?.previewImage(messageId: message.id) }
      applyMessageStatus(to: cell, message: message)
      return cell
    }
    if message.kind == .audio {
      let cell = configuredCell("audio") { NEUIKitAudioCell(style: .default, reuseIdentifier: nil) }
      prepare(cell, message: message)
      cell.configure(
        message,
        showsAvatar: showsAvatars && !message.isSelf,
        avatarURL: avatars[message.senderId],
        isPlaying: activeAudioMessageId == message.id,
        avatarName: names[message.senderId] ?? "",
        transcript: nil,
        waveformProvider: effectiveMessageActions?.audioWaveform
      )
      if activeAudioMessageId == message.id { cell.setPlaybackLevels(audioPlaybackLevels) }
      cell.onLongPress = { [weak self] point in self?.showMenu(for: message, at: point) }
      cell.onAvatarTap = { [weak self] id in self?.effectiveMessageActions?.openProfile(id) }
      cell.onTap = { [weak self] in self?.effectiveMessageActions?.playAudio(message) }
      applyMessageStatus(to: cell, message: message)
      return cell
    }
    if message.kind == .notification || message.kind == .tip {
      let cell = configuredCell("notice") { NEUIKitNoticeCell(style: .default, reuseIdentifier: nil) }
      prepare(cell, message: message)
      cell.configure(message, allowsReedit: !isSelecting && effectiveMessageActions?.reedit != nil)
      cell.onReedit = { [weak self] in self?.effectiveMessageActions?.reedit?(message) }
      return cell
    }
    if message.kind == .video {
      let cell = configuredCell("video") { NEUIKitVideoCell(style: .default, reuseIdentifier: nil) }
      prepare(cell, message: message)
      cell.configure(
        message,
        showsAvatar: showsAvatars && !message.isSelf,
        avatarURL: avatars[message.senderId],
        avatarName: names[message.senderId] ?? "",
        uploadProgress: uploadProgress[message.id]
      )
      cell.onAvatarTap = { [weak self] id in self?.effectiveMessageActions?.openProfile(id) }
      cell.onLongPress = { [weak self] point in self?.showMenu(for: message, at: point) }
      cell.onTap = { [weak self] in self?.effectiveMessageActions?.playVideo(message) }
      applyMessageStatus(to: cell, message: message)
      return cell
    }
    if message.kind == .file {
      let cell = configuredCell("file") { NEUIKitFileCell(style: .default, reuseIdentifier: nil) }
      prepare(cell, message: message)
      cell.configure(
        message,
        showsAvatar: showsAvatars && !message.isSelf,
        avatarURL: avatars[message.senderId],
        avatarName: names[message.senderId] ?? "",
        uploadProgress: uploadProgress[message.id],
        downloadProgress: downloadProgress[message.id]
      )
      cell.onLongPress = { [weak self] point in self?.showMenu(for: message, at: point) }
      cell.onAvatarTap = { [weak self] id in self?.effectiveMessageActions?.openProfile(id) }
      cell.onTap = { [weak self] in self?.effectiveMessageActions?.openFile(message) }
      applyMessageStatus(to: cell, message: message)
      return cell
    }
    if message.kind == .mergedForward {
      let cell = configuredCell("merged") { NEUIKitMergedCell(style: .default, reuseIdentifier: nil) }
      prepare(cell, message: message)
      cell.configure(message, showsAvatar: showsAvatars && !message.isSelf, avatarURL: avatars[message.senderId], avatarName: names[message.senderId] ?? "")
      cell.onLongPress = { [weak self] point in self?.showMenu(for: message, at: point) }
      cell.onAvatarTap = { [weak self] id in self?.effectiveMessageActions?.openProfile(id) }
      cell.onTap = { [weak self] in self?.effectiveMessageActions?.openMerged(message) }
      applyMessageStatus(to: cell, message: message)
      return cell
    }
    if message.kind == .call {
      let cell = configuredCell("call") { NEUIKitCallCell(style: .default, reuseIdentifier: nil) }
      prepare(cell, message: message)
      cell.configure(message, showsAvatar: showsAvatars && !message.isSelf, avatarURL: avatars[message.senderId], avatarName: names[message.senderId] ?? "")
      cell.onLongPress = { [weak self] point in self?.showMenu(for: message, at: point) }
      cell.onAvatarTap = { [weak self] id in self?.effectiveMessageActions?.openProfile(id) }
      cell.onTap = { [weak self] in self?.effectiveMessageActions?.call(message) }
      applyMessageStatus(to: cell, message: message)
      return cell
    }
    let cell = configuredCell("text") { NEUIKitTextCell(style: .default, reuseIdentifier: nil) }
    prepare(cell, message: message)
    let index = messages.firstIndex(where: { $0.id == message.id }) ?? 0
    let previous = index > 0 ? messages[index - 1] : nil
    let groupStart = NEChatGrouping.isGroupStart(messages, at: index)
    let groupEnd = NEChatGrouping.isGroupEnd(messages, at: index)
    let changesTextSender = message.kind == .text && previous?.kind == .text
      && previous?.senderId != message.senderId
      && abs((previous?.createTime ?? 0) - message.createTime) <= 300
      && previous.map { Calendar.current.isDate(Date(timeIntervalSince1970: $0.createTime),
                                                inSameDayAs: Date(timeIntervalSince1970: message.createTime)) } == true
    cell.selectedReactions = ownReactions[message.id] ?? []
    cell.receivedReactionGroups = receivedReactionGroups[message.id] ?? []
    cell.configure(
      message,
      reactions: (reactions[message.id] ?? []).filter(NEEmojiCatalog.supportsReactionIndex),
      showsAvatar: showsAvatars && !message.isSelf,
      avatarURL: avatars[message.senderId],
      groupStart: groupStart,
      groupEnd: groupEnd,
      replyName: names[message.replySenderId] ?? message.replySenderId,
      avatarName: names[message.senderId] ?? "",
      translation: nil,
      receiptState: receiptState(for: message),
      isGroupReceipt: showsAvatars,
      isPinned: pinnedIds.contains(message.id),
      pinnedBy: pinnedOperators[message.id],
      fontSize: palette.messageFont.pointSize * fontScale,
      readReceiptsEnabled: readReceiptsEnabled,
      topSpacing: changesTextSender ? 30 : 2,
      isSelecting: isSelecting,
      allowsStatus: !isReadOnly
    )
    cell.accessoryType = .none
    if forPreview {
      cell.isUserInteractionEnabled = false
      return cell
    }
    cell.onReplyTap = { [weak self] messageId in self?.effectiveMessageActions?.jumpToReply(messageId) }
    cell.onAvatarTap = { [weak self] accountId in self?.effectiveMessageActions?.openProfile(accountId) }
    cell.onMentionTap = isSelecting ? nil : { [weak self] accountId in self?.effectiveMessageActions?.openProfile(accountId) }
    cell.onOpenLink = isSelecting || !allowsMessageInteractions ? nil : { [weak self] url in
      guard self?.allowsMessageInteractions == true else { return }
      UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
    cell.onResend = { [weak self] in self?.effectiveMessageActions?.resend(message) }
    cell.onReadDetail = { [weak self] in self?.effectiveMessageActions?.readDetail(message) }
    cell.onLongPress = { [weak self] point in
      guard let self, !self.isSelecting else { return }
      self.showMenu(for: message, at: point)
    }
    cell.onReact = { [weak self] index in self?.effectiveMessageActions?.react(message, index) }
    cell.onAddReaction = { [weak self, weak cell] in
      guard let self, let cell else { return }
      let point = cell.convert(CGPoint(x: cell.bounds.midX, y: cell.bounds.midY), to: self.view.window)
      self.showMenu(for: message, at: point, presentation: .reactionsOnly)
    }
    return cell
  }

  func scroll(to target: String?) {
    guard imageGroupTransition == nil else {
      // Include nil: clearing a navigation anchor must cancel an older delayed
      // request, rather than letting it overwrite the latest viewport intent.
      if lastScrollTarget != target || pendingScrollTarget != target || pendingImageGroupRender?.scroll != nil {
        lastScrollTarget = target
        pendingScrollTarget = target
        scheduledScrollTarget = nil
        viewportIntentGeneration &+= 1
        deferImageGroupRender(scroll: .target(target))
      }
      return
    }
    guard let target else {
      viewportIntentGeneration &+= 1
      lastScrollTarget = nil
      pendingScrollTarget = nil
      scheduledScrollTarget = nil
      return
    }
    // A pending request must survive until its row is rendered. A completed
    // request with the same ID is already visible and needs no second scroll.
    guard lastScrollTarget != target || pendingScrollTarget == target else { return }
    if lastScrollTarget != target {
      viewportIntentGeneration &+= 1
      scheduledScrollTarget = nil
    }
    lastScrollTarget = target
    pendingScrollTarget = target
    followsLatest = false
    isPositioningInitial = false
    attemptPendingScroll()
  }

  /// Schedule the current anchor once its message row exists. Keeping the
  /// target pending until the asynchronous UIKit scroll is accepted prevents
  /// the initial bottom-position task from winning a history-navigation race.
  private func attemptPendingScroll() {
    guard let target = pendingScrollTarget,
          scheduledScrollTarget != target,
          rows.contains(where: { rowContainsMessage($0, id: target) }) else { return }
    scheduledScrollTarget = target
    viewportIntentGeneration &+= 1
    let intentGeneration = viewportIntentGeneration
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
      guard let self else { return }
      guard self.lastScrollTarget == target,
            self.viewportIntentGeneration == intentGeneration else {
        if self.scheduledScrollTarget == target { self.scheduledScrollTarget = nil }
        return
      }
      guard self.imageGroupTransition == nil else {
        self.scheduledScrollTarget = nil
        self.deferImageGroupRender(scroll: .target(target))
        return
      }
      guard let index = self.rows.firstIndex(where: { self.rowContainsMessage($0, id: target) }) else {
        // A history transaction may have replaced rows between scheduling and
        // execution. Retry after the next rebuild instead of losing the anchor.
        self.scheduledScrollTarget = nil
        return
      }
      self.table.scrollToRow(at: IndexPath(row: index, section: 0), at: .middle, animated: true)
      self.pendingScrollTarget = nil
      self.scheduledScrollTarget = nil
    }
  }

  func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
    // UIKit can reuse a formerly selected cell for a different message during a reload.
    // Resolve its check before it is displayed, including rows which were offscreen.
    synchronizeSelection(of: cell, at: indexPath)
    NEAnimatedImageView.setPlaybackEnabled(animatedImagesVisible && cell.alpha > 0, in: cell)
    if let audio = cell as? NEUIKitAudioCell {
      audio.resumeWaveformWork()
      if rows.indices.contains(indexPath.row), case let .message(message) = rows[indexPath.row] {
        audio.setPlaying(message.id == activeAudioMessageId)
        if message.id == activeAudioMessageId { audio.setPlaybackLevels(audioPlaybackLevels) }
      }
    }
    if case .loadMore = rows[indexPath.row], didInitialScroll, !isPositioningInitial, !followsLatest, imageGroupTransition == nil {
      onLoadMore?()
    }
    if case .loadMoreNewer = rows[indexPath.row], didInitialScroll, !isPositioningInitial,
       imageGroupTransition == nil {
      requestNewerMessages()
    }
  }

  func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath) {
    NEAnimatedImageView.setPlaybackEnabled(false, in: cell)
    (cell as? NEUIKitAudioCell)?.suspendWaveformWork()
  }

  func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
    followsLatest = false
    isPositioningInitial = false
  }

  func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
    if !decelerate { updateFollowingLatest() }
  }

  func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { updateFollowingLatest() }

  private func updateFollowingLatest() {
    followsLatest = table.contentOffset.y + table.bounds.height - table.adjustedContentInset.bottom >= table.contentSize.height - 80
  }

  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    let scrolled = scrollView.contentOffset.y > 4
    if scrolled != lastScrolledState {
      lastScrolledState = scrolled
      onScrolled?(scrolled)
    }
    guard didInitialScroll, !isPositioningInitial, imageGroupTransition == nil else { return }
    if !followsLatest, hasMore, !isLoadingMore, scrollView.contentOffset.y < 200 {
      isLoadingMore = true
      onLoadMore?()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.isLoadingMore = false }
    }
    let visibleBottom = scrollView.contentOffset.y + scrollView.bounds.height - scrollView.adjustedContentInset.bottom
    if hasMoreNewer, visibleBottom >= scrollView.contentSize.height - 200,
       didInitialScroll, !isPositioningInitial, imageGroupTransition == nil {
      requestNewerMessages()
    }
  }

  private func requestNewerMessages() {
    guard hasMoreNewer, !isLoadingMore else { return }
    isLoadingMore = true
    onLoadMoreNewer?()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.isLoadingMore = false }
  }

  func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
    guard allowsMessageInteractions, isSelecting, case let .message(message) = rows[indexPath.row] else { return false }
    return NEMessageSelectionPolicy.canSelect(message)
  }

  func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
    self.tableView(tableView, canEditRowAt: indexPath) ? .delete : .none
  }

  func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
    self.tableView(tableView, canEditRowAt: indexPath)
  }

  func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
    guard allowsMessageInteractions else { return nil }
    guard isSelecting else { return indexPath }
    return self.tableView(tableView, canEditRowAt: indexPath) ? indexPath : nil
  }

  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    guard allowsMessageInteractions else {
      tableView.deselectRow(at: indexPath, animated: false)
      return
    }
    if isSelecting, ProcessInfo.processInfo.arguments.contains("-NEMessageHitDiagnostics") {
      NSLog("[NEMessageHit] native select row=%ld", indexPath.row)
    }
    if !isSelecting {
      tableView.deselectRow(at: indexPath, animated: false)
      if case .loadMore = rows[indexPath.row] { onLoadMore?() }
      if case .loadMoreNewer = rows[indexPath.row] { requestNewerMessages() }
      return
    }
    guard case let .message(message) = rows[indexPath.row], NEMessageSelectionPolicy.canSelect(message) else { return }
    onToggleSelection?(message.id)
  }

  func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath) {
    if isSelecting, ProcessInfo.processInfo.arguments.contains("-NEMessageHitDiagnostics") {
      NSLog("[NEMessageHit] native deselect row=%ld", indexPath.row)
    }
    guard allowsMessageInteractions, isSelecting, case let .message(message) = rows[indexPath.row], NEMessageSelectionPolicy.canSelect(message) else { return }
    onToggleSelection?(message.id)
  }

  func showMenu(for message: NEChatMessageItem, at point: CGPoint, expandedReactions: Bool = false,
                presentation: NEMessageMenuOverlay.Presentation = .messageActions) {
    guard !rows.contains(where: { row in
      if case let .imageGroup(group) = row { return group.contains { $0.id == message.id } }
      return false
    }) else { return }
    guard allowsMessageInteractions, !isReadOnly, !isSelecting, let actions, let window = view.window else { return }
    if followsLatestBeforeMenu == nil { followsLatestBeforeMenu = followsLatest }
    followsLatest = false
    window.viewWithTag(9090)?.removeFromSuperview()
    let overlay = NEMessageMenuOverlay(frame: window.bounds)
    overlay.presentation = presentation
    overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    overlay.backgroundColor = .clear
    overlay.tag = 9090
    window.addSubview(overlay)
    overlay.accessibilityIdentifier = "uikitMessageMenu"
    window.layoutIfNeeded()

    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    blur.frame = overlay.bounds
    blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    blur.isUserInteractionEnabled = false
    blur.alpha = 0.82
    overlay.addSubview(blur)
    let tint = UIView(frame: overlay.bounds)
    tint.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    tint.backgroundColor = UIColor { trait in
      trait.userInterfaceStyle == .dark
        ? UIColor.black.withAlphaComponent(0.45)
        : UIColor.white.withAlphaComponent(0.55)
    }
    tint.isUserInteractionEnabled = true
    tint.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissMenu)))
    overlay.addSubview(tint)

    // The original table stays in place. A bounded, vertically scrollable snapshot keeps
    // every line reachable without letting a tall message push its actions outside the window.
    let previewScroll = UIScrollView()
    previewScroll.tag = 9092
    previewScroll.clipsToBounds = true
    previewScroll.alwaysBounceHorizontal = false
    previewScroll.showsHorizontalScrollIndicator = false
    previewScroll.isDirectionalLockEnabled = true
    previewScroll.contentInsetAdjustmentBehavior = .never
    previewScroll.accessibilityIdentifier = "messageMenu.preview"
    previewScroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissMenu)))
    overlay.addSubview(previewScroll)
    var pressedFrame: CGRect?
    let previewContent: UIView?
    let pointInTable = table.convert(point, from: window)
    if let indexPath = table.indexPathForRow(at: pointInTable),
       rows.indices.contains(indexPath.row), case let .message(pressedMessage) = rows[indexPath.row],
       pressedMessage.id == message.id,
       let cell = table.cellForRow(at: indexPath) {
      let frame = cell.convert(cell.bounds, to: overlay)
      pressedFrame = frame
      let preview: UIView
      if frame.height <= window.bounds.height, let snapshot = cell.snapshotView(afterScreenUpdates: false) {
        preview = snapshot
      } else {
        // Multi-screen rows can return a non-nil but empty snapshot when the image slot fails.
        // Reuse an independent production cell instead of requesting an unbounded snapshot.
        preview = makeMessageCell(at: indexPath, forPreview: true)
        preview.accessibilityIdentifier = "messageMenu.productionCellFallback"
      }
      preview.frame = CGRect(origin: .zero, size: frame.size)
      preview.isUserInteractionEnabled = false
      previewScroll.addSubview(preview)
      animatedMenuPreview = preview
      NEAnimatedImageView.setPlaybackEnabled(animatedImagesVisible, in: preview)
      previewContent = preview
      preview.setNeedsLayout()
      preview.layoutIfNeeded()
      previewScroll.contentSize = frame.size
    } else {
      previewContent = nil
    }

    let source = pressedFrame ?? CGRect(x: point.x - 100, y: point.y - 24, width: 200, height: 48)
    func keepOffsetInsideContent(_ scroll: UIScrollView) {
      let minX = -scroll.contentInset.left
      let minY = -scroll.contentInset.top
      let maxX = max(minX, scroll.contentSize.width + scroll.contentInset.right - scroll.bounds.width)
      let maxY = max(minY, scroll.contentSize.height + scroll.contentInset.bottom - scroll.bounds.height)
      let offset = CGPoint(x: min(max(minX, scroll.contentOffset.x), maxX),
                           y: min(max(minY, scroll.contentOffset.y), maxY))
      if scroll.contentOffset != offset { scroll.contentOffset = offset }
    }
    func layoutPreview(_ scroll: UIScrollView, content: UIView?, frame: CGRect) {
      scroll.frame = frame
      // Preserve the source row's physical position without horizontal scrolling.
      content?.frame.origin.x = source.minX - frame.minX
      scroll.contentSize.width = frame.width
      scroll.contentOffset.x = 0
      scroll.alwaysBounceVertical = scroll.contentSize.height > frame.height
      keepOffsetInsideContent(scroll)
    }

    if presentation == .reactionsOnly {
      guard previewContent != nil else {
        if window.viewWithTag(9090) === overlay { dismissMenu() }
        return
      }
      overlay.relayout = { [weak self, weak overlay, weak previewScroll, weak previewContent] allowed in
        guard let self, let overlay, let previewScroll else { return }
        let frames = NEMessageMenuLayout.expanded(in: allowed, source: source,
                                                  panelHeight: overlay.expandedContentHeight)
        layoutPreview(previewScroll, content: previewContent, frame: frames.preview)
        self.layoutExpandedReactions(overlay: overlay, frame: frames.reactions)
      }
      expandReactions(overlay: overlay, message: message)
      return
    }

    let reactionRow = UIStackView()
    reactionRow.axis = .horizontal
    reactionRow.spacing = 2
    reactionRow.alignment = .center
    reactionRow.distribution = .fillEqually
    for entry in NEEmojiCatalog.quickReactions {
      let button = reactionButton(emoji: entry.emoji, index: entry.reactionIndex)
      button.addAction(UIAction { [weak self] _ in
        guard let self, let currentActions = self.effectiveMessageActions else { return }
        currentActions.react(message, entry.reactionIndex)
        self.dismissMenu()
      }, for: .touchUpInside)
      reactionRow.addArrangedSubview(button)
    }
    let plus = UIButton(type: .system)
    plus.setImage(UIImage(systemName: "plus"), for: .normal)
    plus.tintColor = palette.incomingText
    plus.accessibilityIdentifier = "reactionPlus"
    plus.addAction(UIAction { [weak self, weak overlay] _ in
      guard let self, let overlay else { return }
      self.expandReactions(overlay: overlay, message: message)
    }, for: .touchUpInside)
    reactionRow.addArrangedSubview(plus)
    reactionRow.isLayoutMarginsRelativeArrangement = true
    reactionRow.layoutMargins = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
    reactionRow.backgroundColor = .clear
    reactionRow.layer.cornerRadius = 22
    reactionRow.layer.shadowColor = UIColor.black.cgColor
    reactionRow.layer.shadowOpacity = 0.14
    reactionRow.layer.shadowRadius = 10
    reactionRow.layer.shadowOffset = CGSize(width: 0, height: 4)
    reactionRow.translatesAutoresizingMaskIntoConstraints = true

    let actionStack = UIStackView()
    actionStack.axis = .vertical
    actionStack.backgroundColor = .clear
    actionStack.layer.cornerRadius = 20
    actionStack.layer.shadowColor = UIColor.black.cgColor
    actionStack.layer.shadowOpacity = 0.14
    actionStack.layer.shadowRadius = 18
    actionStack.layer.shadowOffset = CGSize(width: 0, height: 8)
    actionStack.isLayoutMarginsRelativeArrangement = true
    actionStack.layoutMargins = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
    actionStack.translatesAutoresizingMaskIntoConstraints = false
    let actionScroll = UIScrollView()
    populateMenuActions(actionStack, scroll: actionScroll, overlay: overlay,
                        message: message, actions: actions, secondary: false)

    let reactionScroll = UIScrollView()
    reactionScroll.tag = 9096
    reactionScroll.clipsToBounds = true
    reactionScroll.layer.cornerRadius = 22
    reactionScroll.contentInsetAdjustmentBehavior = .never
    reactionScroll.addSubview(reactionRow)
    overlay.addSubview(reactionScroll)

    actionScroll.tag = 9093
    actionScroll.clipsToBounds = true
    actionScroll.layer.cornerRadius = 20
    actionScroll.contentInsetAdjustmentBehavior = .never
    actionScroll.accessibilityIdentifier = "messageMenu.actions"
    actionScroll.addSubview(actionStack)
    NSLayoutConstraint.activate([
      actionStack.leadingAnchor.constraint(equalTo: actionScroll.contentLayoutGuide.leadingAnchor),
      actionStack.trailingAnchor.constraint(equalTo: actionScroll.contentLayoutGuide.trailingAnchor),
      actionStack.topAnchor.constraint(equalTo: actionScroll.contentLayoutGuide.topAnchor),
      actionStack.bottomAnchor.constraint(equalTo: actionScroll.contentLayoutGuide.bottomAnchor),
      actionStack.widthAnchor.constraint(equalTo: actionScroll.frameLayoutGuide.widthAnchor),
    ])
    overlay.addSubview(actionScroll)
    let secondaryScroll = UIScrollView()
    secondaryScroll.tag = 9098
    secondaryScroll.clipsToBounds = true
    secondaryScroll.layer.cornerRadius = 20
    secondaryScroll.contentInsetAdjustmentBehavior = .never
    secondaryScroll.accessibilityIdentifier = "messageMenu.secondaryActions"
    let secondaryStack = UIStackView()
    secondaryStack.axis = .vertical
    secondaryStack.isLayoutMarginsRelativeArrangement = true
    secondaryStack.layoutMargins = actionStack.layoutMargins
    secondaryStack.translatesAutoresizingMaskIntoConstraints = false
    secondaryScroll.addSubview(secondaryStack)
    NSLayoutConstraint.activate([
      secondaryStack.leadingAnchor.constraint(equalTo: secondaryScroll.contentLayoutGuide.leadingAnchor),
      secondaryStack.trailingAnchor.constraint(equalTo: secondaryScroll.contentLayoutGuide.trailingAnchor),
      secondaryStack.topAnchor.constraint(equalTo: secondaryScroll.contentLayoutGuide.topAnchor),
      secondaryStack.bottomAnchor.constraint(equalTo: secondaryScroll.contentLayoutGuide.bottomAnchor),
      secondaryStack.widthAnchor.constraint(equalTo: secondaryScroll.frameLayoutGuide.widthAnchor),
    ])
    overlay.addSubview(secondaryScroll)
    populateMenuActions(secondaryStack, scroll: secondaryScroll, overlay: overlay,
                        message: message, actions: actions, secondary: true)
    func glass(tag: Int, below viewport: UIView) -> UIVisualEffectView {
      let result = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
      result.layer.cornerRadius = 20
      result.layer.cornerCurve = .continuous
      result.clipsToBounds = true
      result.isUserInteractionEnabled = false
      result.tag = tag
      overlay.insertSubview(result, belowSubview: viewport)
      return result
    }
    let reactionGlass = glass(tag: 9095, below: reactionScroll)
    let actionGlass = glass(tag: 9094, below: actionScroll)
    let secondaryGlass = glass(tag: 9099, below: secondaryScroll)
    let menuRTL = isRightToLeft
    overlay.relayout = { [weak self, weak overlay, weak previewScroll, weak previewContent, weak reactionScroll, weak actionScroll, weak actionStack, weak reactionGlass, weak actionGlass, weak reactionRow, weak secondaryScroll, weak secondaryStack, weak secondaryGlass] allowed in
      guard let self, let overlay, let previewScroll, let reactionScroll, let actionScroll, let actionStack, let reactionRow else { return }
      let secondary = overlay.showsSecondaryActions
      let primaryHeight = CGFloat(actionStack.arrangedSubviews.count) * 46 + 16
      let secondaryHeight = CGFloat(secondaryStack?.arrangedSubviews.count ?? 0) * 46 + 16
      let menuHeight = secondary ? max(primaryHeight, secondaryHeight) : primaryHeight
      let compact = NEMessageMenuLayout.compact(in: allowed, source: source, anchorX: point.x,
        actionHeight: menuHeight, isOutgoing: message.isSelf, actionWidth: secondary ? 316 : 180,
        reactionHeight: overlay.showsExpandedReactions ? overlay.expandedContentHeight : 44,
        reactionWidth: overlay.showsExpandedReactions ? 378 : 340)
      let frames = compact
      layoutPreview(previewScroll, content: previewContent, frame: frames.preview)
      reactionScroll.frame = compact.reactions
      reactionRow.frame = CGRect(x: 0, y: 0, width: compact.reactions.width, height: 44)
      reactionScroll.contentSize = reactionRow.bounds.size
      keepOffsetInsideContent(reactionScroll)
      let actionBounds = compact.actions
      let gap: CGFloat = secondary ? min(8, actionBounds.width * 0.04) : 0
      let width = secondary ? (actionBounds.width - gap) / 2 : actionBounds.width
      let primaryX = menuRTL && secondary ? actionBounds.maxX - width : actionBounds.minX
      actionScroll.frame = CGRect(x: primaryX, y: actionBounds.minY, width: width,
                                  height: min(primaryHeight, actionBounds.height))
      actionScroll.layoutIfNeeded()
      keepOffsetInsideContent(actionScroll)
      if let secondaryScroll {
        secondaryScroll.frame = CGRect(x: menuRTL ? actionBounds.minX : actionBounds.minX + width + gap,
          y: actionBounds.minY + max(0, min(46, actionBounds.height - min(secondaryHeight, actionBounds.height))),
          width: width, height: min(secondaryHeight, actionBounds.height))
        secondaryScroll.layoutIfNeeded()
        keepOffsetInsideContent(secondaryScroll)
        secondaryGlass?.frame = secondaryScroll.frame
        secondaryScroll.isHidden = !secondary
      }
      secondaryGlass?.isHidden = !secondary
      reactionGlass?.frame = compact.reactions
      actionGlass?.frame = actionScroll.frame
      let expanded = overlay.showsExpandedReactions
      reactionScroll.isHidden = expanded
      reactionGlass?.isHidden = expanded
      self.layoutExpandedReactions(overlay: overlay, frame: frames.reactions)
    }
    overlay.updateMenuLayout(force: true)
    if expandedReactions {
      expandReactions(overlay: overlay, message: message)
    }
  }

  private func populateMenuActions(_ stack: UIStackView, scroll: UIScrollView,
                                   overlay: NEMessageMenuOverlay, message: NEChatMessageItem,
                                   actions: NEUIKitMessageActions, secondary: Bool) {
    stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
    let pinned = pinnedIds.contains(message.id)
    let translated = translations[message.id] != nil
    let entries = secondary
      ? NEMessageMenuProjection.secondary(for: message, pinned: pinned, translated: translated)
      : NEMessageMenuProjection.initial(for: message, pinned: pinned, translated: translated)
    for entry in entries {
      let button = UIButton(type: .system)
      button.setTitle(NEL10n.text(entry.titleKey), for: .normal)
      button.setImage(NEAssets.templateImage(for: entry.icon(in: palette.menuIcons), size: 32,
        displayScale: view.window?.screen.scale ?? traitCollection.displayScale,
        isRightToLeft: isRightToLeft), for: .normal)
      button.tintColor = palette.incomingText
      button.contentHorizontalAlignment = .leading
      button.titleLabel?.font = .systemFont(ofSize: 16)
      button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 12)
      button.titleEdgeInsets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: -8)
      button.heightAnchor.constraint(equalToConstant: 46).isActive = true
      button.accessibilityIdentifier = "messageMenu.action.\(entry.rawValue)"
      button.addAction(UIAction { [weak self, weak stack, weak scroll, weak overlay] _ in
        guard let self, self.effectiveMessageActions != nil else { return }
        if entry == .more {
          guard let overlay else { return }
          overlay.showsSecondaryActions.toggle()
          overlay.updateMenuLayout(force: true)
        } else {
          self.performMenuAction(entry, message: message, actions: actions)
          self.dismissMenu()
        }
      }, for: .touchUpInside)
      stack.addArrangedSubview(button)
    }
  }

  private func performMenuAction(_ entry: NEMessageMenuAction, message: NEChatMessageItem,
                                 actions: NEUIKitMessageActions) {
    guard let actions = effectiveMessageActions else { return }
    switch entry {
    case .reply: actions.reply(message)
    case .forward: actions.forward(message)
    case .copy: actions.copyMessage(message)
    case .delete: actions.delete(message)
    case .unsend: actions.revoke(message)
    case .pin: actions.pin(message)
    case .unpin: actions.unpin(message)
    case .select: actions.selectMessage(message)
    case .collect: actions.collect(message)
    case .translate: actions.translate?(message)
    case .hideTranslation: actions.hideTranslation?(message)
    case .forwardTranslation: actions.forwardTranslation?(message)
    case .voiceToText: actions.voiceToText?(message)
    case .resend: actions.resend(message)
    case .more, .back: break
    }
  }

  private func layoutExpandedReactions(overlay: NEMessageMenuOverlay, frame: CGRect) {
    if let panel = overlay.viewWithTag(9091) as? UIScrollView,
       let grid = panel.viewWithTag(9097) {
      panel.frame = frame
      let geometry = NEMessageMenuLayout.reactionGrid(width: panel.bounds.width, count: grid.subviews.count)
      let wasAtTop = panel.contentOffset.y <= -panel.contentInset.top + 0.5
      panel.contentInset = UIEdgeInsets(top: geometry.headerHeight, left: 0, bottom: 8, right: 0)
      panel.verticalScrollIndicatorInsets = UIEdgeInsets(top: geometry.headerHeight, left: 0, bottom: 8, right: 0)
      grid.frame = CGRect(x: 0, y: 0, width: panel.bounds.width, height: geometry.contentHeight)
      for (slot, button) in grid.subviews.enumerated() {
        button.frame = geometry.itemFrame(at: slot)
        button.subviews.first?.transform = CGAffineTransform(scaleX: geometry.glyphScale, y: geometry.glyphScale)
      }
      panel.contentSize = grid.bounds.size
      if wasAtTop { panel.contentOffset = CGPoint(x: 0, y: -geometry.headerHeight) }
      let minY = -panel.contentInset.top
      let maxY = max(minY, panel.contentSize.height + panel.contentInset.bottom - panel.bounds.height)
      panel.contentOffset = CGPoint(x: 0, y: min(max(minY, panel.contentOffset.y), maxY))
      if let header = overlay.viewWithTag(9101) {
        header.frame = CGRect(x: frame.minX, y: frame.minY,
                              width: frame.width, height: min(geometry.headerHeight, frame.height))
        for (slot, button) in header.subviews.compactMap({ $0 as? UIButton }).enumerated() {
          var frame = geometry.itemFrame(at: slot)
          frame.origin.y = 8
          button.frame = frame
          button.subviews.first(where: { $0 is UIImageView })?.transform =
            CGAffineTransform(scaleX: geometry.glyphScale, y: geometry.glyphScale)
        }
        if let separator = header.subviews.first(where: { $0.accessibilityIdentifier == "messageMenu.reactionsDivider" }) {
          separator.frame = CGRect(x: 12, y: geometry.headerHeight - 8,
                                   width: max(0, header.bounds.width - 24), height: 1 / (overlay.window?.screen.scale ?? traitCollection.displayScale))
        }
      }
    }
  }

  private func expandReactions(overlay: NEMessageMenuOverlay, message: NEChatMessageItem) {
    guard effectiveMessageActions != nil, overlay.viewWithTag(9091) == nil else { return }
    let extras = NEEmojiCatalog.swiftDefaultReactions
    let panel = UIScrollView()
    panel.tag = 9091
    panel.backgroundColor = palette.surface
    panel.layer.cornerRadius = 28
    panel.layer.cornerCurve = .continuous
    panel.clipsToBounds = true
    panel.alwaysBounceHorizontal = false
    panel.showsHorizontalScrollIndicator = false
    panel.contentInsetAdjustmentBehavior = .never
    panel.accessibilityIdentifier = "messageMenu.reactionsExpanded"
    let grid = UIView()
    grid.tag = 9097
    panel.addSubview(grid)
    let header = UIView()
    header.tag = 9101
    header.accessibilityIdentifier = "messageMenu.reactionsHeader"
    header.backgroundColor = palette.surface
    header.layer.cornerRadius = 28
    header.layer.cornerCurve = .continuous
    header.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    header.clipsToBounds = true
    for entry in NEEmojiCatalog.quickReactions {
      let button = reactionButton(emoji: entry.emoji, index: entry.reactionIndex)
      button.accessibilityIdentifier = "messageMenu.quickReaction.\(entry.reactionIndex)"
      button.addAction(UIAction { [weak self] _ in
        guard let self, let currentActions = self.effectiveMessageActions else { return }
        currentActions.react(message, entry.reactionIndex)
        self.dismissMenu()
      }, for: .touchUpInside)
      header.addSubview(button)
    }
    let separator = UIView()
    separator.accessibilityIdentifier = "messageMenu.reactionsDivider"
    separator.backgroundColor = palette.separator
    header.addSubview(separator)
    func addButton(_ entry: NEEmojiCatalog.Entry, action: @escaping () -> Void) {
      let button = reactionButton(emoji: entry.emoji, index: entry.reactionIndex)
      button.addAction(UIAction { _ in action() }, for: .touchUpInside)
      grid.addSubview(button)
    }
    let close = UIButton(type: .system)
    close.setImage(UIImage(systemName: "xmark"), for: .normal)
    close.tintColor = .secondaryLabel
    close.accessibilityLabel = NEL10n.text("common_close")
    close.accessibilityIdentifier = "messageMenu.reactionsCollapse"
    close.addAction(UIAction { [weak self, weak overlay] _ in
      guard let overlay else { return }
      self?.collapseReactions(overlay: overlay)
    }, for: .touchUpInside)
    for entry in extras {
      addButton(entry) { [weak self] in
        guard let self, let currentActions = self.effectiveMessageActions else { return }
        currentActions.react(message, entry.reactionIndex)
        self.dismissMenu()
      }
    }
    close.tag = 9100
    header.addSubview(close)
    overlay.addSubview(panel)
    overlay.addSubview(header)
    overlay.expandedContentHeight = 240
    overlay.showsExpandedReactions = true
    overlay.updateMenuLayout(force: true)
  }

  private func collapseReactions(overlay: NEMessageMenuOverlay) {
    guard view.window?.viewWithTag(9090) === overlay else { return }
    if overlay.presentation == .reactionsOnly {
      dismissMenu()
      return
    }
    overlay.viewWithTag(9091)?.removeFromSuperview()
    overlay.viewWithTag(9101)?.removeFromSuperview()
    overlay.showsExpandedReactions = false
    overlay.updateMenuLayout(force: true)
  }

  @objc private func dismissMenu() {
    if let preview = animatedMenuPreview {
      NEAnimatedImageView.setPlaybackEnabled(false, in: preview)
    }
    animatedMenuPreview = nil
    if let previous = followsLatestBeforeMenu {
      followsLatestBeforeMenu = nil
      followsLatest = previous
      if previous { scheduleBottomPosition() }
    }
    // The overlay belongs to the message list's own scene. Falling back to the
    // process-wide first key window can dismiss another scene's menu on iPad
    // multi-window, or leave this scene's overlay visible after a scene switch.
    view.window?.viewWithTag(9090)?.removeFromSuperview()
  }

  private func reactionButton(emoji: String, index: Int) -> UIButton {
    let button = UIButton(type: .system)
    button.accessibilityLabel = emoji
    button.accessibilityIdentifier = "messageMenu.reaction.\(index)"
    let image = UIImageView(image: NEEmojiCatalog.image(for: emoji) ?? NEUnicodeEmojiRenderer.image(for: emoji))
    image.translatesAutoresizingMaskIntoConstraints = false
    image.contentMode = .scaleAspectFit
    image.isUserInteractionEnabled = false
    button.addSubview(image)
    NSLayoutConstraint.activate([
      image.widthAnchor.constraint(equalToConstant: 32), image.heightAnchor.constraint(equalToConstant: 32),
      image.centerXAnchor.constraint(equalTo: button.centerXAnchor), image.centerYAnchor.constraint(equalTo: button.centerYAnchor),
    ])
    return button
  }

  static var extraReactionEmojis: [String] { NEEmojiCatalog.reactionCandidates.map(\.emoji) }

  static func emoji(_ index: Int) -> String { NEEmojiCatalog.emoji(forReactionIndex: index) }

}

/// A presentation-only chip. The SDK body and its UTF-16 mention ranges never
/// contain attachments; these are introduced only while drawing a received item.
@MainActor
final class NEMessageMentionPillAttachment: NSTextAttachment {
  let accountId: String
  let sourceRange: NSRange
  let visibleText: String
  let renderedText: String
  let font: UIFont
  let fill: UIColor
  let foreground: UIColor
  let isRTL: Bool
  let followingGap: CGFloat
  private(set) var pillWidth: CGFloat = 0
  private(set) var imageSize = CGSize.zero
  private(set) var wasTruncated = false

  var scale: CGFloat { font.pointSize / 15 }
  var pillHeight: CGFloat { ceil(font.pointSize * 1.7) }
  var horizontalPadding: CGFloat { 4 * scale }

  init(accountId: String, sourceRange: NSRange, visibleText: String, consumedSeparator: Bool, font: UIFont,
       fill: UIColor, foreground: UIColor, isRTL: Bool, followingGap: CGFloat,
       availableWidth: CGFloat) {
    self.accountId = accountId
    self.sourceRange = sourceRange
    self.visibleText = visibleText
    // Auto-sized text excludes the neutral separator's trailing advance.
    // Drop only the separator consumed by the projection, preserving name spaces.
    let mentionText = consumedSeparator ? String(visibleText.dropLast()) : visibleText
    // Names are displayed as one chip even when an external profile contains
    // line separators. The original document and accessibility label stay intact.
    renderedText = mentionText.unicodeScalars.map {
      CharacterSet.newlines.contains($0) || $0 == "\t" ? " " : String($0)
    }.joined()
    self.font = font
    self.fill = fill
    self.foreground = foreground
    self.isRTL = isRTL
    self.followingGap = followingGap
    super.init(data: nil, ofType: nil)
    render(availableWidth: availableWidth)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func render(availableWidth: CGFloat) {
    let textWidth = (renderedText as NSString).size(withAttributes: [.font: font]).width
    let maximum = max(horizontalPadding * 2 + font.pointSize, availableWidth - followingGap)
    pillWidth = min(ceil(textWidth + horizontalPadding * 2), maximum)
    wasTruncated = textWidth > pillWidth - horizontalPadding * 2 + 0.5
    imageSize = CGSize(width: pillWidth + followingGap, height: pillHeight)
    let format = UIGraphicsImageRendererFormat()
    format.opaque = false
    image = UIGraphicsImageRenderer(size: imageSize, format: format).image { _ in
      let x = isRTL ? followingGap : 0
      let pill = CGRect(x: x, y: 0, width: pillWidth, height: pillHeight)
      fill.setFill()
      UIBezierPath(roundedRect: pill, cornerRadius: 8 * scale).fill()
      let paragraph = NSMutableParagraphStyle()
      paragraph.lineBreakMode = .byTruncatingTail
      paragraph.alignment = .natural
      let textRect = CGRect(x: x + horizontalPadding, y: (pillHeight - font.lineHeight) / 2,
                            width: max(0, pillWidth - horizontalPadding * 2), height: font.lineHeight)
      (renderedText as NSString).draw(with: textRect,
                                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                      attributes: [.font: font, .foregroundColor: foreground, .paragraphStyle: paragraph], context: nil)
    }.withRenderingMode(.alwaysOriginal)
    // Match the text inside the image to the surrounding font's actual baseline.
    let textBaseline = (pillHeight - font.lineHeight) / 2 + font.ascender
    bounds = CGRect(x: 0, y: textBaseline - pillHeight, width: imageSize.width, height: pillHeight)
  }

  func pillRect(in glyphRect: CGRect) -> CGRect {
    CGRect(x: glyphRect.minX + (isRTL ? followingGap : 0), y: glyphRect.minY,
           width: pillWidth, height: pillHeight)
  }
}

@MainActor
struct NEMessageMentionProjection {
  let attributedText: NSAttributedString
  let originalText: String
  /// One original UTF-16 position for each displayed UTF-16 position.
  let sourceOffsets: [Int]
  let attachments: [Int: NEMessageMentionPillAttachment]

  init(base: NSAttributedString, tokens: [NEMentionToken], font: UIFont,
       fill: UIColor, foreground: UIColor, isRTL: Bool, availableWidth: CGFloat) {
    originalText = base.string
    let body = base.string as NSString
    let result = NSMutableAttributedString(string: "")
    var offsets: [Int] = []
    var pills: [Int: NEMessageMentionPillAttachment] = [:]
    var cursor = 0
    let paragraph = NSMutableParagraphStyle()
    paragraph.minimumLineHeight = ceil(font.pointSize * 1.7)
    paragraph.maximumLineHeight = paragraph.minimumLineHeight
    paragraph.lineBreakMode = .byWordWrapping
    paragraph.alignment = isRTL ? .right : .left
    paragraph.baseWritingDirection = isRTL ? .rightToLeft : .leftToRight
    func appendPlain(_ range: NSRange) {
      guard range.length > 0 else { return }
      result.append(base.attributedSubstring(from: range))
      offsets.append(contentsOf: range.location..<NSMaxRange(range))
    }
    for token in tokens.sorted(by: { $0.range.location < $1.range.location }) {
      guard token.range.location >= cursor, token.range.location <= body.length,
            token.range.length >= 0, token.range.length <= body.length - token.range.location else { continue }
      appendPlain(NSRange(location: cursor, length: token.range.location - cursor))
      var end = NSMaxRange(token.range)
      // The neutral separator belongs to the source document. It may be consumed
      // visually by the chip without changing either the body or semantic range.
      if end < body.length, body.character(at: end) == 32 { end += 1 }
      let hasFollowingBody = end < body.length && body.character(at: end) != 10 && body.character(at: end) != 13
      let gap = hasFollowingBody ? 10 * font.pointSize / 15 : 0
      let chip = NEMessageMentionPillAttachment(accountId: token.accountId, sourceRange: token.range,
                                                visibleText: body.substring(with: NSRange(location: token.range.location, length: end - token.range.location)),
                                                consumedSeparator: end > NSMaxRange(token.range),
                                                font: font, fill: fill, foreground: foreground, isRTL: isRTL,
                                                followingGap: gap, availableWidth: availableWidth)
      let displayIndex = result.length
      let piece = NSMutableAttributedString(attributedString: NSAttributedString(attachment: chip))
      piece.addAttributes([.font: font, .paragraphStyle: paragraph], range: NSRange(location: 0, length: piece.length))
      result.append(piece)
      offsets.append(token.range.location)
      pills[displayIndex] = chip
      cursor = end
    }
    appendPlain(NSRange(location: cursor, length: body.length - cursor))
    if result.length > 0 { result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: result.length)) }
    attributedText = result
    sourceOffsets = offsets
    attachments = pills
  }

  func sourceIndex(atDisplayIndex index: Int) -> Int? {
    sourceOffsets.indices.contains(index) ? sourceOffsets[index] : nil
  }
}

/// Only chip messages use this TextKit path. Drawing, measurement and hit testing
/// share one storage/container/manager; ordinary messages retain UILabel rendering.
@MainActor
final class NEMessageMentionTextLabel: UILabel, NSLayoutManagerDelegate {
  private let storage = NSTextStorage()
  private let manager = NSLayoutManager()
  private let container = NSTextContainer(size: .zero)
  private var baseText: NSAttributedString?
  private var tokens: [NEMentionToken] = []
  private var chipFont = UIFont.systemFont(ofSize: 15)
  private var chipFill = UIColor.clear
  private var chipText = UIColor.label
  private var rightToLeft = false
  private var availableWidth: CGFloat = 252
  private(set) var projection: NEMessageMentionProjection?

  override init(frame: CGRect) {
    super.init(frame: frame)
    container.lineFragmentPadding = 0
    container.maximumNumberOfLines = 0
    container.lineBreakMode = .byWordWrapping
    manager.delegate = self
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func configure(base: NSAttributedString, mentions: [NEMentionToken], font: UIFont,
                 fill: UIColor, foreground: UIColor, isRTL: Bool) {
    baseText = base
    tokens = mentions
    chipFont = font
    chipFill = fill
    chipText = foreground
    rightToLeft = isRTL
    rebuild()
  }

  func setAvailableWidth(_ width: CGFloat) {
    let width = max(32, width)
    guard abs(width - availableWidth) > 0.5 else { return }
    availableWidth = width
    if !tokens.isEmpty { rebuild() }
  }

  private func rebuild() {
    guard let baseText else { return }
    if tokens.isEmpty {
      projection = nil
      attributedText = baseText
    } else {
      let value = NEMessageMentionProjection(base: baseText, tokens: tokens, font: chipFont,
                                             fill: chipFill, foreground: chipText, isRTL: rightToLeft, availableWidth: availableWidth)
      projection = value
      attributedText = value.attributedText
      storage.setAttributedString(value.attributedText)
    }
    accessibilityLabel = baseText.string
    invalidateIntrinsicContentSize()
    setNeedsDisplay()
  }

  private func layoutText(width: CGFloat) -> CGRect {
    container.size = CGSize(width: max(1, width), height: .greatestFiniteMagnitude)
    manager.ensureLayout(for: container)
    return manager.usedRect(for: container)
  }

  func layoutManager(_ layoutManager: NSLayoutManager,
                     shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<CGRect>,
                     lineFragmentUsedRect: UnsafeMutablePointer<CGRect>,
                     baselineOffset: UnsafeMutablePointer<CGFloat>,
                     in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
    guard projection != nil else { return false }
    // Fixed paragraph heights otherwise place all additional leading above the
    // ordinary glyphs. Center their font box exactly as the attachment renderer
    // does, so both kinds of run share one baseline in every line fragment.
    baselineOffset.pointee = (lineFragmentRect.pointee.height - chipFont.lineHeight) / 2 + chipFont.ascender
    return true
  }

  override var intrinsicContentSize: CGSize {
    guard projection != nil else { return super.intrinsicContentSize }
    let used = layoutText(width: availableWidth)
    return CGSize(width: ceil(used.width), height: ceil(used.maxY))
  }

  override func sizeThatFits(_ size: CGSize) -> CGSize {
    guard projection != nil else { return super.sizeThatFits(size) }
    let used = layoutText(width: min(availableWidth, max(1, size.width)))
    return CGSize(width: ceil(used.width), height: ceil(used.maxY))
  }

  private func drawingOrigin(used: CGRect) -> CGPoint {
    CGPoint(x: 0, y: max(0, (bounds.height - used.height) / 2))
  }

  override func drawText(in rect: CGRect) {
    guard projection != nil else { super.drawText(in: rect); return }
    let used = layoutText(width: bounds.width)
    let origin = drawingOrigin(used: used)
    manager.drawBackground(forGlyphRange: manager.glyphRange(for: container), at: origin)
    manager.drawGlyphs(forGlyphRange: manager.glyphRange(for: container), at: origin)
  }

  func displayedCharacterIndex(at point: CGPoint) -> Int? {
    guard let projection else { return nil }
    let used = layoutText(width: bounds.width)
    let origin = drawingOrigin(used: used)
    let location = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
    guard used.contains(location) else { return nil }
    let glyph = manager.glyphIndex(for: location, in: container)
    guard glyph < manager.numberOfGlyphs else { return nil }
    let glyphRect = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
    let index = manager.characterIndexForGlyph(at: glyph)
    if let chip = projection.attachments[index] {
      return chip.pillRect(in: glyphRect).contains(location) ? index : nil
    }
    return glyphRect.insetBy(dx: -3, dy: -3).contains(location) ? index : nil
  }

  /// Production geometry, also used to exercise the actual tap entry point.
  func displayedRect(forUTF16 index: Int) -> CGRect? {
    guard projection != nil, index >= 0, index < storage.length else { return nil }
    let used = layoutText(width: bounds.width)
    let range = manager.glyphRange(forCharacterRange: NSRange(location: index, length: 1), actualCharacterRange: nil)
    let rect = manager.boundingRect(forGlyphRange: range, in: container)
    let origin = drawingOrigin(used: used)
    if let chip = projection?.attachments[index] { return chip.pillRect(in: rect).offsetBy(dx: origin.x, dy: origin.y) }
    return rect.offsetBy(dx: origin.x, dy: origin.y)
  }

  /// The actual laid-out baselines, in the same coordinate space as drawing and taps.
  func displayedLineMetrics() -> [(glyphRange: NSRange, fragment: CGRect, used: CGRect, baseline: CGFloat)] {
    guard projection != nil else { return [] }
    let used = layoutText(width: bounds.width)
    let origin = drawingOrigin(used: used)
    var metrics: [(glyphRange: NSRange, fragment: CGRect, used: CGRect, baseline: CGFloat)] = []
    manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { [self] fragment, used, _, range, _ in
      // NSTextAttachment's glyph location is its image bottom, unlike an ordinary
      // glyph's font baseline. Prefer a real text glyph whenever the line has one.
      let textGlyph = (range.location..<NSMaxRange(range)).first { glyph in
        let character = manager.characterIndexForGlyph(at: glyph)
        guard storage.attribute(.attachment, at: character, effectiveRange: nil) == nil else { return false }
        let value = (storage.string as NSString).character(at: character)
        return value != 10 && value != 13
      }
      let referenceGlyph = textGlyph ?? range.location
      var baseline = fragment.minY + manager.location(forGlyphAt: referenceGlyph).y + origin.y
      if textGlyph == nil {
        let character = manager.characterIndexForGlyph(at: referenceGlyph)
        if let attachment = storage.attribute(.attachment, at: character, effectiveRange: nil) as? NSTextAttachment {
          baseline += attachment.bounds.minY
        }
      }
      metrics.append((range, fragment.offsetBy(dx: origin.x, dy: origin.y),
                      used.offsetBy(dx: origin.x, dy: origin.y), baseline))
    }
    return metrics
  }
}

/// Latest inline PIN status: 16pt theme icon, 13pt operator text, 20pt row.
final class NEMessagePinStatusView: UIView {
  private let icon = UIImageView()
  private let label = UILabel()

  override init(frame: CGRect) {
    super.init(frame: frame)
    icon.image = UIImage(named: "message_pin", in: NEAssets.bundle, compatibleWith: nil)?.withRenderingMode(.alwaysTemplate)
    icon.contentMode = .scaleAspectFit
    label.font = .systemFont(ofSize: 13)
    label.lineBreakMode = .byTruncatingTail
    for child in [icon, label] { child.translatesAutoresizingMaskIntoConstraints = false; addSubview(child) }
    NSLayoutConstraint.activate([
      icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
      icon.centerYAnchor.constraint(equalTo: centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: 16), icon.heightAnchor.constraint(equalToConstant: 16),
      label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 4),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
      heightAnchor.constraint(equalToConstant: 20),
    ])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  fileprivate func configure(name: String?, messageId: String, palette: NEUIKitMessagePalette) {
    let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    label.text = name.isEmpty ? NEL10n.text("chat_pinned_toast") : NEL10n.format("chat_pinned_by", name)
    label.textColor = palette.secondary
    icon.tintColor = palette.accent
    accessibilityIdentifier = "message.pin.\(messageId)"
    isAccessibilityElement = true
    accessibilityLabel = label.text
    invalidateIntrinsicContentSize()
  }

  override var intrinsicContentSize: CGSize {
    CGSize(width: 28 + label.intrinsicContentSize.width, height: 20)
  }
}

  /// Sender identity uses a 13pt secondary label above the incoming body.
final class NEMessageSenderNameLabel: UILabel {
  static let rowHeight: CGFloat = 20
  static let bodySpacing: CGFloat = 4
  static var bodyOffset: CGFloat { rowHeight + bodySpacing }

  override init(frame: CGRect) {
    super.init(frame: frame)
    translatesAutoresizingMaskIntoConstraints = false
    font = .systemFont(ofSize: 13)
    lineBreakMode = .byTruncatingTail
    isHidden = true
    heightAnchor.constraint(equalToConstant: Self.rowHeight).isActive = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  fileprivate func configure(name: String, messageId: String, visible: Bool, palette: NEUIKitMessagePalette) {
    text = name
    textColor = palette.secondary
    isHidden = !visible
    accessibilityIdentifier = "message.sender.\(messageId)"
  }
}

/// A cell-local image binding, not a second profile cache. UI-only state changes
/// keep the loaded image/request while SDK identity and URL changes rebind it.
@MainActor
final class NEMessageAvatarBinding {
  private struct Identity: Equatable {
    let accountId: String?
    let senderId: String
    let url: URL?
  }
  private var identity: Identity?
  private weak var imageView: UIImageView?
  private var placeholderName = ""
  private var generation = UUID()
  private var task: Task<Void, Never>?
  private var hasLoadedImage = false
  private var hasAttemptedLoad = false

  deinit { task?.cancel() }

  func configure(_ imageView: UIImageView, senderId: String, url: URL?, name: String, visible: Bool) {
    // Resolve relative URL identity without changing the resource's scheme/path/query.
    let next = Identity(accountId: NEAccountContext.accountId, senderId: senderId, url: url?.absoluteURL)
    let changed = identity != next || self.imageView !== imageView
    let nameChanged = placeholderName != name
    if changed {
      task?.cancel()
      task = nil
      generation = UUID()
      identity = next
      self.imageView = imageView
      hasLoadedImage = false
      hasAttemptedLoad = false
      imageView.image = nil
    }
    placeholderName = name
    imageView.isHidden = !visible
    guard visible else { return }

    let loader = NEImageLoader.shared
    if let url = next.url, !hasLoadedImage, let cached = loader.cachedImage(for: url) {
      task?.cancel()
      task = nil
      generation = UUID()
      imageView.image = cached
      hasLoadedImage = true
      hasAttemptedLoad = true
      return
    }
    if !hasLoadedImage, (changed || nameChanged || imageView.image == nil) {
      imageView.image = NEAvatarPlaceholder.image(name: name, accountId: senderId)
    }
    guard let url = next.url, !hasLoadedImage, task == nil, !hasAttemptedLoad else { return }
    hasAttemptedLoad = true
    let requestedGeneration = generation
    task = Task { [weak self, weak imageView] in
      let image = await loader.load(url)
      guard !Task.isCancelled, let self, let imageView,
            self.generation == requestedGeneration, self.identity == next,
            NEAccountContext.accountId == next.accountId else { return }
      self.task = nil
      guard let image else {
        // A later real configuration (for example after network recovery) may retry;
        // the failure itself never publishes or recursively reconfigures the cell.
        self.hasAttemptedLoad = false
        return
      }
      self.hasLoadedImage = true
      imageView.image = image
    }
  }
}

final class NEUIKitTextCell: UITableViewCell, NEUIKitThemedMessageCell, NEUIKitAvatarMessageCell, NEUIKitMessageHitCell {
  #if DEBUG
  static var fittingDiagnostic: ((String, String, NEUIKitTextCell, CGSize) -> Void)?
  #endif
  fileprivate var palette = NEUIKitMessagePalette()
  var onLongPress: ((CGPoint) -> Void)?
  var onReplyTap: ((String) -> Void)?
  var onAvatarTap: ((String) -> Void)?
  private var replyMessageId = ""
  private var representedMessageId = ""
  private var avatarAccountId = ""
  private let bubble = NEUIKitBubbleBackground()
  private let senderName = NEMessageSenderNameLabel()
  private var senderTop: NSLayoutConstraint!
  private let label = NEMessageMentionTextLabel()
  private let standaloneEmoji = UIImageView()
  private var isStandaloneEmoji = false
  private var labelMinimumLeading: NSLayoutConstraint!
  private var labelTrailing: NSLayoutConstraint!
  private var labelBottom: NSLayoutConstraint!
  private var emojiLeading: NSLayoutConstraint!
  private var emojiTrailing: NSLayoutConstraint!
  private var emojiMinimumLeading: NSLayoutConstraint!
  private var emojiTopPlain: NSLayoutConstraint!
  private var emojiTopReply: NSLayoutConstraint!
  private var emojiBottom: NSLayoutConstraint!
  private var emojiSizeConstraints: [NSLayoutConstraint] = []
  private let replyStack = NEChatReplyQuoteView()
  private var replyHeight: NSLayoutConstraint!
  private let receipt = NEChatMessageReceiptView()
  private var receiptBodyAnchor: NSLayoutConstraint!
  private var receiptEmojiAnchor: NSLayoutConstraint!
  private var replyMinimumWidth: NSLayoutConstraint!
  private var replyMaximumWidth: NSLayoutConstraint!
  private let sendingStatus = NEMessageSendingStatusView()
  private let footerStack = UIStackView()
  private let reactionRow = NEMessageReactionView()
  private var textHorizontalInsets: CGFloat = 68
  var selectedReactions: Set<Int> = []
  var receivedReactionGroups: [NEUnicodeReactionGroup] = []
  var onReact: ((Int) -> Void)?
  private var footerLeading: NSLayoutConstraint!
  private var footerTrailing: NSLayoutConstraint!
  var onAddReaction: (() -> Void)?
  var onResend: (() -> Void)?
  var onReadDetail: (() -> Void)?
  var onOpenLink: ((URL) -> Void)?
  private var currentText = ""
  private var currentMentionTokens: [NEMentionToken] = []
  var onMentionTap: ((String) -> Void)?
  fileprivate let avatar: UIImageView = NEAnimatedImageView()
  private let avatarBinding = NEMessageAvatarBinding()
  private let translationLabel = UILabel()
  private let pinLabel = NEMessagePinStatusView()
  private var leading: NSLayoutConstraint!
  private var leadingWithAvatar: NSLayoutConstraint!
  private var trailing: NSLayoutConstraint!
  private var bubbleTop: NSLayoutConstraint!
  private var footerTop: NSLayoutConstraint!
  private var labelLeading: NSLayoutConstraint!
  private var labelTopPlain: NSLayoutConstraint!
  private var labelTopReply: NSLayoutConstraint!
  private var reactionMinimumWidth: NSLayoutConstraint!

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    selectionStyle = .none
    contentView.backgroundColor = .clear

    bubble.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(bubble)

    avatar.translatesAutoresizingMaskIntoConstraints = false
    avatar.contentMode = .scaleAspectFill
    avatar.clipsToBounds = true
    avatar.layer.cornerRadius = 14
    avatar.backgroundColor = UIColor(red: 0.85, green: 0.87, blue: 0.9, alpha: 1)
    avatar.isHidden = true
    avatar.isUserInteractionEnabled = true
    avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleAvatarTap)))
    contentView.addSubview(avatar)
    contentView.addSubview(senderName)
    senderTop = senderName.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2)
    NSLayoutConstraint.activate([
      senderTop,
      senderName.leadingAnchor.constraint(equalTo: bubble.leadingAnchor),
      senderName.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -12),
      avatar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
      avatar.topAnchor.constraint(equalTo: senderName.topAnchor),
      avatar.widthAnchor.constraint(equalToConstant: 28),
      avatar.heightAnchor.constraint(equalToConstant: 28),
    ])

    replyStack.isUserInteractionEnabled = true
    replyStack.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleReplyTap)))

    label.translatesAutoresizingMaskIntoConstraints = false
    label.font = .systemFont(ofSize: 15)
    label.numberOfLines = 0
    label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
    label.isUserInteractionEnabled = true
    label.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTextTap(_:))))
    bubble.addSubview(replyStack)
    replyStack.translatesAutoresizingMaskIntoConstraints = false
    replyHeight = replyStack.heightAnchor.constraint(equalToConstant: 40)
    NSLayoutConstraint.activate([
      replyStack.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 12),
      replyStack.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12),
      replyStack.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 8),
      replyHeight,
    ])
    bubble.addSubview(label)
    standaloneEmoji.translatesAutoresizingMaskIntoConstraints = false
    standaloneEmoji.contentMode = .scaleAspectFit
    standaloneEmoji.isHidden = true
    standaloneEmoji.isAccessibilityElement = true
    standaloneEmoji.accessibilityTraits = .image
    bubble.addSubview(standaloneEmoji)
    emojiLeading = standaloneEmoji.leadingAnchor.constraint(equalTo: bubble.leadingAnchor)
    emojiTrailing = standaloneEmoji.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12)
    emojiMinimumLeading = standaloneEmoji.leadingAnchor.constraint(greaterThanOrEqualTo: bubble.leadingAnchor)
    emojiTopPlain = standaloneEmoji.topAnchor.constraint(equalTo: bubble.topAnchor)
    emojiTopReply = standaloneEmoji.topAnchor.constraint(equalTo: replyStack.bottomAnchor, constant: 8)
    emojiBottom = standaloneEmoji.bottomAnchor.constraint(equalTo: bubble.bottomAnchor)
    emojiSizeConstraints = [
      standaloneEmoji.widthAnchor.constraint(equalToConstant: 48),
      standaloneEmoji.heightAnchor.constraint(equalToConstant: 48),
      standaloneEmoji.trailingAnchor.constraint(lessThanOrEqualTo: bubble.trailingAnchor),
    ]

    leading = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12)
    leadingWithAvatar = bubble.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
    trailing = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12)
    bubbleTop = bubble.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2)
    labelLeading = label.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 12)
    labelMinimumLeading = label.leadingAnchor.constraint(greaterThanOrEqualTo: bubble.leadingAnchor, constant: 12)
    labelTrailing = label.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12)
    labelBottom = label.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -8)
    labelLeading.isActive = true
    NSLayoutConstraint.activate([
      bubbleTop,
      bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, constant: -44),
      bubble.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 12),
      bubble.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -12),
      labelMinimumLeading,
      labelTrailing,
    ])
    labelBottom.isActive = true
    reactionMinimumWidth = bubble.widthAnchor.constraint(greaterThanOrEqualTo: reactionRow.widthAnchor)
    labelTopPlain = label.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 8)
    labelTopReply = label.topAnchor.constraint(equalTo: replyStack.bottomAnchor, constant: 8)
    labelTopPlain.isActive = true
    replyMinimumWidth = bubble.widthAnchor.constraint(greaterThanOrEqualToConstant: 206)
    replyMinimumWidth.priority = .defaultHigh
    replyMaximumWidth = bubble.widthAnchor.constraint(lessThanOrEqualToConstant: 334)
    receipt.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(receipt)
    receiptBodyAnchor = receipt.trailingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: -4)
    receiptEmojiAnchor = receipt.trailingAnchor.constraint(equalTo: standaloneEmoji.leadingAnchor, constant: -4)
    receiptBodyAnchor.isActive = true
    NSLayoutConstraint.activate([
      receipt.widthAnchor.constraint(equalToConstant: 16),
      receipt.heightAnchor.constraint(equalToConstant: 16),
      receipt.bottomAnchor.constraint(equalTo: bubble.bottomAnchor),
    ])
    receipt.onTap = { [weak self] in self?.onReadDetail?() }
    contentView.addSubview(sendingStatus)

    footerStack.axis = .vertical
    footerStack.spacing = 2
    footerStack.alignment = .leading
    footerStack.translatesAutoresizingMaskIntoConstraints = false
    translationLabel.font = .systemFont(ofSize: 13)
    translationLabel.numberOfLines = 0
    translationLabel.isHidden = true
    pinLabel.isHidden = true
    reactionRow.setContentCompressionResistancePriority(.required, for: .horizontal)
    footerStack.addArrangedSubview(reactionRow)
    footerStack.addArrangedSubview(pinLabel)
    footerStack.addArrangedSubview(translationLabel)
    contentView.addSubview(footerStack)
    footerTop = footerStack.topAnchor.constraint(equalTo: bubble.bottomAnchor)
    footerLeading = footerStack.leadingAnchor.constraint(equalTo: bubble.leadingAnchor)
    footerTrailing = footerStack.trailingAnchor.constraint(equalTo: bubble.trailingAnchor)
    NSLayoutConstraint.activate([
      footerStack.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 12),
      footerTop,
      footerStack.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -12),
      footerStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2),
    ])

    let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
    gesture.minimumPressDuration = 0.45
    gesture.cancelsTouchesInView = false
    gesture.delegate = self
    contentView.addGestureRecognizer(gesture)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func prepareForReuse() {
    super.prepareForReuse()
    NEAnimatedImageView.setPlaybackEnabled(false, in: self)
    receivedReactionGroups = []
    selectedReactions = []
    sendingStatus.reset()
  }

  func configure(
    _ message: NEChatMessageItem,
    reactions: [Int],
    showsAvatar: Bool,
    avatarURL: URL?,
    groupStart: Bool,
    groupEnd: Bool,
    replyName: String,
    avatarName: String = "",
    translation: String? = nil,
    receiptState: NEChatMessageReceiptState? = nil,
    isGroupReceipt: Bool = false,
    isPinned: Bool = false,
    pinnedBy: String? = nil,
    fontSize: CGFloat = 15,
    readReceiptsEnabled: Bool = true,
    topSpacing: CGFloat = 2,
    isSelecting: Bool = false,
    allowsStatus: Bool = true
  ) {
    textHorizontalInsets = showsAvatar && !message.isSelf ? 84 : 68
    representedMessageId = message.id
    currentMentionTokens = NEMentionDocument(text: message.text, tokens: message.mentions).validTokens()
    let showsIdentity = showsAvatar && groupStart && !message.isSelf
    senderName.configure(name: avatarName, messageId: message.id, visible: showsIdentity, palette: palette)
    senderTop.constant = topSpacing
    bubbleTop.constant = topSpacing + (showsIdentity ? NEMessageSenderNameLabel.bodyOffset : 0)
    footerLeading.isActive = !message.isSelf
    footerTrailing.isActive = message.isSelf
    footerStack.alignment = message.isSelf ? .trailing : .leading
    reactionMinimumWidth.isActive = !reactions.isEmpty || !receivedReactionGroups.isEmpty
    configureReactions(reactions)
    bubble.semanticContentAttribute = contentView.semanticContentAttribute
    bubble.isOutgoing = message.isSelf
    setNeedsLayout()
    let showAvatarImage = showsAvatar && groupStart
    avatarBinding.configure(avatar, senderId: message.senderId, url: avatarURL,
                            name: avatarName, visible: showAvatarImage)
    leadingWithAvatar.isActive = false
    if showsAvatar {
      leading.isActive = false
      leadingWithAvatar.isActive = true
    }
    avatarAccountId = message.senderId
    let hasReply = !message.replyMessageId.isEmpty || !message.replyText.isEmpty
    isStandaloneEmoji = currentMentionTokens.isEmpty && NEStandaloneEmojiPolicy.isSingleEmoji(message.text)
    receiptBodyAnchor.isActive = !isStandaloneEmoji
    receiptEmojiAnchor.isActive = isStandaloneEmoji
    label.isHidden = isStandaloneEmoji
    standaloneEmoji.isHidden = !isStandaloneEmoji
    standaloneEmoji.accessibilityIdentifier = "message.emoji.body.\(message.id)"
    standaloneEmoji.accessibilityLabel = message.text
    standaloneEmoji.image = isStandaloneEmoji
      ? NEStandaloneEmojiPolicy.image(for: message.text) : nil
    // Keep the pre-existing body alignment; reactions only affect container width.
    labelLeading.isActive = !isStandaloneEmoji && (!hasReply || !message.isSelf)
    labelMinimumLeading.isActive = !isStandaloneEmoji
    labelTrailing.isActive = !isStandaloneEmoji
    labelBottom.isActive = !isStandaloneEmoji
    emojiSizeConstraints.forEach { $0.isActive = isStandaloneEmoji }
    emojiMinimumLeading.isActive = isStandaloneEmoji
    emojiLeading.constant = hasReply ? 12 : 0
    // Reactions can widen the transparent body. Keep an outgoing emoji at the
    // sending edge, just as quoted outgoing bodies already do.
    emojiLeading.isActive = isStandaloneEmoji && !message.isSelf
    emojiTrailing.constant = hasReply ? -12 : 0
    emojiTrailing.isActive = isStandaloneEmoji && message.isSelf
    emojiTopPlain.isActive = isStandaloneEmoji && !hasReply
    emojiTopReply.isActive = isStandaloneEmoji && hasReply
    emojiBottom.constant = hasReply ? -8 : 0
    emojiBottom.isActive = isStandaloneEmoji
    replyMinimumWidth.isActive = hasReply
    replyMaximumWidth.isActive = hasReply
    label.setAvailableWidth(maximumTextWidth(in: contentView.bounds.width))
    replyStack.isHidden = !hasReply
    labelTopPlain.isActive = !isStandaloneEmoji && !hasReply
    labelTopReply.isActive = !isStandaloneEmoji && hasReply
    replyMessageId = message.replyMessageId
    let name = replyName.isEmpty ? message.replySenderId : replyName
    bubble.accessibilityIdentifier = "message.bubble.\(message.id)"
    replyStack.accessibilityIdentifier = "message.quote.\(message.id)"
    replyHeight.constant = NEChatReplyQuoteView.height(thumbnailURL: message.replyThumbnailURL)
    // Hidden quote labels still participate in Auto Layout. Clear their previous
    // content so a reused sender name cannot widen a standalone 48pt emoji body.
    replyStack.configure(name: hasReply ? name : "", text: hasReply ? message.replyText : "",
                         thumbnailURL: hasReply ? message.replyThumbnailURL : nil,
                         foreground: message.isSelf && !isStandaloneEmoji ? palette.outgoingText : palette.incomingText,
                         font: palette.messageQuoteFont,
                         thumbnailKind: hasReply ? message.replyKind : nil, playIcon: palette.replyPlayIcon)
    receipt.semanticContentAttribute = contentView.semanticContentAttribute
    receipt.configure(state: message.isSelf && readReceiptsEnabled && !isSelecting && message.sendState == .sent ? receiptState : nil,
                      color: palette.readReceipt, track: palette.readReceiptTrack, isGroup: isGroupReceipt,
                      progressFill: palette.readReceiptFill)
    receipt.accessibilityIdentifier = "message.receipt.\(message.id)"

    pinLabel.configure(name: pinnedBy, messageId: message.id, palette: palette)
    pinLabel.isHidden = !isPinned
    if let translation, !translation.isEmpty, !message.isSelf {
      let prefix = NEL10n.text("chat_translation_prefix")
      let text = "\(prefix)\n\(translation)"
      translationLabel.text = text
      translationLabel.isHidden = false
      translationLabel.textColor = palette.secondary
    } else {
      translationLabel.text = nil
      translationLabel.isHidden = true
    }

    if message.isSelf {
      avatar.isHidden = true
      leadingWithAvatar.isActive = false
      leading.isActive = false; trailing.isActive = true
      bubble.backgroundColor = palette.outgoing
      applyDisplayText(message.text, color: palette.outgoingText, fontSize: fontSize)
    } else {
      trailing.isActive = false
      if !showsAvatar { leading.isActive = true }
      bubble.backgroundColor = palette.incoming
      applyDisplayText(message.text.isEmpty ? NEL10n.text("msg_custom") : message.text, color: palette.incomingText, fontSize: fontSize)
    }
    bubble.usesMessageShape = !isStandaloneEmoji
    if isStandaloneEmoji { bubble.backgroundColor = .clear }
    sendingStatus.anchor(to: isStandaloneEmoji && !hasReply ? standaloneEmoji : bubble, isSelecting: isSelecting)
    sendingStatus.configure(message, isSelecting: isSelecting, allowsStatus: allowsStatus, palette: palette)
    sendingStatus.onRetry = { [weak self] in self?.onResend?() }
    let hasFooter = footerStack.arrangedSubviews.contains { !$0.isHidden }
    footerTop.constant = reactions.isEmpty && receivedReactionGroups.isEmpty ? (hasFooter ? 4 : 0) : -8
  }

  private func applyDisplayText(_ raw: String, color: UIColor, fontSize: CGFloat) {
    let text = raw.isEmpty ? NEL10n.text("msg_custom") : raw
    currentText = text
    let paragraph = NSMutableParagraphStyle()
    paragraph.minimumLineHeight = fontSize * 1.7
    paragraph.maximumLineHeight = fontSize * 1.7
    let attr = NSMutableAttributedString(
      string: text,
      attributes: [
        .font: palette.messageFont.withSize(fontSize),
        .foregroundColor: color,
        .paragraphStyle: paragraph,
      ]
    )
    let types = NSTextCheckingResult.CheckingType.link.rawValue
      | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
    if let detector = try? NSDataDetector(types: types) {
      let full = NSRange(location: 0, length: (text as NSString).length)
      detector.enumerateMatches(in: text, options: [], range: full) { result, _, _ in
        guard let result, !self.currentMentionTokens.contains(where: { NSIntersectionRange($0.range, result.range).length > 0 }) else { return }
        attr.addAttributes(
          [
            .foregroundColor: color,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
          ],
          range: result.range
        )
      }
    }
    label.configure(base: attr, mentions: currentMentionTokens, font: palette.messageFont.withSize(fontSize),
                    fill: bubble.isOutgoing ? palette.mentionOutgoingFill : palette.mentionIncomingFill,
                    foreground: bubble.isOutgoing ? palette.mentionOutgoingText : palette.mentionIncomingText,
                    isRTL: effectiveUserInterfaceLayoutDirection == .rightToLeft)
  }

  /// UTF-16 character lookup is also used by accessibility/geometry tests without gesture timing.
  @discardableResult
  func activateMention(atUTF16 index: Int) -> Bool {
    guard let mention = currentMentionTokens.first(where: { NSLocationInRange(index, $0.range) }) else { return false }
    if mention.accountId != NEMentionDocument.allAccountId { onMentionTap?(mention.accountId) }
    return true
  }

  override func systemLayoutSizeFitting(_ targetSize: CGSize,
                                        withHorizontalFittingPriority horizontalFittingPriority: UILayoutPriority,
                                        verticalFittingPriority: UILayoutPriority) -> CGSize {
    #if DEBUG
    Self.fittingDiagnostic?("fitting-entry", representedMessageId, self, targetSize)
    #endif
    // UITableView supplies the row width. Let UIKit reserve any accessory
    // before measuring text; a reused cell may still have its previous width.
    if targetSize.width.isFinite, targetSize.width > 0 {
      bounds.size.width = targetSize.width
      #if DEBUG
      Self.fittingDiagnostic?("fitting-bounds", representedMessageId, self, targetSize)
      #endif
      setNeedsLayout()
      layoutIfNeeded()
      #if DEBUG
      Self.fittingDiagnostic?("fitting-layout", representedMessageId, self, targetSize)
      #endif
    }
    let contentWidth = contentView.bounds.width
    reactionRow.setAvailableWidth(maximumReactionWidth(in: contentWidth))
    label.setAvailableWidth(maximumTextWidth(in: contentWidth))
    let result = super.systemLayoutSizeFitting(targetSize, withHorizontalFittingPriority: horizontalFittingPriority,
                                             verticalFittingPriority: verticalFittingPriority)
    #if DEBUG
    Self.fittingDiagnostic?("fitting-result", representedMessageId, self, result)
    #endif
    return result
  }

  override func layoutSubviews() {
    #if DEBUG
    Self.fittingDiagnostic?("layout-entry", representedMessageId, self, bounds.size)
    #endif
    super.layoutSubviews()
    reactionRow.setAvailableWidth(maximumReactionWidth(in: contentView.bounds.width))
    label.setAvailableWidth(maximumTextWidth(in: contentView.bounds.width))
    #if DEBUG
    Self.fittingDiagnostic?("layout-result", representedMessageId, self, bounds.size)
    #endif
  }

  /// Match the body constraints before asking TextKit for intrinsic height.
  /// Reply bubbles have an additional cap even when the table grows wider.
  private func maximumTextWidth(in contentWidth: CGFloat) -> CGFloat {
    let replyBodyWidth = replyMaximumWidth.isActive
      ? replyMaximumWidth.constant - 2 * labelLeading.constant
      : CGFloat.greatestFiniteMagnitude
    return max(32, min(contentWidth - textHorizontalInsets, replyBodyWidth))
  }

  /// The external footer uses the bubble's horizontal budget, not the body's
  /// 12pt text insets. It still respects quote caps and actual editing width.
  private func maximumReactionWidth(in contentWidth: CGFloat) -> CGFloat {
    let replyWidth = replyMaximumWidth.isActive ? replyMaximumWidth.constant : CGFloat.greatestFiniteMagnitude
    return max(32, min(contentWidth - textHorizontalInsets + 24, replyWidth))
  }

  private func configureReactions(_ indices: [Int]) {
    reactionRow.setAvailableWidth(maximumReactionWidth(in: contentView.bounds.width))
    reactionRow.configure(indices: indices, selected: selectedReactions,
                          receivedGroups: receivedReactionGroups,
                          palette: palette,
                          onReact: { [weak self] index in self?.onReact?(index) },
                          onAdd: { [weak self] in self?.onAddReaction?() })
  }

  func containsMessageContent(at point: CGPoint) -> Bool {
    guard !reactionRow.containsButton(at: point, in: self) else { return false }
    if isStandaloneEmoji {
      return NEMessageHitGeometry.contains(point, in: self, view: standaloneEmoji)
        || NEMessageHitGeometry.contains(point, in: self, view: replyStack)
    }
    return NEMessageHitGeometry.contains(point, in: self, view: bubble)
  }

  override func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    guard gestureRecognizer is UILongPressGestureRecognizer, gestureRecognizer.view === contentView else { return true }
    return !NEMessageHitGeometry.isControl(touch.view, before: contentView)
      && containsMessageContent(at: touch.location(in: self))
  }

  @objc private func handleAvatarTap() {
    guard !avatarAccountId.isEmpty else { return }
    onAvatarTap?(avatarAccountId)
  }

  @objc private func handleReplyTap() {
    guard !replyMessageId.isEmpty else { return }
    onReplyTap?(replyMessageId)
  }

  @objc private func handleTextTap(_ gesture: UITapGestureRecognizer) {
    activateText(at: gesture.location(in: label))
  }

  @discardableResult
  func activateText(at point: CGPoint) -> Bool {
    guard let attributedText = label.attributedText, !currentText.isEmpty else { return false }
    let characterIndex: Int
    if let projection = label.projection {
      guard let displayIndex = label.displayedCharacterIndex(at: point),
            let source = projection.sourceIndex(atDisplayIndex: displayIndex) else { return false }
      characterIndex = source
    } else {
      let storage = NSTextStorage(attributedString: attributedText)
      let manager = NSLayoutManager()
      let container = NSTextContainer(size: label.bounds.size)
      container.lineFragmentPadding = 0
      container.maximumNumberOfLines = label.numberOfLines
      container.lineBreakMode = label.lineBreakMode
      manager.addTextContainer(container)
      storage.addLayoutManager(manager)
      manager.ensureLayout(for: container)
      let textBounds = manager.usedRect(for: container)
      let location = CGPoint(x: point.x, y: point.y - max(0, (label.bounds.height - textBounds.height) / 2))
      guard textBounds.contains(location) else { return false }
      let glyphIndex = manager.glyphIndex(for: location, in: container)
      guard glyphIndex < manager.numberOfGlyphs else { return false }
      let glyphBounds = manager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: container)
      guard glyphBounds.insetBy(dx: -3, dy: -3).contains(location) else { return false }
      characterIndex = manager.characterIndexForGlyph(at: glyphIndex)
    }
    if activateMention(atUTF16: characterIndex) { return true }
    guard let onOpenLink else { return false }
    let types = NSTextCheckingResult.CheckingType.link.rawValue | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
    guard let detector = try? NSDataDetector(types: types) else { return false }
    let range = NSRange(location: 0, length: (currentText as NSString).length)
    guard let result = detector.matches(in: currentText, options: [], range: range).first(where: {
      NSLocationInRange(characterIndex, $0.range)
    }) else { return false }
    if let url = result.url {
      onOpenLink(url)
      return true
    } else if let phone = result.phoneNumber {
      let digits = phone.filter { $0.isNumber || $0 == "+" }
      if let url = URL(string: "tel://\(digits)") { onOpenLink(url); return true }
    }
    return false
  }

  @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
    guard gesture.state == .began else { return }
    onLongPress?(gesture.location(in: window))
  }

}

/// The small corner follows the sender's top trailing edge, including RTL.
private final class NEUIKitBubbleBackground: UIView {
  var usesMessageShape = true {
    didSet { layer.mask = usesMessageShape ? shape : nil }
  }
  var isOutgoing = false { didSet { setNeedsLayout() } }
  private let shape = CAShapeLayer()

  override init(frame: CGRect = .zero) {
    super.init(frame: frame)
    layer.mask = shape
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    shape.frame = bounds
    let right = isOutgoing != (effectiveUserInterfaceLayoutDirection == .rightToLeft)
    let path = UIBezierPath(roundedRect: bounds, cornerRadius: 20)
    // Replace the rounded top corner with the four-point corner.
    let w = bounds.width, h = bounds.height
    guard w > 0, h > 0 else { shape.path = nil; return }
    let large = min(20, min(w, h) / 2)
    let tl: CGFloat = right ? large : min(4, large)
    let tr: CGFloat = right ? min(4, large) : large
    path.removeAllPoints()
    path.move(to: CGPoint(x: tl, y: 0))
    path.addLine(to: CGPoint(x: w - tr, y: 0))
    path.addArc(withCenter: CGPoint(x: w - tr, y: tr), radius: tr, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
    path.addLine(to: CGPoint(x: w, y: h - large))
    path.addArc(withCenter: CGPoint(x: w - large, y: h - large), radius: large, startAngle: 0, endAngle: .pi / 2, clockwise: true)
    path.addLine(to: CGPoint(x: large, y: h))
    path.addArc(withCenter: CGPoint(x: large, y: h - large), radius: large, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
    path.addLine(to: CGPoint(x: 0, y: tl))
    path.addArc(withCenter: CGPoint(x: tl, y: tl), radius: tl, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
    path.close()
    shape.path = path.cgPath
  }
}

/// Shared quote, PIN and reaction chrome for all attachment message bodies.
/// Each subclass owns only bodyContainer; vertical metadata participates in self sizing.
class NEUIKitMediaCell: UITableViewCell, NEUIKitThemedMessageCell, NEUIKitMessageHitCell {
  fileprivate var palette = NEUIKitMessagePalette()
  let bodyContainer = UIView()
  private let senderName = NEMessageSenderNameLabel()
  private(set) var showsSenderHeader = false
  var onReplyTap: ((String) -> Void)?
  var onAddReaction: (() -> Void)?
  var onReact: ((Int) -> Void)?
  var selectedReactions: Set<Int> = []
  var receivedReactionGroups: [NEUnicodeReactionGroup] = []
  private let stack = UIStackView()
  private let quoteContainer = NEUIKitBubbleBackground()
  private let quote = NEChatReplyQuoteView()
  private var quoteHeight: NSLayoutConstraint!
  private var quoteContainerTop: NSLayoutConstraint!
  private var replyQuoteHeight: CGFloat = 40
  private let receipt = NEChatMessageReceiptView()
  private let sendingStatus = NEMessageSendingStatusView()
  private var messageBodyView: UIView?
  private var bodyTop: NSLayoutConstraint?
  private var bodyBottom: NSLayoutConstraint?
  private var receiptBodyConstraints: [NSLayoutConstraint] = []
  private var receiptQuoteConstraints: [NSLayoutConstraint] = []
  var replyBodySpacing: CGFloat { 8 }
  private var replyOffset: CGFloat { 8 + replyQuoteHeight + replyBodySpacing }
  private let footerContainer = UIView()
  private let footer = UIStackView()
  private let pin = NEMessagePinStatusView()
  private let reactionRow = NEMessageReactionView()
  private var reactionHorizontalInsets: CGFloat = 24
  private var footerLeading: NSLayoutConstraint!
  private var footerTrailing: NSLayoutConstraint!
  private var replyId = ""

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    contentView.backgroundColor = .clear
    selectionStyle = .none
    stack.axis = .vertical
    stack.spacing = 0
    stack.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(stack)
    for view in [bodyContainer, footerContainer] {
      stack.addArrangedSubview(view)
    }
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      stack.topAnchor.constraint(equalTo: contentView.topAnchor),
      stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])
    bodyContainer.addSubview(senderName)
    NSLayoutConstraint.activate([
      senderName.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: 3),
      senderName.trailingAnchor.constraint(lessThanOrEqualTo: bodyContainer.trailingAnchor, constant: -12),
    ])
    // The backdrop and quote share the attachment's bubble geometry; the attachment
    // remains in its existing body container so preview/playback callbacks stay intact.
    bodyContainer.addSubview(quoteContainer)
    quoteContainer.addSubview(quote)
    quoteContainer.translatesAutoresizingMaskIntoConstraints = false
    quote.translatesAutoresizingMaskIntoConstraints = false
    quoteHeight = quote.heightAnchor.constraint(equalToConstant: 40)
    NSLayoutConstraint.activate([
      quote.leadingAnchor.constraint(equalTo: quoteContainer.leadingAnchor, constant: 12),
      quote.trailingAnchor.constraint(equalTo: quoteContainer.trailingAnchor, constant: -12),
      quote.topAnchor.constraint(equalTo: quoteContainer.topAnchor, constant: 8),
      quoteHeight,
    ])
    quote.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openQuote)))
    contentView.addSubview(receipt)
    contentView.addSubview(sendingStatus)
    receipt.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      receipt.widthAnchor.constraint(equalToConstant: 16),
      receipt.heightAnchor.constraint(equalToConstant: 16),
    ])
    footer.axis = .vertical
    footer.spacing = 3
    footer.alignment = .leading
    footer.translatesAutoresizingMaskIntoConstraints = false
    footerContainer.addSubview(footer)
    reactionRow.setContentCompressionResistancePriority(.required, for: .horizontal)
    footer.addArrangedSubview(reactionRow)
    footer.addArrangedSubview(pin)
    footerLeading = footer.leadingAnchor.constraint(equalTo: footerContainer.leadingAnchor, constant: 12)
    footerTrailing = footer.trailingAnchor.constraint(equalTo: footerContainer.trailingAnchor, constant: -12)
    let footerBottom = footer.bottomAnchor.constraint(equalTo: footerContainer.bottomAnchor, constant: -3)
    footerBottom.priority = .defaultHigh
    NSLayoutConstraint.activate([
      footer.topAnchor.constraint(equalTo: footerContainer.topAnchor),
      footerBottom,
      footer.leadingAnchor.constraint(greaterThanOrEqualTo: footerContainer.leadingAnchor, constant: 12),
      footer.trailingAnchor.constraint(lessThanOrEqualTo: footerContainer.trailingAnchor, constant: -12),
    ])
    quoteContainer.isHidden = true
    footerContainer.isHidden = true
    receipt.isHidden = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func prepareForReuse() {
    super.prepareForReuse()
    NEAnimatedImageView.setPlaybackEnabled(false, in: self)
    onReplyTap = nil
    onAddReaction = nil
    onReact = nil
    receivedReactionGroups = []
    selectedReactions = []
    replyId = ""
    showsSenderHeader = false
    senderName.isHidden = true
    configureReplyLayout(false)
    quoteContainer.isHidden = true
    footerContainer.isHidden = true
    receipt.isHidden = true
    receipt.onTap = nil
    sendingStatus.reset()
  }

  /// Subclasses register their existing top/bottom anchors once. Only quote padding
  /// changes; their body contents and actions remain owned by the original cell.
  func applyLayoutDirection(_ semantics: UISemanticContentAttribute) {
    for view in [stack, bodyContainer, quoteContainer, quote, receipt, footerContainer, footer] {
      view.semanticContentAttribute = semantics
    }
    messageBodyView?.semanticContentAttribute = semantics
  }

  func makeBodyTopConstraint(_ view: UIView) -> NSLayoutConstraint {
    messageBodyView = view
    senderName.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
    footerLeading.isActive = false
    footerTrailing.isActive = false
    footerLeading = footer.leadingAnchor.constraint(equalTo: view.leadingAnchor)
    footerTrailing = footer.trailingAnchor.constraint(equalTo: view.trailingAnchor)
    quoteContainerTop = quoteContainer.topAnchor.constraint(equalTo: view.topAnchor, constant: -replyOffset)
    NSLayoutConstraint.activate([
      quoteContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      quoteContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      quoteContainerTop,
      quoteContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: 8),
    ])
    receiptBodyConstraints = [
      receipt.trailingAnchor.constraint(equalTo: view.leadingAnchor, constant: -4),
      receipt.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ]
    receiptQuoteConstraints = [
      receipt.trailingAnchor.constraint(equalTo: quoteContainer.leadingAnchor, constant: -4),
      receipt.bottomAnchor.constraint(equalTo: quoteContainer.bottomAnchor),
    ]
    NSLayoutConstraint.activate(receiptBodyConstraints)
    let constraint = view.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: 3)
    bodyTop = constraint
    return constraint
  }

  func makeBodyBottomConstraint(_ view: UIView) -> NSLayoutConstraint {
    let constraint = view.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor, constant: -3)
    bodyBottom = constraint
    return constraint
  }

  func configureReplyLayout(_ enabled: Bool) {
    NSLayoutConstraint.deactivate(receiptBodyConstraints + receiptQuoteConstraints)
    NSLayoutConstraint.activate(enabled ? receiptQuoteConstraints : receiptBodyConstraints)
    bodyTop?.constant = 3 + (enabled ? replyOffset : 0) + (showsSenderHeader ? NEMessageSenderNameLabel.bodyOffset : 0)
    bodyBottom?.constant = enabled ? -11 : -3
    setNeedsLayout()
  }

  func configureReceipt(state: NEChatMessageReceiptState?, isGroup: Bool, onTap: @escaping () -> Void) {
    receipt.configure(state: state, color: palette.readReceipt, track: palette.readReceiptTrack, isGroup: isGroup,
                      progressFill: palette.readReceiptFill)
    receipt.onTap = onTap
    setNeedsLayout()
  }

  func configureSendingStatus(_ message: NEChatMessageItem, isSelecting: Bool,
                              allowsStatus: Bool, onRetry: @escaping () -> Void) {
    guard let body = quoteContainer.isHidden ? messageBodyView : quoteContainer else {
      sendingStatus.reset()
      return
    }
    sendingStatus.anchor(to: body, isSelecting: isSelecting)
    sendingStatus.configure(message, isSelecting: isSelecting, allowsStatus: allowsStatus, palette: palette)
    sendingStatus.onRetry = onRetry
  }

  func resetSendingStatus() { sendingStatus.reset() }

  override func systemLayoutSizeFitting(_ targetSize: CGSize,
                                        withHorizontalFittingPriority horizontalFittingPriority: UILayoutPriority,
                                        verticalFittingPriority: UILayoutPriority) -> CGSize {
    // Resolve UIKit's real content width, including the native selection control,
    // before wrapping. Fixed attachment bodies keep their original dimensions.
    if targetSize.width.isFinite, targetSize.width > 0 {
      bounds.size.width = targetSize.width
      setNeedsLayout()
      layoutIfNeeded()
    }
    reactionRow.setAvailableWidth(max(32, contentView.bounds.width - reactionHorizontalInsets))
    return super.systemLayoutSizeFitting(targetSize, withHorizontalFittingPriority: horizontalFittingPriority,
                                         verticalFittingPriority: verticalFittingPriority)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    reactionRow.setAvailableWidth(max(32, contentView.bounds.width - reactionHorizontalInsets))
    contentView.bringSubviewToFront(receipt)
    contentView.bringSubviewToFront(sendingStatus)
  }

  func containsPrimaryMessageBody(at point: CGPoint) -> Bool {
    guard let messageBodyView else { return false }
    return NEMessageHitGeometry.contains(point, in: self, view: messageBodyView)
  }

  func containsMessageContent(at point: CGPoint) -> Bool {
    guard !reactionRow.containsButton(at: point, in: self) else { return false }
    return containsPrimaryMessageBody(at: point)
      || NEMessageHitGeometry.contains(point, in: self, view: quoteContainer)
  }

  override func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    guard gestureRecognizer.view === bodyContainer else { return true }
    guard !NEMessageHitGeometry.isControl(touch.view, before: bodyContainer) else { return false }
    let point = touch.location(in: self)
    if gestureRecognizer is UITapGestureRecognizer {
      // A quote keeps its own jump action; an attachment opens only from its body.
      return containsPrimaryMessageBody(at: point)
        && !NEMessageHitGeometry.contains(point, in: self, view: quote)
    }
    if gestureRecognizer is UILongPressGestureRecognizer {
      return containsMessageContent(at: point)
    }
    return true
  }

  func configureMetadata(_ message: NEChatMessageItem, replyName: String, reactions: [Int], isPinned: Bool, pinnedBy: String? = nil, showsAvatar: Bool, senderName: String = "", groupStart: Bool = true) {
    showsSenderHeader = showsAvatar && groupStart && !message.isSelf
    self.senderName.configure(name: senderName, messageId: message.id, visible: showsSenderHeader, palette: palette)
    reactionHorizontalInsets = showsAvatar && !message.isSelf ? 60 : 24
    replyId = message.replyMessageId
    let showQuote = !replyId.isEmpty || !message.replyText.isEmpty
    replyQuoteHeight = NEChatReplyQuoteView.height(thumbnailURL: message.replyThumbnailURL)
    quoteHeight.constant = replyQuoteHeight
    quoteContainerTop?.constant = -replyOffset
    configureReplyLayout(showQuote)
    quoteContainer.isHidden = !showQuote
    quoteContainer.isOutgoing = message.isSelf
    quoteContainer.backgroundColor = message.isSelf ? palette.outgoing : palette.incoming
    quoteContainer.accessibilityIdentifier = showQuote ? "message.bubble.\(message.id)" : nil
    messageBodyView?.accessibilityIdentifier = showQuote ? "message.body.\(message.id)" : "message.bubble.\(message.id)"
    (messageBodyView as? NEUIKitBubbleBackground)?.isOutgoing = message.isSelf
    quote.configure(name: replyName.isEmpty ? message.replySenderId : replyName,
                    text: message.replyText.isEmpty ? NEL10n.text("action_reply") : message.replyText,
                    thumbnailURL: message.replyThumbnailURL,
                    foreground: message.isSelf ? palette.outgoingText : palette.incomingText,
                    font: palette.messageQuoteFont,
                    thumbnailKind: message.replyKind, playIcon: palette.replyPlayIcon)
    quote.accessibilityIdentifier = "message.quote.\(message.id)"
    receipt.accessibilityIdentifier = "message.receipt.\(message.id)"
    bodyContainer.gestureRecognizers?.filter {
      $0 is UITapGestureRecognizer || $0 is UILongPressGestureRecognizer
    }.forEach { $0.delegate = self }
    footerLeading.isActive = false
    footerTrailing.isActive = false
    if message.isSelf {
      footerTrailing.isActive = true
    } else {
      footerLeading.isActive = true
    }
    pin.configure(name: pinnedBy, messageId: message.id, palette: palette)
    pin.isHidden = !isPinned
    reactionRow.setAvailableWidth(max(32, contentView.bounds.width - reactionHorizontalInsets))
    reactionRow.configure(indices: reactions, selected: selectedReactions,
                          receivedGroups: receivedReactionGroups,
                          palette: palette,
                          onReact: { [weak self] index in self?.onReact?(index) },
                          onAdd: { [weak self] in self?.onAddReaction?() })
    let hasReactions = !reactions.isEmpty || !receivedReactionGroups.isEmpty
    stack.spacing = hasReactions ? -11 : (isPinned ? 1 : 0)
    footerContainer.isHidden = !isPinned && !hasReactions
  }


  @objc private func openQuote() {
    guard !replyId.isEmpty else { return }
    onReplyTap?(replyId)
  }
}

enum NEMessageMediaLayout {
  /// The design uses a 200pt media column; fit the source aspect without stretching.
  static func size(original: CGSize) -> CGSize {
    guard original.width.isFinite, original.height.isFinite,
          original.width > 0, original.height > 0 else { return CGSize(width: 200, height: 150) }
    let scale = min(200 / original.width, 320 / original.height)
    return CGSize(width: original.width * scale, height: original.height * scale)
  }
}

/// Cell-local request identity; decoded pixels use the existing shared image cache.
/// Reconfiguring metadata or switching between grouped and ordinary images must
/// not clear an already loaded thumbnail and start an uncached request again.
@MainActor
private final class NEMessageImageBinding {
  private weak var imageView: UIImageView?
  private var accountId: String?
  private var messageId: String?
  private var url: URL?
  private var generation = UUID()
  private var task: Task<Void, Never>?

  deinit { task?.cancel() }

  func configure(_ imageView: UIImageView, messageId: String, url: URL?) {
    let accountId = NEAccountContext.accountId
    let sourceChanged = self.imageView !== imageView || self.url != url || self.accountId != accountId
    if sourceChanged || self.messageId != messageId {
      task?.cancel()
      task = nil
      generation = UUID()
      if sourceChanged { imageView.image = nil }
      self.imageView = imageView
      self.accountId = accountId
      self.messageId = messageId
      self.url = url
    }
    guard let url else { imageView.image = nil; return }
    guard imageView.image == nil else { return }
    let loader = NEImageLoader.shared
    if let cached = loader.cachedImage(for: url) {
      task?.cancel()
      task = nil
      imageView.image = cached
      return
    }
    guard task == nil else { return }
    let requestedGeneration = generation
    task = Task { [weak self, weak imageView] in
      let image = await loader.load(url)
      guard !Task.isCancelled, let self, let imageView,
            self.generation == requestedGeneration, self.messageId == messageId,
            self.url == url, self.imageView === imageView,
            self.accountId == accountId, NEAccountContext.accountId == accountId else { return }
      self.task = nil
      if let image { imageView.image = image }
    }
  }

  func reset() {
    task?.cancel()
    task = nil
    generation = UUID()
    messageId = nil
    url = nil
    accountId = nil
    imageView?.image = nil
    imageView = nil
  }
}

final class NEUIKitImageCell: NEUIKitMediaCell, NEUIKitAvatarMessageCell, NEUIKitTransferMessageCell {
  var onLongPress: ((CGPoint) -> Void)?
  var onAvatarTap: ((String) -> Void)?
  private var representedMessageId = ""
  private var avatarAccountId = ""
  var onTap: ((URL) -> Void)?
  private var fullURL: URL?
  fileprivate let avatar: UIImageView = NEAnimatedImageView()
  private let avatarBinding = NEMessageAvatarBinding()
  private var leadingWithAvatar: NSLayoutConstraint!
  private let photo = NEAnimatedImageView()
  private var mediaWidth: NSLayoutConstraint!
  private var mediaHeight: NSLayoutConstraint!
  private let progressLabel = UILabel()
  private var leading: NSLayoutConstraint!
  private var trailing: NSLayoutConstraint!
  private let imageBinding = NEMessageImageBinding()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    selectionStyle = .none
    bodyContainer.backgroundColor = .clear
    photo.translatesAutoresizingMaskIntoConstraints = false
    photo.contentMode = .scaleAspectFill
    photo.clipsToBounds = true
    photo.layer.cornerRadius = 20
    photo.layer.cornerCurve = .continuous
    photo.backgroundColor = UIColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1)
    bodyContainer.addSubview(photo)
    avatar.translatesAutoresizingMaskIntoConstraints = false
    avatar.contentMode = .scaleAspectFill
    avatar.clipsToBounds = true
    avatar.layer.cornerRadius = 14
    avatar.isHidden = true
    avatar.isUserInteractionEnabled = true
    avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleAvatarTap)))
    avatar.backgroundColor = UIColor(red: 0.85, green: 0.87, blue: 0.9, alpha: 1)
    bodyContainer.addSubview(avatar)
    NSLayoutConstraint.activate([
      avatar.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12),
      avatar.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: 3),
      avatar.widthAnchor.constraint(equalToConstant: 28),
      avatar.heightAnchor.constraint(equalToConstant: 28),
    ])
    leading = photo.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12)
    leadingWithAvatar = photo.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
    trailing = photo.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor, constant: -12)
    mediaWidth = photo.widthAnchor.constraint(equalToConstant: 200)
    mediaHeight = photo.heightAnchor.constraint(equalToConstant: 150)
    NSLayoutConstraint.activate([
      makeBodyTopConstraint(photo),
      makeBodyBottomConstraint(photo),
      mediaWidth, mediaHeight,
    ])
    progressLabel.translatesAutoresizingMaskIntoConstraints = false
    progressLabel.font = .systemFont(ofSize: 12, weight: .medium)
    progressLabel.textColor = .white
    progressLabel.textAlignment = .center
    progressLabel.backgroundColor = UIColor.black.withAlphaComponent(0.45)
    progressLabel.layer.cornerRadius = 10
    progressLabel.clipsToBounds = true
    progressLabel.isHidden = true
    bodyContainer.addSubview(progressLabel)
    NSLayoutConstraint.activate([
      progressLabel.centerXAnchor.constraint(equalTo: photo.centerXAnchor),
      progressLabel.centerYAnchor.constraint(equalTo: photo.centerYAnchor),
      progressLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
      progressLabel.heightAnchor.constraint(equalToConstant: 22),
    ])
    let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
    gesture.minimumPressDuration = 0.45
    gesture.cancelsTouchesInView = false
    bodyContainer.addGestureRecognizer(gesture)
    bodyContainer.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }


  override func prepareForReuse() {
    super.prepareForReuse()
    representedMessageId = ""
    onAvatarTap = nil
    onLongPress = nil
    onTap = nil
    imageBinding.reset()
    fullURL = nil
  }

  func configure(_ message: NEChatMessageItem, showsAvatar: Bool, avatarURL: URL?, avatarName: String = "", uploadProgress: Double? = nil) {
    let size = NEMessageMediaLayout.size(original: message.mediaSize)
    mediaWidth.constant = size.width
    mediaHeight.constant = size.height
    representedMessageId = message.id
    avatarAccountId = message.senderId
    progressLabel.accessibilityIdentifier = "message.transfer.\(message.id)"
    updateTransferProgress(upload: uploadProgress, download: nil)
    leading.isActive = false; trailing.isActive = false
    leadingWithAvatar.isActive = false
    avatarBinding.configure(avatar, senderId: message.senderId, url: avatarURL,
                            name: avatarName, visible: showsAvatar && showsSenderHeader)
    if showsAvatar { leadingWithAvatar.isActive = true }
    else if message.isSelf { trailing.isActive = true } else { leading.isActive = true }
    fullURL = message.imageURL ?? message.thumbURL
    photo.backgroundColor = palette.incoming
    imageBinding.configure(photo, messageId: message.id, url: message.imageDisplayURL)
  }

  @objc private func handleAvatarTap() {
    guard !avatarAccountId.isEmpty else { return }
    onAvatarTap?(avatarAccountId)
  }

  func updateTransferProgress(upload: Double?, download: Double?) {
    progressLabel.displayTransferProgress(upload)
  }

  @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
    guard gesture.state == .began else { return }
    onLongPress?(gesture.location(in: window))
  }

  @objc private func handleTap() {
    guard let fullURL else { return }
    onTap?(fullURL)
  }
}

final class NEUIKitAudioCell: NEUIKitMediaCell, NEUIKitAvatarMessageCell {
  var onLongPress: ((CGPoint) -> Void)?
  var onAvatarTap: ((String) -> Void)?
  private var representedMessageId = ""
  private var avatarAccountId = ""
  var onTap: (() -> Void)?
  private let bubble = NEUIKitBubbleBackground()
  private let icon = UIImageView()
  private let waveform = NEAudioWaveformView()
  private var isPlayingAudio = false
  private var renderedPlayingState: Bool?
  private var playbackLevels: [CGFloat] = []
  private var fullWaveform: [CGFloat]?
  private var waveformMessage: NEChatMessageItem?
  private var waveformProvider: ((NEChatMessageItem) async -> [CGFloat]?)?
  private var waveformTask: Task<Void, Never>?
  private var waveformRequest = UUID()
  private var preferredWidth: CGFloat = 278
  private var hasReply = false
  private var maximumWidth: NSLayoutConstraint!
  private let durationLabel = UILabel()
  private let transcriptLabel = UILabel()
  private var bubbleWidth: NSLayoutConstraint!
  private var bubbleHeight: NSLayoutConstraint!
  override var replyBodySpacing: CGFloat { 12 }
  private var bubbleBottom: NSLayoutConstraint!
  private var transcriptBottom: NSLayoutConstraint!
  private var transcriptTop: NSLayoutConstraint!
  private var leading: NSLayoutConstraint!
  private var leadingWithAvatar: NSLayoutConstraint!
  private var trailing: NSLayoutConstraint!
  fileprivate let avatar: UIImageView = NEAnimatedImageView()
  private let avatarBinding = NEMessageAvatarBinding()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear; selectionStyle = .none; bodyContainer.backgroundColor = .clear
    bubble.translatesAutoresizingMaskIntoConstraints = false
    bodyContainer.addSubview(bubble)
    avatar.translatesAutoresizingMaskIntoConstraints = false
    avatar.contentMode = .scaleAspectFill
    avatar.clipsToBounds = true
    avatar.layer.cornerRadius = 14
    avatar.isHidden = true
    avatar.isUserInteractionEnabled = true
    avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleAvatarTap)))
    avatar.backgroundColor = UIColor(red: 0.85, green: 0.87, blue: 0.9, alpha: 1)
    bodyContainer.addSubview(avatar)
    NSLayoutConstraint.activate([
      avatar.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12),
      avatar.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: 3),
      avatar.widthAnchor.constraint(equalToConstant: 28),
      avatar.heightAnchor.constraint(equalToConstant: 28),
    ])
    icon.translatesAutoresizingMaskIntoConstraints = false
    icon.image = UIImage(named: "audio_play", in: NEAssets.bundle, compatibleWith: nil)?.withRenderingMode(.alwaysTemplate)
    icon.contentMode = .center
    icon.tintColor = .label
    bubble.addSubview(icon)
    durationLabel.translatesAutoresizingMaskIntoConstraints = false
    waveform.translatesAutoresizingMaskIntoConstraints = false
    bubble.addSubview(waveform)
    durationLabel.font = .systemFont(ofSize: 15)
    durationLabel.textAlignment = .right
    durationLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
    durationLabel.textColor = .label
    bubble.addSubview(durationLabel)
    leading = bubble.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12)
    leadingWithAvatar = bubble.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
    trailing = bubble.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor, constant: -12)
    transcriptLabel.translatesAutoresizingMaskIntoConstraints = false
    transcriptLabel.font = .systemFont(ofSize: 13)
    transcriptLabel.numberOfLines = 0
    transcriptLabel.textColor = .secondaryLabel
    transcriptLabel.isHidden = true
    bodyContainer.addSubview(transcriptLabel)
    bubbleWidth = bubble.widthAnchor.constraint(equalToConstant: 278)
    bubbleWidth.priority = .defaultHigh
    bubbleHeight = bubble.heightAnchor.constraint(equalToConstant: 48)
    bubbleBottom = makeBodyBottomConstraint(bubble)
    transcriptBottom = transcriptLabel.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor, constant: -3)
    transcriptBottom.isActive = false
    transcriptTop = transcriptLabel.topAnchor.constraint(equalTo: bubble.bottomAnchor, constant: 4)
    maximumWidth = bubble.widthAnchor.constraint(lessThanOrEqualTo: bodyContainer.widthAnchor, constant: -48)
    NSLayoutConstraint.activate([
      makeBodyTopConstraint(bubble),
      maximumWidth,
      bubbleBottom,
      bubbleWidth, bubbleHeight,
      icon.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 12),
      icon.centerYAnchor.constraint(equalTo: bubble.centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: 32),
      icon.heightAnchor.constraint(equalToConstant: 32),
      waveform.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
      waveform.trailingAnchor.constraint(equalTo: durationLabel.leadingAnchor, constant: -12),
      waveform.centerYAnchor.constraint(equalTo: bubble.centerYAnchor),
      waveform.heightAnchor.constraint(equalToConstant: 32),
      waveform.widthAnchor.constraint(greaterThanOrEqualToConstant: 16),
      durationLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 40),
      durationLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12),
      durationLabel.centerYAnchor.constraint(equalTo: bubble.centerYAnchor),
      transcriptTop,
      transcriptLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor),
      transcriptLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor),
    ])
    let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
    gesture.minimumPressDuration = 0.45; gesture.cancelsTouchesInView = false
    bodyContainer.addGestureRecognizer(gesture)
    bodyContainer.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc private func handleTap() { onTap?() }

  override func prepareForReuse() {
    super.prepareForReuse()
    waveformRequest = UUID()
    waveformTask?.cancel()
    waveformTask = nil
    waveformMessage = nil
    waveformProvider = nil
    fullWaveform = nil
    playbackLevels = []
    isPlayingAudio = false
    renderedPlayingState = nil
    waveform.showFixedWaveform()
    representedMessageId = ""
    onAvatarTap = nil
    onLongPress = nil
    onTap = nil
  }

  override func configureReplyLayout(_ enabled: Bool) {
    super.configureReplyLayout(enabled)
    hasReply = enabled
    bubbleWidth.constant = enabled ? 307 : preferredWidth
    bubbleHeight.constant = enabled ? 32 : 48
    transcriptTop.constant = enabled ? 12 : 4
  }

  func configure(_ message: NEChatMessageItem, showsAvatar: Bool, avatarURL: URL?, isPlaying: Bool, avatarName: String = "", transcript: String? = nil,
                 waveformProvider: ((NEChatMessageItem) async -> [CGFloat]?)? = nil) {
    preferredWidth = Self.preferredBubbleWidth(duration: message.duration)
    bubbleWidth.constant = hasReply ? 307 : preferredWidth
    maximumWidth.constant = showsAvatar ? -60 : -48
    if representedMessageId != message.id || waveformMessage?.imageURL != message.imageURL {
      waveformRequest = UUID()
      waveformTask?.cancel()
      waveformTask = nil
      fullWaveform = nil
      playbackLevels = []
    }
    waveformMessage = message
    self.waveformProvider = waveformProvider
    representedMessageId = message.id
    avatarAccountId = message.senderId
    leading.isActive = false; trailing.isActive = false
    leadingWithAvatar.isActive = false
    avatarBinding.configure(avatar, senderId: message.senderId, url: avatarURL,
                            name: avatarName, visible: showsAvatar && showsSenderHeader)
    if showsAvatar { leadingWithAvatar.isActive = true }
    else if message.isSelf { trailing.isActive = true } else { leading.isActive = true }
    bubble.backgroundColor = message.replyMessageId.isEmpty && message.replyText.isEmpty ? (message.isSelf ? palette.outgoing : palette.incoming) : .clear
    let tint: UIColor = message.isSelf ? palette.outgoingText : palette.incomingText
    icon.tintColor = tint
    waveform.tintColor = tint
    setPlaying(isPlaying)
    requestFullWaveform()
    waveform.accessibilityIdentifier = "message.audio.waveform.\(message.id)"
    durationLabel.textColor = tint
    let seconds = max(message.duration, 1)
    durationLabel.text = String(format: "%d:%02d", seconds / 60, seconds % 60)
    if let transcript, !transcript.isEmpty {
      transcriptLabel.text = transcript
      transcriptLabel.textColor = palette.secondary
      transcriptLabel.isHidden = false
      bubbleBottom.isActive = false
      transcriptBottom.isActive = true
    } else {
      transcriptLabel.text = nil
      transcriptLabel.isHidden = true
      transcriptBottom.isActive = false
      bubbleBottom.isActive = true
    }
  }
  func setPlaying(_ isPlaying: Bool) {
    let changed = isPlayingAudio != isPlaying
    isPlayingAudio = isPlaying
    if renderedPlayingState != isPlaying {
      renderedPlayingState = isPlaying
      let tint = icon.tintColor
      icon.image = UIImage(named: isPlaying ? "audio_pause" : "audio_play", in: NEAssets.bundle,
                           compatibleWith: nil)?.withRenderingMode(.alwaysTemplate)
      icon.tintColor = tint
      bubble.isAccessibilityElement = true
      bubble.accessibilityTraits = .button
      bubble.accessibilityLabel = NEL10n.text(isPlaying ? "chat_audio_pause" : "chat_audio_play")
    }
    if !isPlaying { playbackLevels = [] }
    if changed || !isPlaying { renderWaveform(animated: false) }
    // Downloaded audio becomes local at the start of playback; reuse that file
    // for its static envelope, without requesting any additional download.
    if changed, isPlaying { requestFullWaveform() }
  }

  func setPlaybackLevels(_ levels: [CGFloat]) {
    guard isPlayingAudio else { return }
    playbackLevels = levels
    renderWaveform(animated: true)
  }

  private func renderWaveform(animated: Bool) {
    if isPlayingAudio {
      waveform.setLevels(playbackLevels, mode: .live, animated: animated)
    } else if let fullWaveform, !fullWaveform.isEmpty {
      waveform.setLevels(fullWaveform, mode: .full, animated: false)
    } else {
      waveform.showFixedWaveform()
    }
  }

  func resumeWaveformWork() { requestFullWaveform() }

  func suspendWaveformWork() {
    waveformRequest = UUID()
    waveformTask?.cancel()
    waveformTask = nil
    renderWaveform(animated: false)
  }

  private func requestFullWaveform() {
    guard waveformTask == nil, let message = waveformMessage, let provider = waveformProvider else { return }
    let request = UUID()
    waveformRequest = request
    waveformTask = Task { @MainActor [weak self] in
      let levels = await provider(message)
      guard !Task.isCancelled, let self, self.waveformRequest == request,
            self.representedMessageId == message.id,
            self.waveformMessage?.imageURL == message.imageURL else { return }
      self.waveformTask = nil
      self.fullWaveform = levels
      if !self.isPlayingAudio { self.renderWaveform(animated: false) }
    }
  }

  deinit { waveformTask?.cancel() }

  static func preferredBubbleWidth(duration: Int) -> CGFloat {
    278 + CGFloat(min(38, max(0, duration - 7))) * 2
  }

  @objc private func handleAvatarTap() {
    guard !avatarAccountId.isEmpty else { return }
    onAvatarTap?(avatarAccountId)
  }

  @objc private func handle(_ g: UILongPressGestureRecognizer) { if g.state == .began { onLongPress?(g.location(in: window)) } }
}

final class NEUIKitFileCell: NEUIKitMediaCell, NEUIKitAvatarMessageCell, NEUIKitTransferMessageCell {
  var onLongPress: ((CGPoint) -> Void)?
  var onAvatarTap: ((String) -> Void)?
  private var representedMessageId = ""
  private var avatarAccountId = ""
  var onTap: (() -> Void)?
  private let bubble = NEUIKitBubbleBackground()
  private let icon = UIImageView()
  private let nameLabel = UILabel()
  private let sizeLabel = UILabel()
  private let progressLabel = UILabel()
  private var leading: NSLayoutConstraint!
  private var leadingWithAvatar: NSLayoutConstraint!
  private var trailing: NSLayoutConstraint!
  fileprivate let avatar: UIImageView = NEAnimatedImageView()
  private let avatarBinding = NEMessageAvatarBinding()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear; selectionStyle = .none; bodyContainer.backgroundColor = .clear
    bubble.translatesAutoresizingMaskIntoConstraints = false
    bubble.layer.cornerRadius = 18; bubble.clipsToBounds = true
    bodyContainer.addSubview(bubble)
    avatar.translatesAutoresizingMaskIntoConstraints = false
    avatar.contentMode = .scaleAspectFill
    avatar.clipsToBounds = true
    avatar.layer.cornerRadius = 14
    avatar.isHidden = true
    avatar.isUserInteractionEnabled = true
    avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleAvatarTap)))
    avatar.backgroundColor = UIColor(red: 0.85, green: 0.87, blue: 0.9, alpha: 1)
    bodyContainer.addSubview(avatar)
    NSLayoutConstraint.activate([
      avatar.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12),
      avatar.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: 3),
      avatar.widthAnchor.constraint(equalToConstant: 28),
      avatar.heightAnchor.constraint(equalToConstant: 28),
    ])
    icon.translatesAutoresizingMaskIntoConstraints = false
    icon.contentMode = .scaleAspectFit
    bubble.addSubview(icon)
    nameLabel.translatesAutoresizingMaskIntoConstraints = false
    nameLabel.font = .systemFont(ofSize: 14, weight: .medium)
    nameLabel.numberOfLines = 1
    nameLabel.lineBreakMode = .byTruncatingMiddle
    bubble.addSubview(nameLabel)
    sizeLabel.translatesAutoresizingMaskIntoConstraints = false
    sizeLabel.font = .systemFont(ofSize: 10)
    sizeLabel.numberOfLines = 1
    bubble.addSubview(sizeLabel)
    leading = bubble.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12)
    leadingWithAvatar = bubble.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
    trailing = bubble.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor, constant: -12)
    NSLayoutConstraint.activate([
      makeBodyTopConstraint(bubble),
      makeBodyBottomConstraint(bubble),
      bubble.widthAnchor.constraint(equalToConstant: 230),
      bubble.heightAnchor.constraint(greaterThanOrEqualToConstant: 56),
      icon.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 12),
      icon.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 12),
      icon.widthAnchor.constraint(equalToConstant: 28), icon.heightAnchor.constraint(equalToConstant: 28),
      nameLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
      nameLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12),
      nameLabel.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 10),
      nameLabel.heightAnchor.constraint(equalToConstant: 18),
      sizeLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
      sizeLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),
      sizeLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 5),
      sizeLabel.heightAnchor.constraint(equalToConstant: 12),
      sizeLabel.bottomAnchor.constraint(lessThanOrEqualTo: bubble.bottomAnchor, constant: -10),
    ])
    progressLabel.translatesAutoresizingMaskIntoConstraints = false
    progressLabel.font = .systemFont(ofSize: 12, weight: .medium)
    progressLabel.textColor = .white
    progressLabel.textAlignment = .center
    progressLabel.backgroundColor = UIColor.black.withAlphaComponent(0.45)
    progressLabel.layer.cornerRadius = 10
    progressLabel.clipsToBounds = true
    progressLabel.isHidden = true
    bodyContainer.addSubview(progressLabel)
    NSLayoutConstraint.activate([
      progressLabel.centerXAnchor.constraint(equalTo: icon.centerXAnchor),
      progressLabel.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
      progressLabel.widthAnchor.constraint(equalToConstant: 44),
      progressLabel.heightAnchor.constraint(equalToConstant: 22),
    ])
    let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
    gesture.minimumPressDuration = 0.45; gesture.cancelsTouchesInView = false
    bodyContainer.addGestureRecognizer(gesture)
    bodyContainer.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc private func handleTap() { onTap?() }

  override func prepareForReuse() {
    super.prepareForReuse()
    representedMessageId = ""
    onAvatarTap = nil
    onLongPress = nil
    onTap = nil
  }

  func configure(_ message: NEChatMessageItem, showsAvatar: Bool, avatarURL: URL?, avatarName: String = "", uploadProgress: Double? = nil, downloadProgress: Double? = nil) {
    representedMessageId = message.id
    bubble.accessibilityIdentifier = "message.bubble.\(message.id)"
    nameLabel.accessibilityIdentifier = "message.file.name.\(message.id)"
    sizeLabel.accessibilityIdentifier = "message.file.size.\(message.id)"
    progressLabel.accessibilityIdentifier = "message.transfer.\(message.id)"
    updateTransferProgress(upload: uploadProgress, download: downloadProgress)
    avatarAccountId = message.senderId
    leading.isActive = false; trailing.isActive = false
    leadingWithAvatar.isActive = false
    avatarBinding.configure(avatar, senderId: message.senderId, url: avatarURL,
                            name: avatarName, visible: showsAvatar && showsSenderHeader)
    if showsAvatar { leadingWithAvatar.isActive = true }
    else if message.isSelf { trailing.isActive = true } else { leading.isActive = true }
    bubble.backgroundColor = message.isSelf ? palette.outgoing : palette.incoming
    nameLabel.textColor = message.isSelf ? palette.outgoingText : palette.incomingText
    sizeLabel.textColor = message.isSelf ? palette.outgoingText.withAlphaComponent(0.8) : palette.secondary
    icon.image = NEFileIconKind(fileName: message.fileName, fileExtension: message.mediaFileExtension).image
    icon.accessibilityIdentifier = "message.file.icon.\(message.id)"
    nameLabel.text = message.fileName.isEmpty ? message.text : message.fileName
    sizeLabel.text = NEDateFormat.chatFileSize(message.fileSize)
  }

  func updateTransferProgress(upload: Double?, download: Double?) {
    progressLabel.displayTransferProgress(upload ?? download)
    icon.isHidden = !progressLabel.isHidden
  }
  @objc private func handleAvatarTap() {
    guard !avatarAccountId.isEmpty else { return }
    onAvatarTap?(avatarAccountId)
  }

  @objc private func handle(_ g: UILongPressGestureRecognizer) { if g.state == .began { onLongPress?(g.location(in: window)) } }
}

final class NEUIKitMergedCell: NEUIKitMediaCell, NEUIKitAvatarMessageCell {
  var onLongPress: ((CGPoint) -> Void)?
  var onAvatarTap: ((String) -> Void)?
  private var representedMessageId = ""
  private var avatarAccountId = ""
  var onTap: (() -> Void)?
  private let card = UIView()
  private let accentBar = UIView()
  private let titleLabel = UILabel()
  private let summaryStack = UIStackView()
  private var summaryLabels: [UILabel] = []
  private var leading: NSLayoutConstraint!
  private var leadingWithAvatar: NSLayoutConstraint!
  private var trailing: NSLayoutConstraint!
  fileprivate let avatar: UIImageView = NEAnimatedImageView()
  private let avatarBinding = NEMessageAvatarBinding()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear; selectionStyle = .none; bodyContainer.backgroundColor = .clear
    card.translatesAutoresizingMaskIntoConstraints = false
    card.layer.cornerRadius = 20; card.clipsToBounds = true
    bodyContainer.addSubview(card)
    avatar.translatesAutoresizingMaskIntoConstraints = false
    avatar.contentMode = .scaleAspectFill
    avatar.clipsToBounds = true
    avatar.layer.cornerRadius = 14
    avatar.isHidden = true
    avatar.isUserInteractionEnabled = true
    avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleAvatarTap)))
    avatar.backgroundColor = UIColor(red: 0.85, green: 0.87, blue: 0.9, alpha: 1)
    bodyContainer.addSubview(avatar)
    NSLayoutConstraint.activate([
      avatar.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12),
      avatar.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: 3),
      avatar.widthAnchor.constraint(equalToConstant: 28),
      avatar.heightAnchor.constraint(equalToConstant: 28),
    ])
    accentBar.translatesAutoresizingMaskIntoConstraints = false
    accentBar.layer.cornerRadius = 1.5
    accentBar.accessibilityIdentifier = "message.merged.accent"
    card.addSubview(accentBar)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    titleLabel.font = .systemFont(ofSize: 15)
    titleLabel.numberOfLines = 1
    titleLabel.lineBreakMode = .byTruncatingTail
    card.addSubview(titleLabel)
    summaryStack.translatesAutoresizingMaskIntoConstraints = false
    summaryStack.axis = .vertical
    summaryStack.spacing = 4
    for _ in 0..<4 {
      let label = UILabel()
      label.font = .systemFont(ofSize: 12)
      label.numberOfLines = 1
      label.lineBreakMode = .byTruncatingTail
      label.heightAnchor.constraint(equalToConstant: 16).isActive = true
      summaryLabels.append(label)
      summaryStack.addArrangedSubview(label)
    }
    card.addSubview(summaryStack)
    leading = card.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12)
    leadingWithAvatar = card.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
    trailing = card.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor, constant: -12)
    NSLayoutConstraint.activate([
      makeBodyTopConstraint(card),
      makeBodyBottomConstraint(card),
      card.widthAnchor.constraint(lessThanOrEqualToConstant: 322),
      card.widthAnchor.constraint(lessThanOrEqualTo: bodyContainer.widthAnchor, constant: -68),
      accentBar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
      accentBar.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
      accentBar.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
      accentBar.widthAnchor.constraint(equalToConstant: 2),
      titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
      titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
      titleLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
      titleLabel.heightAnchor.constraint(equalToConstant: 23),
      summaryStack.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      summaryStack.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      summaryStack.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
      summaryStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
    ])
    let preferredWidth = card.widthAnchor.constraint(equalToConstant: 322)
    preferredWidth.priority = .defaultHigh
    preferredWidth.isActive = true
    let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
    gesture.minimumPressDuration = 0.45; gesture.cancelsTouchesInView = false
    bodyContainer.addGestureRecognizer(gesture)
    bodyContainer.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc private func handleTap() { onTap?() }

  override func prepareForReuse() {
    super.prepareForReuse()
    representedMessageId = ""
    onAvatarTap = nil
    onLongPress = nil
    onTap = nil
  }

  func configure(_ message: NEChatMessageItem, showsAvatar: Bool, avatarURL: URL?, avatarName: String = "") {
    representedMessageId = message.id
    avatarAccountId = message.senderId
    leading.isActive = false; trailing.isActive = false
    leadingWithAvatar.isActive = false
    avatarBinding.configure(avatar, senderId: message.senderId, url: avatarURL,
                            name: avatarName, visible: showsAvatar && showsSenderHeader)
    if showsAvatar { leadingWithAvatar.isActive = true }
    else if message.isSelf { trailing.isActive = true } else { leading.isActive = true }
    card.backgroundColor = message.isSelf ? palette.outgoing : palette.incoming
    let tint: UIColor = message.isSelf ? palette.outgoingText : palette.incomingText
    titleLabel.textColor = tint
    accentBar.backgroundColor = palette.mergedForwardAccent
    titleLabel.text = message.mergedTitle.isEmpty ? NEL10n.text("chat_group_conversation") : message.mergedTitle
    let summaries = message.mergedSummaries.isEmpty ? [NEL10n.text("chat_merged_hint")] : message.mergedSummaries
    for (index, label) in summaryLabels.enumerated() {
      label.text = index < summaries.count ? summaries[index] : nil
      label.isHidden = index >= summaries.count
      label.textColor = message.isSelf ? palette.outgoingText.withAlphaComponent(0.8) : palette.secondary
    }
  }
  @objc private func handleAvatarTap() {
    guard !avatarAccountId.isEmpty else { return }
    onAvatarTap?(avatarAccountId)
  }

  @objc private func handle(_ g: UILongPressGestureRecognizer) { if g.state == .began { onLongPress?(g.location(in: window)) } }
}

final class NEUIKitCallCell: NEUIKitMediaCell, NEUIKitAvatarMessageCell {
  var onTap: (() -> Void)?
  var onLongPress: ((CGPoint) -> Void)?
  var onAvatarTap: ((String) -> Void)?
  private var representedMessageId = ""
  private var avatarAccountId = ""
  private let bubble = NEUIKitBubbleBackground()
  private let icon = UIImageView()
  private let label = UILabel()
  private var leading: NSLayoutConstraint!
  private var leadingWithAvatar: NSLayoutConstraint!
  private var trailing: NSLayoutConstraint!
  fileprivate let avatar: UIImageView = NEAnimatedImageView()
  private let avatarBinding = NEMessageAvatarBinding()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear; selectionStyle = .none; bodyContainer.backgroundColor = .clear
    bubble.translatesAutoresizingMaskIntoConstraints = false
    bubble.layer.cornerRadius = 18; bubble.clipsToBounds = true
    bodyContainer.addSubview(bubble)
    avatar.translatesAutoresizingMaskIntoConstraints = false
    avatar.contentMode = .scaleAspectFill
    avatar.clipsToBounds = true
    avatar.layer.cornerRadius = 14
    avatar.isHidden = true
    avatar.isUserInteractionEnabled = true
    avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleAvatarTap)))
    avatar.backgroundColor = UIColor(red: 0.85, green: 0.87, blue: 0.9, alpha: 1)
    bodyContainer.addSubview(avatar)
    NSLayoutConstraint.activate([
      avatar.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12),
      avatar.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: 3),
      avatar.widthAnchor.constraint(equalToConstant: 28),
      avatar.heightAnchor.constraint(equalToConstant: 28),
    ])
    icon.translatesAutoresizingMaskIntoConstraints = false
    icon.image = UIImage(systemName: "phone.fill")
    bubble.addSubview(icon)
    label.translatesAutoresizingMaskIntoConstraints = false
    label.font = .systemFont(ofSize: 14)
    label.numberOfLines = 2
    bubble.addSubview(label)
    leading = bubble.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12)
    leadingWithAvatar = bubble.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
    trailing = bubble.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor, constant: -12)
    NSLayoutConstraint.activate([
      makeBodyTopConstraint(bubble),
      makeBodyBottomConstraint(bubble),
      bubble.widthAnchor.constraint(equalToConstant: 220),
      icon.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 14),
      icon.centerYAnchor.constraint(equalTo: bubble.centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: 20), icon.heightAnchor.constraint(equalToConstant: 20),
      label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
      label.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -14),
      label.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 10),
      label.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -10),
    ])
    let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
    gesture.minimumPressDuration = 0.45; gesture.cancelsTouchesInView = false
    bodyContainer.addGestureRecognizer(gesture)
    bodyContainer.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleCallTap)))
  }
  required init?(coder: NSCoder) { fatalError() }

  override func prepareForReuse() {
    super.prepareForReuse()
    representedMessageId = ""
    onAvatarTap = nil
    onLongPress = nil
    onTap = nil
  }

  func configure(_ message: NEChatMessageItem, showsAvatar: Bool, avatarURL: URL?, avatarName: String = "") {
    representedMessageId = message.id
    avatarAccountId = message.senderId
    leading.isActive = false; trailing.isActive = false
    leadingWithAvatar.isActive = false
    avatarBinding.configure(avatar, senderId: message.senderId, url: avatarURL,
                            name: avatarName, visible: showsAvatar && showsSenderHeader)
    if showsAvatar { leadingWithAvatar.isActive = true }
    else if message.isSelf { trailing.isActive = true } else { leading.isActive = true }
    bubble.backgroundColor = message.isSelf ? palette.outgoing : palette.incoming
    label.text = message.text.isEmpty ? NEL10n.text("msg_call") : message.text
    label.textColor = message.isSelf ? palette.outgoingText : palette.incomingText
    icon.image = UIImage(systemName: message.callIsVideo ? "video.fill" : "phone.fill")
    icon.tintColor = label.textColor
  }
  @objc private func handleCallTap() { onTap?() }

  @objc private func handleAvatarTap() {
    guard !avatarAccountId.isEmpty else { return }
    onAvatarTap?(avatarAccountId)
  }

  @objc private func handle(_ g: UILongPressGestureRecognizer) { if g.state == .began { onLongPress?(g.location(in: window)) } }
}

final class NEUIKitDateCell: UITableViewCell, NEUIKitThemedMessageCell {
  fileprivate var palette = NEUIKitMessagePalette()
  private let label = UILabel()
  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear; selectionStyle = .none
    label.translatesAutoresizingMaskIntoConstraints = false
    label.font = palette.noticeFont
    label.textColor = .secondaryLabel
    label.textAlignment = .center
    label.accessibilityIdentifier = "message.date.text"
    contentView.addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: NEMessageNoticeMetrics.hInset),
      label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -NEMessageNoticeMetrics.hInset),
      label.heightAnchor.constraint(equalToConstant: NEMessageNoticeMetrics.contentMinHeight),
      label.topAnchor.constraint(equalTo: contentView.topAnchor),
      label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -NEMessageNoticeMetrics.itemSpacing),
    ])
  }
  required init?(coder: NSCoder) { fatalError() }
  func configure(_ text: String) {
    label.font = palette.noticeFont
    label.textColor = palette.secondary
    label.attributedText = NSAttributedString(string: text,
      attributes: NEUIKitNoticeTextStyle.attributes(font: palette.noticeFont, color: palette.secondary,
        lineBreakMode: .byTruncatingTail))
  }
}

final class NEUIKitLoadMoreCell: UITableViewCell, NEUIKitThemedMessageCell {
  fileprivate var palette = NEUIKitMessagePalette()
  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    selectionStyle = .none
    textLabel?.text = NEL10n.text("common_load_more")
    textLabel?.font = .systemFont(ofSize: 13)
    textLabel?.textColor = palette.accent
    textLabel?.textAlignment = .center
  }
  required init?(coder: NSCoder) { fatalError() }
  func configure() {
    textLabel?.text = NEL10n.text("common_load_more")
    textLabel?.textColor = palette.accent
  }
}

final class NEUIKitImageGroupCell: NEUIKitMediaCell, NEUIKitAvatarMessageCell {
  var onTap: (([URL], Int) -> Void)?
  var onToggleExpand: (() -> Void)?
  var onAvatarTap: ((String) -> Void)?
  private var imageURLs: [URL] = []
  private let cluster = UIView()
  private let container = UIView()
  private let photo = NEAnimatedImageView()
  private let backPhotos = [NEAnimatedImageView(), NEAnimatedImageView()]
  private let toggle = UIButton(type: .system)
  fileprivate let avatar: UIImageView = NEAnimatedImageView()
  private let avatarBinding = NEMessageAvatarBinding()
  private var leading: NSLayoutConstraint!
  private var leadingWithAvatar: NSLayoutConstraint!
  private var trailing: NSLayoutConstraint!
  private var incomingCollapsedConstraints: [NSLayoutConstraint] = []
  private var outgoingCollapsedConstraints: [NSLayoutConstraint] = []
  private let photoBinding = NEMessageImageBinding()
  private let backPhotoBindings = [NEMessageImageBinding(), NEMessageImageBinding()]
  private var avatarAccountId = ""

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    for view in [avatar, cluster] {
      view.translatesAutoresizingMaskIntoConstraints = false
      bodyContainer.addSubview(view)
    }
    for view in [container, toggle] {
      view.translatesAutoresizingMaskIntoConstraints = false
      cluster.addSubview(view)
    }
    avatar.contentMode = .scaleAspectFill
    avatar.clipsToBounds = true
    avatar.layer.cornerRadius = 14
    avatar.isUserInteractionEnabled = true
    avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openAvatar)))
    // The two following images peek out from the right of the 200 × 150 front image.
    for (index, image) in backPhotos.reversed().enumerated() {
      image.translatesAutoresizingMaskIntoConstraints = false
      image.contentMode = .scaleAspectFill
      image.clipsToBounds = true
      image.layer.cornerRadius = 16
      container.addSubview(image)
      NSLayoutConstraint.activate([
        image.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: index == 0 ? 32 : 16),
        image.widthAnchor.constraint(equalToConstant: 200),
        image.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        image.heightAnchor.constraint(equalToConstant: index == 0 ? 122 : 136),
      ])
    }
    photo.translatesAutoresizingMaskIntoConstraints = false
    photo.contentMode = .scaleAspectFill
    photo.clipsToBounds = true
    photo.layer.cornerRadius = 20
    photo.layer.cornerCurve = .continuous
    container.addSubview(photo)
    photo.isUserInteractionEnabled = true
    photo.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(previewFirst)))
    toggle.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
    toggle.titleLabel?.numberOfLines = 2
    toggle.titleLabel?.textAlignment = .center
    toggle.layer.cornerRadius = 15
    toggle.accessibilityIdentifier = "imageGroupBadge"
    toggle.addAction(UIAction { [weak self] _ in self?.onToggleExpand?() }, for: .touchUpInside)
    leading = cluster.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12)
    leadingWithAvatar = cluster.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
    trailing = cluster.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor, constant: -12)
    NSLayoutConstraint.activate([
      avatar.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12),
      avatar.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: 3),
      avatar.widthAnchor.constraint(equalToConstant: 28),
      avatar.heightAnchor.constraint(equalToConstant: 28),
      makeBodyTopConstraint(cluster),
      makeBodyBottomConstraint(cluster),
      cluster.widthAnchor.constraint(equalToConstant: 300),
      container.topAnchor.constraint(equalTo: cluster.topAnchor),
      container.widthAnchor.constraint(equalToConstant: 232),
      container.heightAnchor.constraint(equalToConstant: 150),
      photo.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      photo.topAnchor.constraint(equalTo: container.topAnchor),
      photo.widthAnchor.constraint(equalToConstant: 200),
      photo.heightAnchor.constraint(equalToConstant: 150),
    ])
    NSLayoutConstraint.activate([
      container.bottomAnchor.constraint(equalTo: cluster.bottomAnchor),
      toggle.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      toggle.heightAnchor.constraint(equalToConstant: 36),
    ])
    incomingCollapsedConstraints = [
      container.leadingAnchor.constraint(equalTo: cluster.leadingAnchor),
      toggle.leadingAnchor.constraint(equalTo: container.trailingAnchor, constant: 8),
      toggle.trailingAnchor.constraint(equalTo: cluster.trailingAnchor),
    ]
    outgoingCollapsedConstraints = [
      toggle.leadingAnchor.constraint(equalTo: cluster.leadingAnchor),
      container.leadingAnchor.constraint(equalTo: toggle.trailingAnchor, constant: 8),
      container.trailingAnchor.constraint(equalTo: cluster.trailingAnchor),
    ]
  }
  required init?(coder: NSCoder) { fatalError() }

  override func prepareForReuse() {
    super.prepareForReuse()
    photoBinding.reset()
    backPhotoBindings.forEach { $0.reset() }
    onAvatarTap = nil
  }

  func configure(_ group: [NEChatMessageItem], showsAvatar: Bool, avatarURL: URL?, groupStart: Bool, avatarName: String = "") {
    guard let first = group.first else { return }
    NSLayoutConstraint.deactivate(incomingCollapsedConstraints + outgoingCollapsedConstraints)
    NSLayoutConstraint.activate(first.isSelf ? outgoingCollapsedConstraints : incomingCollapsedConstraints)
    let displayable = group.compactMap { item -> (id: String, thumbnail: URL, full: URL)? in
      guard let full = item.imageURL ?? item.thumbURL else { return nil }
      return (item.id, item.imageDisplayURL ?? full, full)
    }
    imageURLs = displayable.map(\.full)
    leading.isActive = false
    leadingWithAvatar.isActive = false
    trailing.isActive = false
    if showsAvatar { leadingWithAvatar.isActive = true }
    else if first.isSelf { trailing.isActive = true }
    else { leading.isActive = true }
    avatarAccountId = first.senderId
    avatarBinding.configure(avatar, senderId: first.senderId, url: avatarURL,
                            name: avatarName, visible: showsAvatar && groupStart)
    toggle.setTitle(NEL10n.format("chat_expand_count", group.count), for: .normal)
    toggle.setTitleColor(palette.incomingText, for: .normal)
    toggle.backgroundColor = palette.surface
    toggle.layer.borderWidth = 0.5
    toggle.layer.borderColor = palette.separator.cgColor
    photo.backgroundColor = palette.incoming
    photoBinding.configure(photo, messageId: displayable.first?.id ?? first.id,
                           url: displayable.first?.thumbnail)
    for index in backPhotos.indices {
      let item = displayable.indices.contains(index + 1) ? displayable[index + 1] : nil
      backPhotos[index].isHidden = item == nil
      backPhotos[index].backgroundColor = palette.incoming
      backPhotoBindings[index].configure(backPhotos[index], messageId: item?.id ?? "", url: item?.thumbnail)
    }
  }

  override func containsPrimaryMessageBody(at point: CGPoint) -> Bool {
    ([photo] + backPhotos).contains { NEMessageHitGeometry.contains(point, in: self, view: $0) }
  }

  @objc private func openAvatar() { onAvatarTap?(avatarAccountId) }
  @objc private func previewFirst() { if !imageURLs.isEmpty { onTap?(imageURLs, 0) } }
}

/// Expanded image groups use the ordinary per-message rows; this only collapses them.
final class NEUIKitImageGroupCollapseCell: UITableViewCell {
  var onCollapse: (() -> Void)?
  private let button = UIButton(type: .system)
  private var leading: NSLayoutConstraint!
  private var trailing: NSLayoutConstraint!

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    selectionStyle = .none
    button.translatesAutoresizingMaskIntoConstraints = false
    button.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
    button.layer.cornerRadius = 13
    button.layer.borderWidth = 0.5
    button.accessibilityIdentifier = "imageGroupCollapse"
    button.addAction(UIAction { [weak self] _ in self?.onCollapse?() }, for: .touchUpInside)
    contentView.addSubview(button)
    leading = button.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12)
    trailing = button.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12)
    NSLayoutConstraint.activate([
      button.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
      button.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
      button.widthAnchor.constraint(equalToConstant: 200),
    ])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  fileprivate func configure(outgoing: Bool, incomingIndent: CGFloat, palette: NEUIKitMessagePalette) {
    leading.constant = incomingIndent
    leading.isActive = !outgoing
    trailing.isActive = outgoing
    button.setTitle(NEL10n.text("chat_collapse_images"), for: .normal)
    button.setTitleColor(palette.incomingText, for: .normal)
    button.backgroundColor = palette.surface
    button.layer.borderColor = palette.separator.cgColor
  }
}

final class NEUIKitVideoCell: NEUIKitMediaCell, NEUIKitAvatarMessageCell, NEUIKitTransferMessageCell {
  var onLongPress: ((CGPoint) -> Void)?
  var onTap: (() -> Void)?
  var onAvatarTap: ((String) -> Void)?
  private let card = UIView()
  private let thumbnail = UIImageView()
  private let icon = UIImageView()
  private let playCircle = UIView()
  private let label = UILabel()
  private let durationChip = UIView()
  private var mediaWidth: NSLayoutConstraint!
  private var mediaHeight: NSLayoutConstraint!
  private let progressLabel = UILabel()
  fileprivate let avatar: UIImageView = NEAnimatedImageView()
  private let avatarBinding = NEMessageAvatarBinding()
  private var representedMessageId = ""
  private var avatarAccountId = ""
  private var leading: NSLayoutConstraint!
  private var leadingWithAvatar: NSLayoutConstraint!
  private var trailing: NSLayoutConstraint!
  private var coverURL: URL?
  private var coverTask: URLSessionDataTask?

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear; selectionStyle = .none; bodyContainer.backgroundColor = .clear
    avatar.translatesAutoresizingMaskIntoConstraints = false
    avatar.contentMode = .scaleAspectFill
    avatar.clipsToBounds = true
    avatar.layer.cornerRadius = 14
    avatar.backgroundColor = UIColor(red: 0.85, green: 0.87, blue: 0.9, alpha: 1)
    avatar.isHidden = true
    avatar.isUserInteractionEnabled = true
    avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleAvatarTap)))
    bodyContainer.addSubview(avatar)
    card.translatesAutoresizingMaskIntoConstraints = false
    card.backgroundColor = UIColor(white: 0.15, alpha: 1)
    card.layer.cornerRadius = 20; card.clipsToBounds = true
    bodyContainer.addSubview(card)
    thumbnail.translatesAutoresizingMaskIntoConstraints = false
    thumbnail.contentMode = .scaleAspectFill
    thumbnail.clipsToBounds = true
    card.addSubview(thumbnail)
    icon.translatesAutoresizingMaskIntoConstraints = false
    icon.image = UIImage(systemName: "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18))
    icon.contentMode = .center
    icon.tintColor = .white
    // A symbol image view's alignment rect differs from its bounds. Keep the
    // 40pt circular backdrop on a plain view so SF-symbol baselines cannot squash it.
    playCircle.translatesAutoresizingMaskIntoConstraints = false
    playCircle.backgroundColor = UIColor.black.withAlphaComponent(0.6)
    playCircle.layer.cornerRadius = 20
    playCircle.clipsToBounds = true
    card.addSubview(playCircle)
    playCircle.addSubview(icon)
    label.translatesAutoresizingMaskIntoConstraints = false
    label.text = NEL10n.text("chat_more_video")
    label.font = .systemFont(ofSize: 12)
    label.textColor = .white
    durationChip.translatesAutoresizingMaskIntoConstraints = false
    durationChip.backgroundColor = UIColor.black.withAlphaComponent(0.6)
    durationChip.layer.cornerRadius = 12
    card.addSubview(durationChip)
    durationChip.addSubview(label)
    leading = card.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12)
    leadingWithAvatar = card.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
    trailing = card.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor, constant: -12)
    mediaWidth = card.widthAnchor.constraint(equalToConstant: 200)
    mediaHeight = card.heightAnchor.constraint(equalToConstant: 150)
    NSLayoutConstraint.activate([
      avatar.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: 12),
      avatar.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: 3),
      avatar.widthAnchor.constraint(equalToConstant: 28),
      avatar.heightAnchor.constraint(equalToConstant: 28),
      makeBodyTopConstraint(card),
      makeBodyBottomConstraint(card),
      mediaWidth, mediaHeight,
      thumbnail.leadingAnchor.constraint(equalTo: card.leadingAnchor),
      thumbnail.trailingAnchor.constraint(equalTo: card.trailingAnchor),
      thumbnail.topAnchor.constraint(equalTo: card.topAnchor),
      thumbnail.bottomAnchor.constraint(equalTo: card.bottomAnchor),
      playCircle.centerXAnchor.constraint(equalTo: card.centerXAnchor),
      playCircle.centerYAnchor.constraint(equalTo: card.centerYAnchor),
      playCircle.widthAnchor.constraint(equalToConstant: 40),
      playCircle.heightAnchor.constraint(equalToConstant: 40),
      icon.centerXAnchor.constraint(equalTo: playCircle.centerXAnchor),
      icon.centerYAnchor.constraint(equalTo: playCircle.centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: 24),
      icon.heightAnchor.constraint(equalToConstant: 24),
      durationChip.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
      durationChip.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
      durationChip.heightAnchor.constraint(equalToConstant: 24),
      label.leadingAnchor.constraint(equalTo: durationChip.leadingAnchor, constant: 8),
      label.trailingAnchor.constraint(equalTo: durationChip.trailingAnchor, constant: -8),
      label.centerYAnchor.constraint(equalTo: durationChip.centerYAnchor),
    ])
    progressLabel.translatesAutoresizingMaskIntoConstraints = false
    progressLabel.font = .systemFont(ofSize: 12, weight: .medium)
    progressLabel.textColor = .white
    progressLabel.textAlignment = .center
    progressLabel.backgroundColor = UIColor.black.withAlphaComponent(0.45)
    progressLabel.layer.cornerRadius = 10
    progressLabel.clipsToBounds = true
    progressLabel.isHidden = true
    bodyContainer.addSubview(progressLabel)
    NSLayoutConstraint.activate([
      progressLabel.centerXAnchor.constraint(equalTo: card.centerXAnchor),
      progressLabel.centerYAnchor.constraint(equalTo: card.centerYAnchor),
      progressLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
      progressLabel.heightAnchor.constraint(equalToConstant: 22),
    ])
    bodyContainer.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:))))
    bodyContainer.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
  }
  required init?(coder: NSCoder) { fatalError() }


  override func prepareForReuse() {
    super.prepareForReuse()
    representedMessageId = ""
    onAvatarTap = nil
    onLongPress = nil
    onTap = nil
    coverTask?.cancel()
    coverURL = nil
    thumbnail.image = nil
  }

  func configure(_ message: NEChatMessageItem, showsAvatar: Bool, avatarURL: URL?, avatarName: String = "", uploadProgress: Double? = nil) {
    let size = NEMessageMediaLayout.size(original: message.mediaSize)
    mediaWidth.constant = size.width
    mediaHeight.constant = size.height
    durationChip.accessibilityIdentifier = "message.video.duration.\(message.id)"
    playCircle.accessibilityIdentifier = "message.video.play.\(message.id)"
    representedMessageId = message.id
    avatarAccountId = message.senderId
    progressLabel.accessibilityIdentifier = "message.transfer.\(message.id)"
    updateTransferProgress(upload: uploadProgress, download: nil)
    leading.isActive = false; leadingWithAvatar.isActive = false; trailing.isActive = false
    avatarBinding.configure(avatar, senderId: message.senderId, url: avatarURL,
                            name: avatarName, visible: showsAvatar && showsSenderHeader)
    if showsAvatar { leadingWithAvatar.isActive = true }
    else if message.isSelf { trailing.isActive = true } else { leading.isActive = true }
    label.text = message.duration > 0 ? String(format: "%d:%02d", message.duration / 60, message.duration % 60) : NEL10n.text("chat_more_video")
    coverTask?.cancel()
    coverURL = message.thumbURL
    thumbnail.image = nil
    guard let url = coverURL else { return }
    if url.isFileURL {
      thumbnail.image = UIImage(contentsOfFile: url.path)
      return
    }
    coverTask = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
      guard let data, let image = UIImage(data: data) else { return }
      DispatchQueue.main.async {
        guard let self, self.coverURL == url else { return }
        self.thumbnail.image = image
      }
    }
    coverTask?.resume()
  }
  func updateTransferProgress(upload: Double?, download: Double?) {
    progressLabel.displayTransferProgress(upload)
  }
  @objc private func handleAvatarTap() { onAvatarTap?(avatarAccountId) }
  @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
    if g.state == .began { onLongPress?(g.location(in: window)) }
  }
  @objc private func handleTap() { onTap?() }
}

final class NEUIKitNoticeCell: UITableViewCell, NEUIKitThemedMessageCell {
  fileprivate var palette = NEUIKitMessagePalette()
  var onReedit: (() -> Void)?
  private let label = UILabel()
  private let reeditButton = UIButton(type: .system)
  private let line = UIStackView()
  private var expiresAt: TimeInterval?
  private var expiryTimer: Timer?

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    selectionStyle = .none
    label.font = palette.noticeFont
    label.textColor = .secondaryLabel
    label.textAlignment = .center
    label.numberOfLines = 0
    label.lineBreakMode = .byWordWrapping
    label.accessibilityIdentifier = "message.notice.text"
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    reeditButton.titleLabel?.font = .systemFont(ofSize: 15)
    reeditButton.setContentCompressionResistancePriority(.required, for: .horizontal)
    reeditButton.addTarget(self, action: #selector(reedit), for: .touchUpInside)
    reeditButton.isHidden = true
    line.axis = .horizontal
    line.spacing = NEMessageNoticeMetrics.itemSpacing
    line.alignment = .center
    line.translatesAutoresizingMaskIntoConstraints = false
    line.addArrangedSubview(label)
    line.addArrangedSubview(reeditButton)
    contentView.addSubview(line)
    NSLayoutConstraint.activate([
      line.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: NEMessageNoticeMetrics.hInset),
      line.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -NEMessageNoticeMetrics.hInset),
      line.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
      line.heightAnchor.constraint(greaterThanOrEqualToConstant: NEMessageNoticeMetrics.contentMinHeight),
      line.topAnchor.constraint(equalTo: contentView.topAnchor),
      line.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -NEMessageNoticeMetrics.itemSpacing),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }
  deinit { expiryTimer?.invalidate() }

  override func prepareForReuse() {
    super.prepareForReuse()
    expiryTimer?.invalidate()
    expiryTimer = nil
    expiresAt = nil
    onReedit = nil
    reeditButton.isHidden = true
    label.attributedText = nil
    label.text = nil
  }

  func configure(_ message: NEChatMessageItem, allowsReedit: Bool = false) {
    expiryTimer?.invalidate()
    expiryTimer = nil
    label.attributedText = nil
    label.font = palette.noticeFont
    label.textColor = palette.secondary
    label.textAlignment = .center
    let attributes = NEUIKitNoticeTextStyle.attributes(font: palette.noticeFont, color: palette.secondary)
    let nicknameRanges = message.text.isEmpty ? [] : message.noticeNicknameRanges
    let text = NSMutableAttributedString(string: message.text.isEmpty ? NEL10n.text("sys_unknown") : message.text,
      attributes: attributes)
    for range in nicknameRanges where range.location >= 0 && range.length > 0
      && range.location <= text.length && range.length <= text.length - range.location {
      text.addAttribute(.foregroundColor, value: palette.accent, range: range)
    }
    label.attributedText = text
    reeditButton.tintColor = palette.accent
    reeditButton.setTitle(NEL10n.text("action_reedit"), for: .normal)
    reeditButton.accessibilityIdentifier = "message.reedit.\(message.id)"
    expiresAt = message.reeditExpiresAt
    let valid = allowsReedit && message.isSelf && message.reeditDocument != nil
      && message.reeditExpiresAt.map { $0.isFinite && $0 > Date().timeIntervalSince1970 } == true
    reeditButton.isHidden = !valid
    guard valid, let expiry = expiresAt else { return }
    expiryTimer = Timer.scheduledTimer(withTimeInterval: max(0.01, expiry - Date().timeIntervalSince1970), repeats: false) { [weak self] _ in
      Task { @MainActor in
        self?.reeditButton.isHidden = true
        self?.setNeedsLayout()
      }
    }
  }

  @objc private func reedit() {
    guard let expiresAt, Date().timeIntervalSince1970 < expiresAt else {
      reeditButton.isHidden = true
      return
    }
    onReedit?()
  }
}

@MainActor
enum NEAvatarPlaceholder {
  static func image(name: String, accountId: String, size: CGFloat = 28) -> UIImage {
    NEAvatarRules.image(name: name, accountId: accountId, size: size)
  }
}
