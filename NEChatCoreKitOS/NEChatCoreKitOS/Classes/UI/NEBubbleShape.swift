import SwiftUI

/// iOS 15 lacks UnevenRoundedRectangle, so this shape lets each bubble corner be specified independently.
public struct NEBubbleShape: Shape {
  public var topLeading: CGFloat
  public var topTrailing: CGFloat
  public var bottomLeading: CGFloat
  public var bottomTrailing: CGFloat

  public init(
    topLeading: CGFloat,
    topTrailing: CGFloat,
    bottomLeading: CGFloat,
    bottomTrailing: CGFloat
  ) {
    self.topLeading = topLeading
    self.topTrailing = topTrailing
    self.bottomLeading = bottomLeading
    self.bottomTrailing = bottomTrailing
  }

  public func path(in rect: CGRect) -> Path {
    var path = Path()
    let tl = min(topLeading, min(rect.width, rect.height) / 2)
    let tt = min(topTrailing, min(rect.width, rect.height) / 2)
    let bl = min(bottomLeading, min(rect.width, rect.height) / 2)
    let bt = min(bottomTrailing, min(rect.width, rect.height) / 2)

    path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX - tt, y: rect.minY))
    path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + tt), control: CGPoint(x: rect.maxX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bt))
    path.addQuadCurve(to: CGPoint(x: rect.maxX - bt, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
    path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - bl), control: CGPoint(x: rect.minX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
    path.addQuadCurve(to: CGPoint(x: rect.minX + tl, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
    path.closeSubpath()
    return path
  }
}
