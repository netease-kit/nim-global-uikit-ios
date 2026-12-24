import NEChatCoreKitOS
import SwiftUI
import UIKit

/// The transparent quote inside a message bubble.
/// The owner supplies the bubble's text color and keeps the quote in the same bubble as its body.
final class NEChatReplyQuoteView: UIView {
  private let rule = UIView()
  private let senderLabel = UILabel()
  private let summaryLabel = UILabel()
  private let textStack = UIStackView()
  private let contentStack = UIStackView()
  private let thumbnail = NEAnimatedImageView()
  private let videoPlay = UIImageView()
  private var thumbnailURL: URL?
  private var thumbnailAccountId: String?
  private var thumbnailGeneration = UUID()
  private var thumbnailTask: Task<Void, Never>?
  private var ruleHeight: NSLayoutConstraint!

  static func height(thumbnailURL: URL?) -> CGFloat { thumbnailURL == nil ? 40 : 71 }
  private var lastLayoutDirection: UIUserInterfaceLayoutDirection?

  override init(frame: CGRect = .zero) {
    super.init(frame: frame)
    backgroundColor = .clear
    isAccessibilityElement = true
    accessibilityTraits = .button

    rule.layer.cornerRadius = 4
    rule.translatesAutoresizingMaskIntoConstraints = false
    ruleHeight = rule.heightAnchor.constraint(equalToConstant: 28)
    NSLayoutConstraint.activate([
      rule.widthAnchor.constraint(equalToConstant: 2), ruleHeight,
    ])

    for label in [senderLabel, summaryLabel] {
      label.font = .systemFont(ofSize: 12, weight: .regular)
      label.numberOfLines = 1
      label.lineBreakMode = .byTruncatingTail
      label.textAlignment = .natural
    }
    textStack.axis = .vertical
    textStack.spacing = 4
    textStack.alignment = .fill
    textStack.addArrangedSubview(senderLabel)
    textStack.addArrangedSubview(summaryLabel)
    thumbnail.contentMode = .scaleAspectFill
    thumbnail.layer.cornerRadius = 4
    thumbnail.clipsToBounds = true
    thumbnail.translatesAutoresizingMaskIntoConstraints = false
    thumbnail.isHidden = true
    thumbnail.accessibilityIdentifier = "message.quote.thumbnail"
    videoPlay.translatesAutoresizingMaskIntoConstraints = false
    videoPlay.contentMode = .scaleAspectFit
    videoPlay.tintColor = .white
    videoPlay.isUserInteractionEnabled = false
    videoPlay.isAccessibilityElement = false
    videoPlay.semanticContentAttribute = .forceLeftToRight
    videoPlay.accessibilityIdentifier = "message.quote.videoPlay"
    videoPlay.isHidden = true
    thumbnail.addSubview(videoPlay)
    NSLayoutConstraint.activate([
      videoPlay.widthAnchor.constraint(equalToConstant: 16),
      videoPlay.heightAnchor.constraint(equalToConstant: 16),
      videoPlay.centerXAnchor.constraint(equalTo: thumbnail.centerXAnchor),
      videoPlay.centerYAnchor.constraint(equalTo: thumbnail.centerYAnchor),
    ])
    let thumbnailRow = UIStackView(arrangedSubviews: [thumbnail, UIView()])
    thumbnailRow.alignment = .top
    thumbnailRow.isHidden = true
    thumbnailRow.accessibilityIdentifier = "message.quote.thumbnailRow"
    NSLayoutConstraint.activate([
      thumbnail.widthAnchor.constraint(equalToConstant: 60),
      thumbnail.heightAnchor.constraint(equalToConstant: 45),
    ])
    textStack.addArrangedSubview(thumbnailRow)

    // Directional margins and the stack's inherited direction mirror the rule in RTL.
    contentStack.axis = .horizontal
    contentStack.alignment = .center
    contentStack.spacing = 8
    contentStack.isLayoutMarginsRelativeArrangement = true
    contentStack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 2, bottom: 4, trailing: 2)
    contentStack.addArrangedSubview(rule)
    contentStack.addArrangedSubview(textStack)
    contentStack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(contentStack)
    NSLayoutConstraint.activate([
      contentStack.leadingAnchor.constraint(equalTo: leadingAnchor),
      contentStack.trailingAnchor.constraint(equalTo: trailingAnchor),
      contentStack.topAnchor.constraint(equalTo: topAnchor),
      contentStack.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  deinit { thumbnailTask?.cancel() }

  override var intrinsicContentSize: CGSize {
    CGSize(width: UIView.noIntrinsicMetric, height: Self.height(thumbnailURL: thumbnailURL))
  }

  func configure(name: String, text: String, thumbnailURL: URL? = nil, foreground: UIColor,
                 font: UIFont = UIFont(name: "PingFangSC-Regular", size: 12) ?? .systemFont(ofSize: 12, weight: .regular),
                 thumbnailKind: NEChatMessageKind? = nil, playIcon: NESkinToken.NEIcon? = nil) {
    let sender = name.isEmpty ? "" : name + ":"
    rule.backgroundColor = foreground
    let color = foreground.withAlphaComponent(foreground.cgColor.alpha * 0.7)
    senderLabel.font = font
    summaryLabel.font = font
    senderLabel.textColor = color
    summaryLabel.textColor = color
    senderLabel.attributedText = attributed(sender, color: color, font: font)
    summaryLabel.attributedText = attributed(text, color: color, font: font)
    accessibilityLabel = [sender, text].filter { !$0.isEmpty }.joined(separator: ", ")
    let showsThumbnail = thumbnailURL != nil
    summaryLabel.isHidden = showsThumbnail
    thumbnail.superview?.isHidden = !showsThumbnail
    thumbnail.isHidden = !showsThumbnail
    videoPlay.isHidden = !showsThumbnail || thumbnailKind != .video
    if let asset = playIcon?.assetName {
      videoPlay.image = UIImage(named: asset, in: NEAssets.bundle, compatibleWith: nil)?.withRenderingMode(.alwaysTemplate)
    } else if let symbol = playIcon?.systemName {
      videoPlay.image = UIImage(systemName: symbol)?.withRenderingMode(.alwaysTemplate)
    } else {
      videoPlay.image = nil
    }
    ruleHeight.constant = showsThumbnail ? 63 : 28
    let accountId = NEAccountContext.accountId
    if self.thumbnailURL != thumbnailURL || thumbnailAccountId != accountId {
      thumbnailTask?.cancel()
      thumbnailTask = nil
      thumbnailGeneration = UUID()
      self.thumbnailURL = thumbnailURL
      thumbnailAccountId = accountId
      thumbnail.image = nil
      thumbnail.backgroundColor = foreground.withAlphaComponent(0.12)
    }
    if let url = thumbnailURL, thumbnail.image == nil, thumbnailTask == nil {
      let loader = NEImageLoader.shared
      if let image = loader.cachedImage(for: url) {
        thumbnail.image = image
      } else {
        let generation = thumbnailGeneration
        thumbnailTask = Task { @MainActor [weak self] in
          let image = await loader.load(url)
          guard !Task.isCancelled, let self, self.thumbnailGeneration == generation,
                self.thumbnailURL == url, self.thumbnailAccountId == accountId,
                NEAccountContext.accountId == accountId else { return }
          self.thumbnailTask = nil
          if let image { self.thumbnail.image = image }
        }
      }
    }
    invalidateIntrinsicContentSize()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard lastLayoutDirection != effectiveUserInterfaceLayoutDirection else { return }
    lastLayoutDirection = effectiveUserInterfaceLayoutDirection
    // Keep Latin account names at the semantic leading edge in an Arabic interface too.
    for label in [senderLabel, summaryLabel] {
      label.textAlignment = effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
      label.attributedText = attributed(label.text ?? "", color: label.textColor, font: label.font)
    }
  }

  private func attributed(_ text: String, color: UIColor, font: UIFont) -> NSAttributedString {
    let paragraph = NSMutableParagraphStyle()
    paragraph.minimumLineHeight = 14.4
    paragraph.maximumLineHeight = 14.4
    paragraph.lineBreakMode = .byTruncatingTail
    paragraph.alignment = effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
    return NSAttributedString(string: text, attributes: [
      .font: font,
      .foregroundColor: color,
      .paragraphStyle: paragraph,
    ])
  }
}

/// Composer preview has its own surface, separate from the input bar's glass.
/// A 49pt row with a top separator, two 20pt text frames, and a 32pt cancel control.
struct ChatComposerReplyPreview: View {
  let name: String
  let summary: String
  let onCancel: () -> Void

  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 0) {
        Text(NEL10n.format("chat_replying_to", name))
          .frame(maxWidth: .infinity, alignment: .leading)
          .frame(height: 20, alignment: .leading)
        Text(summary)
          .frame(maxWidth: .infinity, alignment: .leading)
          .frame(height: 20, alignment: .leading)
      }
      .font(Font(ne: skin.fonts.messageQuote))
      .foregroundColor(skin.colors.textPrimary)
      .lineLimit(1)
      .truncationMode(.tail)
      .frame(maxWidth: .infinity, alignment: .leading)

      Button(action: onCancel) {
        NEIconView(skin.icons.composerReplyClose, size: 32, color: skin.colors.textPrimary)
          .frame(width: 32, height: 32)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(NEL10n.text("common_cancel"))
      .accessibilityIdentifier("chat.reply.cancel")
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 4)
    .padding(.top, 1)
    .frame(height: 49)
    .background(skin.colors.surface)
    .overlay(alignment: .top) {
      Rectangle().fill(skin.colors.separator).frame(height: 1)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("chat.reply.composer")
  }
}
