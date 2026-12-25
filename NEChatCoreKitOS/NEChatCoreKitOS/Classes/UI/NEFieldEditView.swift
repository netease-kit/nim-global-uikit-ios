import SwiftUI
import UIKit

/// Full-screen editor used by group information and other profile fields.
/// Keeping the header and input surface in one component avoids each editor
/// drifting away from the overseas design as new fields are added.
public struct NEFieldEditView: View {
  let title: String
  let placeholder: String
  @Binding var text: String
  let characterLimit: Int?
  let multiline: Bool
  let showsCharacterCount: Bool
  let onCancel: () -> Void
  let onDone: () -> Void
  let canSubmit: () -> Bool
  let message: String?
  let keyboardType: UIKeyboardType
  let autocapitalization: TextInputAutocapitalization

  @Environment(\.neSkin) private var skin

  public init(title: String, placeholder: String = "", text: Binding<String>, characterLimit: Int? = nil,
       multiline: Bool = false, showsCharacterCount: Bool = false, onCancel: @escaping () -> Void,
       canSubmit: @escaping () -> Bool = { true }, message: String? = nil,
       keyboardType: UIKeyboardType = .default,
       autocapitalization: TextInputAutocapitalization = .sentences,
       onDone: @escaping () -> Void) {
    self.title = title
    self.placeholder = placeholder
    _text = text
    self.characterLimit = characterLimit
    self.multiline = multiline
    self.showsCharacterCount = showsCharacterCount
    self.onCancel = onCancel
    self.canSubmit = canSubmit
    self.message = message
    self.keyboardType = keyboardType
    self.autocapitalization = autocapitalization
    self.onDone = onDone
  }

  public var body: some View {
    VStack(spacing: 0) {
      header
      editorSurface
      if showsCharacterCount, let characterLimit {
        Text(verbatim: "\(text.count)/\(characterLimit)")
          .font(Font(ne: skin.fonts.caption))
          .foregroundColor(skin.colors.textSecondary)
          .monospacedDigit()
          .frame(maxWidth: .infinity, alignment: .trailing)
          .padding(.horizontal, 16)
          .padding(.top, 8)
          .accessibilityIdentifier("field.edit.characterCount")
      }
      if let message, !message.isEmpty {
        Text(message)
          .font(Font(ne: skin.fonts.caption))
          .foregroundColor(skin.colors.dangerInk)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 16)
          .padding(.top, 8)
      }
      Spacer(minLength: 0)
    }
    .background(skin.colors.canvas)
    .navigationBarHidden(true)
    .tint(skin.colors.accent)
  }

  private var header: some View {
    NENavigationBar(title: title, onBack: onCancel,
                    titleFont: skin.fonts.headline, centeredTitle: true,
                    backAccessibilityIdentifier: "field.edit.cancel") {
      Button(NEL10n.text("common_done")) {
        guard canSubmit() else { return }
        onDone()
      }
      .font(.system(size: 15, weight: .medium))
      .foregroundColor(canSubmit() ? skin.colors.accent : skin.colors.textSecondary)
      .padding(.horizontal, 16)
      .frame(height: 44)
      .modifier(NEGlassSurface(in: Capsule(), isInteractive: true))
      .disabled(!canSubmit())
      .accessibilityIdentifier("field.edit.done")
    }
  }

  @ViewBuilder
  private var editorSurface: some View {
    Group {
      if multiline {
        NETextEditor(text: limitedText, font: skin.fonts.body)
          .frame(minHeight: 120, maxHeight: 220)
          .padding(.horizontal, 14)
          .padding(.vertical, 8)
          .background(RoundedRectangle(cornerRadius: 18).fill(skin.colors.inputBackground))
          .accessibilityIdentifier("field.edit.input")
      } else {
        TextField(placeholder, text: $text)
          .font(Font(ne: skin.fonts.body))
          .foregroundColor(skin.colors.textPrimary)
          .textInputAutocapitalization(autocapitalization)
          .autocorrectionDisabled()
          .keyboardType(keyboardType)
          // Publish the raw edit before normalizing it so SwiftUI also updates
          // the focused UITextField's displayed value after an over-limit paste.
          .onChange(of: text) { value in
            if let characterLimit, value.count > characterLimit {
              text = String(value.prefix(characterLimit))
            }
          }
          .accessibilityIdentifier("field.edit.input")
          .neClearable(text: limitedText)
        .frame(height: 52)
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 18).fill(skin.colors.inputBackground))
      }
    }
    .padding(.horizontal, 16)
  }

  private var limitedText: Binding<String> {
    Binding(
      get: { text },
      set: { value in
        if let characterLimit, value.count > characterLimit {
          text = String(value.prefix(characterLimit))
        } else {
          text = value
        }
      }
    )
  }
}
