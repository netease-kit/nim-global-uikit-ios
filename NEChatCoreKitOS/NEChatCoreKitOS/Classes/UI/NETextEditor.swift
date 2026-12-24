import SwiftUI
import UIKit

/// Shared input accessory. Layout reserves its own column rather than covering text.
final class NEInputClearButton: UIButton {
  var onClear: (() -> Void)?
  override var intrinsicContentSize: CGSize { CGSize(width: 24, height: 24) }

  override init(frame: CGRect) {
    super.init(frame: frame)
    let configuration = UIImage.SymbolConfiguration(pointSize: 15)
    setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: configuration), for: .normal)
    accessibilityIdentifier = "input.clear"
    addTarget(self, action: #selector(clearText), for: .touchUpInside)
    setContentHuggingPriority(.required, for: .horizontal)
    setContentCompressionResistancePriority(.required, for: .horizontal)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  @objc private func clearText() {
    guard isEnabled else { return }
    onClear?()
  }
}

struct NEClearTextButton: UIViewRepresentable {
  @Binding var text: String
  @Environment(\.neSkin) private var skin
  @Environment(\.isEnabled) private var isEnabled

  func makeUIView(context: Context) -> NEInputClearButton { NEInputClearButton(frame: .zero) }

  func updateUIView(_ view: NEInputClearButton, context: Context) {
    view.tintColor = UIColor(skin.colors.textSecondary)
    view.accessibilityLabel = NEL10n.text("common_clear")
    view.isEnabled = isEnabled
    view.onClear = { text = "" }
  }
}

private struct NEClearableInput: ViewModifier {
  @Binding var text: String

  func body(content: Content) -> some View {
    HStack(spacing: 8) {
      content
      if !text.isEmpty {
        NEClearTextButton(text: $text).frame(width: 24, height: 24)
      }
    }
  }
}

public extension View {
  /// Adds the shared trailing clear action without replacing or refocusing the input.
  func neClearable(text: Binding<String>) -> some View {
    modifier(NEClearableInput(text: text))
  }
}

/// A multiline editor that follows the active skin on iOS 15 without changing global UITextView appearance.
public struct NETextEditor: UIViewRepresentable {
  @Binding private var text: String
  private let isEditable: Bool
  private let font: UIFont?
  private let lineHeight: CGFloat?
  @Environment(\.neSkin) private var skin
  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.isEnabled) private var isEnabled

  public init(text: Binding<String>, isEditable: Bool = true, font: UIFont? = nil, lineHeight: CGFloat? = nil) {
    _text = text
    self.isEditable = isEditable
    self.font = font
    self.lineHeight = lineHeight
  }

  public func makeCoordinator() -> Coordinator { Coordinator(self) }

  public func makeUIView(context: Context) -> UITextView {
    let view = NEClearableTextView()
    view.backgroundColor = .clear
    view.textContainer.lineFragmentPadding = 0
    view.adjustsFontForContentSizeCategory = true
    view.isScrollEnabled = true
    view.delegate = context.coordinator
    view.clearButton.onClear = { [weak view, weak coordinator = context.coordinator] in
      guard let view, view.isEditable else { return }
      view.unmarkText()
      view.text = ""
      view.selectedRange = NSRange(location: 0, length: 0)
      coordinator?.textViewDidChange(view)
    }
    return view
  }

  public func updateUIView(_ view: UITextView, context: Context) {
    context.coordinator.parent = self
    if view.text != text, view.markedTextRange == nil {
      let selection = view.selectedRange
      view.text = text
      let length = (text as NSString).length
      view.selectedRange = NSRange(location: min(selection.location, length), length: 0)
    }
    view.isEditable = isEditable && isEnabled
    view.font = font ?? skin.fonts.body
    view.textColor = UIColor(skin.colors.textPrimary)
    view.tintColor = UIColor(skin.colors.accent)
    view.textAlignment = .natural
    view.semanticContentAttribute = layoutDirection == .rightToLeft ? .forceRightToLeft : .forceLeftToRight
    let insets = UIEdgeInsets(top: 8, left: layoutDirection == .rightToLeft ? 32 : 0,
      bottom: 8, right: layoutDirection == .rightToLeft ? 0 : 32)
    if view.textContainerInset != insets { view.textContainerInset = insets }
    if let view = view as? NEClearableTextView {
      view.clearButton.tintColor = UIColor(skin.colors.textSecondary)
      view.clearButton.accessibilityLabel = NEL10n.text("common_clear")
      view.clearButton.isEnabled = view.isEditable
      view.clearButton.isHidden = view.text.isEmpty
    }
    // Only explicit callers opt into a fixed paragraph metric. Update attributes in
    // place so selection, undo state, and IME marked text are never replaced.
    if let lineHeight, lineHeight.isFinite, lineHeight > 0, view.markedTextRange == nil {
      let paragraph = NSMutableParagraphStyle()
      paragraph.alignment = .natural
      paragraph.minimumLineHeight = lineHeight
      paragraph.maximumLineHeight = lineHeight
      var typingAttributes = view.typingAttributes
      typingAttributes[.paragraphStyle] = paragraph
      view.typingAttributes = typingAttributes
      var ranges: [NSRange] = []
      view.textStorage.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: view.textStorage.length)) { value, range, _ in
        let existing = value as? NSParagraphStyle
        if existing?.minimumLineHeight != lineHeight || existing?.maximumLineHeight != lineHeight {
          ranges.append(range)
        }
      }
      for range in ranges { view.textStorage.addAttribute(.paragraphStyle, value: paragraph, range: range) }
    }
  }

  public final class Coordinator: NSObject, UITextViewDelegate {
    var parent: NETextEditor
    init(_ parent: NETextEditor) { self.parent = parent }
    public func textViewDidChange(_ textView: UITextView) {
      (textView as? NEClearableTextView)?.clearButton.isHidden = textView.text.isEmpty
      parent.text = textView.text ?? ""
    }
  }
}

private final class NEClearableTextView: UITextView {
  let clearButton = NEInputClearButton(frame: .zero)

  init() {
    super.init(frame: .zero, textContainer: nil)
    clearButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(clearButton)
    NSLayoutConstraint.activate([
      clearButton.widthAnchor.constraint(equalToConstant: 24),
      clearButton.heightAnchor.constraint(equalToConstant: 24),
      clearButton.topAnchor.constraint(equalTo: frameLayoutGuide.topAnchor, constant: 8),
      clearButton.trailingAnchor.constraint(equalTo: frameLayoutGuide.trailingAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
