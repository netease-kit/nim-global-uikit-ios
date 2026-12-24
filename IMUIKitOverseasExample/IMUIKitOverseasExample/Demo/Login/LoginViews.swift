import SwiftUI
import NEChatCoreKitOS
struct LoginFlowView: View {
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin

  var body: some View {
    NavigationView {
      WelcomeView()
        .neIconOnlyNavigationBack()
    }
    .navigationViewStyle(.stack)
  }
}

struct WelcomeView: View {
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(spacing: skin.spacing.l) {
      Spacer()

      ZStack {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
          .fill(skin.colors.accent)
          .frame(width: 96, height: 96)
        Text("N")
          .font(.system(size: 48, weight: .bold))
          .foregroundColor(skin.colors.onAccent)
      }

      Text("CommsEase")
        .font(Font(ne: skin.fonts.largeTitle))
        .foregroundColor(skin.colors.textPrimary)

      Text(NEL10n.text("login_tagline"))
        .font(Font(ne: skin.fonts.body))
        .foregroundColor(skin.colors.textSecondary)

      Spacer()

      VStack(spacing: skin.spacing.m) {
        NavigationLink {
          AccountLoginView()
        } label: {
          Text(NEL10n.text("login_account_signin"))
            .font(Font(ne: skin.fonts.headline))
            .foregroundColor(skin.colors.accent)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(
              RoundedRectangle(cornerRadius: 13)
                .stroke(skin.colors.separator, lineWidth: skin.size.hairline)
            )
        }
        .buttonStyle(.plain)

        Text(NEL10n.text("login_terms"))
          .font(Font(ne: skin.fonts.tiny))
          .foregroundColor(skin.colors.textSecondary)
          .multilineTextAlignment(.center)
      }
      .padding(.horizontal, skin.spacing.xl)

      Text("NetEase Yunxin")
        .font(Font(ne: skin.fonts.tiny))
        .foregroundColor(skin.colors.textPlaceholder)
      Spacer().frame(height: skin.spacing.l)
    }
    .padding()
    .background(skin.colors.canvas)
    .navigationBarHidden(true)
  }
}

struct EmailLoginView: View {
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @StateObject private var viewModel = LoginViewModel(mode: .email)

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: skin.spacing.l) {
        Text(NEL10n.text("login_email"))
          .font(Font(ne: skin.fonts.caption))
          .foregroundColor(skin.colors.textSecondary)
        TextField("you@example.com", text: $viewModel.email)
          .textInputAutocapitalization(.never)
          .keyboardType(.emailAddress)
          .autocorrectionDisabled()
          .accessibilityIdentifier("login.email")
          .neClearable(text: $viewModel.email)
          .padding(skin.spacing.m)
          .background(RoundedRectangle(cornerRadius: 12).fill(skin.colors.inputBackground))

        Text(NEL10n.text("login_password"))
          .font(Font(ne: skin.fonts.caption))
          .foregroundColor(skin.colors.textSecondary)
        HStack {
          Group {
            if viewModel.isPasswordVisible {
              TextField(NEL10n.text("login_password"), text: $viewModel.password)
            } else {
              SecureField(NEL10n.text("login_password"), text: $viewModel.password)
            }
          }
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .accessibilityIdentifier("login.password")
          .neClearable(text: $viewModel.password)

          Button {
            viewModel.isPasswordVisible.toggle()
          } label: {
            Image(systemName: viewModel.isPasswordVisible ? "eye.slash" : "eye")
              .foregroundColor(skin.colors.textSecondary)
          }
        }
        .padding(skin.spacing.m)
        .background(RoundedRectangle(cornerRadius: 12).fill(skin.colors.inputBackground))

        Toggle(isOn: $viewModel.rememberAccount) {
          Text(NEL10n.text("login_remember_email"))
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.textSecondary)
        }
        .tint(skin.colors.accent)

        HStack {
          NavigationLink(NEL10n.text("login_forgot_password")) {
            RegisterView(mode: .resetPassword)
          }
          Spacer()
          NavigationLink(NEL10n.text("login_create_account")) {
            RegisterView(mode: .register)
          }
        }
        .font(Font(ne: skin.fonts.caption))
        .foregroundColor(skin.colors.accent)

        if let error = viewModel.errorMessage {
          Text(error)
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.dangerInk)
        }

        Button {
          Task {
            guard let user = await viewModel.submit() else { return }
            viewModel.isLoading = true
            appState.authStore.login(accountId: user.imAccid, token: user.imToken) { error in
              viewModel.isLoading = false
              if let error {
                let message = error.localizedDescription.lowercased()
                if !NENetworkMonitor.shared.isConnected || message.contains("resolve") || message.contains("network") {
                  viewModel.errorMessage = NEL10n.text("network_error")
                } else {
                  viewModel.errorMessage = error.localizedDescription
                }
              }
            }
          }
        } label: {
          HStack {
            if viewModel.isLoading { ProgressView().tint(skin.colors.onAccent) }
            Text(viewModel.isLoading ? NEL10n.text("login_signing_in") : NEL10n.text("login_signin"))
              .font(Font(ne: skin.fonts.headline))
          }
          .foregroundColor(skin.colors.onAccent)
          .frame(maxWidth: .infinity)
          .frame(height: 48)
          .background(RoundedRectangle(cornerRadius: 13).fill(skin.colors.accent))
        }
        .buttonStyle(.plain)
        .disabled(!viewModel.canSubmit || viewModel.isLoading)
        .opacity(viewModel.canSubmit ? 1 : skin.colors.disabledOpacity)

        Spacer()
      }
      .padding(skin.spacing.xl)
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("login_email_signin"))
    .navigationBarTitleDisplayMode(.inline)
    .neIconOnlyNavigationBack()
  }
}

struct AccountLoginView: View {
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @StateObject private var viewModel = LoginViewModel(mode: .account)

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: skin.spacing.l) {
        Text(NEL10n.text("account_id"))
          .font(Font(ne: skin.fonts.caption))
          .foregroundColor(skin.colors.textSecondary)
        TextField("accid", text: $viewModel.accountId)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .accessibilityIdentifier("login.accountId")
          .neClearable(text: $viewModel.accountId)
          .padding(skin.spacing.m)
          .background(RoundedRectangle(cornerRadius: 12).fill(skin.colors.inputBackground))

        Text(NEL10n.text("login_token"))
          .font(Font(ne: skin.fonts.caption))
          .foregroundColor(skin.colors.textSecondary)
        SecureField("token", text: $viewModel.token)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .accessibilityIdentifier("login.token")
          .neClearable(text: $viewModel.token)
          .padding(skin.spacing.m)
          .background(RoundedRectangle(cornerRadius: 12).fill(skin.colors.inputBackground))

        if let error = viewModel.errorMessage {
          Text(error)
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.dangerInk)
        }

        Button {
          Task {
            guard let user = await viewModel.submit() else { return }
            viewModel.isLoading = true
            appState.authStore.login(accountId: user.imAccid, token: user.imToken) { error in
              viewModel.isLoading = false
              if let error {
                let message = error.localizedDescription.lowercased()
                if !NENetworkMonitor.shared.isConnected || message.contains("resolve") || message.contains("network") {
                  viewModel.errorMessage = NEL10n.text("network_error")
                } else {
                  viewModel.errorMessage = error.localizedDescription
                }
              }
            }
          }
        } label: {
          HStack {
            if viewModel.isLoading { ProgressView().tint(skin.colors.onAccent) }
            Text(viewModel.isLoading ? NEL10n.text("login_signing_in") : NEL10n.text("login_signin"))
              .font(Font(ne: skin.fonts.headline))
          }
          .foregroundColor(skin.colors.onAccent)
          .frame(maxWidth: .infinity)
          .frame(height: 48)
          .background(RoundedRectangle(cornerRadius: 13).fill(skin.colors.accent))
        }
        .buttonStyle(.plain)
        .disabled(!viewModel.canSubmit || viewModel.isLoading)
        .opacity(viewModel.canSubmit ? 1 : skin.colors.disabledOpacity)

        Spacer()
      }
      .padding(skin.spacing.xl)
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("login_account_signin"))
    .navigationBarTitleDisplayMode(.inline)
  }
}

