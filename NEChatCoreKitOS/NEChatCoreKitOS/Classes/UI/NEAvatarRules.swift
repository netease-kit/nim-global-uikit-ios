import UIKit

/// Provides the stable avatar text and color contract used by the app.
public enum NEAvatarRules {
  public static func text(name: String, accountId: String) -> String {
    let source = name.isEmpty ? accountId : name
    return String(source.suffix(2))
  }

  public static func backgroundColor(accountId: String) -> UIColor {
    let colors: [UInt32] = [0x60CFA7, 0x53C3F3, 0x537FF4, 0x854FE2, 0xBE65D9, 0xE9749D, 0xF9B751]
    let index = Int(accountId.last?.asciiValue ?? 0) % colors.count
    let hex = colors[index]
    return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                   green: CGFloat((hex >> 8) & 0xFF) / 255,
                   blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
  }

  @MainActor
  public static func image(name: String, accountId: String, size: CGFloat = 28) -> UIImage {
    let rect = CGRect(origin: .zero, size: CGSize(width: size, height: size))
    return UIGraphicsImageRenderer(size: rect.size).image { _ in
      backgroundColor(accountId: accountId).setFill()
      UIBezierPath(ovalIn: rect).fill()
      let title = text(name: name, accountId: accountId) as NSString
      let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.white]
      let bounds = title.size(withAttributes: attributes)
      title.draw(at: CGPoint(x: (size - bounds.width) / 2, y: (size - bounds.height) / 2), withAttributes: attributes)
    }
  }
}
