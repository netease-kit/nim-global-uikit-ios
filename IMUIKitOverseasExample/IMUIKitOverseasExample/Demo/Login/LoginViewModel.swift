import Foundation
import NEChatCoreKitOS
@MainActor
final class LoginViewModel: ObservableObject {
  enum Mode {
    case email
    case account
  }

  let mode: Mode

  @Published var email = ""
  @Published var password = ""
  @Published var accountId = ""
  @Published var token = ""
  @Published var isPasswordVisible = false
  @Published var rememberAccount = true
  @Published var isLoading = false
  @Published var errorMessage: String?

  init(mode: Mode) {
    self.mode = mode
    if mode == .email,
       let saved = NEUserDefaultsStore.shared.string(forKey: "ne.login.email") {
      email = saved
    }
  }

  var canSubmit: Bool {
    switch mode {
    case .email:
      return !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
    case .account:
      return !accountId.trimmingCharacters(in: .whitespaces).isEmpty && !token.isEmpty
    }
  }

  func submit() async -> YXUserInfo? {
    guard canSubmit, !isLoading else { return nil }
    errorMessage = nil
    isLoading = true
    defer { isLoading = false }

    do {
      let user: YXUserInfo
      switch mode {
      case .email:
        guard isValidEmail(email) else {
          errorMessage = "Email format is invalid"
          return nil
        }
        user = try await YXAuthService.shared.emailLogin(email: email, password: password)
      case .account:
        // Direct account and token login: the account is the accid and the token is the IM token.
        user = YXUserInfo(
          accessToken: nil,
          imAccid: accountId,
          imToken: token,
          accountId: accountId,
          nickname: nil,
          avatar: nil
        )
      }

      if mode == .email, rememberAccount {
        NEUserDefaultsStore.shared.set(email, forKey: "ne.login.email")
      }
      SessionStore.save(user)
      return user
    } catch {
      errorMessage = error.localizedDescription
      return nil
    }
  }

  private func isValidEmail(_ value: String) -> Bool {
    let pattern = "^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"
    return value.range(of: pattern, options: .regularExpression) != nil
  }
}
