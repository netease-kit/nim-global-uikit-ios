import Combine
import Foundation
import UIKit
import NIMSDK

public struct NEUserDisplayProfile: Equatable {
  public let accountId: String
  public let name: String
  public let alias: String
  public let avatarURL: URL?
}

public struct NETeamDisplayProfile: Equatable {
  public let teamId: String
  public let typeRaw: Int
  public let name: String
  public let avatarURL: URL?
}

/// Shared presentation cache for friends, non-friends, conversation headers and group members.
/// SDK entities remain in Core; every page projects names/avatars from this same cache.
@MainActor
public final class NEProfileResolver: NSObject, ObservableObject {
  public static let shared = NEProfileResolver()
  @Published public private(set) var userProfiles: [String: NEUserDisplayProfile] = [:]
  @Published public private(set) var teamProfiles: [String: NETeamDisplayProfile] = [:]
  private var accountId: String?
  private var generation = UUID()
  private var aliases: [String: String] = [:]
  private var aliasesLoaded = false
  private var aliasTask: Task<Void, Never>?
  private var userTasks: [String: Task<Void, Never>] = [:]
  private var userRevisions: [String: UUID] = [:]
  private var teamRevisions: [String: UUID] = [:]
  private var teamRequestTokens: [String: UUID] = [:]
  private(set) var cachedSDKUsers: [String: V2NIMUser] = [:]

  public override init() {
    super.init()
    accountId = NEAccountContext.accountId
    NEListenerHub.shared.addUserListener(self)
    NEListenerHub.shared.addTeamListener(self)
  }

  func resetAccountIfNeeded() {
    guard accountId != NEAccountContext.accountId else { return }
    accountId = NEAccountContext.accountId
    generation = UUID()
    aliasTask?.cancel(); aliasTask = nil
    userTasks.values.forEach { $0.cancel() }; userTasks = [:]
    userProfiles = [:]; teamProfiles = [:]; aliases = [:]; aliasesLoaded = false; userRevisions = [:]; teamRevisions = [:]; teamRequestTokens = [:]
    cachedSDKUsers = [:]
  }

  public func displayName(accountId: String, teamNick: String? = nil, showAlias: Bool = true) -> String {
    let profile = self.profile(accountId: accountId)
    return Self.preferredName(accountId: accountId, nickname: profile?.name, alias: profile?.alias,
                              teamNick: teamNick, showAlias: showAlias)
  }

  public static func preferredName(accountId: String, nickname: String?, alias: String?, teamNick: String? = nil, showAlias: Bool = true) -> String {
    if showAlias, let alias, !alias.isEmpty { return alias }
    if let teamNick, !teamNick.isEmpty { return teamNick }
    if let nickname, !nickname.isEmpty { return nickname }
    return accountId
  }

  /// Distinguishes an unresolved user from an authoritative profile with no avatar.
  public func profile(accountId: String) -> NEUserDisplayProfile? {
    guard self.accountId == NEAccountContext.accountId else { return nil }
    return userProfiles[accountId]
  }

  public func avatarURL(accountId: String) -> URL? {
    profile(accountId: accountId)?.avatarURL
  }
  public func teamName(teamId: String, typeRaw: Int) -> String {
    guard accountId == NEAccountContext.accountId else { return teamId }
    return teamProfiles[Self.teamKey(teamId, typeRaw)]?.name ?? teamId
  }
  public func teamAvatarURL(teamId: String, typeRaw: Int) -> URL? {
    guard accountId == NEAccountContext.accountId else { return nil }
    return teamProfiles[Self.teamKey(teamId, typeRaw)]?.avatarURL
  }
  public func cacheTeam(_ team: NETeamItem) {
    resetAccountIfNeeded()
    let key = Self.teamKey(team.id, team.teamTypeRaw)
    let profile = NETeamDisplayProfile(
      teamId: team.id, typeRaw: team.teamTypeRaw, name: team.name.isEmpty ? team.id : team.name, avatarURL: team.avatarURL)
    guard teamProfiles[key] != profile else { return }
    teamRevisions[key] = UUID()
    teamProfiles[key] = profile
  }
  private static func teamKey(_ teamId: String, _ type: Int) -> String { "\(type)|\(teamId)" }

  public func resolveUsers(_ accountIds: [String], force: Bool = false) async {
    resetAccountIfNeeded()
    await resolveAliases()
    let requestedGeneration = generation
    let ids = Set(accountIds.filter { !$0.isEmpty })
    let pending = Set(ids.filter { force || cachedSDKUsers[$0] == nil || cachedSDKUsers[$0]?.name?.isEmpty != false })
    let fresh = Array(pending.filter { userTasks[$0] == nil })
    for start in stride(from: 0, to: fresh.count, by: 100) {
      let batch = Array(fresh[start..<min(start + 100, fresh.count)])
      let revisions = userRevisions
      let task = Task { @MainActor [weak self] in
        let users: [V2NIMUser]? = await withCheckedContinuation { continuation in
          NIMSDK.shared().v2UserService.getUserList(fromCloud: batch) { users in
            continuation.resume(returning: users)
          } failure: { _ in continuation.resume(returning: nil) }
        }
        guard let self, self.generation == requestedGeneration, !Task.isCancelled else { return }
        if let users {
          self.cacheUsers(users.filter { user in
            guard let id = user.accountId else { return false }
            return self.userRevisions[id] == revisions[id]
          })
        }
        for id in batch { self.userTasks[id] = nil }
      }
      for id in batch { userTasks[id] = task }
    }
    let tasks = pending.compactMap { userTasks[$0] }
    for task in tasks { await task.value }
  }

  public func resolveTeam(teamId: String, typeRaw: Int, force: Bool = false) async {
    resetAccountIfNeeded()
    guard force || teamProfiles[Self.teamKey(teamId, typeRaw)] == nil else { return }
    let requestedGeneration = generation
    let key = Self.teamKey(teamId, typeRaw)
    let revision = teamRevisions[key]
    let token = UUID()
    teamRequestTokens[key] = token
    let type = V2NIMTeamType(rawValue: typeRaw) ?? .TEAM_TYPE_NORMAL
    let team: V2NIMTeam? = await withCheckedContinuation { continuation in
      NIMSDK.shared().v2TeamService.getTeamInfo(fromCloud: teamId, teamType: type) { team in
        continuation.resume(returning: team)
      } failure: { _ in continuation.resume(returning: nil) }
    }
    guard generation == requestedGeneration, teamRequestTokens[key] == token,
          teamRevisions[key] == revision, let team else { return }
    cacheSDKTeam(team, authoritative: false)
  }

  func cacheFriends(_ friends: [V2NIMFriend]) {
    resetAccountIfNeeded()
    aliases = Dictionary(friends.compactMap { friend in
      guard let id = friend.accountId, let alias = friend.alias, !alias.isEmpty else { return nil }
      return (id, alias)
    }, uniquingKeysWith: { _, new in new })
    aliasesLoaded = true
    cacheUsers(friends.compactMap(\.userProfile), replaceExisting: false)
    for (id, user) in cachedSDKUsers { project(user, accountId: id) }
  }

  func cacheUsers(_ users: [V2NIMUser], replaceExisting: Bool = true) {
    resetAccountIfNeeded()
    for user in users {
      guard let id = user.accountId, !id.isEmpty else { continue }
      if replaceExisting || cachedSDKUsers[id] == nil { cachedSDKUsers[id] = user }
      if let current = cachedSDKUsers[id] { project(current, accountId: id) }
    }
  }

  private func project(_ user: V2NIMUser, accountId: String) {
    let profile = NEUserDisplayProfile(accountId: accountId, name: user.name ?? "",
                                       alias: aliases[accountId] ?? "", avatarURL: user.avatar.flatMap { $0.isEmpty ? nil : URL(string: $0) })
    if userProfiles[accountId] != profile { userProfiles[accountId] = profile }
  }

  private func resolveAliases() async {
    guard !aliasesLoaded else { return }
    if let aliasTask { await aliasTask.value; return }
    let requestedGeneration = generation
    let task = Task { @MainActor [weak self] in
      let friends: [V2NIMFriend]? = await withCheckedContinuation { continuation in
        NIMSDK.shared().v2FriendService.getFriendList { friends in continuation.resume(returning: friends ?? []) }
          failure: { _ in continuation.resume(returning: nil) }
      }
      guard let self, self.generation == requestedGeneration, !Task.isCancelled else { return }
      if let friends { self.cacheFriends(friends) }
      self.aliasTask = nil
    }
    aliasTask = task
    await task.value
  }

  private func cacheSDKTeam(_ team: V2NIMTeam, authoritative: Bool = true) {
    if authoritative { teamRevisions[Self.teamKey(team.teamId, team.teamType.rawValue)] = UUID() }
    teamProfiles[Self.teamKey(team.teamId, team.teamType.rawValue)] = NETeamDisplayProfile(teamId: team.teamId,
                                                                                           typeRaw: team.teamType.rawValue, name: team.name.isEmpty ? team.teamId : team.name,
                                                                                           avatarURL: team.avatar.flatMap { $0.isEmpty ? nil : URL(string: $0) })
  }
}

extension NEProfileResolver: V2NIMUserListener {
  nonisolated public func onUserProfileChanged(_ users: [V2NIMUser]) {
    Task { @MainActor in
      resetAccountIfNeeded()
      for user in users { if let id = user.accountId { userRevisions[id] = UUID() } }
      cacheUsers(users)
    }
  }
  nonisolated public func onBlockListAdded(_ user: V2NIMUser) {
    Task { @MainActor in cacheUsers([user]) }
  }
  // Block-list membership belongs to NEContactStore, not the profile presentation cache.
  nonisolated public func onBlockListRemoved(_ accountId: String) {}
}
extension NEProfileResolver: V2NIMTeamListener {
  nonisolated public func onTeamInfoUpdated(_ team: V2NIMTeam) {
    Task { @MainActor in resetAccountIfNeeded(); cacheSDKTeam(team) }
  }
  nonisolated public func onTeamCreated(_ team: V2NIMTeam) {
    Task { @MainActor in resetAccountIfNeeded(); cacheSDKTeam(team) }
  }
  nonisolated public func onTeamJoined(_ team: V2NIMTeam) {
    Task { @MainActor in resetAccountIfNeeded(); cacheSDKTeam(team) }
  }
}
