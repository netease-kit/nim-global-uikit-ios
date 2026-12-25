import Foundation
import NEChatCoreKitOS
struct YXUserInfo: Codable, Equatable {
  let accessToken: String?
  let imAccid: String
  let imToken: String
  let accountId: String?
  let nickname: String?
  let avatar: String?

  enum CodingKeys: String, CodingKey {
    case accessToken, imAccid, imToken, accountId, nickname, avatar
  }
}

enum YXAuthError: LocalizedError {
  case business(code: Int, message: String)
  case network(String)
  case invalidResponse

  var errorDescription: String? {
    switch self {
    case .business(_, let message): return message
    case .network(let message): return message
    case .invalidResponse: return "Invalid response"
    }
  }
}


final class YXAuthService {
  static let shared = YXAuthService()

  private let session: URLSession
  private let keychain: NEKeychainStore

  init(session: URLSession = .shared, keychain: NEKeychainStore = .shared) {
    self.session = session
    self.keychain = keychain
  }

  private var baseURL: String {
    AppConfig.authBaseURL
  }

  private var appKey: String {
    AppConfig.imAppKey
  }

  private var deviceId: String {
    if let value = keychain.string(for: NEKeychainKey.deviceId) { return value }
    let value = UUID().uuidString
    keychain.set(value, for: NEKeychainKey.deviceId)
    return value
  }

  func emailLogin(email: String, password: String) async throws -> YXUserInfo {
    try await post(path: "/userCenter/v1/auth/email/login", body: ["email": email, "password": password])
  }

  func loginByToken(accountId: String) async throws -> YXUserInfo {
    try await post(path: "/userCenter/v1/auth/loginByToken", body: ["accountId": accountId])
  }

  func sendLoginEmailCode(email: String) async throws {
    _ = try await postRaw(path: "/userCenter/v1/auth/email/sendLoginEmailCode", body: ["email": email])
  }

  func register(email: String, code: String, password: String) async throws {
    _ = try await postRaw(
      path: "/userCenter/v1/auth/email/register",
      body: ["email": email, "emailCode": code, "password": password, "checkPassword": password]
    )
  }

  func resetPassword(email: String, code: String, password: String) async throws {
    _ = try await postRaw(
      path: "/userCenter/v1/auth/email/resetPassword",
      body: ["email": email, "emailCode": code, "password": password, "checkPassword": password]
    )
  }

  private func post<T: Decodable>(path: String, body: [String: Any]) async throws -> T {
    let data = try await postRaw(path: path, body: body)
    let envelope = try JSONDecoder().decode(Envelope<T>.self, from: data)
    guard let payload = envelope.data else { throw YXAuthError.invalidResponse }
    return payload
  }

  @discardableResult
  private func postRaw(path: String, body: [String: Any]) async throws -> Data {
    guard let url = URL(string: baseURL + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) else {
      throw YXAuthError.invalidResponse
    }
    var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue(appKey, forHTTPHeaderField: "appKey")
    request.setValue("2", forHTTPHeaderField: "parentScope")
    request.setValue("7", forHTTPHeaderField: "scope")
    request.setValue(deviceId, forHTTPHeaderField: "deviceId")
    request.setValue(keychain.string(for: NEKeychainKey.accessToken) ?? "", forHTTPHeaderField: "accessToken")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)

    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
      throw YXAuthError.network("Network error")
    }

    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let code = json["code"] as? Int else {
      throw YXAuthError.invalidResponse
    }
    if code != 200 {
      let message = json["msg"] as? String ?? "Request failed"
      throw YXAuthError.business(code: code, message: message)
    }
    return data
  }

  private struct Envelope<T: Decodable>: Decodable {
    let code: Int
    let msg: String?
    let data: T?
  }
}
