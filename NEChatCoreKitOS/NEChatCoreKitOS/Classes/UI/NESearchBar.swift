import SwiftUI

/// Search field with 40pt height, 20pt corners, and built-in clear action.
public struct NESearchBar: View {
  @Binding private var text: String
  private let placeholder: String
  private let onSubmit: ((String) -> Void)?
  private let autoFocus: Bool
  private let background: Color?
  private let onActivate: (() -> Void)?

  @Environment(\.neSkin) private var skin
  @Environment(\.layoutDirection) private var direction
  @FocusState private var focused: Bool

  public init(
    text: Binding<String>,
    placeholder: String,
    autoFocus: Bool = false,
    background: Color? = nil,
    onActivate: (() -> Void)? = nil,
    onSubmit: ((String) -> Void)? = nil
  ) {
    _text = text
    self.placeholder = placeholder
    self.autoFocus = autoFocus
    self.background = background
    self.onSubmit = onSubmit
    self.onActivate = onActivate
  }

  public var body: some View {
    Group {
      if let onActivate {
        Button(action: onActivate) { content }
          .buttonStyle(.plain)
          .accessibilityLabel(placeholder)
      } else { content }
    }
    .environment(\.layoutDirection, direction)
    .onAppear {
      guard autoFocus, onActivate == nil else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focused = true }
    }
  }

  private var content: some View {
    HStack(spacing: 12) {
      NEIconView(skin.icons.search, size: 24, color: skin.colors.textPlaceholder)
        .font(.system(size: 15, weight: .medium))
        .foregroundColor(skin.colors.textSecondary)

      if onActivate != nil {
        Text(placeholder).font(.system(size: 13)).foregroundColor(skin.colors.textPlaceholder)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
      TextField(placeholder, text: $text)
        .font(.system(size: 13))
        .foregroundColor(skin.colors.textPrimary)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.search)
        .focused($focused)
        .onSubmit { onSubmit?(text) }
      }

      if onActivate == nil && !text.isEmpty {
        NEClearTextButton(text: $text).frame(width: 24, height: 24)
      }
    }
    .padding(.horizontal, 15)
    .frame(height: 40)
    .background(Capsule().fill(background ?? skin.colors.inputBackground))
    .contentShape(Capsule())
  }
}


/// A search request changes progress, not the geometry or identity of its results.
/// Keep the input outside this container so cancel, editing and clearing stay usable.
public struct NESearchResultsContainer<Content: View>: View {
  private let isLoading: Bool
  private let content: Content

  public init(isLoading: Bool, @ViewBuilder content: () -> Content) {
    self.isLoading = isLoading
    self.content = content()
  }

  public var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .disabled(isLoading)
      .overlay {
        if isLoading {
          ProgressView()
            .progressViewStyle(.circular)
            .accessibilityIdentifier("search.loading")
            .allowsHitTesting(false)
        }
      }
  }
}
