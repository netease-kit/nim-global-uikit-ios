import SwiftUI
import NEChatCoreKitOS
struct RegisterView: View {
  enum Mode {
    case register
    case resetPassword
  }

  let mode: Mode

  @Environment(\.dismiss) private var dismiss
  @Environment(\.neSkin) private var skin

  @State private var email = ""
  @State private var code = ""
  @State private var password = ""
  @State private var confirmPassword = ""
  @State private var isLoading = false
  @State private var isSendingCode = false
  @State private var countdown = 0
  @State private var errorMessage: String?
  @State private var showsSuccess = false

  private var title: String {
    mode == .register ? NEL10n.text("login_create_account") : NEL10n.text("login_reset_password")
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: skin.spacing.l) {
        field(NEL10n.text("login_email")) {
          TextField("you@example.com", text: $email)
            .textInputAutocapitalization(.never)
            .keyboardType(.emailAddress)
            .autocorrectionDisabled()
            .accessibilityIdentifier("register.email")
            .neClearable(text: $email)
        }

        field(NEL10n.text("login_verification_code")) {
          HStack {
            TextField(NEL10n.text("login_six_code"), text: $code)
              .keyboardType(.numberPad)
              .accessibilityIdentifier("register.code")
              .neClearable(text: $code)
            Button(countdown > 0 ? NEL10n.format("login_countdown", countdown) : NEL10n.text("login_send_code")) {
              sendCode()
            }
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.accent)
            .disabled(countdown > 0 || isSendingCode || email.isEmpty)
          }
        }

        field(NEL10n.text("login_password")) {
          SecureField(NEL10n.text("login_password"), text: $password)
            .textInputAutocapitalization(.never)
            .accessibilityIdentifier("register.password")
            .neClearable(text: $password)
        }

        field(NEL10n.text("login_confirm_password")) {
          SecureField(NEL10n.text("login_confirm_password"), text: $confirmPassword)
            .textInputAutocapitalization(.never)
            .accessibilityIdentifier("register.confirmPassword")
            .neClearable(text: $confirmPassword)
        }

        if let errorMessage {
          Text(errorMessage)
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.dangerInk)
        }

        Button {
          submit()
        } label: {
          HStack {
            if isLoading { ProgressView().tint(skin.colors.onAccent) }
            Text(isLoading ? NEL10n.text("login_submitting") : (mode == .register ? NEL10n.text("login_create_account") : NEL10n.text("login_reset_password")))
              .font(Font(ne: skin.fonts.headline))
          }
          .foregroundColor(skin.colors.onAccent)
          .frame(maxWidth: .infinity)
          .frame(height: 48)
          .background(RoundedRectangle(cornerRadius: 13).fill(skin.colors.accent))
        }
        .buttonStyle(.plain)
        .disabled(isLoading || !canSubmit)
        .opacity(canSubmit ? 1 : skin.colors.disabledOpacity)
      }
      .padding(skin.spacing.xl)
    }
    .background(skin.colors.canvas)
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .alert(NEL10n.text("login_done"), isPresented: $showsSuccess) {
      Button(NEL10n.text("common_ok")) { dismiss() }
    } message: {
      Text(mode == .register ? NEL10n.text("login_account_created") : NEL10n.text("login_password_reset"))
    }
  }

  private var canSubmit: Bool {
    !email.isEmpty && !code.isEmpty && !password.isEmpty && password == confirmPassword
  }

  @ViewBuilder
  private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: skin.spacing.xs) {
      Text(label)
        .font(Font(ne: skin.fonts.caption))
        .foregroundColor(skin.colors.textSecondary)
      content()
        .padding(skin.spacing.m)
        .background(RoundedRectangle(cornerRadius: 12).fill(skin.colors.inputBackground))
    }
  }

  private func sendCode() {
    guard !email.isEmpty else { return }
    isSendingCode = true
    Task {
      defer {
        isSendingCode = false
      }
      do {
        try await YXAuthService.shared.sendLoginEmailCode(email: email)
        countdown = 60
        while countdown > 0 {
          try await Task.sleep(nanoseconds: 1_000_000_000)
          countdown -= 1
        }
      } catch {
        errorMessage = error.localizedDescription
      }
    }
  }

  private func submit() {
    guard canSubmit else { return }
    isLoading = true
    errorMessage = nil
    Task {
      defer { isLoading = false }
      do {
        if mode == .register {
          try await YXAuthService.shared.register(email: email, code: code, password: password)
        } else {
          try await YXAuthService.shared.resetPassword(email: email, code: code, password: password)
        }
        showsSuccess = true
      } catch {
        errorMessage = error.localizedDescription
      }
    }
  }
}
