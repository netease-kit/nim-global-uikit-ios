import Combine
import Foundation
import UIKit
import NIMSDK

public enum NEPersonalProfileField: String, CaseIterable, Identifiable {
  case name, mobile, email, sign
  public var id: String { rawValue }
  public var limit: Int {
    switch self {
    case .name: return 15
    case .mobile: return 11
    case .email: return 30
    case .sign: return 50
    }
  }
  public var titleKey: String {
    switch self {
    case .name: return "profile_nickname"
    case .mobile: return "profile_mobile"
    case .email: return "profile_email"
    case .sign: return "profile_signature"
    }
  }
  public func isValid(_ value: String) -> Bool {
    guard value.utf16.count <= limit else { return false }
    guard self == .email, !value.isEmpty else { return true }
    return value.range(of: #"^\w+@\w+\.[a-zA-Z]{2,}$"#, options: .regularExpression) != nil
  }
}

/// Own-profile persistence stays in Core. Drafts belong to the editing page until SDK success.
@MainActor
public final class NEPersonalProfileStore: NSObject, ObservableObject {
  @Published public private(set) var profile: NEContactItem?
  @Published public private(set) var isLoading = false
  @Published public private(set) var isSaving = false
  @Published public private(set) var errorMessage: String?
  @Published public private(set) var pendingAvatarImage: UIImage?
  private var accountId: String?
  private var accountGeneration: UUID?
  private var loadRequest = UUID()
  private var saveRequest = UUID()
  private var isStarted = false
  private var avatarUploadTask: Task<String, Error>?

  public override init() { super.init() }

  public func clearError() { errorMessage = nil }

  public func start() {
    guard !isStarted else { return }
    isStarted = true
    NEListenerHub.shared.addUserListener(self)
    Task { await load() }
  }

  public func stop() {
    guard isStarted else { return }
    isStarted = false
    loadRequest = UUID()
    saveRequest = UUID()
    avatarUploadTask?.cancel()
    avatarUploadTask = nil
    pendingAvatarImage = nil
    isSaving = false
    NEListenerHub.shared.removeUserListener(self)
  }

  public func load() async {
    guard let current = NEAccountContext.accountId, !current.isEmpty else {
      avatarUploadTask?.cancel()
      avatarUploadTask = nil
      saveRequest = UUID()
      pendingAvatarImage = nil
      isSaving = false
      isLoading = false
      accountId = nil
      accountGeneration = nil
      profile = nil
      errorMessage = NEL10n.text("common_failed")
      return
    }
    let generation = NEAccountContext.generation
    if accountId != current || accountGeneration != generation {
      avatarUploadTask?.cancel()
      avatarUploadTask = nil
      saveRequest = UUID()
      pendingAvatarImage = nil
      isSaving = false
      profile = nil
      accountId = current
      accountGeneration = generation
    }
    let request = UUID()
    loadRequest = request
    isLoading = true
    errorMessage = nil
    let result: [V2NIMUser]? = await withCheckedContinuation { continuation in
      let once = NECallbackContinuation(continuation)
      NIMSDK.shared().v2UserService.getUserList(fromCloud: [current]) { once.resume(returning: $0) }
        failure: { _ in once.resume(returning: nil) }
    }
    guard loadRequest == request, NEAccountContext.accountId == current, NEAccountContext.generation == generation else { return }
    isLoading = false
    guard let user = result?.first(where: { $0.accountId == current }) else {
      errorMessage = NEL10n.text("common_failed")
      return
    }
    profile = Self.map(user)
    NEProfileResolver.shared.cacheUsers([user])
  }

  public func value(for field: NEPersonalProfileField) -> String {
    switch field {
    case .name: return profile?.name ?? ""
    case .mobile: return profile?.mobile ?? ""
    case .email: return profile?.email ?? ""
    case .sign: return profile?.sign ?? ""
    }
  }

  public func update(_ field: NEPersonalProfileField, value: String) async -> Bool {
    guard field.isValid(value) else {
      errorMessage = NEL10n.text(field == .email ? "profile_invalid_email" : "profile_field_limit")
      return false
    }
    let params = V2NIMUserUpdateParams()
    switch field {
    case .name: params.name = value.isEmpty ? NEAccountContext.accountId : value
    case .mobile: params.mobile = value
    case .email: params.email = value
    case .sign: params.sign = value
    }
    return await save(params) { profile in
      switch field {
      case .name: profile.name = value.isEmpty ? profile.accountId : value
      case .mobile: profile.mobile = value
      case .email: profile.email = value
      case .sign: profile.sign = value
      }
    }
  }

  public func updateGender(_ rawValue: Int) async -> Bool {
    guard let gender = V2NIMGender(rawValue: rawValue), (0...2).contains(rawValue) else { return false }
    let params = V2NIMUserUpdateParams()
    params.gender = gender
    return await save(params) { $0.gender = rawValue }
  }

  public func updateBirthday(_ value: String) async -> Bool {
    let params = V2NIMUserUpdateParams()
    params.birthday = value
    return await save(params) { $0.birthday = value }
  }

  public func updateAvatar(_ image: UIImage) async -> Bool {
    guard let selection = try? NEAvatarImageSelection(editedImage: image) else { return false }
    return await updateAvatar(selection)
  }

  public func updateAvatar(_ selection: NEAvatarImageSelection) async -> Bool {
    do { return await updateAvatar(imageData: try selection.imageData(compressionQuality: 0.6)) }
    catch {
      errorMessage = (error as? NEAvatarUploadError)?.localizedMessage ?? NEL10n.text("team_avatar_prepare_failed")
      return false
    }
  }

  public func updateAvatar(imageData bytes: Data) async -> Bool {
    guard !Task.isCancelled, !isSaving, let current = NEAccountContext.accountId, current == accountId,
          accountGeneration == NEAccountContext.generation else { return false }
    let generation = NEAccountContext.generation
    guard NENetworkMonitor.shared.isConnected else { errorMessage = NEL10n.text("network_error"); return false }
    let selection: NEAvatarImageSelection
    do { selection = try NEAvatarImageSelection(imageData: bytes) }
    catch {
      errorMessage = (error as? NEAvatarUploadError)?.localizedMessage ?? NEL10n.text("team_avatar_prepare_failed")
      return false
    }
    let request = UUID()
    saveRequest = request
    isSaving = true
    errorMessage = nil
    pendingAvatarImage = selection.image
    let task = Task { try await NEAvatarUploader.upload(imageData: bytes) }
    avatarUploadTask = task
    defer {
      if saveRequest == request {
        avatarUploadTask = nil
        pendingAvatarImage = nil
        isSaving = false
      }
    }
    do {
      let url = try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
      guard !Task.isCancelled, saveRequest == request, NEAccountContext.accountId == current,
            NEAccountContext.generation == generation else { return false }
      avatarUploadTask = nil
      let params = V2NIMUserUpdateParams()
      params.avatar = url
      let saved = await save(params, prepared: true, request: request) { $0.avatarURL = URL(string: url) }
      return saved
    } catch {
      if saveRequest == request, NEAccountContext.accountId == current, NEAccountContext.generation == generation,
         !(error is CancellationError) {
        errorMessage = (error as? NEAvatarUploadError)?.localizedMessage ?? NEL10n.text("common_failed")
      }
      return false
    }
  }

  private func save(_ params: V2NIMUserUpdateParams, prepared: Bool = false, request suppliedRequest: UUID? = nil,
                    applying change: (inout NEContactItem) -> Void) async -> Bool {
    guard !Task.isCancelled, prepared || !isSaving, let current = accountId, current == NEAccountContext.accountId,
          accountGeneration == NEAccountContext.generation,
          suppliedRequest == nil || suppliedRequest == saveRequest else { return false }
    let generation = NEAccountContext.generation
    guard NENetworkMonitor.shared.isConnected else {
      isSaving = false
      errorMessage = NEL10n.text("network_error")
      return false
    }
    let request = suppliedRequest ?? UUID()
    saveRequest = request
    isSaving = true
    errorMessage = nil
    let errorCode: Int? = await withCheckedContinuation { continuation in
      let once = NECallbackContinuation(continuation)
      NIMSDK.shared().v2UserService.updateSelfUserProfile(params) { once.resume(returning: nil) }
        failure: { once.resume(returning: Int($0.code)) }
    }
    guard saveRequest == request else { return false }
    guard !Task.isCancelled, NEAccountContext.accountId == current, NEAccountContext.generation == generation else {
      isSaving = false; return false
    }
    isSaving = false
    guard errorCode == nil else {
      errorMessage = NEL10n.text(errorCode == 103_451 ? "profile_content_rejected" : "common_failed")
      return false
    }
    if var currentProfile = profile { change(&currentProfile); profile = currentProfile }
    await load()
    guard NEAccountContext.accountId == current, NEAccountContext.generation == generation else { return false }
    await NEProfileResolver.shared.resolveUsers([current], force: true)
    return NEAccountContext.accountId == current && NEAccountContext.generation == generation
  }

  private static func map(_ user: V2NIMUser) -> NEContactItem {
    let id = user.accountId ?? ""
    let name = user.name.flatMap { $0.isEmpty ? nil : $0 } ?? id
    return NEContactItem(id: id, accountId: id, name: name,
                         avatarURL: user.avatar.flatMap { $0.isEmpty ? nil : URL(string: $0) }, sign: user.sign ?? "",
                         email: user.email ?? "", birthday: user.birthday ?? "", mobile: user.mobile ?? "", gender: user.gender)
  }
}

extension NEPersonalProfileStore: V2NIMUserListener {
  nonisolated public func onUserProfileChanged(_ users: [V2NIMUser]) {
    Task { @MainActor in
      guard isStarted, let accountId, accountId == NEAccountContext.accountId,
            accountGeneration == NEAccountContext.generation,
            let user = users.first(where: { $0.accountId == accountId }) else { return }
      loadRequest = UUID()
      isLoading = false
      profile = Self.map(user)
    }
  }
  nonisolated public func onBlockListAdded(_ user: V2NIMUser) {}
  nonisolated public func onBlockListRemoved(_ accountId: String) {}
}
