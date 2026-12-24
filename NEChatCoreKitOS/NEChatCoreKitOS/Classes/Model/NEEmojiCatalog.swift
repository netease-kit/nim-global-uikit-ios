import Foundation
import UIKit
import CoreText
import NIMSDK

/// One display catalogue for the composer, reaction picker and rendered reactions.
/// Unicode identity is separate from display order and legacy SDK indices.
/// The 69 input assets and 112 reaction assets have verified glyph
/// correspondences. Existing >=1000 IDs retain their established meanings;
/// this display catalogue does not enable the proposed cross-platform writer.
public enum NEEmojiCatalog {
  public struct Entry: Identifiable, Equatable {
    public var id: Int { reactionIndex }
    public let emoji: String
    public let reactionIndex: Int
    public var assetName: String { NEEmojiCatalog.assetName(for: emoji) }
  }

  public static let extensionProtocolIdentifier = "overseas-emoji-v1"
  public static let swiftBuiltInIndices = 1...112

  private static let designInputEmojis = [
    "😀", "😃", "😄", "😆", "😅", "😁", "🤣",
    "😂", "🙂", "🙃", "😉", "😜", "☺️", "😇",
    "🥰", "😍", "😈", "😊", "😎", "🥲", "🤩",
    "😘", "😗", "😙", "😚", "😋", "😶", "😛",
    "🤒", "🤬", "😤", "😵‍💫", "🙄", "🤨", "😮",
    "🧐", "😷", "🤕", "🤭", "🤮", "😖", "😕",
    "🤠", "😢", "🤫", "😴", "😪", "🙁", "🤪",
    "🤐", "🤔", "😫", "😒", "😩", "😟", "🥱",
    "🥴", "😮‍💨", "😶‍🌫️", "😱", "🤓", "😐", "😔",
    "😣", "😌", "😡", "😏", "🤧", "🥺", "😝",
    "😑", "😨", "😳", "😦", "☹️", "😬", "🤗",
    "🥵", "😯", "🤑", "😠", "😧", "😲", "😰",
    "😞", "🥸", "😵", "😓", "🤤", "🥳",
  ]

  public static let swiftDefaultReactions: [Entry] = [
    Entry(emoji: "💯", reactionIndex: 1),
    Entry(emoji: "🎯", reactionIndex: 2),
    Entry(emoji: "👌", reactionIndex: 3),
    Entry(emoji: "🤝", reactionIndex: 4),
    Entry(emoji: "🙏", reactionIndex: 5),
    Entry(emoji: "✌️", reactionIndex: 6),
    Entry(emoji: "🤙", reactionIndex: 7),
    Entry(emoji: "🤞", reactionIndex: 8),
    Entry(emoji: "💪", reactionIndex: 9),
    Entry(emoji: "👋", reactionIndex: 10),
    Entry(emoji: "✋", reactionIndex: 11),
    Entry(emoji: "🖐️", reactionIndex: 12),
    Entry(emoji: "🙌", reactionIndex: 13),
    Entry(emoji: "🤲", reactionIndex: 14),
    Entry(emoji: "🫶", reactionIndex: 15),
    Entry(emoji: "🫰", reactionIndex: 16),
    Entry(emoji: "👉", reactionIndex: 17),
    Entry(emoji: "👈", reactionIndex: 18),
    Entry(emoji: "👍", reactionIndex: 19),
    Entry(emoji: "👏", reactionIndex: 20),
    Entry(emoji: "✅", reactionIndex: 21),
    Entry(emoji: "❌", reactionIndex: 22),
    Entry(emoji: "👀", reactionIndex: 23),
    Entry(emoji: "💬", reactionIndex: 24),
    Entry(emoji: "🥇", reactionIndex: 25),
    Entry(emoji: "🏆", reactionIndex: 26),
    Entry(emoji: "😍", reactionIndex: 27),
    Entry(emoji: "😘", reactionIndex: 28),
    Entry(emoji: "😎", reactionIndex: 29),
    Entry(emoji: "🤔", reactionIndex: 30),
    Entry(emoji: "😅", reactionIndex: 31),
    Entry(emoji: "😭", reactionIndex: 32),
    Entry(emoji: "😡", reactionIndex: 33),
    Entry(emoji: "🥰", reactionIndex: 34),
    Entry(emoji: "😇", reactionIndex: 35),
    Entry(emoji: "🤩", reactionIndex: 36),
    Entry(emoji: "😋", reactionIndex: 37),
    Entry(emoji: "😜", reactionIndex: 38),
    Entry(emoji: "🙄", reactionIndex: 39),
    Entry(emoji: "😱", reactionIndex: 40),
    Entry(emoji: "😴", reactionIndex: 41),
    Entry(emoji: "🤗", reactionIndex: 42),
    Entry(emoji: "😏", reactionIndex: 43),
    Entry(emoji: "😢", reactionIndex: 44),
    Entry(emoji: "😤", reactionIndex: 45),
    Entry(emoji: "🤯", reactionIndex: 46),
    Entry(emoji: "😳", reactionIndex: 47),
    Entry(emoji: "🥳", reactionIndex: 48),
    Entry(emoji: "😬", reactionIndex: 49),
    Entry(emoji: "🤓", reactionIndex: 50),
    Entry(emoji: "😈", reactionIndex: 51),
    Entry(emoji: "💀", reactionIndex: 52),
    Entry(emoji: "🤡", reactionIndex: 53),
    Entry(emoji: "👻", reactionIndex: 54),
    Entry(emoji: "🤖", reactionIndex: 55),
    Entry(emoji: "😺", reactionIndex: 56),
    Entry(emoji: "😸", reactionIndex: 57),
    Entry(emoji: "😹", reactionIndex: 58),
    Entry(emoji: "😻", reactionIndex: 59),
    Entry(emoji: "😼", reactionIndex: 60),
    Entry(emoji: "😽", reactionIndex: 61),
    Entry(emoji: "🙀", reactionIndex: 62),
    Entry(emoji: "😿", reactionIndex: 63),
    Entry(emoji: "😾", reactionIndex: 64),
    Entry(emoji: "❤️", reactionIndex: 65),
    Entry(emoji: "🧡", reactionIndex: 66),
    Entry(emoji: "💛", reactionIndex: 67),
    Entry(emoji: "💚", reactionIndex: 68),
    Entry(emoji: "💙", reactionIndex: 69),
    Entry(emoji: "💜", reactionIndex: 70),
    Entry(emoji: "🖤", reactionIndex: 71),
    Entry(emoji: "🤍", reactionIndex: 72),
    Entry(emoji: "💔", reactionIndex: 73),
    Entry(emoji: "💖", reactionIndex: 74),
    Entry(emoji: "💗", reactionIndex: 75),
    Entry(emoji: "💓", reactionIndex: 76),
    Entry(emoji: "💞", reactionIndex: 77),
    Entry(emoji: "💕", reactionIndex: 78),
    Entry(emoji: "❣️", reactionIndex: 79),
    Entry(emoji: "💘", reactionIndex: 80),
    Entry(emoji: "💝", reactionIndex: 81),
    Entry(emoji: "💟", reactionIndex: 82),
    Entry(emoji: "🐶", reactionIndex: 83),
    Entry(emoji: "🐱", reactionIndex: 84),
    Entry(emoji: "🐭", reactionIndex: 85),
    Entry(emoji: "🐹", reactionIndex: 86),
    Entry(emoji: "🐰", reactionIndex: 87),
    Entry(emoji: "🦊", reactionIndex: 88),
    Entry(emoji: "🐻", reactionIndex: 89),
    Entry(emoji: "🐼", reactionIndex: 90),
    Entry(emoji: "🐨", reactionIndex: 91),
    Entry(emoji: "🐯", reactionIndex: 92),
    Entry(emoji: "🦁", reactionIndex: 93),
    Entry(emoji: "🐮", reactionIndex: 94),
    Entry(emoji: "🐷", reactionIndex: 95),
    Entry(emoji: "🐸", reactionIndex: 96),
    Entry(emoji: "🐵", reactionIndex: 97),
    Entry(emoji: "🐔", reactionIndex: 98),
    Entry(emoji: "🐧", reactionIndex: 99),
    Entry(emoji: "🐦", reactionIndex: 100),
    Entry(emoji: "🦄", reactionIndex: 101),
    Entry(emoji: "🐝", reactionIndex: 102),
    Entry(emoji: "🐙", reactionIndex: 103),
    Entry(emoji: "🦀", reactionIndex: 104),
    Entry(emoji: "🌞", reactionIndex: 105),
    Entry(emoji: "⭐", reactionIndex: 106),
    Entry(emoji: "🌟", reactionIndex: 107),
    Entry(emoji: "✨", reactionIndex: 108),
    Entry(emoji: "⚡", reactionIndex: 109),
    Entry(emoji: "🔥", reactionIndex: 110),
    Entry(emoji: "🌈", reactionIndex: 111),
    Entry(emoji: "🌸", reactionIndex: 112),
  ]

  public static let swiftDefaultInputEmojis: [String] = [
    "😀", "😌", "😍", "😎", "😏", "😚", "😛",
    "😉", "😊", "😜", "😝", "😬", "😆", "😮",
    "😥", "😅", "😇", "😂", "😰", "😨", "😭",
    "😩", "😱", "😲", "😳", "😴", "😵", "😷",
    "😐", "😑", "😒", "😔", "😕", "😖", "😠",
    "😈", "😡", "😤", "😦", "😧", "💔", "💓",
    "👌", "👎", "👍", "👏", "💪", "👊", "🙏",
    "👋", "☝️", "✊", "✋", "✌️", "🙋", "🙅",
    "🙆", "🙇", "🐗", "🙉", "🙈", "🙊", "🐵",
    "💣", "💤", "💨", "🚀", "🚑", "💩",
  ]

  /// The overseas composer uses the same Unicode resources as the expanded
  /// quick-reaction panel. Layout columns/pages remain owned by the composer;
  /// this catalogue only changes the resource sequence.
  public static let inputEmojis: [String] = swiftDefaultReactions.map(\.emoji)

  // Retain the original 25 mappings as the established glyph-to-write-ID profile.
  // They are also verified against the complete source-glyph recovery above.
  // IDs are protocol identifiers, never positions in the display grid.
  public static let swiftDesignReactions: [Entry] = [
    Entry(emoji: "👍", reactionIndex: 19),
    Entry(emoji: "😍", reactionIndex: 27),
    Entry(emoji: "😘", reactionIndex: 28),
    Entry(emoji: "😎", reactionIndex: 29),
    Entry(emoji: "🤔", reactionIndex: 30),
    Entry(emoji: "😅", reactionIndex: 31),
    Entry(emoji: "😡", reactionIndex: 33),
    Entry(emoji: "🥰", reactionIndex: 34),
    Entry(emoji: "😇", reactionIndex: 35),
    Entry(emoji: "🤩", reactionIndex: 36),
    Entry(emoji: "😋", reactionIndex: 37),
    Entry(emoji: "😜", reactionIndex: 38),
    Entry(emoji: "🙄", reactionIndex: 39),
    Entry(emoji: "😱", reactionIndex: 40),
    Entry(emoji: "😴", reactionIndex: 41),
    Entry(emoji: "🤗", reactionIndex: 42),
    Entry(emoji: "😏", reactionIndex: 43),
    Entry(emoji: "😢", reactionIndex: 44),
    Entry(emoji: "😤", reactionIndex: 45),
    Entry(emoji: "😳", reactionIndex: 47),
    Entry(emoji: "🥳", reactionIndex: 48),
    Entry(emoji: "😬", reactionIndex: 49),
    Entry(emoji: "🤓", reactionIndex: 50),
    Entry(emoji: "😈", reactionIndex: 51),
    Entry(emoji: "❤️", reactionIndex: 65),
  ]

  // Explicit shared extension contract. Never reorder or reuse an assigned ID.
  // Integrating clients can register these with MessageReactionEmojiRegistry.addCustomEmoji.
  public static let extendedReactions: [Entry] = [
    Entry(emoji: "😓", reactionIndex: 1001),
    Entry(emoji: "😀", reactionIndex: 1002),
    Entry(emoji: "😃", reactionIndex: 1003),
    Entry(emoji: "😄", reactionIndex: 1004),
    Entry(emoji: "😆", reactionIndex: 1005),
    Entry(emoji: "😁", reactionIndex: 1006),
    Entry(emoji: "🤣", reactionIndex: 1007),
    Entry(emoji: "😂", reactionIndex: 1008),
    Entry(emoji: "🙂", reactionIndex: 1009),
    Entry(emoji: "🙃", reactionIndex: 1010),
    Entry(emoji: "😉", reactionIndex: 1011),
    Entry(emoji: "☺️", reactionIndex: 1012),
    Entry(emoji: "😊", reactionIndex: 1013),
    Entry(emoji: "🥲", reactionIndex: 1014),
    Entry(emoji: "😗", reactionIndex: 1015),
    Entry(emoji: "😙", reactionIndex: 1016),
    Entry(emoji: "😚", reactionIndex: 1017),
    Entry(emoji: "😶", reactionIndex: 1018),
    Entry(emoji: "😛", reactionIndex: 1019),
    Entry(emoji: "🤒", reactionIndex: 1020),
    Entry(emoji: "🤬", reactionIndex: 1021),
    Entry(emoji: "😵‍💫", reactionIndex: 1022),
    Entry(emoji: "🤨", reactionIndex: 1023),
    Entry(emoji: "😮", reactionIndex: 1024),
    Entry(emoji: "🧐", reactionIndex: 1025),
    Entry(emoji: "😷", reactionIndex: 1026),
    Entry(emoji: "🤕", reactionIndex: 1027),
    Entry(emoji: "🤭", reactionIndex: 1028),
    Entry(emoji: "🤮", reactionIndex: 1029),
    Entry(emoji: "😖", reactionIndex: 1030),
    Entry(emoji: "😕", reactionIndex: 1031),
    Entry(emoji: "🤠", reactionIndex: 1032),
    Entry(emoji: "🤫", reactionIndex: 1033),
    Entry(emoji: "😪", reactionIndex: 1034),
    Entry(emoji: "🙁", reactionIndex: 1035),
    Entry(emoji: "🤪", reactionIndex: 1036),
    Entry(emoji: "🤐", reactionIndex: 1037),
    Entry(emoji: "😫", reactionIndex: 1038),
    Entry(emoji: "😒", reactionIndex: 1039),
    Entry(emoji: "😩", reactionIndex: 1040),
    Entry(emoji: "😟", reactionIndex: 1041),
    Entry(emoji: "🥱", reactionIndex: 1042),
    Entry(emoji: "🥴", reactionIndex: 1043),
    Entry(emoji: "😮‍💨", reactionIndex: 1044),
    Entry(emoji: "😶‍🌫️", reactionIndex: 1045),
    Entry(emoji: "😐", reactionIndex: 1046),
    Entry(emoji: "😔", reactionIndex: 1047),
    Entry(emoji: "😣", reactionIndex: 1048),
    Entry(emoji: "😌", reactionIndex: 1049),
    Entry(emoji: "🤧", reactionIndex: 1050),
    Entry(emoji: "🥺", reactionIndex: 1051),
    Entry(emoji: "😝", reactionIndex: 1052),
    Entry(emoji: "😑", reactionIndex: 1053),
    Entry(emoji: "😨", reactionIndex: 1054),
    Entry(emoji: "😦", reactionIndex: 1055),
    Entry(emoji: "☹️", reactionIndex: 1056),
    Entry(emoji: "🥵", reactionIndex: 1057),
    Entry(emoji: "😯", reactionIndex: 1058),
    Entry(emoji: "🤑", reactionIndex: 1059),
    Entry(emoji: "😠", reactionIndex: 1060),
    Entry(emoji: "😧", reactionIndex: 1061),
    Entry(emoji: "😲", reactionIndex: 1062),
    Entry(emoji: "😰", reactionIndex: 1063),
    Entry(emoji: "😞", reactionIndex: 1064),
    Entry(emoji: "🥸", reactionIndex: 1065),
    Entry(emoji: "😵", reactionIndex: 1066),
    Entry(emoji: "🤤", reactionIndex: 1067),
  ]

  // Existing glyph-to-index choices take priority. Newly recovered mappings may
  // add display coverage, but cannot renumber old writes or merge raw aliases.
  private static let entries: [Entry] = {
    let established = swiftDesignReactions + extendedReactions
    let indices = Set(established.map(\.reactionIndex))
    return established + swiftDefaultReactions.filter { !indices.contains($0.reactionIndex) }
  }()

  // The default configuration has seven items; its unexpanded menu takes six.
  public static let quickReactions: [Entry] = [3, 5, 1, 21, 65, 19].compactMap { index in
    swiftDefaultReactions.first { $0.reactionIndex == index }
  }

  /// Input-only glyphs have no invented reaction ID. New wire assignments remain
  /// subject to the cross-platform namespace and interoperability gates.
  /// Legacy read/search surface retained for compatibility. It is deliberately
  /// separate from both the composer and the quick-reaction panel.
  public static let reactionCandidates: [Entry] = {
    var seen = Set<String>()
    let legacyGlyphs = (designInputEmojis + swiftDefaultReactions.map(\.emoji) + swiftDefaultInputEmojis)
      .filter { seen.insert($0).inserted }
    return legacyGlyphs.compactMap { glyph in entries.first { $0.emoji == glyph } }
  }()

  public static func reactionIndex(for emoji: String) -> Int? {
    entries.first { $0.emoji == emoji }?.reactionIndex
  }

  public static func assetName(for emoji: String) -> String {
    "emoji_catalog_" + emoji.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "_")
  }

  public static func supportsReactionIndex(_ index: Int) -> Bool {
    swiftBuiltInIndices.contains(index) || extendedReactions.contains { $0.reactionIndex == index }
  }

  public static func swiftAssetName(forReactionIndex index: Int) -> String? {
    guard swiftBuiltInIndices.contains(index) else { return nil }
    return String(format: "swift_reaction_%03d", index)
  }

  @MainActor public static func image(for emoji: String) -> UIImage? {
    guard NEStandaloneEmojiPolicy.isSingleEmoji(emoji) else { return nil }
    return NEUnicodeEmojiRenderer.image(for: emoji, pointSize: 35)
  }

  @MainActor public static func image(forReactionIndex index: Int) -> UIImage? {
    guard let entry = entries.first(where: { $0.reactionIndex == index }) else { return nil }
    return NEUnicodeEmojiRenderer.image(for: entry.emoji)
  }

  public static func emoji(forReactionIndex index: Int) -> String {
    entries.first { $0.reactionIndex == index }?.emoji ?? "?"
  }
}

/// Renders the complete color glyph before fitting it into the design's image
/// box. A font point size is not an emoji image size: its ink can extend beyond
/// an equally sized UILabel, especially on a different OS emoji font version.
/// Shared by the composer, search, quick/expanded reactions and message rendering.
@MainActor
public enum NEUnicodeEmojiRenderer {
  private static let cache: NSCache<NSString, UIImage> = {
    let cache = NSCache<NSString, UIImage>()
    cache.countLimit = 512
    cache.totalCostLimit = 8 * 1024 * 1024
    return cache
  }()

  public static func image(for emoji: String, pointSize: CGFloat = 18) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.opaque = false
    format.preferredRange = .standard
    let scale = max(1, format.scale)
    format.scale = scale
    let key = "\(emoji)|\(pointSize)|\(scale)" as NSString
    if let cached = cache.object(forKey: key) { return cached }
    let font = UIFont.systemFont(ofSize: pointSize)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: emoji, attributes: [.font: font]) as CFAttributedString)
    var ink = CTLineGetImageBounds(line, nil)
    if ink.isNull || ink.isEmpty || !ink.width.isFinite || !ink.height.isFinite {
      var ascent: CGFloat = 0
      var descent: CGFloat = 0
      let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
      ink = CGRect(x: 0, y: -descent, width: max(1, width), height: max(1, ascent + descent))
    }
    // Round outwards and retain a transparent physical pixel on all four
    // sides. Never cut a color glyph to the destination rectangle.
    let left = floor(ink.minX * scale) / scale
    let bottom = floor(ink.minY * scale) / scale
    let right = ceil(ink.maxX * scale) / scale
    let top = ceil(ink.maxY * scale) / scale
    let padding = 1 / scale
    let size = CGSize(width: right - left + padding * 2, height: top - bottom + padding * 2)
    let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
      context.cgContext.translateBy(x: padding - left, y: padding + top)
      context.cgContext.scaleBy(x: 1, y: -1)
      context.cgContext.textMatrix = .identity
      context.cgContext.textPosition = .zero
      CTLineDraw(line, context.cgContext)
    }.withRenderingMode(.alwaysOriginal)
    cache.setObject(image, forKey: key, cost: Int(size.width * scale * size.height * scale * 4))
    return image
  }
}

/// A single extended grapheme cluster qualifies; whitespace, multiple emoji and
/// emoji mixed with text keep the ordinary text-message presentation.
public enum NEStandaloneEmojiPolicy {
  public static func isSingleEmoji(_ text: String) -> Bool {
    guard text.count == 1, let character = text.first else { return false }
    let values = Array(character.unicodeScalars)
    guard !values.isEmpty else { return false }
    func regional(_ scalar: Unicode.Scalar) -> Bool { (0x1F1E6...0x1F1FF).contains(scalar.value) }
    if values.count == 1 {
      return values[0].properties.isEmojiPresentation
        && !values[0].properties.isEmojiModifier && !regional(values[0])
    }
    if values.allSatisfy(regional) { return values.count == 2 }
    if values.last?.value == 0x20E3 {
      let first = values[0].value
      return (first == 0x23 || first == 0x2A || (0x30...0x39).contains(first))
        && (values.count == 2 || values.count == 3 && values[1].value == 0xFE0F)
    }
    let hasEmoji = values.contains { $0.properties.isEmojiPresentation }
      || values.contains { $0.value == 0xFE0F }
    guard hasEmoji, values[0].properties.isEmoji, values[0].value > 0x7F else { return false }
    return values.allSatisfy { scalar in
      scalar.properties.isEmoji || scalar.properties.isEmojiModifier
        || scalar.value == 0xFE0F || scalar.value == 0x200D
        || (0xE0020...0xE007F).contains(scalar.value)
    }
  }

  /// Keep the complete system glyph inside the design's fixed 48pt content box.
  @MainActor public static func image(for emoji: String, size: CGFloat = 48) -> UIImage {
    let glyph = NEUnicodeEmojiRenderer.image(for: emoji, pointSize: size)
    let factor = min(size / max(1, glyph.size.width), size / max(1, glyph.size.height))
    let fitted = CGSize(width: glyph.size.width * factor, height: glyph.size.height * factor)
    return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
      glyph.draw(in: CGRect(x: (size - fitted.width) / 2, y: (size - fitted.height) / 2,
                            width: fitted.width, height: fitted.height))
    }.withRenderingMode(.alwaysOriginal)
  }
}

// BEGIN GENERATED PROPOSED UNICODE REACTION READ REGISTRY
/// Read-only candidate registry. Namespace ownership and SDK/server interoperability
/// are unconfirmed. This table is not permission to enable a v1 writer or renumber IDs.
public enum NEUnicodeReactionRegistry {
  public struct Entry: Equatable {
    public let wireId: Int64
    public let codePoints: [UInt32]
    public let aliases: [[UInt32]]
    public let legacyReadIndices: [Int64]
    public var codePointKey: String { NEUnicodeReactionRegistry.key(codePoints) }
    public var emoji: String {
      String(String.UnicodeScalarView(codePoints.compactMap(Unicode.Scalar.init)))
    }
  }

  public static let status = "PROPOSED_NOT_ACTIVE"
  public static let schema = "unicode-reactions/1"
  public static let marker = "ue1"
  public static let catalogRevision = 1
  public static let unicodeDataVersion = "15.1"
  public static let sourceManifestSHA256 = "ab9c54558c70805f69bf9c9fa907987a30f100b02876d32cde495d863cb2c1c0"
  public static let entries: [Entry] = [
    Entry(wireId: 2000001, codePoints: [0x1F604], aliases: [], legacyReadIndices: [1004]),
    Entry(wireId: 2000002, codePoints: [0x2764, 0xFE0F], aliases: [[0x2764]], legacyReadIndices: [65]),
    Entry(wireId: 2000003, codePoints: [0x1F44D], aliases: [], legacyReadIndices: []),
    Entry(wireId: 2000004, codePoints: [0x1F600], aliases: [], legacyReadIndices: [1002]),
    Entry(wireId: 2000005, codePoints: [0x1F601], aliases: [], legacyReadIndices: [1006]),
    Entry(wireId: 2000006, codePoints: [0x1F602], aliases: [], legacyReadIndices: [1008]),
    Entry(wireId: 2000007, codePoints: [0x1F603], aliases: [], legacyReadIndices: [1003]),
    Entry(wireId: 2000008, codePoints: [0x1F605], aliases: [], legacyReadIndices: [31]),
    Entry(wireId: 2000009, codePoints: [0x1F606], aliases: [], legacyReadIndices: [1005]),
    Entry(wireId: 2000010, codePoints: [0x1F607], aliases: [], legacyReadIndices: [35]),
    Entry(wireId: 2000011, codePoints: [0x1F608], aliases: [], legacyReadIndices: [51]),
    Entry(wireId: 2000012, codePoints: [0x1F609], aliases: [], legacyReadIndices: [1011]),
    Entry(wireId: 2000013, codePoints: [0x1F60A], aliases: [], legacyReadIndices: [1013]),
    Entry(wireId: 2000014, codePoints: [0x1F60B], aliases: [], legacyReadIndices: [37]),
    Entry(wireId: 2000015, codePoints: [0x1F60C], aliases: [], legacyReadIndices: [1049]),
    Entry(wireId: 2000016, codePoints: [0x1F60D], aliases: [], legacyReadIndices: []),
    Entry(wireId: 2000017, codePoints: [0x1F60E], aliases: [], legacyReadIndices: []),
    Entry(wireId: 2000018, codePoints: [0x1F60F], aliases: [], legacyReadIndices: [43]),
    Entry(wireId: 2000019, codePoints: [0x1F610], aliases: [], legacyReadIndices: [1046]),
    Entry(wireId: 2000020, codePoints: [0x1F611], aliases: [], legacyReadIndices: [1053]),
    Entry(wireId: 2000021, codePoints: [0x1F612], aliases: [], legacyReadIndices: [1039]),
    Entry(wireId: 2000022, codePoints: [0x1F613], aliases: [], legacyReadIndices: [1001]),
    Entry(wireId: 2000023, codePoints: [0x1F614], aliases: [], legacyReadIndices: [1047]),
    Entry(wireId: 2000024, codePoints: [0x1F615], aliases: [], legacyReadIndices: [1031]),
    Entry(wireId: 2000025, codePoints: [0x1F616], aliases: [], legacyReadIndices: [1030]),
    Entry(wireId: 2000026, codePoints: [0x1F617], aliases: [], legacyReadIndices: [1015]),
    Entry(wireId: 2000027, codePoints: [0x1F618], aliases: [], legacyReadIndices: []),
    Entry(wireId: 2000028, codePoints: [0x1F619], aliases: [], legacyReadIndices: [1016]),
    Entry(wireId: 2000029, codePoints: [0x1F61A], aliases: [], legacyReadIndices: [1017]),
    Entry(wireId: 2000030, codePoints: [0x1F61B], aliases: [], legacyReadIndices: [1019]),
    Entry(wireId: 2000031, codePoints: [0x1F61C], aliases: [], legacyReadIndices: [38]),
    Entry(wireId: 2000032, codePoints: [0x1F61D], aliases: [], legacyReadIndices: [1052]),
    Entry(wireId: 2000033, codePoints: [0x1F61E], aliases: [], legacyReadIndices: [1064]),
    Entry(wireId: 2000034, codePoints: [0x1F61F], aliases: [], legacyReadIndices: [1041]),
    Entry(wireId: 2000035, codePoints: [0x1F620], aliases: [], legacyReadIndices: [1060]),
    Entry(wireId: 2000036, codePoints: [0x1F621], aliases: [], legacyReadIndices: [33]),
    Entry(wireId: 2000037, codePoints: [0x1F622], aliases: [], legacyReadIndices: [44]),
    Entry(wireId: 2000038, codePoints: [0x1F623], aliases: [], legacyReadIndices: [1048]),
    Entry(wireId: 2000039, codePoints: [0x1F624], aliases: [], legacyReadIndices: [45]),
    Entry(wireId: 2000040, codePoints: [0x1F626], aliases: [], legacyReadIndices: [1055]),
    Entry(wireId: 2000041, codePoints: [0x1F627], aliases: [], legacyReadIndices: [1061]),
    Entry(wireId: 2000042, codePoints: [0x1F628], aliases: [], legacyReadIndices: [1054]),
    Entry(wireId: 2000043, codePoints: [0x1F629], aliases: [], legacyReadIndices: [1040]),
    Entry(wireId: 2000044, codePoints: [0x1F62A], aliases: [], legacyReadIndices: [1034]),
    Entry(wireId: 2000045, codePoints: [0x1F62B], aliases: [], legacyReadIndices: [1038]),
    Entry(wireId: 2000046, codePoints: [0x1F62C], aliases: [], legacyReadIndices: [49]),
    Entry(wireId: 2000047, codePoints: [0x1F62E], aliases: [], legacyReadIndices: [1024]),
    Entry(wireId: 2000048, codePoints: [0x1F62E, 0x200D, 0x1F4A8], aliases: [], legacyReadIndices: [1044]),
    Entry(wireId: 2000049, codePoints: [0x1F62F], aliases: [], legacyReadIndices: [1058]),
    Entry(wireId: 2000050, codePoints: [0x1F630], aliases: [], legacyReadIndices: [1063]),
    Entry(wireId: 2000051, codePoints: [0x1F631], aliases: [], legacyReadIndices: [40]),
    Entry(wireId: 2000052, codePoints: [0x1F632], aliases: [], legacyReadIndices: [1062]),
    Entry(wireId: 2000053, codePoints: [0x1F633], aliases: [], legacyReadIndices: [47]),
    Entry(wireId: 2000054, codePoints: [0x1F634], aliases: [], legacyReadIndices: [41]),
    Entry(wireId: 2000055, codePoints: [0x1F635], aliases: [], legacyReadIndices: [1066]),
    Entry(wireId: 2000056, codePoints: [0x1F635, 0x200D, 0x1F4AB], aliases: [], legacyReadIndices: [1022]),
    Entry(wireId: 2000057, codePoints: [0x1F636], aliases: [], legacyReadIndices: [1018]),
    Entry(wireId: 2000058, codePoints: [0x1F636, 0x200D, 0x1F32B, 0xFE0F], aliases: [[0x1F636, 0x200D, 0x1F32B]], legacyReadIndices: [1045]),
    Entry(wireId: 2000059, codePoints: [0x1F637], aliases: [], legacyReadIndices: [1026]),
    Entry(wireId: 2000060, codePoints: [0x1F641], aliases: [], legacyReadIndices: [1035]),
    Entry(wireId: 2000061, codePoints: [0x1F642], aliases: [], legacyReadIndices: [1009]),
    Entry(wireId: 2000062, codePoints: [0x1F643], aliases: [], legacyReadIndices: [1010]),
    Entry(wireId: 2000063, codePoints: [0x1F644], aliases: [], legacyReadIndices: [39]),
    Entry(wireId: 2000064, codePoints: [0x1F910], aliases: [], legacyReadIndices: [1037]),
    Entry(wireId: 2000065, codePoints: [0x1F911], aliases: [], legacyReadIndices: [1059]),
    Entry(wireId: 2000066, codePoints: [0x1F912], aliases: [], legacyReadIndices: [1020]),
    Entry(wireId: 2000067, codePoints: [0x1F913], aliases: [], legacyReadIndices: [50]),
    Entry(wireId: 2000068, codePoints: [0x1F914], aliases: [], legacyReadIndices: []),
    Entry(wireId: 2000069, codePoints: [0x1F915], aliases: [], legacyReadIndices: [1027]),
    Entry(wireId: 2000070, codePoints: [0x1F917], aliases: [], legacyReadIndices: [42]),
    Entry(wireId: 2000071, codePoints: [0x1F920], aliases: [], legacyReadIndices: [1032]),
    Entry(wireId: 2000072, codePoints: [0x1F923], aliases: [], legacyReadIndices: [1007]),
    Entry(wireId: 2000073, codePoints: [0x1F924], aliases: [], legacyReadIndices: [1067]),
    Entry(wireId: 2000074, codePoints: [0x1F927], aliases: [], legacyReadIndices: [1050]),
    Entry(wireId: 2000075, codePoints: [0x1F928], aliases: [], legacyReadIndices: [1023]),
    Entry(wireId: 2000076, codePoints: [0x1F929], aliases: [], legacyReadIndices: [36]),
    Entry(wireId: 2000077, codePoints: [0x1F92A], aliases: [], legacyReadIndices: [1036]),
    Entry(wireId: 2000078, codePoints: [0x1F92B], aliases: [], legacyReadIndices: [1033]),
    Entry(wireId: 2000079, codePoints: [0x1F92C], aliases: [], legacyReadIndices: [1021]),
    Entry(wireId: 2000080, codePoints: [0x1F92D], aliases: [], legacyReadIndices: [1028]),
    Entry(wireId: 2000081, codePoints: [0x1F92E], aliases: [], legacyReadIndices: [1029]),
    Entry(wireId: 2000082, codePoints: [0x1F970], aliases: [], legacyReadIndices: [34]),
    Entry(wireId: 2000083, codePoints: [0x1F971], aliases: [], legacyReadIndices: [1042]),
    Entry(wireId: 2000084, codePoints: [0x1F972], aliases: [], legacyReadIndices: [1014]),
    Entry(wireId: 2000085, codePoints: [0x1F973], aliases: [], legacyReadIndices: [48]),
    Entry(wireId: 2000086, codePoints: [0x1F974], aliases: [], legacyReadIndices: [1043]),
    Entry(wireId: 2000087, codePoints: [0x1F975], aliases: [], legacyReadIndices: [1057]),
    Entry(wireId: 2000088, codePoints: [0x1F978], aliases: [], legacyReadIndices: [1065]),
    Entry(wireId: 2000089, codePoints: [0x1F97A], aliases: [], legacyReadIndices: [1051]),
    Entry(wireId: 2000090, codePoints: [0x1F9D0], aliases: [], legacyReadIndices: [1025]),
    Entry(wireId: 2000091, codePoints: [0x2639, 0xFE0F], aliases: [[0x2639]], legacyReadIndices: [1056]),
    Entry(wireId: 2000092, codePoints: [0x263A, 0xFE0F], aliases: [[0x263A]], legacyReadIndices: [1012]),
  ]

  public static func key(_ codePoints: [UInt32]) -> String {
    codePoints.map { String(format: "%04X", $0) }.joined(separator: "-")
  }

  public static func entry(wireId: Int64) -> Entry? {
    entries.first { $0.wireId == wireId }
  }

  /// Accept only the full registered scalar sequence or an explicit manifest alias.
  /// Message bodies are never normalized by this read-only reaction lookup.
  public static func entry(unicode: String) -> Entry? {
    let points = unicode.unicodeScalars.map(\.value)
    return entries.first { $0.codePoints == points || $0.aliases.contains(points) }
  }
}
// END GENERATED PROPOSED UNICODE REACTION READ REGISTRY

/// A legacy profile is a deployment assertion supplied by an integrator, never
/// inferred from a user, client version, asset or current catalog position.
public enum NEUnicodeReactionLegacyProfile: String, Hashable {
  case overseasCatalog20261211 = "overseas-catalog-2026-12-11"
}

/// Original SDK fields, retained even when a reader cannot assign Unicode.
/// Invalid numeric indices are reported as rejected observations, never rounded.
public struct NEReactionRawContribution: Equatable {
  public let operatorId: String
  public let index: Double
  public let serverExtension: String
  public let createTime: Double

  public init(operatorId: String, index: Double, serverExtension: String, createTime: Double) {
    self.operatorId = operatorId
    self.index = index
    self.serverExtension = serverExtension
    self.createTime = createTime
  }
}

/// SDK uniqueness is operator + numeric index within one message ledger.
/// A marker is retained as data; it is not assumed to add another SDK key.
public struct NEReactionRawKey: Hashable {
  public let operatorId: String
  public let index: Int64
}

public enum NEUnicodeReactionIdentity: Hashable {
  case unicode(codePointKey: String)
  case unknown(index: Int64)

  public var id: String {
    switch self {
    case .unicode(let key): return "unicode|" + key
    case .unknown(let index): return "unknown|\(index)"
    }
  }
}

/// Every observation for one raw key stays available to the caller. Conflicting
/// markers cannot be resolved using an unverified SDK timestamp ordering rule.
public struct NEReactionLedgerEntry: Equatable {
  public let key: NEReactionRawKey
  public let identity: NEUnicodeReactionIdentity
  public let observations: [NEReactionRawContribution]
  public let hasConflict: Bool
}

public struct NEUnicodeReactionGroup: Identifiable, Equatable {
  public let identity: NEUnicodeReactionIdentity
  public let emoji: String?
  public let contributions: [NEReactionLedgerEntry]
  public var id: String { identity.id }
  public var operatorIds: [String] { Array(Set(contributions.map { $0.key.operatorId })).sorted() }
  public var count: Int { operatorIds.count }
  public var rawKeys: [NEReactionRawKey] { contributions.map(\.key) }
  public func isSelected(by operatorId: String) -> Bool { contributions.contains { $0.key.operatorId == operatorId } }
}

/// Read result for a single message snapshot. It deliberately does not assert
/// that the SDK snapshot is complete/current or authorize any add/remove call.
public struct NEUnicodeReactionReadResult: Equatable {
  public let ledger: [NEReactionLedgerEntry]
  public let groups: [NEUnicodeReactionGroup]
  public let rejected: [NEReactionRawContribution]
}

/// Pure reader only. Existing product catalog and legacy writer are unchanged.
public enum NEUnicodeReactionReader {
  public static let maximumSafeInteger: Double = 9_007_199_254_740_991

  public static func rawKey(for raw: NEReactionRawContribution) -> NEReactionRawKey? {
    guard !raw.operatorId.isEmpty, raw.index.isFinite,
          abs(raw.index) <= maximumSafeInteger, raw.index.rounded(.towardZero) == raw.index,
          let index = Int64(exactly: raw.index) else { return nil }
    return NEReactionRawKey(operatorId: raw.operatorId, index: index)
  }

  public static func project(_ raw: [NEReactionRawContribution],
                             legacyProfiles: Set<NEUnicodeReactionLegacyProfile> = []) -> NEUnicodeReactionReadResult {
    var observations: [NEReactionRawKey: [NEReactionRawContribution]] = [:]
    var rejected: [NEReactionRawContribution] = []
    for contribution in raw {
      guard let key = rawKey(for: contribution) else { rejected.append(contribution); continue }
      // Keep all observations, including exact replays, for provenance diagnostics.
      observations[key, default: []].append(contribution)
    }
    let ledger = observations.map { key, values -> NEReactionLedgerEntry in
      let identities = Set(values.map { identity(index: key.index, marker: $0.serverExtension, legacyProfiles: legacyProfiles) })
      let conflict = Set(values.map(\.serverExtension)).count > 1 || identities.count > 1
      let resolved = conflict ? NEUnicodeReactionIdentity.unknown(index: key.index)
        : (identities.first ?? .unknown(index: key.index))
      return NEReactionLedgerEntry(key: key, identity: resolved, observations: values, hasConflict: conflict)
    }.sorted {
      if $0.key.index != $1.key.index { return $0.key.index < $1.key.index }
      return $0.key.operatorId < $1.key.operatorId
    }
    let grouped = Dictionary(grouping: ledger, by: \.identity)
    let groups = grouped.map { identity, contributions -> NEUnicodeReactionGroup in
      let emoji: String?
      switch identity {
      case .unicode(let key): emoji = NEUnicodeReactionRegistry.entries.first { $0.codePointKey == key }?.emoji
      case .unknown: emoji = nil
      }
      return NEUnicodeReactionGroup(identity: identity, emoji: emoji, contributions: contributions)
    }.sorted { $0.id < $1.id }
    return NEUnicodeReactionReadResult(ledger: ledger, groups: groups, rejected: rejected)
  }

  private static func identity(index: Int64, marker: String,
                               legacyProfiles: Set<NEUnicodeReactionLegacyProfile>) -> NEUnicodeReactionIdentity {
    if marker == NEUnicodeReactionRegistry.marker {
      guard index > 0, index <= Int64(Int32.max), let entry = NEUnicodeReactionRegistry.entry(wireId: index) else { return .unknown(index: index) }
      return .unicode(codePointKey: entry.codePointKey)
    }
    // Unknown markers never fall through to legacy. Ambiguous historical 1...30
    // remain unknown even when the integrator explicitly selects a profile.
    guard index > 30, marker.isEmpty || marker == NEEmojiCatalog.extensionProtocolIdentifier,
          legacyProfiles.contains(.overseasCatalog20261211),
          let entry = NEUnicodeReactionRegistry.entries.first(where: { $0.legacyReadIndices.contains(index) }) else { return .unknown(index: index) }
    return .unicode(codePointKey: entry.codePointKey)
  }
}

public extension NEReactionRawContribution {
  init(quickComment: V2NIMMessageQuickComment) {
    self.init(operatorId: quickComment.operatorId ?? "", index: quickComment.index,
              serverExtension: quickComment.serverExtension ?? "", createTime: quickComment.createTime)
  }
}
