import SwiftUI
import UIKit

/// Shared icon entry point:

/// - Use exported PDF assets for icons present in the design, tinted as templates by the active skin;

/// - use SF Symbols for actions without a design asset;

/// - mirror icons marked `mirrored` in RTL layouts.
public struct NEIconView: View {
  public let icon: NESkinToken.NEIcon
  public var size: CGFloat
  public var color: Color?

  @Environment(\.neSkin) private var skin
  @Environment(\.layoutDirection) private var layoutDirection

  public init(_ icon: NESkinToken.NEIcon, size: CGFloat = 24, color: Color? = nil) {
    self.icon = icon
    self.size = size
    self.color = color
  }

  public var body: some View {
    content
      .frame(width: size, height: size)
      .foregroundColor(color ?? skin.colors.textPrimary)
      .scaleEffect(x: mirrorFactor, y: 1)
      .accessibilityHidden(true)
  }

  @ViewBuilder
  private var content: some View {
    if let assetName = icon.assetName {
      Image(assetName, bundle: NEResourceBundle.bundle(for: NEAssetsBundleToken.self, name: "NEChatCoreKitOS"))
        .renderingMode(.template)
        .resizable()
        .interpolation(.high)
        .scaledToFit()
    } else if let systemName = icon.systemName {
      Image(systemName: systemName)
        .resizable()
        .scaledToFit()
    } else {
      Color.clear
    }
  }

  private var mirrorFactor: CGFloat {
    layoutDirection == .rightToLeft && icon.mirrored ? -1 : 1
  }
}

private final class NEAssetsBundleToken {}

/// One attachment classification shared by UIKit cells and SwiftUI lists.
/// The filename's final suffix wins; SDK metadata only fills a missing suffix.
public enum NEFileIconKind: String, CaseIterable {
  case pdf, word, spreadsheet, presentation, text, other

  public init(fileName: String, fileExtension: String = "") {
    let name = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
    let suffix = (name as NSString).pathExtension
    let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))
    let normalized = (suffix.isEmpty ? fileExtension : suffix).trimmingCharacters(in: trim).lowercased()
    switch normalized {
    case "pdf": self = .pdf
    case "doc", "docx", "docm", "dot", "dotx", "dotm": self = .word
    case "xls", "xlsx", "xlsm", "xlsb", "xlt", "xltx", "xltm", "csv", "tsv": self = .spreadsheet
    case "ppt", "pptx", "pptm", "pot", "potx", "potm", "pps", "ppsx", "ppsm": self = .presentation
    case "txt", "text", "rtf", "md", "markdown", "log": self = .text
    default: self = .other
    }
  }

  public var assetName: String {
    switch self {
    case .pdf: return "file_pdf"
    case .word: return "file_word"
    case .spreadsheet: return "file_excel"
    case .presentation: return "file_powerpoint"
    case .text: return "file_text"
    case .other: return "file_unknown"
    }
  }

  /// File artwork retains its exported colors in every theme and direction.
  public var image: UIImage? {
    UIImage(named: assetName, in: NEAssets.bundle, compatibleWith: nil)?.withRenderingMode(.alwaysOriginal)
  }
}

public struct NEFileIcon: View {
  public let kind: NEFileIconKind
  public let size: CGFloat

  public init(fileName: String, fileExtension: String = "", size: CGFloat = 40) {
    kind = NEFileIconKind(fileName: fileName, fileExtension: fileExtension)
    self.size = size
  }

  public var body: some View {
    Image(kind.assetName, bundle: NEAssets.bundle)
      .renderingMode(.original)
      .resizable()
      .scaledToFit()
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

public enum NEAssets {
  public static var bundle: Bundle {
    NEResourceBundle.bundle(for: NEAssetsBundleToken.self, name: "NEChatCoreKitOS")
  }

  /// UIKit uses the same icon tokens as SwiftUI, in an explicitly sized slot.
  /// Missing exported assets stay missing rather than silently changing glyphs.
  public static func templateImage(for icon: NESkinToken.NEIcon, size: CGFloat,
                                   displayScale: CGFloat, isRightToLeft: Bool = false) -> UIImage? {
    guard size.isFinite, size > 0, displayScale.isFinite, displayScale > 0 else { return nil }
    let source: UIImage?
    if let asset = icon.assetName {
      source = UIImage(named: asset, in: bundle, compatibleWith: nil)
    } else if let symbol = icon.systemName {
      source = UIImage(systemName: symbol)
    } else {
      return nil
    }
    guard let source, source.size.width > 0, source.size.height > 0 else { return nil }
    let fit = min(size / source.size.width, size / source.size.height)
    // Design exports include their transparent slot. Keep the existing native
    // point size for system-only fallbacks, centered in the same output slot.
    let factor = icon.assetName == nil ? min(1, fit) : fit
    let width = source.size.width * factor
    let height = source.size.height * factor
    let frame = CGRect(x: (size - width) / 2, y: (size - height) / 2, width: width, height: height)
    let format = UIGraphicsImageRendererFormat()
    format.scale = displayScale
    format.opaque = false
    return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
      if isRightToLeft && icon.mirrored {
        context.cgContext.translateBy(x: size, y: 0)
        context.cgContext.scaleBy(x: -1, y: 1)
      }
      source.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: frame)
    }.withRenderingMode(.alwaysTemplate)
  }
}

/// Tab bar icon: use system template tinting by default and compose the unread dot within the final skin-tinted icon size.
public struct NETabIcon: View {
  public let asset: String
  public var size: CGFloat
  public var showsUnreadDot: Bool
  public var color: Color?
  @Environment(\.neSkin) private var skin
  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.displayScale) private var displayScale

  public init(asset: String, size: CGFloat = 24, showsUnreadDot: Bool = false, color: Color? = nil) {
    self.asset = asset
    self.size = size
    self.showsUnreadDot = showsUnreadDot
    self.color = color
  }

  public var body: some View {
    Group {
      if let image = renderedImage {
        // TabView extracts an Image, not arbitrary overlay content. Draw the
        // selected/unselected icon color into the final image so the system tab
        // bar cannot tint both states with one color.
        Image(uiImage: image).renderingMode(.original)
      } else if showsUnreadDot, let image = unreadImage {
        Image(uiImage: image).renderingMode(.original)
      } else {
        Image(asset, bundle: NEAssets.bundle)
          .renderingMode(.template)
          .resizable()
          .interpolation(.high)
          .scaledToFit()
      }
    }
    .frame(width: size, height: size)
  }

  /// Generates an untouched-color icon for containers that must not re-tint it.
  public static func renderedImage(asset: String, size: CGFloat, showsUnreadDot: Bool,
                                   color: UIColor, unreadColor: UIColor, unreadDotSize: CGFloat,
                                   displayScale: CGFloat, isRightToLeft: Bool) -> UIImage? {
    guard let source = UIImage(named: asset, in: NEAssets.bundle, compatibleWith: nil) else { return nil }
    let tinted = source.withTintColor(color, renderingMode: .alwaysOriginal)
    guard showsUnreadDot else { return tinted }
    let format = UIGraphicsImageRendererFormat()
    format.scale = displayScale
    let bounds = CGRect(x: 0, y: 0, width: size, height: size)
    return UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
      tinted.draw(in: bounds)
      unreadColor.setFill()
      let x: CGFloat = isRightToLeft ? 0 : size - unreadDotSize
      UIBezierPath(ovalIn: CGRect(x: x, y: 0, width: unreadDotSize, height: unreadDotSize)).fill()
    }.withRenderingMode(.alwaysOriginal)
  }

  private var renderedImage: UIImage? {
    guard let color else { return nil }
    return Self.renderedImage(asset: asset, size: size, showsUnreadDot: showsUnreadDot,
                              color: UIColor(color), unreadColor: UIColor(skin.colors.unread),
                              unreadDotSize: skin.unreadDotSize, displayScale: displayScale,
                              isRightToLeft: layoutDirection == .rightToLeft)
  }

  private var unreadImage: UIImage? {
    Self.renderedImage(asset: asset, size: size, showsUnreadDot: true,
                       color: UIColor(skin.colors.textPrimary), unreadColor: UIColor(skin.colors.unread),
                       unreadDotSize: skin.unreadDotSize, displayScale: displayScale,
                       isRightToLeft: layoutDirection == .rightToLeft)
  }
}
