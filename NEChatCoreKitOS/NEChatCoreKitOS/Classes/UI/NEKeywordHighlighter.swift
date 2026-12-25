import Foundation
import SwiftUI
import UIKit

/// A piece of the original text, retaining its spelling and Unicode contents.
public struct NEKeywordMatchSegment: Equatable {
  public let text: String
  public let isMatch: Bool

  public init(text: String, isMatch: Bool) {
    self.text = text
    self.isMatch = isMatch
  }
}

/// Shared literal matching for search filtering and highlighted result text.
public enum NEKeywordHighlighter {
  /// Foundation ranges keep emoji and CJK offsets intact. The query is never a regex.
  public static func segments(_ value: String, query: String) -> [NEKeywordMatchSegment] {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty, !value.isEmpty else {
      return [NEKeywordMatchSegment(text: value, isMatch: false)]
    }
    let string = value as NSString
    var offset = 0
    var result: [NEKeywordMatchSegment] = []
    while offset < string.length {
      let range = string.range(of: query, options: [.caseInsensitive],
        range: NSRange(location: offset, length: string.length - offset))
      guard range.location != NSNotFound, range.length > 0 else { break }
      if range.location > offset {
        result.append(NEKeywordMatchSegment(text: string.substring(with: NSRange(location: offset,
          length: range.location - offset)), isMatch: false))
      }
      result.append(NEKeywordMatchSegment(text: string.substring(with: range), isMatch: true))
      offset = NSMaxRange(range)
    }
    if offset < string.length {
      result.append(NEKeywordMatchSegment(text: string.substring(from: offset), isMatch: false))
    }
    return result
  }

  public static func contains(_ value: String, query: String) -> Bool {
    segments(value, query: query).contains(where: \.isMatch)
  }

  /// Chat previews retain emphasized matches; identity results can keep regular weight.
  public static func text(_ value: String, query: String, color: Color, emphasized: Bool = true) -> Text {
    segments(value, query: query).reduce(Text("")) { value, segment in
      guard segment.isMatch else { return value + Text(segment.text) }
      let match = Text(segment.text).foregroundColor(color)
      return value + (emphasized ? match.bold() : match)
    }
  }
}


/// A search excerpt whose visible window follows the first literal match. Empty
/// queries and nonmatching content keep the original SwiftUI rendering path.
@MainActor
public struct NEKeywordWindowText: View {
  private let value: String
  private let query: String
  private let font: UIFont
  private let foreground: Color
  private let highlight: Color
  private let lineLimit: Int
  private let emphasized: Bool
  @Environment(\.layoutDirection) private var layoutDirection

  public init(_ value: String, query: String, font: UIFont, foreground: Color,
              highlight: Color, lineLimit: Int = 1, emphasized: Bool = true) {
    self.value = value
    self.query = query
    self.font = font
    self.foreground = foreground
    self.highlight = highlight
    self.lineLimit = max(1, lineLimit)
    self.emphasized = emphasized
  }

  public var body: some View {
    if NEKeywordHighlighter.contains(value, query: query) {
      NEKeywordWindowSurface(value: value, query: query, font: font,
        foreground: UIColor(foreground), highlight: UIColor(highlight),
        lineLimit: lineLimit, emphasized: emphasized, isRTL: layoutDirection == .rightToLeft)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    } else {
      NEKeywordHighlighter.text(value, query: query, color: highlight, emphasized: emphasized)
        .font(Font(ne: font))
        .foregroundColor(foreground)
        .lineLimit(lineLimit)
        .truncationMode(.tail)
    }
  }
}

/// Matching ranges always come from the complete original attributed text.
/// Artificial omission markers remain ordinary text even when the query is "…".
@MainActor
enum NEKeywordWindowLayout {
  static func window(value: String, query: String, font: UIFont, foreground: UIColor,
                     highlight: UIColor, width: CGFloat, lineLimit: Int,
                     emphasized: Bool, alignment: NSTextAlignment = .natural) -> NSAttributedString {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    paragraph.baseWritingDirection = .natural
    paragraph.lineBreakMode = .byWordWrapping
    let base: [NSAttributedString.Key: Any] = [
      .font: font, .foregroundColor: foreground, .paragraphStyle: paragraph,
    ]
    let full = NSMutableAttributedString(string: "")
    let bold = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitBold))
      .map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
    var firstMatch: NSRange?
    var sourceOffset = 0
    for segment in NEKeywordHighlighter.segments(value, query: query) {
      let length = segment.text.utf16.count
      if segment.isMatch && firstMatch == nil {
        firstMatch = NSRange(location: sourceOffset, length: length)
      }
      sourceOffset += length
      var attributes = base
      if segment.isMatch {
        attributes[.foregroundColor] = highlight
        if emphasized { attributes[.font] = bold }
      }
      full.append(NSAttributedString(string: segment.text, attributes: attributes))
    }
    guard width.isFinite, width > 0 else { return NSAttributedString(string: "", attributes: base) }
    let lines = max(1, lineLimit)
    // A small layout allowance avoids returning an excerpt whose last glyph is
    // clipped by the native label's physical-pixel rounding.
    let availableWidth = max(0, width - 0.5)
    @MainActor func fits(_ text: NSAttributedString) -> Bool {
      measure(text, width: availableWidth, lineLimit: lines).fits
    }
    if fits(full) { return full }
    guard let match = firstMatch else { return full }

    // Offsets delimit whole extended grapheme clusters, including flags, skin
    // tones, ZWJ emoji and canonically decomposed text.
    var boundaries = [0]
    for character in value { boundaries.append(boundaries.last! + String(character).utf16.count) }
    let first = boundaries.lastIndex(where: { $0 <= match.location }) ?? 0
    let last = boundaries.firstIndex(where: { $0 >= NSMaxRange(match) }) ?? boundaries.count - 1
    let end = boundaries.count - 1
    let marker = NSAttributedString(string: "…", attributes: base)
    @MainActor func excerpt(_ lower: Int, _ upper: Int, prefix: Bool? = nil, suffix: Bool? = nil) -> NSAttributedString {
      let result = NSMutableAttributedString(string: "")
      if prefix ?? (lower > 0) { result.append(marker) }
      result.append(full.attributedSubstring(from: NSRange(location: boundaries[lower],
        length: boundaries[upper] - boundaries[lower])))
      if suffix ?? (upper < end) { result.append(marker) }
      return result
    }

    let anchor = excerpt(first, last)
    guard fits(anchor) else {
      // A complete keyword has priority over omission indicators on an extremely
      // narrow row. Normal widths continue to show markers for both omitted ends.
      for flags in [(first > 0, false), (false, last < end), (false, false)] {
        let complete = excerpt(first, last, prefix: flags.0, suffix: flags.1)
        if fits(complete) { return complete }
      }
      // The keyword itself exceeds the available window. Slice its original
      // attributes, so its visible portion remains highlighted without rematching.
      var low = first, high = last
      var best: NSAttributedString?
      while low <= high {
        let middle = low + (high - low) / 2
        let candidate = excerpt(first, middle, suffix: true)
        if fits(candidate) {
          if middle > first { best = candidate }
          low = middle + 1
        } else { high = middle - 1 }
      }
      if let best { return best }
      // Even a marker can crowd out the first matching grapheme. Prefer visible
      // keyword ink; if no grapheme physically fits, return only a fitting marker.
      let firstCluster = excerpt(first, min(first + 1, last), prefix: false, suffix: false)
      if fits(firstCluster) { return firstCluster }
      return fits(marker) ? marker : NSAttributedString(string: "", attributes: base)
    }

    let before = first, after = end - last
    @MainActor func bounds(_ count: Int) -> (Int, Int) {
      var leading = min(before, (count + 1) / 2)
      var trailing = min(after, count - leading)
      var remaining = count - leading - trailing
      let moreLeading = min(before - leading, remaining)
      leading += moreLeading
      remaining -= moreLeading
      trailing += min(after - trailing, remaining)
      return (first - leading, last + trailing)
    }
    var low = 0, high = before + after
    var best = anchor
    var bestCount = 0
    while low <= high {
      let count = low + (high - low) / 2
      let range = bounds(count)
      let candidate = excerpt(range.0, range.1)
      if fits(candidate) {
        best = candidate
        bestCount = count
        low = count + 1
      } else { high = count - 1 }
    }
    // Reaching a source edge removes an ellipsis and can make a previously tight
    // candidate fit. Check those two discontinuities rather than assuming widths
    // grow monotonically across marker removal.
    for count in [before * 2, after * 2, before + after] where count > bestCount && count <= before + after {
      let range = bounds(count)
      let candidate = excerpt(range.0, range.1)
      if fits(candidate) { best = candidate; bestCount = count }
    }
    return best
  }

  static func measure(_ text: NSAttributedString, width: CGFloat,
                      lineLimit: Int) -> (fits: Bool, size: CGSize) {
    guard text.length > 0 else { return (true, .zero) }
    guard width.isFinite, width > 0 else { return (false, .zero) }
    let storage = NSTextStorage(attributedString: text)
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    container.lineBreakMode = .byWordWrapping
    container.maximumNumberOfLines = lineLimit < Int.max ? max(1, lineLimit) + 1 : Int.max
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    let glyphs = manager.glyphRange(for: container)
    var lineCount = 0
    var tooWide = false
    var height: CGFloat = 0
    manager.enumerateLineFragments(forGlyphRange: glyphs) { rect, used, _, _, stop in
      lineCount += 1
      height = max(height, rect.maxY)
      if used.width > width + 0.01 { tooWide = true }
      if lineCount > lineLimit { stop.pointee = true }
    }
    let characters = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    let complete = NSMaxRange(characters) >= text.length
    // A trailing paragraph separator owns an empty final line outside the glyph
    // range. Count it as well, preserving full-text height and the line budget.
    if complete, manager.extraLineFragmentTextContainer === container, manager.extraLineFragmentRect.height > 0 {
      lineCount += 1
      height = max(height, manager.extraLineFragmentRect.maxY)
    }
    return (complete && lineCount <= lineLimit && !tooWide,
      CGSize(width: width, height: ceil(height)))
  }
}

@MainActor
final class NEKeywordWindowLabel: UILabel {
  private struct Configuration: Equatable {
    let value: String
    let query: String
    let font: UIFont
    let foreground: UIColor
    let highlight: UIColor
    let lines: Int
    let emphasized: Bool
    let isRTL: Bool
  }
  private var configuration: Configuration?
  private var cachedWidth: CGFloat = -1
  private var cachedText: NSAttributedString?
  private var cachedSize: CGSize = .zero
  private var appliedHeight: CGFloat = -1

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    clipsToBounds = true
    isUserInteractionEnabled = false
    isAccessibilityElement = true
    setContentHuggingPriority(.defaultLow, for: .horizontal)
    setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func configure(value: String, query: String, font: UIFont, foreground: UIColor,
                 highlight: UIColor, lineLimit: Int, emphasized: Bool, isRTL: Bool) {
    let next = Configuration(value: value, query: query, font: font, foreground: foreground,
      highlight: highlight, lines: max(1, lineLimit), emphasized: emphasized, isRTL: isRTL)
    guard configuration != next else { return }
    configuration = next
    cachedWidth = -1
    cachedText = nil
    self.font = font
    textColor = foreground
    numberOfLines = next.lines
    lineBreakMode = .byWordWrapping
    textAlignment = isRTL ? .right : .left
    semanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
    accessibilityLabel = value
    applyWindow(width: bounds.width)
    invalidateIntrinsicContentSize()
    setNeedsLayout()
  }

  private func projection(width: CGFloat) -> (NSAttributedString, CGSize) {
    guard let configuration else { return (NSAttributedString(string: ""), .zero) }
    let width = width.isFinite ? max(0, width) : max(1, bounds.width)
    if cachedWidth == width, let cachedText { return (cachedText, cachedSize) }
    let text = NEKeywordWindowLayout.window(value: configuration.value, query: configuration.query,
      font: configuration.font, foreground: configuration.foreground, highlight: configuration.highlight,
      width: width, lineLimit: configuration.lines, emphasized: configuration.emphasized,
      alignment: configuration.isRTL ? .right : .left)
    let measured = NEKeywordWindowLayout.measure(text, width: max(0, width - 0.5), lineLimit: configuration.lines)
    let size = CGSize(width: width, height: max(ceil(configuration.font.lineHeight), measured.size.height))
    cachedWidth = width
    cachedText = text
    cachedSize = size
    return (text, size)
  }

  private func applyWindow(width: CGFloat) {
    guard width > 0, width.isFinite else { return }
    let projected = projection(width: width)
    let previousHeight = appliedHeight
    appliedHeight = projected.1.height
    if attributedText?.isEqual(to: projected.0) != true { attributedText = projected.0 }
    if preferredMaxLayoutWidth != width { preferredMaxLayoutWidth = width }
    if abs(previousHeight - projected.1.height) > 0.5 { invalidateIntrinsicContentSize() }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    applyWindow(width: bounds.width)
  }

  override var intrinsicContentSize: CGSize {
    guard let configuration else { return super.intrinsicContentSize }
    let width = bounds.width > 0 ? bounds.width : preferredMaxLayoutWidth
    let height = width > 0 ? projection(width: width).1.height : ceil(configuration.font.lineHeight)
    return CGSize(width: UIView.noIntrinsicMetric, height: height)
  }

  override func sizeThatFits(_ size: CGSize) -> CGSize {
    let width = size.width.isFinite && size.width > 0 ? size.width : max(1, bounds.width)
    return projection(width: width).1
  }
}

private struct NEKeywordWindowSurface: UIViewRepresentable {
  let value: String
  let query: String
  let font: UIFont
  let foreground: UIColor
  let highlight: UIColor
  let lineLimit: Int
  let emphasized: Bool
  let isRTL: Bool

  func makeUIView(context: Context) -> NEKeywordWindowLabel { NEKeywordWindowLabel(frame: .zero) }
  func updateUIView(_ view: NEKeywordWindowLabel, context: Context) {
    view.configure(value: value, query: query, font: font, foreground: foreground,
      highlight: highlight, lineLimit: lineLimit, emphasized: emphasized, isRTL: isRTL)
  }
  @available(iOS 16.0, *)
  func sizeThatFits(_ proposal: ProposedViewSize, uiView: NEKeywordWindowLabel, context: Context) -> CGSize? {
    guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
    return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
  }
}
