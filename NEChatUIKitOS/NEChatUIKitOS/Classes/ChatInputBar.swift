import SwiftUI
import UIKit
import NEChatCoreKitOS

/// Standalone chat input bar to keep ChatView metadata manageable.
struct ChatInputBar: View {
  @ObservedObject var store: NEChatStore
  let showsEmoji: Bool
  let showsMore: Bool
  let isRecording: Bool
  let isMuted: Bool
  let onEmoji: () -> Void
  let onCamera: () -> Void
  let onMic: () -> Void
  let onMore: () -> Void
  let onSend: () -> Void
  let onMention: () -> Void

  @Environment(\.neSkin) private var skin
  @State private var focused = false
  @State private var inputHeight: CGFloat = 22
  private let initialText: String
  private let onMentionAtRange: ((NSRange) -> Void)?
  private let focusRequest: Int
  private let onKeyboardFocus: () -> Void
  private var text: String { store.mentionDocument.text }

  init(
    store: NEChatStore,
    initialText: String,
    showsEmoji: Bool,
    showsMore: Bool,
    isRecording: Bool,
    onEmoji: @escaping () -> Void,
    onCamera: @escaping () -> Void,
    onMic: @escaping () -> Void,
    onMore: @escaping () -> Void,
    onSend: @escaping () -> Void,
    onMention: @escaping () -> Void,
    onMentionAtRange: ((NSRange) -> Void)? = nil,
    focusRequest: Int = 0,
    onKeyboardFocus: @escaping () -> Void = {},
    isMuted: Bool = false
  ) {
    self.store = store
    self.showsEmoji = showsEmoji
    self.showsMore = showsMore
    self.isRecording = isRecording
    self.isMuted = isMuted
    self.onEmoji = onEmoji
    self.onCamera = onCamera
    self.onMic = onMic
    self.onMore = onMore
    self.onSend = onSend
    self.onMention = onMention
    self.initialText = initialText
    self.onMentionAtRange = onMentionAtRange
    self.focusRequest = focusRequest
    self.onKeyboardFocus = onKeyboardFocus
  }

  var body: some View {
    HStack(alignment: !isMuted && inputHeight > 32 ? .bottom : .center, spacing: 4) {
      Button {
        guard !isMuted else { return }
        focused = false
        onEmoji()
      } label: {
        NEIconView(skin.icons.inputEmoji, size: 24, color: skin.colors.textPrimary)
          .frame(width: 32, height: 32)
      }
      .buttonStyle(.plain)
      .transaction { transaction in
        transaction.animation = nil
        transaction.disablesAnimations = true
      }
      .accessibilityLabel(NEL10n.text("chat_emoji_all"))
      .accessibilityIdentifier("chat.emoji")

      inputField

      trailing
        .transaction { transaction in
          transaction.animation = nil
          transaction.disablesAnimations = true
        }
    }
    .opacity(isMuted ? skin.colors.disabledOpacity : 1)
    .padding(4)
    .frame(minHeight: 40)
    .background(ChatInputPillBackground())
    .disabled(isMuted)
    .allowsHitTesting(!isMuted)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("chat.inputBar")
    .padding(.horizontal, 12)
    .padding(.bottom, !isMuted && (focused || showsEmoji) ? 8 : 6)
    .onAppear {
      #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-NEMentionFocusDiagnostics") {
        NSLog("[MentionFocus] onAppear request=%d focused=%d", focusRequest, focused ? 1 : 0)
      }
      #endif
      if store.draft.isEmpty, !initialText.isEmpty { store.draft = initialText }
    }
    .onChange(of: focusRequest) { request in
      #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-NEMentionFocusDiagnostics") {
        NSLog("[MentionFocus] onChange request=%d focusedBefore=%d", request, focused ? 1 : 0)
      }
      #endif
      focused = !isMuted
    }
    .onChange(of: focused) { editing in
      guard !isMuted else {
        if editing { focused = false }
        return
      }
      if editing { onKeyboardFocus() }
    }
    .onChange(of: isMuted) { muted in
      if muted { focused = false }
    }
    .onChange(of: showsEmoji) { showing in
      if showing { focused = false }
    }
    .onChange(of: showsMore) { showing in
      if showing { focused = false }
    }
  }

  @ViewBuilder
  private var inputField: some View {
    if isMuted {
      Text(NEL10n.text("chat_group_muted"))
        .font(Font(ne: inputFont))
        .foregroundColor(skin.colors.textPrimary)
        .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
        .accessibilityIdentifier("chat.input.muted")
    } else {
      editableInputField
    }
  }

  private var editableInputField: some View {
    ZStack(alignment: .topLeading) {
      if text.isEmpty {
        Text(NEL10n.text("chat_sent_message"))
          .font(Font(ne: inputFont))
          .foregroundColor(skin.colors.textPlaceholder)
          .padding(.top, 2)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      ChatGrowingTextView(
        document: Binding(get: { store.mentionDocument }, set: { store.mentionDocument = $0 }),
        focused: $focused,
        height: $inputHeight,
        textColor: UIColor(skin.colors.textPrimary),
        tintColor: UIColor(skin.colors.accent),
        mentionTextColor: UIColor(skin.mentionComposerText),
        isRTL: NELocalizationManager.shared.language.layoutDirection == .rightToLeft,
        font: inputFont,
        focusRequest: focusRequest,
        onTypedMention: { range in
          if let onMentionAtRange { onMentionAtRange(range) }
          else { onMention() }
        }
      )
      .frame(height: inputHeight)
    }
  }

  private var inputFont: UIFont {
    UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: skin.fonts.message.withSize(14))
  }

  private var isMentionOnlyDraft: Bool {
    let document = store.mentionDocument
    let tokens = document.validTokens()
    guard !tokens.isEmpty else { return false }
    let body = NSMutableString(string: document.text)
    for token in tokens.sorted(by: { $0.range.location > $1.range.location }) {
      body.replaceCharacters(in: token.range, with: "")
    }
    return (body as String).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  @ViewBuilder
  private var trailing: some View {
    if isMuted || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!focused && isMentionOnlyDraft) {
      HStack(spacing: 12) {
        Button {
          guard !isMuted else { return }
          onCamera()
        } label: {
          NEIconView(skin.icons.inputCamera, size: 24, color: skin.colors.textPrimary)
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NEL10n.text("chat_more_shoot"))
        .accessibilityIdentifier("chat.camera")

        Button {
          guard !isMuted else { return }
          focused = false
          onMic()
        } label: {
          NEIconView(skin.icons.inputMic, size: 24, color: isRecording && !isMuted ? skin.colors.danger : skin.colors.textPrimary)
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NEL10n.text("chat_more_record"))
        .accessibilityIdentifier("chat.mic")

        Button {
          guard !isMuted else { return }
          focused = false
          onMore()
        } label: {
          NEIconView(skin.icons.inputPlus, size: 24, color: skin.colors.textPrimary)
            .rotationEffect(.degrees(showsMore && !isMuted ? 45 : 0))
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NEL10n.text("chat_input_more"))
        .accessibilityIdentifier("chat.more")
      }
      .padding(.horizontal, 4)
      .frame(height: 32)
      .transition(.identity)
    } else {
      ChatSendButton(icon: skin.icons.send, tint: UIColor(skin.colors.onAccent)) {
        guard !isMuted else { return }
        UIApplication.shared.sendAction(#selector(ChatInputTextView.commitCompositionForAction), to: nil, from: nil, for: nil)
        onSend()
      }
      .frame(width: 48, height: 32)
      .background(Capsule().fill(skin.colors.accent))
      .transition(.identity)
    }
  }
}

/// A native control lets the shared background-tap policy identify the real
/// source of Send touches before clearing the draft replaces this control.
private struct ChatSendButton: UIViewRepresentable {
  let icon: NESkinToken.NEIcon
  let tint: UIColor
  let action: () -> Void
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.displayScale) private var displayScale

  func makeCoordinator() -> Coordinator { Coordinator(action: action) }

  func makeUIView(context: Context) -> UIButton {
    let button = UIButton(type: .custom)
    button.backgroundColor = .clear
    button.imageView?.contentMode = .center
    button.addTarget(context.coordinator, action: #selector(Coordinator.send(_:)), for: .touchUpInside)
    return button
  }

  func updateUIView(_ button: UIButton, context: Context) {
    context.coordinator.action = action
    button.isEnabled = isEnabled
    button.tintColor = tint
    button.setImage(NEAssets.templateImage(for: icon, size: 20, displayScale: displayScale,
      isRightToLeft: layoutDirection == .rightToLeft), for: .normal)
    button.accessibilityIdentifier = "chat.send"
    button.accessibilityLabel = NEL10n.text("chat_send")
  }

  final class Coordinator: NSObject {
    var action: () -> Void
    init(action: @escaping () -> Void) { self.action = action }
    @objc func send(_ sender: UIButton) {
      guard sender.isEnabled else { return }
      action()
    }
  }
}

/// UITextView supplies the same five-line, composition-safe input on iOS 15 and later.
struct ChatGrowingTextView: UIViewRepresentable {
  @Binding var document: NEMentionDocument
  @Binding var focused: Bool
  @Binding var height: CGFloat
  let textColor: UIColor
  let tintColor: UIColor
  var mentionTextColor: UIColor? = nil
  let isRTL: Bool
  var font: UIFont = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 14))
  var focusRequest: Int = 0
  var onTypedMention: (NSRange) -> Void = { _ in }

  func makeUIView(context: Context) -> ChatInputTextView {
    let view = ChatInputTextView()
    view.backgroundColor = .clear
    view.textContainerInset = .zero
    view.textContainer.lineFragmentPadding = 0
    view.font = font
    view.adjustsFontForContentSizeCategory = true
    view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    view.delegate = context.coordinator
    view.accessibilityIdentifier = "chat.input"
    view.accessibilityLabel = NEL10n.text("chat_sent_message")
    return view
  }

  func updateUIView(_ view: ChatInputTextView, context: Context) {
    context.coordinator.parent = self
    view.diagnosticFocusRequest = focusRequest
    view.diagnosticFocused = focused
    view.traceFocus("update")
    context.coordinator.render(document, in: view)
    view.tintColor = tintColor
    let alignment: NSTextAlignment = isRTL ? .right : .left
    if view.textAlignment != alignment { view.textAlignment = alignment }
    let semantics: UISemanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
    if view.semanticContentAttribute != semantics { view.semanticContentAttribute = semantics }
    view.heightChanged = { [weak coordinator = context.coordinator] value in
      guard let coordinator else { return }
      if abs(coordinator.parent.height - value) > 0.5 {
        DispatchQueue.main.async { coordinator.parent.height = value }
      }
    }
    view.requestKeyboardFocus(focused)
    view.setNeedsLayout()
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator: NSObject, UITextViewDelegate {
    var parent: ChatGrowingTextView
    private var isRendering = false
    private var pendingDocument: NEMentionDocument?
    private var pendingMentionRange: NSRange?
    private var mentionActionGeneration: UInt64 = 0
    init(_ parent: ChatGrowingTextView) { self.parent = parent }

    private var normalAttributes: [NSAttributedString.Key: Any] {
      [.font: parent.font, .foregroundColor: parent.textColor]
    }

    func render(_ document: NEMentionDocument, in textView: UITextView) {
      guard textView.markedTextRange == nil else { return }
      let attributed = NSMutableAttributedString(string: document.text, attributes: normalAttributes)
      for token in document.validTokens() {
        attributed.addAttribute(.foregroundColor, value: parent.mentionTextColor ?? parent.tintColor, range: token.range)
      }
      isRendering = true
      if (textView.text ?? "") != document.text {
        textView.attributedText = attributed
        (textView as? ChatInputTextView)?.requestCaretRevealAfterEditing()
      } else {
        updateOwnedAttributes(in: textView.textStorage, desired: attributed)
      }
      let selection = document.normalizedSelection(document.selection)
      if textView.selectedRange != selection { textView.selectedRange = selection }
      updateTypingAttributes(in: textView)
      isRendering = false
    }

    /// Publish the final native composition before an explicit action reads or
    /// clears the draft, while cancelling a queued typed-@ picker request.
    func commitDocument(in textView: UITextView) {
      mentionActionGeneration &+= 1
      pendingMentionRange = nil
      textViewDidChange(textView)
    }

    /// UIKit owns paragraph and composition attributes. Comparing the whole
    /// attributed string against our font/color-only model would erase those
    /// native runs on every bridge update and invalidate incremental text sizing.
    private func updateOwnedAttributes(in storage: NSTextStorage, desired: NSAttributedString) {
      guard storage.length > 0 else { return }
      let full = NSRange(location: 0, length: storage.length)
      var changes: [(NSAttributedString.Key, Any, NSRange)] = []
      for key in [NSAttributedString.Key.font, .foregroundColor] {
        desired.enumerateAttribute(key, in: full) { expected, desiredRange, _ in
          guard let expected else { return }
          storage.enumerateAttribute(key, in: desiredRange) { actual, actualRange, _ in
            if (actual as? NSObject)?.isEqual(expected) != true {
              changes.append((key, expected, actualRange))
            }
          }
        }
      }
      guard !changes.isEmpty else { return }
      storage.beginEditing()
      for (key, value, range) in changes { storage.addAttribute(key, value: value, range: range) }
      storage.endEditing()
    }

    private func updateTypingAttributes(in textView: UITextView) {
      var attributes = textView.typingAttributes
      var changed = false
      for (key, value) in normalAttributes where (attributes[key] as? NSObject)?.isEqual(value) != true {
        attributes[key] = value
        changed = true
      }
      if changed { textView.typingAttributes = attributes }
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
      guard !isRendering else { return true }
      pendingMentionRange = nil
      guard textView.markedTextRange == nil else {
        pendingDocument = nil
        return true
      }
      var document = parent.document
      // iOS 26+ may report backspace as a zero-length range at the caret.
      var effectiveRange = range
      if text.isEmpty, range.length == 0, range.location > 0 {
        effectiveRange = (document.text as NSString).rangeOfComposedCharacterSequence(at: range.location - 1)
      }
      document.replaceCharacters(in: effectiveRange, with: text)
      let original = (textView.text ?? "") as NSString
      let nativeText: String?
      if range.location <= original.length, range.length <= original.length - range.location {
        nativeText = original.replacingCharacters(in: range, with: text)
      } else { nativeText = nil }
      if nativeText != document.text {
        pendingDocument = nil
        parent.document = document
        render(document, in: textView)
        textView.setNeedsLayout()
        if text == "@" {
          enqueueMention(NSRange(location: document.selection.location - 1, length: 1), in: textView)
        }
        return false
      }
      pendingDocument = document
      if text == "@" {
        pendingMentionRange = NSRange(location: document.selection.location - 1, length: 1)
      }
      updateTypingAttributes(in: textView)
      return true
    }

    func textViewDidChange(_ textView: UITextView) {
      guard !isRendering else { return }
      var document = parent.document
      if let pendingDocument, pendingDocument.text == textView.text { document = pendingDocument }
      if document.text != textView.text { document.reconcileText(textView.text) }
      document.selection = document.normalizedSelection(textView.selectedRange)
      parent.document = document
      pendingDocument = nil
      if textView.markedTextRange == nil { render(document, in: textView) }
      (textView as? ChatInputTextView)?.requestCaretRevealAfterEditing()
      if let range = pendingMentionRange, textView.markedTextRange == nil,
         NSMaxRange(range) <= (document.text as NSString).length,
         (document.text as NSString).substring(with: range) == "@" {
        enqueueMention(range, in: textView)
      }
      pendingMentionRange = nil
    }

    private func enqueueMention(_ range: NSRange, in textView: UITextView) {
      let generation = mentionActionGeneration
      DispatchQueue.main.async { [weak self, weak textView] in
        guard let self, self.mentionActionGeneration == generation,
              let textView, textView.window != nil, textView.markedTextRange == nil else { return }
        let body = self.parent.document.text as NSString
        guard range.location >= 0, NSMaxRange(range) <= body.length,
              body.substring(with: range) == "@" else { return }
        self.parent.onTypedMention(range)
      }
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
      guard !isRendering, textView.markedTextRange == nil, textView.text == parent.document.text else { return }
      var document = parent.document
      let selected = document.normalizedSelection(textView.selectedRange)
      if selected != textView.selectedRange {
        isRendering = true
        textView.selectedRange = selected
        isRendering = false
      }
      if document.selection != selected {
        document.selection = selected
        parent.document = document
      }
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
      (textView as? ChatInputTextView)?.traceFocus("didBegin parentFocused=\(parent.focused)")
      parent.focused = true
    }
    func textViewDidEndEditing(_ textView: UITextView) {
      (textView as? ChatInputTextView)?.traceFocus("didEnd parentFocused=\(parent.focused)")
      parent.focused = false
    }
  }
}

class ChatInputTextView: UITextView, NEKeyboardScrollDismissPolicy {
  var dismissesKeyboardOnScroll: Bool { false }

  var diagnosticFocusRequest = 0
  var diagnosticFocused = false
  func traceFocus(_ event: String) {
    #if DEBUG
    guard ProcessInfo.processInfo.arguments.contains("-NEMentionFocusDiagnostics") else { return }
    NSLog("[MentionFocus] %@ view=%@ request=%d desired=%d window=%d first=%d hidden=%d marked=%d length=%d", event,
      String(describing: Unmanaged.passUnretained(self).toOpaque()), diagnosticFocusRequest,
      diagnosticFocused ? 1 : 0, window == nil ? 0 : 1, isFirstResponder ? 1 : 0, isHidden ? 1 : 0,
      markedTextRange == nil ? 0 : 1, (text as NSString?)?.length ?? 0)
    #endif
  }

  private var pendingEditingCaretReveal = false

  /// A native edit can finish before the growing viewport enables scrolling.
  /// Consume its reveal once that viewport has its final height, not on unrelated
  /// layout or while the user is scrolling earlier text.
  func requestCaretRevealAfterEditing() {
    pendingEditingCaretReveal = true
    setNeedsLayout()
  }

  private var desiredKeyboardFocus = false
  private var pendingKeyboardFocus = false
  private var keyboardTransitionScheduled = false

  /// The representable records intent during rendering; UIKit transitions happen after that
  /// transaction, so delegate bindings never mutate SwiftUI state inside updateUIView.
  func requestKeyboardFocus(_ desired: Bool) {
    let changed = desiredKeyboardFocus != desired
    desiredKeyboardFocus = desired
    if desired {
      if isFirstResponder { pendingKeyboardFocus = false }
      else if changed { pendingKeyboardFocus = true }
    } else {
      pendingKeyboardFocus = false
    }
    if desired && pendingKeyboardFocus || !desired && changed && isFirstResponder {
      scheduleKeyboardTransition()
    }
  }

  private func scheduleKeyboardTransition() {
    guard !keyboardTransitionScheduled else { return }
    keyboardTransitionScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.keyboardTransitionScheduled = false
      if !self.desiredKeyboardFocus {
        if self.isFirstResponder {
          let result = self.resignFirstResponder()
          self.traceFocus("deferred resign result=\(result)")
        }
        return
      }
      guard self.pendingKeyboardFocus, self.window != nil else { return }
      if self.isFirstResponder { self.pendingKeyboardFocus = false; return }
      let result = self.becomeFirstResponder()
      if result { self.pendingKeyboardFocus = false }
      self.traceFocus("deferred become result=\(result)")
    }
  }

  /// Explicit actions commit marked text without starting a keyboard hide/show cycle.
  @objc func commitCompositionForAction() {
    if markedTextRange != nil { unmarkText() }
    if let coordinator = delegate as? ChatGrowingTextView.Coordinator {
      coordinator.commitDocument(in: self)
    } else {
      delegate?.textViewDidChange?(self)
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    traceFocus("didMoveToWindow")
    if window != nil, desiredKeyboardFocus, pendingKeyboardFocus { scheduleKeyboardTransition() }
    if window != nil, pendingEditingCaretReveal { setNeedsLayout() }
  }
  var heightChanged: ((CGFloat) -> Void)?

  // SwiftUI owns the viewport height. UITextView's full-document fitting height
  // must not escape that five-line frame when native scrolling is toggled.
  override var intrinsicContentSize: CGSize {
    CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
  }

  private var maximumInputHeight: CGFloat { ceil((font?.lineHeight ?? 18) * 5) }

  override func sizeThatFits(_ size: CGSize) -> CGSize {
    let natural = super.sizeThatFits(size)
    return CGSize(width: natural.width, height: min(maximumInputHeight, max(22, ceil(natural.height))))
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if desiredKeyboardFocus, pendingKeyboardFocus, window != nil { scheduleKeyboardTransition() }
    guard bounds.width > 0 else { return }
    let natural = super.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height
    let maximum = maximumInputHeight
    let target = min(maximum, max(22, ceil(natural)))
    let shouldScroll = natural > maximum
    if isScrollEnabled != shouldScroll { isScrollEnabled = shouldScroll }
    heightChanged?(target)
    revealCaretAfterEditing(viewportHeight: target)
  }

  private func revealCaretAfterEditing(viewportHeight: CGFloat) {
    guard pendingEditingCaretReveal else { return }
    if isTracking || isDragging || isDecelerating {
      pendingEditingCaretReveal = false
      return
    }
    guard window != nil, abs(bounds.height - viewportHeight) <= 0.5 else { return }
    pendingEditingCaretReveal = false
    guard let selection = selectedTextRange else { return }
    let caret = caretRect(for: selection.end)
    guard caret.minY.isFinite, caret.maxY.isFinite,
          contentSize.height.isFinite, bounds.height.isFinite else { return }
    let insets = adjustedContentInset
    let visible = bounds.inset(by: insets)
    let desired: CGFloat
    if selectedRange.length == 0, selectedRange.location == ((text ?? "") as NSString).length {
      desired = caret.maxY - bounds.height + insets.bottom
    } else if caret.minY < visible.minY {
      desired = caret.minY - insets.top
    } else if caret.maxY > visible.maxY {
      desired = caret.maxY - bounds.height + insets.bottom
    } else { return }
    let minimum = -insets.top
    let maximum = max(minimum, contentSize.height - bounds.height + insets.bottom)
    let offset = min(maximum, max(minimum, desired))
    if abs(contentOffset.y - offset) > 0.5 {
      setContentOffset(CGPoint(x: contentOffset.x, y: offset), animated: false)
    }
  }
}
