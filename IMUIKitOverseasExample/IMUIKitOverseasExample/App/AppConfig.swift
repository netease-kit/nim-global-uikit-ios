import Foundation

enum AppConfig {
  // Keep the demo credentials together so a local build can be pointed at a
  // test account by editing this one file. Production integrations should
  // provide credentials from their own login service instead.
  // Development AppKey for the sample application. Host releases should inject their own value.
  static let appKey = ""
  static let accountId = ""
  static let token = ""

  static let defaultAppKey = appKey

  static func removeRetiredEnvironmentOverrides() {
    ["ne.config.node", "ne.config.privateAppKey", "ne.config.privateBaseURL", "ne.config.apnsToken"].forEach {
      UserDefaults.standard.removeObject(forKey: $0)
    }
  }

  // Overseas traffic is pinned to the Singapore service unit.
  static var serviceRegionRaw: Int { 2 }

  static var imAppKey: String {
    #if DEBUG
    if let override = ProcessInfo.processInfo.arguments
      .first(where: { $0.hasPrefix("-NEAppKey=") })?
      .split(separator: "=").last.map(String.init), !override.isEmpty {
      return override
    }
    #endif
    return defaultAppKey
  }

  /// Credentials used by the example app's direct-login bootstrap. Launch
  /// arguments remain useful for UI tests and override the values above.
  static var configuredCredentials: (accountId: String, token: String)? {
    let arguments = ProcessInfo.processInfo.arguments
    let account = arguments.first(where: { $0.hasPrefix("-NEAccount=") })?
      .split(separator: "=", maxSplits: 1).last.map(String.init) ?? accountId
    let token = arguments.first(where: { $0.hasPrefix("-NEToken=") })?
      .split(separator: "=", maxSplits: 1).last.map(String.init) ?? self.token
    guard !account.isEmpty, !token.isEmpty else { return nil }
    return (account, token)
  }

  static var authBaseURL: String {
    #if DEBUG
    return "https://yiyong-user-center-qa.netease.im/"
    #else
    return "https://yiyong-user-center.netease.im/"
    #endif
  }

  static var apnsCertificateName: String {
    let configured = Bundle.main.object(forInfoDictionaryKey: "NEAPNsCertificateName") as? String
    let profileData = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
      .flatMap { try? Data(contentsOf: $0) }
    return resolveAPNsCertificateName(infoOverride: configured, profileData: profileData,
      fallbackEnvironment: defaultAPNsEnvironment)
  }

  enum APNsEnvironment: String {
    case development, production

    var certificateName: String { self == .development ? "dev_im" : "dis_im" }
  }

  /// Missing, unreadable or unknown profiles use this deterministic fallback:
  /// simulator/Debug builds use development; other Release builds use production
  /// for profile-less App Store distribution. An actual profile takes priority.
  static var defaultAPNsEnvironment: APNsEnvironment {
    #if targetEnvironment(simulator) || DEBUG
    return .development
    #else
    return .production
    #endif
  }

  static func resolveAPNsCertificateName(infoOverride: String?, profileData: Data?,
                                         fallbackEnvironment: APNsEnvironment) -> String {
    if let configured = infoOverride, !configured.isEmpty { return configured }
    return (provisioningAPNsEnvironment(profileData: profileData) ?? fallbackEnvironment).certificateName
  }

  /// Read only the plist payload carried by the app's own provisioning profile.
  /// This does not verify the CMS signature or use private entitlement APIs.
  static func provisioningAPNsEnvironment(profileData: Data?) -> APNsEnvironment? {
    guard let profileData else { return nil }
    let payload: Data
    let start = profileData.range(of: Data("<?xml".utf8))
      ?? profileData.range(of: Data("<plist".utf8))
    if let start,
       let end = profileData.range(of: Data("</plist>".utf8), in: start.lowerBound..<profileData.endIndex) {
      payload = profileData.subdata(in: start.lowerBound..<end.upperBound)
    } else {
      payload = profileData
    }
    guard let profile = try? PropertyListSerialization.propertyList(from: payload, options: [], format: nil)
      as? [String: Any],
      let entitlements = profile["Entitlements"] as? [String: Any],
      let raw = entitlements["aps-environment"] as? String else { return nil }
    return APNsEnvironment(rawValue: raw)
  }
}
