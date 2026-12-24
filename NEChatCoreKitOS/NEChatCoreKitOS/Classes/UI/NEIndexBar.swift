import SwiftUI

/// Contact index bar: 16pt wide with 16pt rows; the parent places it on the left in RTL.
public struct NEIndexBar: View {
  /// The physical lane reserved by list containers on either side of RTL.
  public static let laneWidth: CGFloat = 16
  private let letters: [String]
  @Binding private var current: String?
  private let onSelect: (String) -> Void

  @Environment(\.neSkin) private var skin

  public init(letters: [String], current: Binding<String?>, onSelect: @escaping (String) -> Void) {
    self.letters = letters
    _current = current
    self.onSelect = onSelect
  }

  public var body: some View {
    GeometryReader { geometry in
      VStack(spacing: 0) {
        ForEach(letters, id: \.self) { letter in
          Text(letter)
            .font(.system(size: 12))
            .foregroundColor(letter == current ? skin.colors.accent : skin.colors.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 16)
        }
      }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            update(at: value.location, height: geometry.size.height)
          }
      )
    }
    .frame(width: Self.laneWidth, height: CGFloat(letters.count) * 16)
  }

  private func update(at location: CGPoint, height: CGFloat) {
    guard !letters.isEmpty, height > 0 else { return }
    let itemHeight = height / CGFloat(letters.count)
    let index = min(max(Int(location.y / itemHeight), 0), letters.count - 1)
    let letter = letters[index]
    guard letter != current else { return }
    current = letter
    onSelect(letter)
  }
}
