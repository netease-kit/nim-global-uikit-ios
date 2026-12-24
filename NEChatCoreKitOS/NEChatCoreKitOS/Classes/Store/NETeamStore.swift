import Combine
import Foundation
import UIKit
import NIMSDK

public enum NETeamJoinOutcome {
  case joined, pendingApproval, failed
}

enum NETeamSearchCloudResult {
  case found(NETeamItem), notFound, failed
}

/// Overseas currently exposes normal advanced groups and discussion groups only.
/// Keep this as one policy so lists, searches and route guards cannot drift.
public enum NETeamSupportPolicy {
  public static let supportedTeamTypeRaws: Set<Int> = [1]
  public static func supportsTeamType(raw: Int) -> Bool { supportedTeamTypeRaws.contains(raw) }
  public static func supportsConversationType(raw: Int) -> Bool { raw != 3 }
  public static func supportsConversationId(_ id: String) -> Bool {
    return V2NIMConversationIdUtil.conversationType(id) != .CONVERSATION_TYPE_SUPER_TEAM
  }
}

public enum NETeamInvalidReason: String, Equatable {
  case left, kicked, dismissed, unavailable

  /// A later generic lookup failure must not replace a more useful live-event reason.
  func preservingSpecificReason(over existing: Self?) -> Self {
    if let existing, existing == .kicked || existing == .dismissed {
      if self == .left || self == .unavailable { return existing }
    }
    return self
  }
}

enum NETeamOwnRoleState: Equatable {
  case pending, ready(Int), refreshing(Int), failed

  /// Only a normal display refresh can continue showing the last exact role.
  /// An authority event invalidates it before starting its replacement query.
  var confirmedRole: Int? {
    switch self {
    case .ready(let role), .refreshing(let role): return role
    case .pending, .failed: return nil
    }
  }

  func needsRefresh(invalidatingKnownRole: Bool) -> Bool {
    if invalidatingKnownRole { return true }
    switch self {
    case .pending, .refreshing: return false
    case .ready, .failed: return true
    }
  }

  func beginningRefresh(invalidatingKnownRole: Bool) -> Self {
    if !invalidatingKnownRole, let role = confirmedRole { return .refreshing(role) }
    return .pending
  }
}

/// One request record owns both role visibility and result ordering. A later
/// authority event replaces the generation before an earlier response can grant.
struct NETeamOwnRoleRequest {
  private(set) var state: NETeamOwnRoleState = .failed
  private(set) var generation = UUID()
  private(set) var invalidReason: NETeamInvalidReason?
  private(set) var invalidEventId: UUID?

  mutating func begin(invalidatingKnownRole: Bool) -> UUID? {
    guard state.needsRefresh(invalidatingKnownRole: invalidatingKnownRole) else { return nil }
    state = state.beginningRefresh(invalidatingKnownRole: invalidatingKnownRole)
    generation = UUID()
    return generation
  }

  @discardableResult
  mutating func complete(role: Int?, generation: UUID, confirmedValid: Bool = false,
                         invalidReason: NETeamInvalidReason? = nil) -> Bool {
    guard self.generation == generation else { return false }
    if let invalidReason {
      let reason = invalidReason.preservingSpecificReason(over: self.invalidReason)
      if reason != self.invalidReason { invalidEventId = UUID() }
      self.invalidReason = reason
    } else if confirmedValid, role != nil {
      self.invalidReason = nil
      invalidEventId = nil
    }
    state = self.invalidReason == nil ? role.map { .ready($0) } ?? .failed : .failed
    return true
  }

  mutating func invalidate(reason: NETeamInvalidReason) {
    generation = UUID()
    let reason = reason.preservingSpecificReason(over: invalidReason)
    if reason != invalidReason { invalidEventId = UUID() }
    invalidReason = reason
    state = .failed
  }

  mutating func markJoined() {
    generation = UUID()
    invalidReason = nil
    invalidEventId = nil
    state = .failed
  }
}

/// SDK errors are NSObject values, not Swift Error conformers.
private enum NETeamMembershipQuery<Value> {
  case success(Value)
  case failure(Int)
}

/// Upload failures remain distinct from SDK create failures so the draft can be retried.
public enum NETeamCreationError: Error {
  case avatarUploadFailed(Error)
  case accountChanged
}

/// Production ordering seam: upload must finish before the create side effect.
/// Closures keep this independently verifiable without substituting a second store.
@MainActor
enum NETeamCreationPipeline {
  static func run<Created>(
    avatarImageData: Data?,
    isAccountCurrent: () -> Bool,
    upload: (Data) async throws -> String,
    create: (String?) async throws -> Created
  ) async throws -> Created {
    guard isAccountCurrent() else { throw NETeamCreationError.accountChanged }
    let avatarURL: String?
    if let data = avatarImageData {
      do {
        try NEAvatarUploadValidation.imageData(data)
        avatarURL = try NEAvatarUploadValidation.url(await upload(data))
      } catch {
        guard isAccountCurrent() else { throw NETeamCreationError.accountChanged }
        throw NETeamCreationError.avatarUploadFailed(error)
      }
    } else {
      avatarURL = nil
    }
    guard isAccountCurrent() else { throw NETeamCreationError.accountChanged }
    let created: Created
    do { created = try await create(avatarURL) }
    catch {
      guard isAccountCurrent() else { throw NETeamCreationError.accountChanged }
      throw error
    }
    guard isAccountCurrent() else { throw NETeamCreationError.accountChanged }
    return created
  }

  /// Post-create operations retain their order and partial-success semantics,
  /// while every asynchronous boundary shares the original account session.
  static func finish<Completed>(isAccountCurrent: () -> Bool,
                                ensureConversation: () async -> Bool, invite: () async -> [String],
                                complete: (Bool, [String]) -> Completed) async throws -> Completed {
    guard isAccountCurrent() else { throw NETeamCreationError.accountChanged }
    let conversationCreated = await ensureConversation()
    guard isAccountCurrent() else { throw NETeamCreationError.accountChanged }
    let failedIds = await invite()
    guard isAccountCurrent() else { throw NETeamCreationError.accountChanged }
    let result = complete(conversationCreated, failedIds)
    guard isAccountCurrent() else { throw NETeamCreationError.accountChanged }
    return result
  }
}

enum NETeamAvatarUpdateError: Error { case accountChanged, editDenied }

/// The Store supplies its current team and exact own-role projection each time;
/// a completed upload never retains the permission observed when it began.
@MainActor
enum NETeamAvatarUpdatePipeline {
  static func run(imageData: Data, isAccountCurrent: @MainActor () -> Bool,
                  currentAccess: @MainActor () -> NETeamAccess, upload: @MainActor (Data) async throws -> String,
                  persist: @MainActor (String) async -> Bool) async throws -> Bool {
    try Task.checkCancellation()
    guard isAccountCurrent() else { throw NETeamAvatarUpdateError.accountChanged }
    guard currentAccess().canEditInfo else { throw NETeamAvatarUpdateError.editDenied }
    let avatarURL = try NEAvatarUploadValidation.url(await upload(imageData))
    try Task.checkCancellation()
    guard isAccountCurrent() else { throw NETeamAvatarUpdateError.accountChanged }
    guard currentAccess().canEditInfo else { throw NETeamAvatarUpdateError.editDenied }
    let updated = await persist(avatarURL)
    try Task.checkCancellation()
    guard isAccountCurrent() else { throw NETeamAvatarUpdateError.accountChanged }
    return updated
  }
}

public struct NETeamCreationResult {
  public let teamId: String
  public let failedInviteeAccountIds: [String]
  public let localConversationCreated: Bool
}

public struct NETeamMemberItem: Identifiable, Equatable {
  public let id: String
  public let accountId: String
  public let name: String
  public let roleRaw: Int
  public let joinTime: TimeInterval
  public let teamNick: String

  public init(id: String, accountId: String, name: String, roleRaw: Int, joinTime: TimeInterval, teamNick: String = "") {
    self.id = id
    self.accountId = accountId
    self.name = name
    self.roleRaw = roleRaw
    self.joinTime = joinTime
    self.teamNick = teamNick
  }
}

public struct NETeamMemberSection: Identifiable, Equatable {
  public let letter: String
  public let members: [NETeamMemberItem]
  public var id: String { letter }
}

enum NETeamMemberPagePolicy {
  static func advances(requestToken: String?, nextToken: String?, finished: Bool) -> Bool {
    finished || (nextToken?.isEmpty == false && nextToken != requestToken)
  }
}

public struct NETeamItem: Identifiable, Equatable {
  public let id: String
  public let name: String
  public let avatarURL: URL?
  public let memberCount: Int
  public let memberLimit: Int
  public let teamTypeRaw: Int
  public let intro: String
  public let announcement: String
  public let inviteModeRaw: Int
  public let agreeModeRaw: Int
  public let joinModeRaw: Int
  public let updateInfoModeRaw: Int
  public let chatBannedModeRaw: Int
  public let ownerAccountId: String
  public let serverExtension: String

  public var isDiscussion: Bool {
    teamTypeRaw == 1 && serverExtension.contains("im_ui_kit_group")
  }

  public init(
    id: String,
    name: String,
    avatarURL: URL?,
    memberCount: Int,
    teamTypeRaw: Int,
    intro: String,
    announcement: String = "",
    inviteModeRaw: Int = 0,
    agreeModeRaw: Int = 0,
    joinModeRaw: Int = 0,
    updateInfoModeRaw: Int = 0,
    chatBannedModeRaw: Int = 0,
    ownerAccountId: String = "",
    serverExtension: String = "",
    memberLimit: Int = 0
  ) {
    self.id = id
    self.name = name
    self.avatarURL = avatarURL
    self.memberCount = memberCount
    self.memberLimit = memberLimit
    self.teamTypeRaw = teamTypeRaw
    self.intro = intro
    self.announcement = announcement
    self.inviteModeRaw = inviteModeRaw
    self.agreeModeRaw = agreeModeRaw
    self.joinModeRaw = joinModeRaw
    self.updateInfoModeRaw = updateInfoModeRaw
    self.chatBannedModeRaw = chatBannedModeRaw
    self.ownerAccountId = ownerAccountId
    self.serverExtension = serverExtension
  }
}

/// Current team capabilities projected from the matching team and exact own-member role.
/// This value has no storage or querying behavior; unknown membership never grants actions.
public struct NETeamAccess: Equatable {
  public let isMember: Bool
  public let isDiscussion: Bool
  public let canManage: Bool
  public let canInvite: Bool
  public let canAddMember: Bool
  public let canEditInfo: Bool
  public let canEditNickname: Bool
  public let canMuteAll: Bool
  public let canDismiss: Bool
  public let canManageAdmins: Bool
  public let showsMore: Bool

  public init(team: NETeamItem?, roleRaw: Int?) {
    isMember = team != nil && roleRaw.map { [0, 1, 2].contains($0) } == true
    isDiscussion = team?.isDiscussion ?? false
    let isOwner = isMember && roleRaw == 1
    let isManager = isMember && (roleRaw == 1 || roleRaw == 2)
    canManage = isManager && !isDiscussion
    canInvite = isMember && (isManager || team?.inviteModeRaw == 1)
    canAddMember = canInvite && team.map { $0.memberLimit <= 0 || $0.memberCount < $0.memberLimit } == true
    canEditInfo = isMember && (isManager || team?.updateInfoModeRaw == 1)
    canEditNickname = isMember && !isDiscussion
    canMuteAll = isOwner && !isDiscussion
    canDismiss = isOwner && !isDiscussion
    canManageAdmins = isOwner && !isDiscussion
    showsMore = canEditInfo
  }
}

/// Team list, team profile, and team search store.
@MainActor
public final class NETeamStore: NSObject, ObservableObject, NEStore {
  @Published public private(set) var teams: [NETeamItem] = []
  @Published public private(set) var searchResults: [NETeamItem] = []
  @Published public private(set) var searchResultsKeyword = ""
  @Published public private(set) var isSearching = false
  @Published public private(set) var searchFailed = false
  private var searchQuery = ""
  @Published public private(set) var members: [NETeamMemberItem] = []
  public var memberAvatars: [String: URL] {
    NEProfileResolver.shared.userProfiles.compactMapValues(\.avatarURL)
  }
  @Published public private(set) var membersHasMore = false
  @Published public private(set) var membersTeamId: String?
  @Published public private(set) var membersTeamTypeRaw: Int?
  @Published public private(set) var isLoadingMembers = false
  @Published public private(set) var membersLoadFailed = false
  /// Compatibility projection; typed membership requests remain the sole authority.
  public var dismissedTeamIds: Set<String> {
    guard isMembershipAccountCurrent else { return [] }
    return Set(ownRoleRequests.compactMap { key, request in
      request.invalidReason == nil ? nil : key.split(separator: "|", maxSplits: 1).last.map(String.init)
    })
  }
  @Published public private(set) var mutedTeamIds: Set<String> = []
  private var searchGeneration = UUID()
  private var teamsGeneration = UUID()
  /// All list/search snapshots belong to one account session.  The Store is
  /// retained by the app root across logout, so account changes must invalidate
  /// these values before a new page can use them for membership routing.
  private var scopedAccountId: String?
  private var scopedAccountGeneration: UUID?
  private var membersNextToken: String?
  private var membersGeneration = UUID()
  private var teamSnapshots: [String: NETeamItem] = [:]
  /// Store-owned role/member mutations.  UI pages can disappear or an account
  /// can be replaced while an SDK callback is in flight; keeping the request
  /// identity here prevents that callback from completing a newer operation.
  private struct TeamMutationRequest {
    let operationId: UUID
    let key: String
    let accountId: String
    let accountGeneration: UUID
    let teamId: String
    let typeRaw: Int
    let allowedActorRoles: Set<Int>
    let targetAccountIds: [String]
    let targetRoleRaw: Int?
  }
  private var activeTeamMutations: [String: UUID] = [:]
  @Published private var ownRoleRequests: [String: NETeamOwnRoleRequest] = [:]
  private var ownRoleAccountId: String?
  private var ownRoleAccountGeneration: UUID?
  @Published private var voluntaryExitKeys: Set<String> = []
  private var exitOperations: [String: UUID] = [:]
  @Published public private(set) var isLoading = false
  @Published public private(set) var isLoadingTeams = false
  @Published public private(set) var teamsLoadFailed = false

  public override init() {
    super.init()
    NEListenerHub.shared.addTeamListener(self)
  }

  /// Make a retained Store safe to reuse after logout/login without relying on
  /// process termination to reconstruct it.
  public func prepareForCurrentAccount() {
    ensureAccountScope()
  }

  /// Returns membership only when the joined-team snapshot belongs to the
  /// current account session.  It deliberately does not mutate published state
  /// so SwiftUI can call it while rendering a row.
  public func containsCurrentTeam(_ team: NETeamItem) -> Bool {
    guard scopedAccountId == NEAccountContext.accountId,
          scopedAccountGeneration == NEAccountContext.generation else { return false }
    return teams.contains { $0.id == team.id && $0.teamTypeRaw == team.teamTypeRaw }
  }

  public func containsCurrentTeam(id: String, typeRaw: Int) -> Bool {
    guard scopedAccountId == NEAccountContext.accountId,
          scopedAccountGeneration == NEAccountContext.generation else { return false }
    return teams.contains { $0.id == id && $0.teamTypeRaw == typeRaw }
  }

  public func load() {
    ensureAccountScope()
    teamsGeneration = UUID()
    let generation = teamsGeneration
    let accountId = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    isLoading = true
    isLoadingTeams = true
    teamsLoadFailed = false
    NIMSDK.shared().v2TeamService.getJoinedTeamList([]) { [weak self] teams in
      let mapped = (teams ?? []).map(Self.map).filter { NETeamSupportPolicy.supportsTeamType(raw: $0.teamTypeRaw) }
      NSLog("[NETeamStore] teams count=\(mapped.count) first=\(mapped.first?.id ?? "-") type=\(mapped.first?.teamTypeRaw ?? -1)")
      Task { @MainActor in
        guard let self, self.teamsGeneration == generation, NEAccountContext.accountId == accountId, NEAccountContext.generation == sessionGeneration else { return }
        self.teams = mapped
        self.teamSnapshots = Dictionary(uniqueKeysWithValues: mapped.map { ("\($0.teamTypeRaw)|\($0.id)", $0) })
        for team in mapped { NEProfileResolver.shared.cacheTeam(team) }
        self.isLoading = false
        self.isLoadingTeams = false
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        guard let self, self.teamsGeneration == generation, NEAccountContext.accountId == accountId, NEAccountContext.generation == sessionGeneration else { return }
        self.isLoading = false
        self.isLoadingTeams = false
        self.teamsLoadFailed = true
      }
    }
  }

  public func search(keyword: String) {
    ensureAccountScope()
    search(keyword: keyword, local: { query in
      return await withCheckedContinuation { continuation in
        NIMSDK.shared().v2TeamService.searchTeam(byKeyword: query) { teams in
          continuation.resume(returning: (teams ?? []).map(Self.map).filter { NETeamSupportPolicy.supportsTeamType(raw: $0.teamTypeRaw) })
        } failure: { _ in continuation.resume(returning: nil) }
      }
    }, cloud: { query in
      return await withCheckedContinuation { continuation in
        NIMSDK.shared().v2TeamService.getTeamInfo(fromCloud: query, teamType: .TEAM_TYPE_NORMAL) { team in
          let mapped = Self.map(team)
          continuation.resume(returning: NETeamSupportPolicy.supportsTeamType(raw: mapped.teamTypeRaw) ? .found(mapped) : .notFound)
        } failure: { error in
          continuation.resume(returning: Int(error.code) == 108404 ? .notFound : .failed)
        }
      }
    })
  }

  /// Keep the real SDK pipeline injectable for ordering checks, without a second Store.
  func search(keyword: String, local: @escaping (String) async -> [NETeamItem]?,
              cloud: @escaping (String) async -> NETeamSearchCloudResult) {
    ensureAccountScope()
    let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    cancelSearch()
    searchQuery = query
    searchFailed = false
    guard !query.isEmpty else {
      searchResults = []
      searchResultsKeyword = ""
      return
    }
    isSearching = true
    let generation = searchGeneration
    let accountId = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    Task { @MainActor [weak self] in
      let localResult = await local(query)
      guard let self, self.searchGeneration == generation, NEAccountContext.accountId == accountId, NEAccountContext.generation == sessionGeneration else { return }
      var found = (localResult ?? []).filter { NETeamSupportPolicy.supportsTeamType(raw: $0.teamTypeRaw) }
      var failed = localResult == nil
      // The join-group entry searches an exact ID in the cloud, including unjoined teams.
      if query.allSatisfy({ $0.isNumber }) {
        let cloudResult = await cloud(query)
        guard self.searchGeneration == generation, NEAccountContext.accountId == accountId, NEAccountContext.generation == sessionGeneration else { return }
        switch cloudResult {
        case .found(let item) where NETeamSupportPolicy.supportsTeamType(raw: item.teamTypeRaw):
          found.removeAll { $0.id == item.id && $0.teamTypeRaw == item.teamTypeRaw }
          found.insert(item, at: 0)
          failed = false
        case .found, .notFound:
          failed = false
        case .failed:
          failed = true
        }
      }
      // A failed lookup may retain the previous committed result. Its keyword
      // still identifies that snapshot, so the page cannot open it for a new query.
      if !failed || !found.isEmpty {
        self.searchResultsKeyword = query
        self.searchResults = found
      }
      self.searchFailed = failed
      self.isSearching = false
      if failed { NEToast.show(NEL10n.text("common_failed")) }
    }
  }

  public func cancelSearch() {
    searchGeneration = UUID()
    if isSearching { isSearching = false }
  }

  /// SwiftUI can deliver onChange after onSubmit for the same text. Only an
  /// actual input change may cancel the newly submitted request.
  public func searchInputDidChange(_ value: String) {
    let query = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard query != searchQuery else { return }
    cancelSearch()
    searchFailed = false
    if query.isEmpty {
      searchQuery = ""
      searchResultsKeyword = ""
      searchResults = []
    }
  }

  /// Query candidate membership independently of the first page loaded by the UI.
  public func existingMemberIds(in teamId: String, typeRaw: Int, accountIds: [String]) async -> Set<String>? {
    let ids = Array(Set(accountIds)).filter { !$0.isEmpty }
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    var existing = Set<String>()
    for start in stride(from: 0, to: ids.count, by: 100) {
      let batch = Array(ids[start..<min(start + 100, ids.count)])
      let members: [V2NIMTeamMember]? = await withCheckedContinuation { continuation in
        NIMSDK.shared().v2TeamService.getTeamMemberList(byIds: teamId, teamType: type, accountIds: batch) { members in
          continuation.resume(returning: members)
        } failure: { _ in continuation.resume(returning: nil) }
      }
      guard let members else { return nil }
      existing.formUnion(members.filter(\.inTeam).map(\.accountId))
    }
    return existing
  }

  public static func isSendingBlocked(modeRaw: Int, roleRaw: Int?, individuallyBanned: Bool) -> Bool {
    if individuallyBanned || modeRaw == 3 { return true }
    return modeRaw == 1 && roleRaw == 0
  }

  public static func invalidReason(forErrorCode code: Int) -> NETeamInvalidReason? {
    switch code {
    case 108404: return .unavailable
    case 109404: return .left
    default: return nil
    }
  }

  public func invalidReason(in teamId: String, typeRaw: Int) -> NETeamInvalidReason? {
    guard isMembershipAccountCurrent else { return nil }
    return ownRoleRequests["\(typeRaw)|\(teamId)"]?.invalidReason
  }

  /// Stable across display refreshes and duplicate callbacks; a real rejoin clears it.
  public func invalidEventId(in teamId: String, typeRaw: Int) -> UUID? {
    guard isMembershipAccountCurrent else { return nil }
    return ownRoleRequests["\(typeRaw)|\(teamId)"]?.invalidEventId
  }

  public func isPerformingExit(in teamId: String, typeRaw: Int) -> Bool {
    isMembershipAccountCurrent && voluntaryExitKeys.contains("\(typeRaw)|\(teamId)")
  }

  /// A new explicit page entry may show the historical exit notice again. Listener
  /// refreshes do not clear this suppression while the original exit unwinds UI.
  public func prepareMembershipEntry(teamId: String, typeRaw: Int) {
    ensureMembershipAccount()
    let key = "\(typeRaw)|\(teamId)"
    if exitOperations[key] == nil { voluntaryExitKeys.remove(key) }
  }

  public func resetMembershipState() {
    ownRoleAccountId = nil
    ownRoleAccountGeneration = nil
    ownRoleRequests = [:]
    voluntaryExitKeys = []
    exitOperations = [:]
    mutedTeamIds = []
    membersGeneration = UUID()
    members = []
    membersTeamId = nil
    membersTeamTypeRaw = nil
    membersNextToken = nil
    membersHasMore = false
    isLoadingMembers = false
    membersLoadFailed = false
    activeTeamMutations.removeAll()
    teamSnapshots.removeAll()
  }

  /// Clears every account-owned team snapshot when the app session ends.  Keep
  /// this separate from membership-role reset because role refreshes during a
  /// live session must not discard the joined-team list used by the UI.
  public func resetSessionState() {
    resetMembershipState()
    // This method is also used by the app-level logout reset.  Clear all
    // account-owned group snapshots so the next account cannot inherit the
    // previous account's joined-team routing or search state.
    teamsGeneration = UUID()
    searchGeneration = UUID()
    teams = []
    searchResults = []
    searchResultsKeyword = ""
    searchQuery = ""
    isSearching = false
    searchFailed = false
    isLoading = false
    isLoadingTeams = false
    teamsLoadFailed = false
  }

  private func ensureAccountScope() {
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    guard scopedAccountId != accountId || scopedAccountGeneration != accountGeneration else { return }
    scopedAccountId = accountId
    scopedAccountGeneration = accountGeneration
    resetSessionState()
  }

  private var isMembershipAccountCurrent: Bool {
    ownRoleAccountId != nil && ownRoleAccountId == NEAccountContext.accountId
      && ownRoleAccountGeneration == NEAccountContext.generation
  }

  private func ensureMembershipAccount() {
    ensureAccountScope()
    guard ownRoleAccountId != NEAccountContext.accountId || ownRoleAccountGeneration != NEAccountContext.generation else { return }
    resetMembershipState()
    ownRoleAccountId = NEAccountContext.accountId
    ownRoleAccountGeneration = NEAccountContext.generation
  }

  /// SDK refreshes and role changes enter the same authoritative request path.
  /// A same-ID login after logout must start pending rather than preserve ready.
  func beginOwnRoleRequest(teamId: String, typeRaw: Int, invalidatingKnownRole: Bool) -> UUID? {
    ensureMembershipAccount()
    guard isMembershipAccountCurrent else { return nil }
    let key = "\(typeRaw)|\(teamId)"
    var request = ownRoleRequests[key] ?? NETeamOwnRoleRequest()
    guard let generation = request.begin(invalidatingKnownRole: invalidatingKnownRole) else { return nil }
    ownRoleRequests[key] = request
    return generation
  }

  func applyInvalidation(teamId: String, typeRaw: Int, reason: NETeamInvalidReason) {
    ensureMembershipAccount()
    guard ownRoleAccountId != nil else { return }
    let key = "\(typeRaw)|\(teamId)"
    activeTeamMutations[key] = nil
    var request = ownRoleRequests[key] ?? NETeamOwnRoleRequest()
    request.invalidate(reason: reason)
    ownRoleRequests[key] = request
    mutedTeamIds.remove(teamId)
    clearMembers(teamId: teamId, typeRaw: typeRaw)
  }

  func applyJoined(teamId: String, typeRaw: Int) {
    ensureMembershipAccount()
    guard ownRoleAccountId != nil else { return }
    let key = "\(typeRaw)|\(teamId)"
    activeTeamMutations[key] = nil
    var request = ownRoleRequests[key] ?? NETeamOwnRoleRequest()
    request.markJoined()
    ownRoleRequests[key] = request
    voluntaryExitKeys.remove(key)
    exitOperations[key] = nil
  }

  public func refreshSendPermission(teamId: String, typeRaw: Int, invalidatingKnownRole: Bool = true) {
    refreshMembership(teamId: teamId, typeRaw: typeRaw,
                      invalidatingKnownRole: invalidatingKnownRole, knownTeam: nil)
  }

  private func refreshMembership(teamId: String, typeRaw: Int, invalidatingKnownRole: Bool,
                                 knownTeam: V2NIMTeam?) {
    if let knownTeam {
      guard knownTeam.teamId == teamId, knownTeam.teamType.rawValue == typeRaw else { return }
    }
    guard let generation = beginOwnRoleRequest(teamId: teamId, typeRaw: typeRaw,
                                               invalidatingKnownRole: invalidatingKnownRole), let accountId = NEAccountContext.accountId else { return }
    let accountGeneration = NEAccountContext.generation
    let key = "\(typeRaw)|\(teamId)"
    Task { @MainActor [weak self] in
      guard let self, NEAccountContext.accountId == accountId, NEAccountContext.generation == accountGeneration,
            self.isMembershipAccountCurrent, self.ownRoleRequests[key]?.generation == generation else { return }
      let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
      let infoResult: NETeamMembershipQuery<V2NIMTeam>
      if let knownTeam {
        infoResult = .success(knownTeam)
      } else {
        infoResult = await withCheckedContinuation { continuation in
          NIMSDK.shared().v2TeamService.getTeamInfo(fromCloud: teamId, teamType: type) { team in
            continuation.resume(returning: .success(team))
          } failure: { error in continuation.resume(returning: .failure(Int(error.code))) }
        }
      }
      guard self.ownRoleRequests[key]?.generation == generation, NEAccountContext.accountId == accountId,
            NEAccountContext.generation == accountGeneration, self.isMembershipAccountCurrent else { return }
      let info: V2NIMTeam
      switch infoResult {
      case .failure(let code):
        self.completeOwnRoleRequest(key: key, generation: generation, role: nil,
                                    invalidReason: Self.invalidReason(forErrorCode: code))
        return
      case .success(let team):
        guard team.isValidTeam else {
          self.completeOwnRoleRequest(key: key, generation: generation, role: nil, invalidReason: .unavailable)
          return
        }
        info = team
      }
      let memberResult: NETeamMembershipQuery<[V2NIMTeamMember]> = await withCheckedContinuation { continuation in
        NIMSDK.shared().v2TeamService.getTeamMemberList(byIds: teamId, teamType: type, accountIds: [accountId]) { members in
          continuation.resume(returning: .success(members))
        } failure: { error in continuation.resume(returning: .failure(Int(error.code))) }
      }
      guard self.ownRoleRequests[key]?.generation == generation, NEAccountContext.accountId == accountId,
            NEAccountContext.generation == accountGeneration, self.isMembershipAccountCurrent else { return }
      switch memberResult {
      case .failure(let code):
        self.completeOwnRoleRequest(key: key, generation: generation, role: nil,
                                    invalidReason: Self.invalidReason(forErrorCode: code))
      case .success(let members):
        guard let ownMember = members.first(where: { $0.accountId == accountId }) else {
          self.completeOwnRoleRequest(key: key, generation: generation, role: nil)
          return
        }
        guard ownMember.inTeam else {
          self.completeOwnRoleRequest(key: key, generation: generation, role: nil, invalidReason: .left)
          return
        }
        self.completeOwnRoleRequest(key: key, generation: generation, role: ownMember.memberRole.rawValue, confirmedValid: true)
        self.teamSnapshots[key] = Self.map(info)
        NEProfileResolver.shared.cacheTeam(Self.map(info))
        let blocked = Self.isSendingBlocked(modeRaw: info.chatBannedMode.rawValue,
                                            roleRaw: ownMember.memberRole.rawValue, individuallyBanned: ownMember.chatBanned)
        if blocked { self.mutedTeamIds.insert(teamId) } else { self.mutedTeamIds.remove(teamId) }
      }
    }
  }

  /// Display a recoverable lookup error without treating unknown membership as a role.
  public func ownRoleLoadFailed(in teamId: String, typeRaw: Int) -> Bool {
    guard isMembershipAccountCurrent,
          let request = ownRoleRequests["\(typeRaw)|\(teamId)"], request.invalidReason == nil else { return false }
    return request.state == .failed
  }

  func completeOwnRoleRequest(key: String, generation: UUID, role: Int?, confirmedValid: Bool = false,
                              invalidReason: NETeamInvalidReason? = nil) {
    guard isMembershipAccountCurrent, var request = ownRoleRequests[key],
          request.complete(role: role, generation: generation, confirmedValid: confirmedValid, invalidReason: invalidReason) else { return }
    ownRoleRequests[key] = request
    if request.invalidReason != nil,
       let separator = key.firstIndex(of: "|"), let typeRaw = Int(key[..<separator]) {
      clearMembers(teamId: String(key[key.index(after: separator)...]), typeRaw: typeRaw)
    }
  }

  /// Exact-role state is the only authority when SDK-backed. Ordinary refreshes
  /// keep its known value, while authority changes and failures fail closed.
  public func ownRole(in teamId: String, typeRaw: Int, accountId: String) -> Int? {
    guard isMembershipAccountCurrent, ownRoleAccountId == accountId else { return nil }
    return ownRoleRequests["\(typeRaw)|\(teamId)"]?.state.confirmedRole
  }

  public static func sortedMembers(_ members: [NETeamMemberItem]) -> [NETeamMemberItem] {
    func rank(_ role: Int) -> Int {
      switch role {
      case 1: return 0 // owner
      case 2: return 1 // manager
      default: return 2
      }
    }
    return members.sorted { lhs, rhs in
      let left = rank(lhs.roleRaw)
      let right = rank(rhs.roleRaw)
      if left != right { return left < right }
      if lhs.joinTime != rhs.joinTime { return lhs.joinTime < rhs.joinTime }
      return lhs.accountId < rhs.accountId
    }
  }

  /// A page must enter the published list in global order, before optional profile IO.
  static func mergingMemberPage(_ page: [NETeamMemberItem], into members: [NETeamMemberItem], append: Bool) -> [NETeamMemberItem] {
    var merged = append ? members : []
    var known = Set(merged.map(\.accountId))
    for member in page where known.insert(member.accountId).inserted { merged.append(member) }
    return sortedMembers(merged)
  }

  /// Display grouping is independent of management role; role remains on each row.
  public static func alphabeticalSections(_ members: [NETeamMemberItem]) -> [NETeamMemberSection] {
    let grouped = Dictionary(grouping: members) { NESortKey.firstLetter(for: $0.name) }
    return grouped.keys.sorted { left, right in
      if left == "#" { return false }
      if right == "#" { return true }
      return left < right
    }.map { letter in
      NETeamMemberSection(letter: letter, members: (grouped[letter] ?? []).sorted { left, right in
        let comparison = left.name.localizedCaseInsensitiveCompare(right.name)
        return comparison == .orderedSame ? left.accountId < right.accountId : comparison == .orderedAscending
      })
    }
  }

  public func members(in teamId: String, typeRaw: Int) -> [NETeamMemberItem] {
    guard membersTeamId == teamId, membersTeamTypeRaw == typeRaw else { return [] }
    return members
  }

  /// Loads the first member page only when the shared store has no usable
  /// snapshot.  Detail pages share one store, so entering a child page must
  /// not clear and request the same list again when the parent already loaded
  /// it.
  public func loadMembersIfNeeded(teamId: String, typeRaw: Int) {
    guard membersTeamId != teamId || membersTeamTypeRaw != typeRaw ||
      (!isLoadingMembers && members.isEmpty && !membersLoadFailed) else { return }
    loadMembers(teamId: teamId, typeRaw: typeRaw)
  }

  /// Finds joined teams shared with the specified account.
  public func commonTeams(with accountId: String, completion: @escaping ([NETeamItem]) -> Void) {
    guard !teams.isEmpty else { completion([]); return }
    let group = DispatchGroup()
    let lock = NSLock()
    var result: [NETeamItem] = []
    for team in teams {
      group.enter()
      let type = V2NIMTeamType(rawValue: team.teamTypeRaw) ?? .TEAM_TYPE_NORMAL
      NIMSDK.shared().v2TeamService.getTeamMemberList(byIds: team.id, teamType: type, accountIds: [accountId]) { members in
        if !members.isEmpty {
          lock.lock(); result.append(team); lock.unlock()
        }
        group.leave()
      } failure: { _ in
        group.leave()
      }
    }
    group.notify(queue: .main) { completion(result) }
  }

  /// Finds other teams that share members with the specified team.
  public func commonTeams(memberIds: [String], excluding teamId: String, completion: @escaping ([NETeamItem]) -> Void) {
    let ids = Array(memberIds.prefix(100))
    guard !ids.isEmpty else { completion([]); return }
    let group = DispatchGroup()
    let lock = NSLock()
    var result: [NETeamItem] = []
    for team in teams where team.id != teamId {
      group.enter()
      let type = V2NIMTeamType(rawValue: team.teamTypeRaw) ?? .TEAM_TYPE_NORMAL
      NIMSDK.shared().v2TeamService.getTeamMemberList(byIds: team.id, teamType: type, accountIds: ids) { members in
        if !members.isEmpty { lock.lock(); result.append(team); lock.unlock() }
        group.leave()
      } failure: { _ in group.leave() }
    }
    group.notify(queue: .main) { completion(result) }
  }

  public func loadMembers(teamId: String, typeRaw: Int) {
    let changedTeam = membersTeamId != teamId || membersTeamTypeRaw != typeRaw
    if !changedTeam && isLoadingMembers { return }
    membersGeneration = UUID()
    membersTeamId = teamId
    membersTeamTypeRaw = typeRaw
    if changedTeam { members = [] }
    membersNextToken = nil
    membersHasMore = false
    refreshSendPermission(teamId: teamId, typeRaw: typeRaw, invalidatingKnownRole: false)
    loadMembers(teamId: teamId, typeRaw: typeRaw, nextToken: nil, append: false)
  }

  public func loadMoreMembers(teamId: String, typeRaw: Int) {
    guard membersHasMore, !isLoadingMembers,
          membersTeamId == teamId, membersTeamTypeRaw == typeRaw else { return }
    loadMembers(teamId: teamId, typeRaw: typeRaw, nextToken: membersNextToken, append: true)
  }

  public var membersPagingKey: String {
    "\(membersGeneration.uuidString)|\(membersNextToken ?? "")"
  }

  public func retryMembers(teamId: String, typeRaw: Int) {
    guard !isLoadingMembers else { return }
    if membersTeamId == teamId, membersTeamTypeRaw == typeRaw, membersHasMore {
      loadMoreMembers(teamId: teamId, typeRaw: typeRaw)
    } else {
      loadMembers(teamId: teamId, typeRaw: typeRaw)
    }
  }

  private func loadMembers(teamId: String, typeRaw: Int, nextToken: String?, append: Bool) {
    let generation = membersGeneration
    let accountId = NEAccountContext.accountId
    isLoadingMembers = true
    membersLoadFailed = false
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    let option = V2NIMTeamMemberQueryOption()
    option.limit = 100
    option.roleQueryType = V2NIMTeamMemberRoleQueryType(rawValue: 0)!
    option.direction = V2NIMQueryDirection(rawValue: 0)!
    option.nextToken = nextToken ?? ""
    NIMSDK.shared().v2TeamService.getTeamMemberList(teamId, teamType: type, queryOption: option) { [weak self] result in
      let mapped = (result.memberList ?? []).map { member in
        NETeamMemberItem(
          id: member.accountId,
          accountId: member.accountId,
          name: (member.teamNick?.isEmpty == false ? member.teamNick : member.accountId) ?? member.accountId,
          roleRaw: member.memberRole.rawValue,
          joinTime: member.joinTime,
          teamNick: member.teamNick ?? ""
        )
      }
      NSLog("[NETeamStore] members count=\(result.memberList?.count ?? -1) finished=\(result.finished)")
      Task { @MainActor in
        guard let self, self.membersGeneration == generation, NEAccountContext.accountId == accountId,
              self.membersTeamId == teamId, self.membersTeamTypeRaw == typeRaw else { return }
        guard NETeamMemberPagePolicy.advances(requestToken: nextToken, nextToken: result.nextToken, finished: result.finished) else {
          self.isLoadingMembers = false
          self.membersLoadFailed = true
          return
        }
        self.members = Self.mergingMemberPage(mapped, into: self.members, append: append)
        self.membersNextToken = result.nextToken
        self.membersHasMore = !result.finished
        self.isLoadingMembers = false
        await NEProfileResolver.shared.resolveUsers(self.members.map(\.accountId))
        guard self.membersGeneration == generation, NEAccountContext.accountId == accountId else { return }
        self.members = self.members.map { member in
          NETeamMemberItem(id: member.id, accountId: member.accountId,
                           name: NEProfileResolver.shared.displayName(accountId: member.accountId, teamNick: member.teamNick),
                           roleRaw: member.roleRaw, joinTime: member.joinTime, teamNick: member.teamNick)
        }
      }
    } failure: { [weak self] error in
      NSLog("[NETeamStore] members failed \(error.code) \(error.desc)")
      Task { @MainActor in
        guard let self, self.membersGeneration == generation, NEAccountContext.accountId == accountId else { return }
        self.isLoadingMembers = false
        self.membersLoadFailed = true
      }
    }
  }

  /// Applies a completed role mutation to the already loaded page.  The SDK
  /// listener will reconcile a later authoritative event, but the visible
  /// list should not wait for a second full-page request.
  @discardableResult
  public func applyLoadedMemberRoleChanges(teamId: String, typeRaw: Int,
                                           accountIds: [String], roleRaw: Int) -> Bool {
    guard membersTeamId == teamId, membersTeamTypeRaw == typeRaw else { return false }
    let ids = Set(accountIds)
    var changed = false
    let updatedMembers = members.map { member in
      guard ids.contains(member.accountId), member.roleRaw != roleRaw else { return member }
      changed = true
      return NETeamMemberItem(id: member.id, accountId: member.accountId,
                              name: member.name, roleRaw: roleRaw, joinTime: member.joinTime, teamNick: member.teamNick)
    }
    if changed { members = Self.sortedMembers(updatedMembers) }
    return changed
  }

  @discardableResult
  public func removeLoadedMembers(teamId: String, typeRaw: Int, accountIds: [String]) -> Bool {
    guard membersTeamId == teamId, membersTeamTypeRaw == typeRaw else { return false }
    let ids = Set(accountIds)
    let updated = members.filter { !ids.contains($0.accountId) }
    guard updated.count != members.count else { return false }
    members = updated
    return true
  }

  /// Merges fields changed by a successful settings request into the shared
  /// cache.  Publishing only when a value actually changes prevents a no-op
  /// SDK callback from rebuilding every group-settings section.
  @discardableResult
  public func applyLocalTeamUpdate(teamId: String, typeRaw: Int,
                                   name: String? = nil, avatarURL: URL? = nil,
                                   intro: String? = nil, announcement: String? = nil,
                                   inviteModeRaw: Int? = nil, agreeModeRaw: Int? = nil,
                                   joinModeRaw: Int? = nil, updateInfoModeRaw: Int? = nil,
                                   chatBannedModeRaw: Int? = nil) -> NETeamItem? {
    let key = "\(typeRaw)|\(teamId)"
    guard let current = teams.first(where: { $0.id == teamId && $0.teamTypeRaw == typeRaw })
      ?? teamSnapshots[key] else { return nil }
    let updated = NETeamItem(id: current.id,
                             name: name ?? current.name,
                             avatarURL: avatarURL ?? current.avatarURL,
                             memberCount: current.memberCount,
                             teamTypeRaw: current.teamTypeRaw,
                             intro: intro ?? current.intro,
                             announcement: announcement ?? current.announcement,
                             inviteModeRaw: inviteModeRaw ?? current.inviteModeRaw,
                             agreeModeRaw: agreeModeRaw ?? current.agreeModeRaw,
                             joinModeRaw: joinModeRaw ?? current.joinModeRaw,
                             updateInfoModeRaw: updateInfoModeRaw ?? current.updateInfoModeRaw,
                             chatBannedModeRaw: chatBannedModeRaw ?? current.chatBannedModeRaw,
                             ownerAccountId: current.ownerAccountId,
                             serverExtension: current.serverExtension,
                             memberLimit: current.memberLimit)
    teamSnapshots[key] = updated
    NEProfileResolver.shared.cacheTeam(updated)
    if let index = teams.firstIndex(where: { $0.id == teamId && $0.teamTypeRaw == typeRaw }), teams[index] != updated {
      teams[index] = updated
    }
    return updated
  }

  public func updateModes(
    teamId: String,
    typeRaw: Int,
    inviteModeRaw: Int? = nil,
    agreeModeRaw: Int? = nil,
    joinModeRaw: Int? = nil,
    updateInfoModeRaw: Int? = nil,
    completion: @escaping (Bool) -> Void
  ) {
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    let params = V2NIMUpdateTeamInfoParams()
    if let inviteModeRaw, let value = V2NIMTeamInviteMode(rawValue: inviteModeRaw) {
      params.inviteMode = value
    }
    if let agreeModeRaw, let value = V2NIMTeamAgreeMode(rawValue: agreeModeRaw) {
      params.agreeMode = value
    }
    if let joinModeRaw, let value = V2NIMTeamJoinMode(rawValue: joinModeRaw) {
      params.joinMode = value
    }
    if let updateInfoModeRaw, let value = V2NIMTeamUpdateInfoMode(rawValue: updateInfoModeRaw) {
      params.updateInfoMode = value
    }
    NIMSDK.shared().v2TeamService.updateTeamInfo(teamId, teamType: type, updateTeamInfoParams: params, antispamConfig: nil) {
      completion(true)
    } failure: { _ in
      completion(false)
    }
  }

  @discardableResult
  public func updateAvatar(teamId: String, typeRaw: Int, imageData: Data,
                           completion: @escaping (Bool) -> Void) -> Task<Void, Never>? {
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    return Task { @MainActor in
      guard !Task.isCancelled, let accountId, !accountId.isEmpty, NEAccountContext.accountId == accountId,
            NEAccountContext.generation == accountGeneration,
            self.invalidReason(in: teamId, typeRaw: typeRaw) == nil else {
        completion(false)
        return
      }
      let isAccountCurrent = {
        NEAccountContext.accountId == accountId && NEAccountContext.generation == accountGeneration
      }
      // A detail route can arrive before the joined-team list. Reuse the
      // existing local team query only for that missing snapshot, never query
      // a second role source or reuse an upload-start permission boolean.
      var snapshot = self.teams.first { $0.id == teamId && $0.teamTypeRaw == typeRaw }
      if snapshot == nil { snapshot = await self.team(teamId, typeRaw: typeRaw) }
      do {
        let updated = try await NETeamAvatarUpdatePipeline.run(imageData: imageData,
                                                               isAccountCurrent: isAccountCurrent,
                                                               currentAccess: {
                                                                 guard self.invalidReason(in: teamId, typeRaw: typeRaw) == nil else {
                                                                   return NETeamAccess(team: nil, roleRaw: nil)
                                                                 }
                                                                 let latest = self.teams.first { $0.id == teamId && $0.teamTypeRaw == typeRaw } ?? snapshot
                                                                 return NETeamAccess(team: latest, roleRaw: self.ownRole(in: teamId, typeRaw: typeRaw, accountId: accountId))
                                                               }, upload: { data in
                                                                 let avatarURL = try await NEAvatarUploader.upload(imageData: data)
                                                                 if self.teams.first(where: { $0.id == teamId && $0.teamTypeRaw == typeRaw }) == nil, isAccountCurrent() {
                                                                   snapshot = await self.team(teamId, typeRaw: typeRaw)
                                                                 }
                                                                 return avatarURL
                                                               }, persist: { avatarURL in
                                                                 // No suspension between the pipeline's current permission check
                                                                 // and submitting updateTeamInfo on the MainActor.
                                                                 let params = V2NIMUpdateTeamInfoParams()
                                                                 params.avatar = avatarURL
                                                                 let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
                                                                 return await withCheckedContinuation { continuation in
                                                                   let once = NECallbackContinuation(continuation)
                                                                   NIMSDK.shared().v2TeamService.updateTeamInfo(teamId, teamType: type, updateTeamInfoParams: params, antispamConfig: nil) {
                                                                     once.resume(returning: true)
                                                                   } failure: { _ in once.resume(returning: false) }
                                                                 }
                                                               })
        completion(updated)
      } catch {
        completion(false)
      }
    }
  }

  public func updatePermission(
    teamId: String,
    typeRaw: Int,
    atAll: Bool? = nil,
    topMessage: Bool? = nil,
    completion: @escaping (Bool) -> Void
  ) {
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    let accountId = NEAccountContext.accountId
    NIMSDK.shared().v2TeamService.getTeamInfo(teamId, teamType: type) { team in
      Task { @MainActor in
        guard NEAccountContext.accountId == accountId else { completion(false); return }
        var ext = (try? JSONSerialization.jsonObject(with: Data((team.serverExtension ?? "{}").utf8))) as? [String: Any] ?? [:]
        if let atAll {
          ext["yxAllowAt"] = atAll ? "all" : "manager"
          ext["lastOpt"] = "yxAllowAt"
        }
        if let topMessage {
          ext["yxAllowTop"] = topMessage ? "all" : "manager"
          ext["lastOpt"] = "yxAllowTop"
        }
        let params = V2NIMUpdateTeamInfoParams()
        params.serverExtension = (try? JSONSerialization.data(withJSONObject: ext))
          .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        NIMSDK.shared().v2TeamService.updateTeamInfo(teamId, teamType: type, updateTeamInfoParams: params, antispamConfig: nil) {
          completion(true)
        } failure: { _ in completion(false) }
      }
    } failure: { _ in completion(false) }
  }

  public func setMuteAll(teamId: String, typeRaw: Int, banned: Bool, completion: @escaping (Bool) -> Void) {
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    let mode = V2NIMTeamChatBannedMode(rawValue: banned ? 1 : 0)!
    NIMSDK.shared().v2TeamService.setTeamChatBannedMode(teamId, teamType: type, chatBannedMode: mode) {
      completion(true)
    } failure: { _ in completion(false) }
  }

  public static func creationName(_ name: String, isDiscussion: Bool, memberNames: [String] = []) -> String {
    let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let generated = memberNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }.joined(separator: "、")
    let resolved = normalized.isEmpty ? generated : normalized
    return String((resolved.isEmpty ? NEL10n.text(isDiscussion ? "new_discussion" : "new_group") : resolved).prefix(30))
  }

  public func createTeam(
    name: String,
    inviteeAccountIds: [String],
    isDiscussion: Bool,
    avatarImageData: Data? = nil,
    completion: @escaping (Result<NETeamCreationResult, Error>) -> Void
  ) {
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    let resolvedName = Self.creationName(name, isDiscussion: isDiscussion)
    Task { @MainActor [weak self] in
      guard let accountId, !accountId.isEmpty, NEAccountContext.accountId == accountId,
            NEAccountContext.generation == accountGeneration else {
        completion(.failure(NETeamCreationError.accountChanged))
        return
      }
      let isAccountCurrent = {
        NEAccountContext.accountId == accountId && NEAccountContext.generation == accountGeneration
      }
      let result: V2NIMCreateTeamResult
      do {
        result = try await NETeamCreationPipeline.run(
          avatarImageData: avatarImageData,
          isAccountCurrent: isAccountCurrent,
          upload: { try await NEAvatarUploader.upload(imageData: $0) },
          create: { avatarURL in
            let params = V2NIMCreateTeamParams()
            params.name = resolvedName
            params.avatar = avatarURL
            params.teamType = .TEAM_TYPE_NORMAL
            params.joinMode = .TEAM_JOIN_MODE_FREE
            params.agreeMode = .TEAM_AGREE_MODE_NO_AUTH
            params.updateExtensionMode = .TEAM_UPDATE_EXTENSION_MODE_ALL
            if isDiscussion {
              params.serverExtension = "{\"im_ui_kit_group\":true}"
              params.inviteMode = .TEAM_INVITE_MODE_ALL
              params.updateInfoMode = .TEAM_UPDATE_INFO_MODE_ALL
            }
            let created: Result<V2NIMCreateTeamResult, Error> = await withCheckedContinuation { continuation in
              let once = NECallbackContinuation(continuation)
              NIMSDK.shared().v2TeamService.createTeam(params, inviteeAccountIds: [], postscript: nil, antispamConfig: nil) { result in
                once.resume(returning: .success(result))
              } failure: { error in
                NSLog("[NETeamStore] create failed code=\(error.code)")
                once.resume(returning: .failure(NSError(domain: "NIMSDK", code: Int(error.code), userInfo: [NSLocalizedDescriptionKey: error.desc])))
              }
            }
            return try created.get()
          }
        )
      } catch {
        completion(.failure(error))
        return
      }
      guard let team = result.team, !team.teamId.isEmpty else {
        completion(.failure(NSError(domain: "NETeamStore", code: -1)))
        return
      }
      // Create first, seed an empty local conversation, then invite.
      // An account change stops post-create side effects in the new account.
      let invitees = Array(Set(inviteeAccountIds)).filter { !$0.isEmpty && $0 != accountId }.sorted()
      do {
        let completed = try await NETeamCreationPipeline.finish(isAccountCurrent: isAccountCurrent,
                                                                ensureConversation: {
                                                                  guard let conversationId = V2NIMConversationIdUtil.teamConversationId(team.teamId) else { return false }
                                                                  return await withCheckedContinuation { continuation in
                                                                    let once = NECallbackContinuation(continuation)
                                                                    NIMSDK.shared().v2LocalConversationService.createConversation(conversationId) { _ in
                                                                      once.resume(returning: true)
                                                                    } failure: { error in
                                                                      NSLog("[NETeamStore] create local conversation failed code=\(error.code)")
                                                                      once.resume(returning: false)
                                                                    }
                                                                  }
                                                                }, invite: {
                                                                  guard !invitees.isEmpty else { return [] }
                                                                  return await withCheckedContinuation { continuation in
                                                                    let once = NECallbackContinuation(continuation)
                                                                    NIMSDK.shared().v2TeamService.inviteMember(team.teamId, teamType: team.teamType,
                                                                                                               inviteeAccountIds: invitees, postscript: nil) { failed in
                                                                      once.resume(returning: failed)
                                                                    } failure: { error in
                                                                      NSLog("[NETeamStore] create invite failed code=\(error.code)")
                                                                      once.resume(returning: invitees)
                                                                    }
                                                                  }
                                                                }, complete: { conversationCreated, failedIds in
                                                                  NETeamCreationResult(teamId: team.teamId, failedInviteeAccountIds: failedIds, localConversationCreated: conversationCreated)
                                                                })
        guard isAccountCurrent() else { completion(.failure(NETeamCreationError.accountChanged)); return }
        self?.load()
        guard isAccountCurrent() else { completion(.failure(NETeamCreationError.accountChanged)); return }
        // Failures after creation still return the created ID, avoiding duplicate groups.
        completion(.success(completed))
      } catch {
        completion(.failure(error))
      }
    }
  }

  /// Starts a join request for a non-member from team search results.
  public func applyJoin(teamId: String, typeRaw: Int, postscript: String = "", completion: @escaping (Bool) -> Void) {
    applyJoinWithOutcome(teamId: teamId, typeRaw: typeRaw, postscript: postscript) { outcome in
      completion(outcome != .failed)
    }
  }

  public func applyJoinWithOutcome(teamId: String, typeRaw: Int, postscript: String = "", completion: @escaping (NETeamJoinOutcome) -> Void) {
    guard NETeamSupportPolicy.supportsTeamType(raw: typeRaw) else { completion(.failed); return }
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    NIMSDK.shared().v2TeamService.applyJoinTeam(teamId, teamType: type, postscript: postscript) { [weak self] team in
      Task { @MainActor in
        guard let self else { completion(.failed); return }
        if team.isValidTeam { self.load(); completion(.joined); return }
        guard let accountId = NEAccountContext.accountId,
              let joined = await self.existingMemberIds(in: teamId, typeRaw: typeRaw, accountIds: [accountId]) else {
          completion(.failed)
          return
        }
        if joined.contains(accountId) { self.load(); completion(.joined) }
        else { completion(.pendingApproval) }
      }
    } failure: { _ in
      Task { @MainActor in completion(.failed) }
    }
  }

  public func invite(teamId: String, typeRaw: Int, accountIds: [String], completion: @escaping (Bool) -> Void) {
    guard !accountIds.isEmpty else {
      completion(false)
      return
    }
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    NIMSDK.shared().v2TeamService.inviteMember(teamId, teamType: type, inviteeAccountIds: accountIds, postscript: "") { failedIds in
      Task { @MainActor in completion(failedIds.isEmpty) }
    } failure: { _ in
      Task { @MainActor in completion(false) }
    }
  }

  public func kick(teamId: String, typeRaw: Int, accountId: String, completion: @escaping (Bool) -> Void) {
    guard let request = beginTeamMutation(teamId: teamId, typeRaw: typeRaw, accountIds: [accountId],
                                          changingToRole: nil) else { completion(false); return }
    // beginTeamMutation only accepts the supported normal-group type.
    NIMSDK.shared().v2TeamService.kickMember(teamId, teamType: .TEAM_TYPE_NORMAL, memberAccountIds: [accountId]) { [weak self] in
      Task { @MainActor in self?.completeTeamMutation(request, success: true, completion: completion) }
    } failure: { [weak self] _ in
      Task { @MainActor in self?.completeTeamMutation(request, success: false, completion: completion) }
    }
  }

  public func setRole(teamId: String, typeRaw: Int, accountId: String, roleRaw: Int, completion: @escaping (Bool) -> Void) {
    setRoles(teamId: teamId, typeRaw: typeRaw, accountIds: [accountId], roleRaw: roleRaw, completion: completion)
  }

  /// The selected batch is changed with one SDK call. Its callback has no
  /// per-account result, so callers must preserve the whole selection on failure.
  public func setRoles(teamId: String, typeRaw: Int, accountIds: [String], roleRaw: Int, completion: @escaping (Bool) -> Void) {
    let ids = Array(Set(accountIds)).sorted()
    guard let request = beginTeamMutation(teamId: teamId, typeRaw: typeRaw, accountIds: ids,
                                          changingToRole: roleRaw) else { completion(false); return }
    guard let role = V2NIMTeamMemberRole(rawValue: roleRaw) else {
      completeTeamMutation(request, success: false, completion: completion)
      return
    }
    NIMSDK.shared().v2TeamService.updateTeamMemberRole(teamId, teamType: .TEAM_TYPE_NORMAL, memberAccountIds: ids, memberRole: role) { [weak self] in
      Task { @MainActor in self?.completeTeamMutation(request, success: true, completion: completion) }
    } failure: { [weak self] _ in
      Task { @MainActor in self?.completeTeamMutation(request, success: false, completion: completion) }
    }
  }

  /// Only current local authority is consulted between confirmation and SDK
  /// submission.  Unknown, paged-out, removed or changed targets fail closed;
  /// the SDK remains the final permission authority for concurrent server edits.
  private func beginTeamMutation(teamId: String, typeRaw: Int, accountIds: [String],
                                 changingToRole roleRaw: Int?) -> TeamMutationRequest? {
    ensureMembershipAccount()
    guard let actorId = NEAccountContext.accountId, !actorId.isEmpty,
          NETeamSupportPolicy.supportsTeamType(raw: typeRaw), !teamId.isEmpty,
          invalidReason(in: teamId, typeRaw: typeRaw) == nil,
          let actorRole = ownRole(in: teamId, typeRaw: typeRaw, accountId: actorId),
          let team = teams.first(where: { $0.id == teamId && $0.teamTypeRaw == typeRaw })
          ?? teamSnapshots["\(typeRaw)|\(teamId)"],
          Self.permitsTeamMutation(team: team, actorId: actorId, actorRole: actorRole,
                                   targets: members(in: teamId, typeRaw: typeRaw), accountIds: accountIds,
                                   changingToRole: roleRaw) else { return nil }
    let key = "\(typeRaw)|\(teamId)"
    guard activeTeamMutations[key] == nil else { return nil }
    let request = TeamMutationRequest(operationId: UUID(), key: key, accountId: actorId,
                                      accountGeneration: NEAccountContext.generation, teamId: teamId, typeRaw: typeRaw,
                                      allowedActorRoles: roleRaw == nil ? Set([1, 2]) : Set([1]),
                                      targetAccountIds: accountIds, targetRoleRaw: roleRaw)
    activeTeamMutations[key] = request.operationId
    return request
  }

  /// Shared with focused policy tests; a partial batch is never submitted.
  static func permitsTeamMutation(team: NETeamItem, actorId: String, actorRole: Int?,
                                  targets: [NETeamMemberItem], accountIds: [String], changingToRole roleRaw: Int?) -> Bool {
    let access = NETeamAccess(team: team, roleRaw: actorRole)
    guard NETeamSupportPolicy.supportsTeamType(raw: team.teamTypeRaw), !team.isDiscussion,
          !actorId.isEmpty, !team.ownerAccountId.isEmpty, !accountIds.isEmpty,
          accountIds.allSatisfy({ !$0.isEmpty && $0 != actorId }) else { return false }
    let members = Dictionary(targets.map { ($0.accountId, $0) }, uniquingKeysWith: { _, new in new })
    if let roleRaw {
      guard [0, 2].contains(roleRaw), access.canManageAdmins else { return false }
      let previousRole = roleRaw == 2 ? 0 : 2
      return accountIds.allSatisfy { id in
        id != team.ownerAccountId && members[id]?.roleRaw == previousRole
      }
    }
    guard access.canManage else { return false }
    return accountIds.allSatisfy { id in
      guard id != team.ownerAccountId, let target = members[id], [0, 2].contains(target.roleRaw) else { return false }
      return actorRole == 1 || target.roleRaw == 0
    }
  }

  private func completeTeamMutation(_ request: TeamMutationRequest, success: Bool,
                                    completion: (Bool) -> Void) {
    guard activeTeamMutations[request.key] == request.operationId else { return }
    activeTeamMutations[request.key] = nil
    guard NEAccountContext.accountId == request.accountId,
          NEAccountContext.generation == request.accountGeneration else { return }
    guard invalidReason(in: request.teamId, typeRaw: request.typeRaw) == nil,
          let role = ownRole(in: request.teamId, typeRaw: request.typeRaw, accountId: request.accountId),
          request.allowedActorRoles.contains(role) else {
      completion(false)
      return
    }
    if success {
      if let roleRaw = request.targetRoleRaw {
        _ = applyLoadedMemberRoleChanges(teamId: request.teamId, typeRaw: request.typeRaw,
                                         accountIds: request.targetAccountIds, roleRaw: roleRaw)
      } else {
        _ = removeLoadedMembers(teamId: request.teamId, typeRaw: request.typeRaw,
                                accountIds: request.targetAccountIds)
      }
    }
    completion(success)
  }

  public func updateInfo(teamId: String, typeRaw: Int, name: String?, intro: String?, announcement: String? = nil, completion: @escaping (Bool) -> Void) {
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    let params = V2NIMUpdateTeamInfoParams()
    if let name { params.name = name }
    if let intro { params.intro = intro }
    if let announcement { params.announcement = announcement }
    NIMSDK.shared().v2TeamService.updateTeamInfo(teamId, teamType: type, updateTeamInfoParams: params, antispamConfig: nil) {
      completion(true)
    } failure: { _ in
      completion(false)
    }
  }

  public func updateMyNick(teamId: String, typeRaw: Int, accountId: String, nick: String, completion: @escaping (Bool) -> Void) {
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    NIMSDK.shared().v2TeamService.updateTeamMemberNick(teamId, teamType: type, accountId: accountId, teamNick: nick) {
      completion(true)
    } failure: { _ in
      completion(false)
    }
  }

  public func updatePermissions(
    teamId: String,
    typeRaw: Int,
    inviteModeRaw: Int,
    updateInfoModeRaw: Int,
    agreeModeRaw: Int,
    completion: @escaping (Bool) -> Void
  ) {
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    let params = V2NIMUpdateTeamInfoParams()
    params.inviteMode = V2NIMTeamInviteMode(rawValue: inviteModeRaw) ?? .TEAM_INVITE_MODE_MANAGER
    params.updateInfoMode = V2NIMTeamUpdateInfoMode(rawValue: updateInfoModeRaw) ?? .TEAM_UPDATE_INFO_MODE_MANAGER
    params.agreeMode = V2NIMTeamAgreeMode(rawValue: agreeModeRaw) ?? .TEAM_AGREE_MODE_AUTH
    NIMSDK.shared().v2TeamService.updateTeamInfo(teamId, teamType: type, updateTeamInfoParams: params, antispamConfig: nil) {
      DispatchQueue.main.async { completion(true) }
    } failure: { _ in
      DispatchQueue.main.async { completion(false) }
    }
  }

  func voluntaryExitCompletion(teamId: String, typeRaw: Int, reason: NETeamInvalidReason,
                               completion: @escaping (Bool) -> Void) -> (Bool) -> Void {
    ensureMembershipAccount()
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    let key = "\(typeRaw)|\(teamId)"
    let operation = UUID()
    exitOperations[key] = operation
    voluntaryExitKeys.insert(key)
    return { [weak self] succeeded in
      Task { @MainActor in
        guard let self, NEAccountContext.accountId == accountId, NEAccountContext.generation == accountGeneration,
              self.isMembershipAccountCurrent,
              self.exitOperations[key] == operation else { return }
        self.exitOperations[key] = nil
        if succeeded {
          self.applyInvalidation(teamId: teamId, typeRaw: typeRaw, reason: reason)
        } else {
          self.voluntaryExitKeys.remove(key)
        }
        completion(succeeded)
      }
    }
  }

  public func leave(teamId: String, typeRaw: Int, completion: @escaping (Bool) -> Void) {
    Task { @MainActor [weak self] in
      guard let self, let accountId = NEAccountContext.accountId else { completion(false); return }
      guard let info = await self.team(teamId, typeRaw: typeRaw) else {
        NEToast.show(NEL10n.text("common_failed")); completion(false); return
      }
      guard NEAccountContext.accountId == accountId else { completion(false); return }
      guard info.isDiscussion, info.ownerAccountId == accountId else {
        self.leaveNormally(teamId: teamId, typeRaw: typeRaw, completion: completion)
        return
      }
      let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
      guard let members = await self.allMembers(teamId: teamId, type: type) else {
        NEToast.show(NEL10n.text("common_failed")); completion(false); return
      }
      guard NEAccountContext.accountId == accountId else { completion(false); return }
      let aiUsers: [V2NIMAIUser]? = await withCheckedContinuation { continuation in
        NIMSDK.shared().v2AIService.getAIUserList { users in
          continuation.resume(returning: users ?? [])
        } failure: { _ in continuation.resume(returning: nil) }
      }
      guard NEAccountContext.accountId == accountId else { completion(false); return }
      guard let aiUsers else { NEToast.show(NEL10n.text("common_failed")); completion(false); return }
      let bots = Set(aiUsers.compactMap(\.accountId))
      if let successor = Self.successorAccountId(members, owner: info.ownerAccountId, excludedAccountIds: bots) {
        let finish = self.voluntaryExitCompletion(teamId: teamId, typeRaw: typeRaw, reason: .left, completion: completion)
        NIMSDK.shared().v2TeamService.transferTeamOwner(teamId, teamType: type, accountId: successor, leave: true) {
          finish(true)
        } failure: { _ in
          Task { @MainActor in NEToast.show(NEL10n.text("common_failed")); finish(false) }
        }
      } else {
        self.dismiss(teamId: teamId, typeRaw: typeRaw, completion: completion)
      }
    }
  }

  public static func successorAccountId(_ members: [NETeamMemberItem], owner: String, excludedAccountIds: Set<String>) -> String? {
    members.enumerated().filter { $0.element.accountId != owner && !excludedAccountIds.contains($0.element.accountId) }
      .sorted { lhs, rhs in
        lhs.element.joinTime == rhs.element.joinTime ? lhs.offset < rhs.offset : lhs.element.joinTime < rhs.element.joinTime
      }.first?.element.accountId
  }

  private func leaveNormally(teamId: String, typeRaw: Int, completion: @escaping (Bool) -> Void) {
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    let finish = voluntaryExitCompletion(teamId: teamId, typeRaw: typeRaw, reason: .left, completion: completion)
    NIMSDK.shared().v2TeamService.leaveTeam(teamId, teamType: type) {
      finish(true)
    } failure: { _ in
      Task { @MainActor in NEToast.show(NEL10n.text("common_failed")); finish(false) }
    }
  }

  private func allMembers(teamId: String, type: V2NIMTeamType) async -> [NETeamMemberItem]? {
    var members: [NETeamMemberItem] = []
    var token = ""
    var visited = Set<String>()
    while true {
      let option = V2NIMTeamMemberQueryOption()
      option.limit = 100
      option.roleQueryType = V2NIMTeamMemberRoleQueryType(rawValue: 0)!
      option.direction = .QUERY_DIRECTION_DESC
      option.nextToken = token
      let result: V2NIMTeamMemberListResult? = await withCheckedContinuation { continuation in
        NIMSDK.shared().v2TeamService.getTeamMemberList(teamId, teamType: type, queryOption: option) { result in
          continuation.resume(returning: result)
        } failure: { _ in continuation.resume(returning: nil) }
      }
      guard let result else { return nil }
      members.append(contentsOf: (result.memberList ?? []).map {
        NETeamMemberItem(id: $0.accountId, accountId: $0.accountId, name: $0.teamNick ?? $0.accountId,
                         roleRaw: $0.memberRole.rawValue, joinTime: $0.joinTime)
      })
      if result.finished { return members }
      token = result.nextToken ?? ""
      guard !token.isEmpty, visited.insert(token).inserted else { return nil }
    }
  }

  public func dismiss(teamId: String, typeRaw: Int, completion: @escaping (Bool) -> Void) {
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    let finish = voluntaryExitCompletion(teamId: teamId, typeRaw: typeRaw, reason: .dismissed, completion: completion)
    NIMSDK.shared().v2TeamService.dismissTeam(teamId, teamType: type) {
      finish(true)
    } failure: { _ in
      Task { @MainActor in
        NEToast.show(NEL10n.text("common_failed"))
        finish(false)
      }
    }
  }

  /// nil means the cloud check failed; do not treat a network failure as a dissolved group.
  public func validTeam(_ teamId: String, typeRaw: Int) async -> Bool? {
    ensureAccountScope()
    return await withCheckedContinuation { (continuation: CheckedContinuation<Bool?, Never>) in
      let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
      NIMSDK.shared().v2TeamService.getTeamInfo(fromCloud: teamId, teamType: type) { team in
        continuation.resume(returning: team.isValidTeam)
      } failure: { _ in
        continuation.resume(returning: nil)
      }
    }
  }

  public func team(_ teamId: String, typeRaw: Int) async -> NETeamItem? {
    ensureAccountScope()
    guard NETeamSupportPolicy.supportsTeamType(raw: typeRaw) else { return nil }
    let accountId = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    let item: NETeamItem? = await withCheckedContinuation { continuation in
      let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
      NIMSDK.shared().v2TeamService.getTeamInfo(teamId, teamType: type) { team in
        continuation.resume(returning: Self.map(team))
      } failure: { _ in
        continuation.resume(returning: nil)
      }
    }
    guard NEAccountContext.accountId == accountId, NEAccountContext.generation == sessionGeneration else { return nil }
    if let item {
      teamSnapshots["\(typeRaw)|\(teamId)"] = item
      NEProfileResolver.shared.cacheTeam(item)
    }
    if let item, let index = teams.firstIndex(where: { $0.id == teamId && $0.teamTypeRaw == typeRaw }), teams[index] != item {
      teams[index] = item
    }
    return item
  }

  private static func map(_ team: V2NIMTeam) -> NETeamItem {
    NETeamItem(
      id: team.teamId,
      name: team.name,
      avatarURL: {
        guard let avatar = team.avatar, !avatar.isEmpty else { return nil }
        return URL(string: avatar)
      }(),
      memberCount: team.memberCount,
      teamTypeRaw: team.teamType.rawValue,
      intro: team.intro ?? "",
      announcement: team.announcement ?? "",
      inviteModeRaw: team.inviteMode.rawValue,
      agreeModeRaw: team.agreeMode.rawValue,
      joinModeRaw: team.joinMode.rawValue,
      updateInfoModeRaw: team.updateInfoMode.rawValue,
      chatBannedModeRaw: team.chatBannedMode.rawValue,
      ownerAccountId: team.ownerAccountId,
      serverExtension: team.serverExtension ?? "",
      memberLimit: team.memberLimit
    )
  }

  private func clearMembers(teamId: String, typeRaw: Int) {
    guard membersTeamId == teamId, membersTeamTypeRaw == typeRaw else { return }
    membersGeneration = UUID()
    members = []
    membersNextToken = nil
    membersHasMore = false
    isLoadingMembers = false
    membersLoadFailed = false
  }

}


extension NETeamStore: V2NIMTeamListener {
  public func onTeamCreated(_ team: V2NIMTeam) { load() }
  public func onTeamDismissed(_ team: V2NIMTeam) {
    applyInvalidation(teamId: team.teamId, typeRaw: team.teamType.rawValue, reason: .dismissed)
    load()
  }
  public func onTeamJoined(_ team: V2NIMTeam) {
    applyJoined(teamId: team.teamId, typeRaw: team.teamType.rawValue)
    load()
    refreshSendPermission(teamId: team.teamId, typeRaw: team.teamType.rawValue, invalidatingKnownRole: false)
  }
  public func onTeamLeft(_ team: V2NIMTeam, isKicked: Bool) {
    applyInvalidation(teamId: team.teamId, typeRaw: team.teamType.rawValue, reason: isKicked ? .kicked : .left)
    load()
  }
  public func onTeamInfoUpdated(_ team: V2NIMTeam) {
    let mapped = Self.map(team)
    let key = "\(team.teamType.rawValue)|\(team.teamId)"
    let previous = teamSnapshots[key]
    teamSnapshots[key] = mapped
    NEProfileResolver.shared.cacheTeam(mapped)
    // A duplicate SDK callback for the same snapshot must not invalidate a
    // pending list request or rebuild all group settings sections.
    if previous == mapped { return }
    if let index = teams.firstIndex(where: { $0.id == team.teamId && $0.teamTypeRaw == team.teamType.rawValue }) {
      if teams[index] != mapped {
        teamsGeneration = UUID()
        isLoading = false
        isLoadingTeams = false
        teamsLoadFailed = false
        teams[index] = mapped
      }
    } else {
      load()
    }
    // A cloud lookup itself can publish this event. Consume its already-current
    // team instead of starting another cloud lookup and invalidating it forever.
    refreshMembership(teamId: team.teamId, typeRaw: team.teamType.rawValue,
                      invalidatingKnownRole: true, knownTeam: team)
  }
  public func onTeamMemberJoined(_ teamMembers: [V2NIMTeamMember]) {
    let ownMemberships = teamMembers.filter { $0.accountId == NEAccountContext.accountId }
    for member in ownMemberships {
      applyJoined(teamId: member.teamId, typeRaw: member.teamType.rawValue)
    }
    refreshCurrentMembers(affected: teamMembers)
    load()
    // If no member list is open, the generic list refresh above does not query
    // our role. Always restore it after the last authoritative join event;
    // an already-pending exact-role request is shared rather than restarted.
    for member in ownMemberships {
      refreshSendPermission(teamId: member.teamId, typeRaw: member.teamType.rawValue, invalidatingKnownRole: false)
    }
  }
  public func onTeamMemberKicked(_ operatorAccountId: String, teamMembers: [V2NIMTeamMember]) {
    let ownMemberships = teamMembers.filter { $0.accountId == NEAccountContext.accountId }
    for member in ownMemberships {
      applyInvalidation(teamId: member.teamId, typeRaw: member.teamType.rawValue, reason: .kicked)
    }
    for member in teamMembers {
      _ = removeLoadedMembers(teamId: member.teamId, typeRaw: member.teamType.rawValue,
                              accountIds: [member.accountId])
    }
    load()
  }
  public func onTeamMemberLeft(_ teamMembers: [V2NIMTeamMember]) {
    let ownMemberships = teamMembers.filter { $0.accountId == NEAccountContext.accountId }
    for member in ownMemberships {
      applyInvalidation(teamId: member.teamId, typeRaw: member.teamType.rawValue, reason: .left)
    }
    for member in teamMembers {
      _ = removeLoadedMembers(teamId: member.teamId, typeRaw: member.teamType.rawValue,
                              accountIds: [member.accountId])
    }
    load()
  }
  public func onTeamMemberInfoUpdated(_ teamMembers: [V2NIMTeamMember]) {
    updateCurrentMembers(affected: teamMembers)
    for member in teamMembers where member.accountId == NEAccountContext.accountId {
      // Role changes for the current account alter every permission-gated
      // entry point, even when this group's member list is already visible.
      refreshSendPermission(teamId: member.teamId, typeRaw: member.teamType.rawValue)
    }
  }

  private func refreshCurrentMembers(affected: [V2NIMTeamMember]) {
    guard let teamId = membersTeamId, let typeRaw = membersTeamTypeRaw,
          affected.contains(where: { $0.teamId == teamId && $0.teamType.rawValue == typeRaw }) else { return }
    if affected.contains(where: { $0.accountId == NEAccountContext.accountId }) {
      refreshSendPermission(teamId: teamId, typeRaw: typeRaw)
    }
    // A join can introduce an account that is not in the currently loaded
    // page.  Role/nickname updates are merged in place by
    // `updateCurrentMembers` and do not need a network reload.
    if !updateCurrentMembers(affected: affected) {
      loadMembers(teamId: teamId, typeRaw: typeRaw)
    }
  }

  /// Reconciles SDK member-info callbacks with the visible page.  Returning
  /// false means that at least one affected member is not in the loaded page,
  /// which is the only case where a follow-up query is useful (for joins).
  @discardableResult
  private func updateCurrentMembers(affected: [V2NIMTeamMember]) -> Bool {
    guard let teamId = membersTeamId, let typeRaw = membersTeamTypeRaw,
          !members.isEmpty else { return false }
    let matching = affected.filter { $0.teamId == teamId && $0.teamType.rawValue == typeRaw }
    guard !matching.isEmpty else { return true }
    let updates = Dictionary(uniqueKeysWithValues: matching.map { member in
      (member.accountId, NETeamMemberItem(id: member.accountId, accountId: member.accountId,
                                          name: NEProfileResolver.shared.displayName(accountId: member.accountId, teamNick: member.teamNick ?? ""),
                                          roleRaw: member.memberRole.rawValue, joinTime: member.joinTime, teamNick: member.teamNick ?? ""))
    })
    var changed = false
    var known = Set<String>()
    let updatedMembers = members.map { current in
      guard let updated = updates[current.accountId] else { return current }
      known.insert(current.accountId)
      guard current != updated else { return current }
      changed = true
      return updated
    }
    if changed { members = Self.sortedMembers(updatedMembers) }
    return matching.allSatisfy { known.contains($0.accountId) }
  }


}
