import Combine
import Foundation
import NIMSDK

public struct NEContactItem: Identifiable, Equatable {
  public let id: String
  public let accountId: String
  public var name: String
  public var avatarURL: URL?
  public var isOnline: Bool
  public var sign: String
  public var email: String
  public var birthday: String
  public var mobile: String
  public var gender: Int

  public init(
    id: String,
    accountId: String,
    name: String,
    avatarURL: URL? = nil,
    isOnline: Bool = false,
    sign: String = "",
    email: String = "",
    birthday: String = "",
    mobile: String = "",
    gender: Int = 0
  ) {
    self.id = id
    self.accountId = accountId
    self.name = name
    self.avatarURL = avatarURL
    self.isOnline = isOnline
    self.sign = sign
    self.email = email
    self.birthday = birthday
    self.mobile = mobile
    self.gender = gender
  }

  public var sortLetter: String {
    NESortKey.contactLetter(for: name)
  }
}

public struct NEVerificationItem: Identifiable, Equatable {
  public let id: String
  public let accountId: String
  public let name: String
  public let message: String
  public let statusText: String
  public let timestamp: TimeInterval
  public let isPending: Bool
  public let isUnread: Bool
  public var rawIDs: [String] = []
  public var representativeRawID: String = ""
  public var totalCount: Int = 1
  public var unreadCount: Int = 0
}

public struct NETeamApplicationItem: Identifiable, Equatable {
  public let id: String
  public let teamId: String
  public let fromAccountId: String
  public let postscript: String
  public let statusRaw: Int
  public let timestamp: TimeInterval
  public let isPending: Bool
  public let isUnread: Bool
  public var teamTypeRaw: Int = 1
  public var actionTypeRaw: Int = 0
  public var targetAccountId: String? = nil
  public var rawIDs: [String] = []
  public var representativeRawID: String = ""
  public var totalCount: Int = 1
  public var unreadCount: Int = 0
  public var isInvitation: Bool { actionTypeRaw == 2 || actionTypeRaw == 3 }
}

/// Value-only grouping. SDK objects remain keyed by their original server identity.
enum NEVerificationGrouping {
  struct Record {
    let rawID: String
    let key: [String]
    let timestamp: TimeInterval
    let isUnread: Bool
  }
  struct Group {
    let id: String
    let rawIDs: [String]
    let representativeRawID: String
    let totalCount: Int
    let unreadCount: Int
  }
  static func friendKey(applicant: String, recipient: String, status: Int) -> [String] {
    ["friend", applicant, recipient, String(status)]
  }
  static func teamKey(type: Int, team: String, operatorId: String, target: String, action: Int, status: Int) -> [String] {
    // Target isolation prevents one inviter's requests for different recipients merging.
    ["team", String(type), team, operatorId, target, String(action), String(status)]
  }
  static func identity(_ key: [String]) -> String {
    String(data: try! JSONEncoder().encode(key), encoding: .utf8)!
  }
  static func project(_ records: [Record]) -> [Group] {
    // A repeated raw ID is one record; newest timestamp wins deterministically.
    let unique = Dictionary(records.map { ($0.rawID, $0) }, uniquingKeysWith: { a, b in
      if a.timestamp != b.timestamp { return a.timestamp > b.timestamp ? a : b }
      let left = identity(a.key), right = identity(b.key)
      if left != right { return left < right ? a : b }
      return Record(rawID: a.rawID, key: a.key, timestamp: a.timestamp, isUnread: a.isUnread || b.isUnread)
    })
    return Dictionary(grouping: unique.values, by: { identity($0.key) }).map { id, values in
      let ordered = values.sorted { $0.timestamp == $1.timestamp ? $0.rawID < $1.rawID : $0.timestamp > $1.timestamp }
      return Group(id: id, rawIDs: ordered.map(\.rawID), representativeRawID: ordered[0].rawID,
                   totalCount: ordered.count, unreadCount: ordered.filter(\.isUnread).count)
    }.sorted { a, b in
      let left = unique[a.representativeRawID]!.timestamp, right = unique[b.representativeRawID]!.timestamp
      return left == right ? a.id < b.id : left > right
    }
  }
}

struct NEContactVerificationTransport {
  var markFriendRead: (V2NIMFriendAddApplication, @escaping () -> Void, @escaping () -> Void) -> Void
  var markTeamRead: (V2NIMTeamJoinActionInfo, @escaping () -> Void, @escaping () -> Void) -> Void
  var handleFriend: (V2NIMFriendAddApplication, Bool, @escaping () -> Void, @escaping () -> Void) -> Void
  var handleTeam: (V2NIMTeamJoinActionInfo, Bool, @escaping () -> Void, @escaping () -> Void) -> Void
  var queryFriendApplications: ((V2NIMFriendAddApplicationQueryOption,
                                 @escaping (V2NIMFriendAddApplicationResult) -> Void,
                                 @escaping () -> Void) -> Void)? = nil
}

public struct NEContactSection: Identifiable, Equatable {
  public let letter: String
  public var items: [NEContactItem]
  public var id: String { letter }

  public init(letter: String, items: [NEContactItem]) {
    self.letter = letter
    self.items = items
  }
}

public enum NESortKey {
  /// The Overseas address book only indexes literal A–Z initials; Chinese and other scripts use #.
  public static func contactLetter(for name: String) -> String {
    guard let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first,
          first.isASCII, first.isLetter else { return "#" }
    return String(first).uppercased()
  }

  /// Maps Chinese names to pinyin initials; English, digits, and other characters map to their letter or # section.
  public static func firstLetter(for name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let first = trimmed.first else { return "#" }
    if first.isLetter, first.isASCII {
      return String(first).uppercased()
    }
    let mutable = NSMutableString(string: trimmed)
    CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
    CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
    if let latinFirst = String(mutable).first, latinFirst.isASCII, latinFirst.isLetter {
      return String(latinFirst).uppercased()
    }
    return "#"
  }
}

/// Demand belongs to a page scope; only the union is reflected in the SDK subscription.
/// Kept value based so paging, duplicate IDs and cross-page ownership can be tested offline.
struct NEOnlineStatusScopes {
  private(set) var owners: [String: Set<String>] = [:]

  var accountIds: Set<String> {
    owners.values.reduce(into: Set<String>()) { $0.formUnion($1) }
  }

  mutating func subscribe(_ accountIds: [String], scope: String) {
    let ids = Set(accountIds.filter { !$0.isEmpty })
    guard !ids.isEmpty else { return }
    owners[scope, default: []].formUnion(ids)
  }

  mutating func unsubscribe(_ accountIds: [String], scope: String) {
    guard var ids = owners[scope] else { return }
    ids.subtract(accountIds)
    if ids.isEmpty { owners.removeValue(forKey: scope) }
    else { owners[scope] = ids }
  }

  mutating func clear(scope: String) { owners.removeValue(forKey: scope) }
  mutating func clear() { owners.removeAll() }

  static func batches(_ accountIds: Set<String>) -> [[String]] {
    let ids = accountIds.filter { !$0.isEmpty }.sorted()
    return stride(from: 0, to: ids.count, by: 100).map { start in
      Array(ids[start..<min(start + 100, ids.count)])
    }
  }
}

/// Presence semantics: leaving one device is not offline
/// while the server still reports another logged-in client.
enum NEOnlinePresenceProjection {
  static func isOnline(statusTypeRaw: Int, serverExtension: String?) -> Bool {
    // V2NIMUserStatusType.LOGIN is 1 in the SDK subscription header.
    if statusTypeRaw == 1 { return true }
    guard let serverExtension,
          let data = serverExtension.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data),
          let dictionary = object as? [String: Any],
          let onlineClients = dictionary["online"] as? [Any] else { return false }
    return !onlineClients.isEmpty
  }
}

/// Contact store for friends, verification unread state, and blacklist; online status is scoped to visible content.
@MainActor
public final class NEContactStore: NSObject, ObservableObject, NEStore {
  @Published public private(set) var items: [NEContactItem] = []
  @Published public private(set) var sections: [NEContactSection] = []
  @Published public private(set) var applicationUnread = 0
  @Published public private(set) var applications: [NEVerificationItem] = []
  @Published public private(set) var blacklist: [NEContactItem] = [] {
    didSet { rebuildVisibleSections() }
  }
  @Published public private(set) var isLoading = false
  @Published public private(set) var teamApplications: [NETeamApplicationItem] = []
  @Published public private(set) var teamApplicationUnread = 0
  @Published public private(set) var isLoadingApplications = false
  @Published public private(set) var applicationsLoadFailed = false
  @Published public private(set) var applicationsHasMore = false
  @Published public private(set) var isLoadingTeamApplications = false
  @Published public private(set) var teamApplicationsLoadFailed = false
  @Published public private(set) var teamApplicationsHasMore = false
  @Published public private(set) var isLoadingBlacklist = false
  @Published public private(set) var blacklistLoadFailed = false
  @Published public private(set) var handlingVerificationIds: Set<String> = []
  @Published public private(set) var verificationReadFailedIds: Set<String> = []
  public var verificationUnreadCount: Int { applicationUnread + teamApplicationUnread }
  private var verificationDefaults = NEUserDefaultsStore.shared
  private struct ReadObservation {
    let account: String?
    let session: UUID
    let generation: UUID
    var friends: [String: Int] = [:]
    var teams: [String: Int] = [:]
  }
  private struct ReadRequest {
    var ids: [String: Int]
    let isTeam: Bool
  }
  private var observations: [String: ReadObservation] = [:]
  private var pendingReadTokens: [String: UUID] = [:]
  private var queuedReadRequests: [String: ReadRequest] = [:]
  private var pendingHandleTokens: [String: UUID] = [:]
  private var failedReadRawIDs: Set<String> = []
  private var loadedFriendRawIDs: Set<String> = []
  private var friendApplicationAliases: [String: String] = [:]
  private var loadedTeamRawIDs: Set<String> = []
  // Membership metadata from the last complete server scan, not another content ledger.
  private var teamCountRawIDs: Set<String>?
  private var friendSemanticFingerprints: [String: String] = [:]
  private var teamSemanticFingerprints: [String: String] = [:]
  private var friendProtectedUnread: [String: String] = [:]
  private var teamReadWatermark: TimeInterval = 0
  private var teamReadFingerprints: [String: String] = [:]
  private var teamLateFingerprints: [String: String] = [:]
  private var verificationTransport: NEContactVerificationTransport?
  private var applicationsRevision = 0
  private var teamApplicationsRevision = 0
  private var applicationVersions: [String: Int] = [:]
  private var teamApplicationVersions: [String: Int] = [:]
  private var applicationsGeneration = UUID()
  private var applicationUnreadGeneration = UUID()
  private var teamApplicationsGeneration = UUID()
  private var teamUnreadTask: Task<Void, Never>?
  private var teamUnreadRefreshPending = false
  private var friendUnreadTask: Task<Void, Never>?
  private var friendUnreadRefreshPending = false
  @Published public private(set) var teamApplicationUnreadLoadFailed = false

  private var rawApplications: [String: V2NIMFriendAddApplication] = [:]
  private var rawTeamApplications: [String: V2NIMTeamJoinActionInfo] = [:]

  private var isStarted = false
  private var verificationScopes: Set<String> = []
  private var unreadScopes: Set<String> = []
  private var hasContactListeners = false
  private var onlineScopes = NEOnlineStatusScopes()
  private var subscribedOnlineIds: Set<String> = []
  private var onlineStates: [String: Bool] = [:]
  private var onlineAccountId: String?
  private var onlineAccountGeneration = NEAccountContext.generation
  private var onlineGeneration = UUID()
  private var onlineSubscriptionTask: Task<Void, Never>?
  private var hasSubscriptionListener = false
  private var onlineNetworkCancellable: AnyCancellable?
  private var onlineRecoveryPending = false
  private var profileCancellable: AnyCancellable?
  private var reloadGeneration = UUID()
  private var blacklistGeneration = UUID()

  public override init() {
    super.init()
    profileCancellable = NEProfileResolver.shared.$userProfiles.sink { [weak self] _ in
      let requestedAccount = NEAccountContext.accountId
      let requestedSessionGeneration = NEAccountContext.generation
      Task { @MainActor in
        guard let self, requestedAccount == NEAccountContext.accountId, requestedSessionGeneration == NEAccountContext.generation else { return }
        // Read the current resolver projection rather than replaying a queued old-account snapshot.
        NEProfileResolver.shared.resetAccountIfNeeded()
        let profiles = NEProfileResolver.shared.userProfiles
        let updated = Self.projectingProfiles(self.items, profiles: profiles)
        if updated != self.items { self.apply(updated) }
        let updatedBlacklist = Self.projectingProfiles(self.blacklist, profiles: profiles)
        if updatedBlacklist != self.blacklist { self.blacklist = updatedBlacklist }
      }
    }
    onlineNetworkCancellable = NENetworkMonitor.shared.$isConnected
      .removeDuplicates()
      .dropFirst()
      .filter { $0 }
      .sink { [weak self] _ in
        Task { @MainActor [weak self] in
          guard let self else { return }
          self.resetOnlineAccountIfNeeded()
          if !self.unreadScopes.isEmpty {
            self.refreshApplicationUnread()
            self.refreshTeamApplicationUnread()
          }
          if self.onlineSubscriptionTask != nil {
            // Preserve this one recovery event if an SDK callback is still in flight.
            self.onlineRecoveryPending = true
          } else {
            self.reconcileOnlineSubscriptions()
          }
        }
      }
  }

  convenience init(verificationTransport: NEContactVerificationTransport, defaults: NEUserDefaultsStore) {
    self.init()
    self.verificationTransport = verificationTransport
    self.verificationDefaults = defaults
  }

  public func start() {
    resetOnlineAccountIfNeeded()
    isStarted = true
    updateContactListeners()
    updateOnlineListener()
    reload()
    loadTeamApplications()
  }

  public func stop() {
    isStarted = false
    updateContactListeners()
    // A conversation or chat may still own status subscriptions after Contacts disappears.
    updateOnlineListener()
  }

  /// Home-level unread ownership is independent of Contacts visibility and read observation.
  /// Repeating an owner refreshes counts without duplicating listener registration.
  public func beginUnreadScope(_ scope: String) {
    resetOnlineAccountIfNeeded()
    unreadScopes.insert(scope)
    updateContactListeners()
    refreshApplicationUnread()
    refreshTeamApplicationUnread()
  }

  public func endUnreadScope(_ scope: String) {
    unreadScopes.remove(scope)
    updateContactListeners()
  }

  public func beginVerificationScope(_ scope: String) {
    resetOnlineAccountIfNeeded()
    verificationScopes.insert(scope)
    updateContactListeners()
  }

  public func endVerificationScope(_ scope: String) {
    commitVerificationRead(scope: scope)
    verificationScopes.remove(scope)
    updateContactListeners()
  }

  private func updateContactListeners() {
    let needsListeners = isStarted || !verificationScopes.isEmpty || !unreadScopes.isEmpty
    guard needsListeners != hasContactListeners else { return }
    hasContactListeners = needsListeners
    if needsListeners {
      NEListenerHub.shared.addFriendListener(self)
      NEListenerHub.shared.addUserListener(self)
      NEListenerHub.shared.addTeamListener(self)
    } else {
      NEListenerHub.shared.removeFriendListener(self)
      NEListenerHub.shared.removeUserListener(self)
      NEListenerHub.shared.removeTeamListener(self)
    }
  }

  public func reload() {
    let request = beginContactReload()
    loadBlacklist()
    let requestedAccount = NEAccountContext.accountId
    NEProfileResolver.shared.resetAccountIfNeeded()
    let cached = NEProfileResolver.shared.cachedSDKUsers
    NIMSDK.shared().v2FriendService.getFriendList { [weak self] friends in
      let friendList = friends ?? []
      Task { @MainActor in
        guard let self, self.acceptsReload(request, accountId: requestedAccount) else { return }
        NEProfileResolver.shared.cacheFriends(friendList)
      }
      let accountIds = friendList.compactMap { $0.accountId }
      guard !accountIds.isEmpty else {
        Task { @MainActor in
          self?.completeContactReload([], request: request, accountId: requestedAccount)
        }
        return
      }
      let missing = accountIds.filter { cached[$0] == nil || cached[$0]?.name?.isEmpty != false }
      let finish: ([String: V2NIMUser]) -> Void = { [weak self] profiles in
        let aliases = Dictionary(uniqueKeysWithValues: friendList.compactMap { friend -> (String, String)? in
          guard let accountId = friend.accountId, let alias = friend.alias, !alias.isEmpty else { return nil }
          return (accountId, alias)
        })
        let mapped: [NEContactItem] = friendList.compactMap { friend in
          guard let accountId = friend.accountId else { return nil }
          let user = profiles[accountId]
          let name = NEProfileResolver.preferredName(accountId: accountId, nickname: user?.name, alias: aliases[accountId])
          return NEContactItem(
            id: accountId,
            accountId: accountId,
            name: name,
            avatarURL: user?.avatar.flatMap(URL.init(string:)),
            isOnline: false,
            sign: user?.sign ?? "",
            email: user?.email ?? "",
            birthday: user?.birthday ?? "",
            mobile: user?.mobile ?? "",
            gender: user?.gender ?? 0
          )
        }
        Task { @MainActor in
          guard let self, self.acceptsReload(request, accountId: requestedAccount) else { return }
          NEProfileResolver.shared.cacheUsers(profiles.values.map { $0 })
          self.completeContactReload(mapped, request: request, accountId: requestedAccount)
        }
      }
      if missing.isEmpty {
        finish(cached)
        return
      }
      NIMSDK.shared().v2UserService.getUserList(missing) { users in
        var profiles: [String: V2NIMUser] = [:]
        for user in users ?? [] {
          if let id = user.accountId { profiles[id] = user }
        }
        finish(cached.merging(profiles) { _, new in new })
      } failure: { [weak self] _ in
        Task { @MainActor in
          guard let self, self.acceptsReload(request, accountId: requestedAccount) else { return }
          self.isLoading = false
          NEToast.show(NEL10n.text("network_error"))
        }
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        guard let self, self.acceptsReload(request, accountId: requestedAccount) else { return }
        self.isLoading = false
        NEToast.show(NEL10n.text("network_error"))
      }
    }

    refreshApplicationUnread()
  }

  internal func beginContactReload() -> UUID {
    resetOnlineAccountIfNeeded()
    isLoading = true
    let request = UUID()
    reloadGeneration = request
    return request
  }

  @discardableResult
  internal func completeContactReload(_ newItems: [NEContactItem], request: UUID, accountId: String?) -> Bool {
    guard acceptsReload(request, accountId: accountId) else { return false }
    apply(newItems)
    isLoading = false
    return true
  }

  private func acceptsReload(_ request: UUID, accountId: String?) -> Bool {
    reloadGeneration == request && NEAccountContext.accountId == accountId && onlineAccountGeneration == NEAccountContext.generation
  }

  public static func makeSections(_ newItems: [NEContactItem], excludingAccountIds: Set<String> = []) -> ([NEContactItem], [NEContactSection]) {
    let sorted = newItems.filter { !excludingAccountIds.contains($0.accountId) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    let grouped = Dictionary(grouping: sorted) { $0.sortLetter }
    let sections = grouped.keys.sorted { lhs, rhs in
      if lhs == "#" { return false }
      if rhs == "#" { return true }
      return lhs < rhs
    }.map { NEContactSection(letter: $0, items: grouped[$0] ?? []) }
    return (sorted, sections)
  }

  static func applyingOnlineStatuses(_ newItems: [NEContactItem], statuses: [String: Bool]) -> [NEContactItem] {
    newItems.map { item in
      var item = item
      if let online = statuses[item.accountId] { item.isOnline = online }
      return item
    }
  }

  private static func projectingProfiles(_ items: [NEContactItem], profiles: [String: NEUserDisplayProfile]) -> [NEContactItem] {
    items.map { original in
      var item = original
      if let profile = profiles[item.accountId] {
        item.name = NEProfileResolver.preferredName(accountId: item.accountId, nickname: profile.name, alias: profile.alias)
        item.avatarURL = profile.avatarURL
      } else {
        item.name = NEProfileResolver.preferredName(accountId: item.accountId, nickname: item.name, alias: nil)
      }
      return item
    }
  }

  private func apply(_ newItems: [NEContactItem]) {
    let (sorted, _) = Self.makeSections(Self.applyingOnlineStatuses(newItems, statuses: onlineStates))
    // Online callbacks can arrive repeatedly with the same status snapshot.
    // Avoid publishing an identical contact array while a list is decelerating;
    // on older iOS releases that invalidation can make LazyVStack recalculate
    // its visible anchor and visibly jump.
    guard sorted != items else { return }
    items = sorted
    rebuildVisibleSections()
  }

  #if DEBUG
    internal func applyForTesting(_ newItems: [NEContactItem]) {
      apply(newItems)
    }
  #endif

  private func rebuildVisibleSections() {
    // Keep friendship identity in items; hiding a blocked friend is a presentation projection.
    let next = Self.makeSections(items, excludingAccountIds: Set(blacklist.map(\.accountId))).1
    guard next != sections else { return }
    sections = next
  }

  public func onlineStatus(for accountId: String) -> Bool? {
    onlineStates[accountId] ?? items.first { $0.accountId == accountId }?.isOnline
  }

  /// Each caller releases only its own page scope. The default preserves existing API callers.
  public func subscribeOnlineStatus(accountIds: [String], scope: String = "legacy") {
    resetOnlineAccountIfNeeded()
    onlineScopes.subscribe(accountIds, scope: scope)
    reconcileOnlineSubscriptions()
  }

  public func unsubscribeOnlineStatus(accountIds: [String], scope: String = "legacy") {
    onlineScopes.unsubscribe(accountIds, scope: scope)
    reconcileOnlineSubscriptions()
  }

  public func clearOnlineStatusSubscriptions(scope: String) {
    onlineScopes.clear(scope: scope)
    reconcileOnlineSubscriptions()
  }

  private func resetOnlineAccountIfNeeded() {
    let accountId = NEAccountContext.accountId
    guard onlineAccountId != accountId || onlineAccountGeneration != NEAccountContext.generation else { return }
    onlineAccountId = accountId
    onlineAccountGeneration = NEAccountContext.generation
    onlineGeneration = UUID()
    reloadGeneration = UUID()
    blacklistGeneration = UUID()
    applicationsGeneration = UUID()
    applicationUnreadGeneration = UUID()
    teamApplicationsGeneration = UUID()
    applications = []; teamApplications = []
    applicationsRevision += 1; teamApplicationsRevision += 1
    friendUnreadTask?.cancel(); friendUnreadTask = nil; friendUnreadRefreshPending = false
    teamUnreadTask?.cancel(); teamUnreadTask = nil; teamUnreadRefreshPending = false
    teamApplicationUnreadLoadFailed = false
    applicationVersions = [:]; teamApplicationVersions = [:]
    handlingVerificationIds = []; verificationReadFailedIds = []
    loadedFriendRawIDs = []; loadedTeamRawIDs = []; teamCountRawIDs = nil; friendProtectedUnread = [:]
    friendApplicationAliases = [:]
    friendSemanticFingerprints = [:]; teamSemanticFingerprints = [:]
    observations = [:]; pendingReadTokens = [:]; queuedReadRequests = [:]; pendingHandleTokens = [:]; failedReadRawIDs = []
    loadTeamReadLedger(account: accountId)
    applicationUnread = 0; teamApplicationUnread = 0
    applicationOffset = 0; teamApplicationOffset = 0
    isLoadingApplications = false; applicationsLoadFailed = false; applicationsHasMore = false
    isLoadingTeamApplications = false; teamApplicationsLoadFailed = false; teamApplicationsHasMore = false
    isLoadingBlacklist = false; blacklistLoadFailed = false
    rawApplications = [:]; rawTeamApplications = [:]
    // A reused Store must not show the previous account while the next request is in flight.
    apply([])
    blacklist = []
    onlineScopes.clear()
    subscribedOnlineIds.removeAll()
    onlineStates.removeAll()
  }

  private func updateOnlineListener() {
    let needsListener = isStarted || !onlineScopes.accountIds.isEmpty
    guard needsListener != hasSubscriptionListener else { return }
    hasSubscriptionListener = needsListener
    if needsListener { NEListenerHub.shared.addSubscribeListener(self) }
    else { NEListenerHub.shared.removeSubscribeListener(self) }
  }

  private func reconcileOnlineSubscriptions() {
    updateOnlineListener()
    guard onlineSubscriptionTask == nil else { return }
    onlineSubscriptionTask = Task { [weak self] in
      guard let self else { return }
      // SDK operations are serialized: an old unsubscribe cannot overtake a new page's subscribe.
      var failedAdds: Set<String> = []
      var failedRemovals: Set<String> = []
      while !Task.isCancelled {
        let desired = self.onlineScopes.accountIds
        let removals = self.subscribedOnlineIds.subtracting(desired).subtracting(failedRemovals)
        let additions = desired.subtracting(self.subscribedOnlineIds).subtracting(failedAdds)
        let removing = !removals.isEmpty
        guard let batch = NEOnlineStatusScopes.batches(removing ? removals : additions).first else { break }
        let generation = self.onlineGeneration
        let failures = await self.performOnlineSubscription(batch, subscribe: !removing)
        guard generation == self.onlineGeneration else {
          failedAdds.removeAll()
          failedRemovals.removeAll()
          continue
        }
        let requested = Set(batch)
        let failed = failures.map { $0.intersection(requested) } ?? requested
        let succeeded = requested.subtracting(failed)
        if removing {
          self.subscribedOnlineIds.subtract(succeeded)
          failedRemovals.formUnion(failed)
        } else {
          self.subscribedOnlineIds.formUnion(succeeded)
          failedAdds.formUnion(failed)
        }
      }
      self.onlineSubscriptionTask = nil
      self.updateOnlineListener()
      if self.onlineRecoveryPending {
        self.onlineRecoveryPending = false
        self.reconcileOnlineSubscriptions()
      }
    }
  }

  /// nil means the complete request failed; otherwise only the returned IDs failed.
  private func performOnlineSubscription(_ accountIds: [String], subscribe: Bool) async -> Set<String>? {
    return await withCheckedContinuation { continuation in
      if subscribe {
        let option = V2NIMSubscribeUserStatusOption()
        option.accountIds = accountIds
        // A stationary page must not expire after 5 minutes.
        option.duration = 30 * 24 * 60 * 60
        option.immediateSync = true
        NIMSDK.shared().v2SubscriptionService.subscribeUserStatus(option) { failedIds in
          continuation.resume(returning: Set(failedIds))
        } failure: { _ in continuation.resume(returning: nil) }
      } else {
        let option = V2NIMUnsubscribeUserStatusOption()
        option.accountIds = accountIds
        NIMSDK.shared().v2SubscriptionService.unsubscribeUserStatus(option) { failedIds in
          continuation.resume(returning: Set(failedIds))
        } failure: { _ in continuation.resume(returning: nil) }
      }
    }
  }

  private var applicationOffset = 0

  public func loadMoreApplications() {
    guard applicationsHasMore, !isLoadingApplications else { return }
    queryApplications(reset: false)
  }

  public func observeApplication(_ item: NEVerificationItem, scope: String) {
    resetOnlineAccountIfNeeded()
    guard verificationScopes.contains(scope) else { return }
    var observed = observations[scope] ?? ReadObservation(account: NEAccountContext.accountId,
                                                          session: NEAccountContext.generation, generation: onlineGeneration)
    for originalID in item.rawIDs.isEmpty ? [item.id] : item.rawIDs {
      let id = canonicalFriendID(originalID)
      guard rawApplications[id] != nil else { continue }
      observed.friends[id] = applicationVersions[id] ?? 0
    }
    observations[scope] = observed
  }

  public func observeTeamApplication(_ item: NETeamApplicationItem, scope: String) {
    resetOnlineAccountIfNeeded()
    guard verificationScopes.contains(scope) else { return }
    var observed = observations[scope] ?? ReadObservation(account: NEAccountContext.accountId,
                                                          session: NEAccountContext.generation, generation: onlineGeneration)
    for id in item.rawIDs.isEmpty ? [item.id] : item.rawIDs where rawTeamApplications[id] != nil {
      observed.teams[id] = teamApplicationVersions[id] ?? 0
    }
    observations[scope] = observed
  }

  public func commitVerificationRead(scope: String) {
    resetOnlineAccountIfNeeded()
    guard let observed = observations.removeValue(forKey: scope), observed.account == NEAccountContext.accountId,
          observed.session == NEAccountContext.generation, observed.generation == onlineGeneration else { return }
    submitRead(observed.friends, isTeam: false)
    submitRead(observed.teams, isTeam: true)
  }

  /// Explicit compatibility APIs; visible rows use observe/commit instead.
  public func markApplicationsRead() { for item in applications where item.isUnread { markApplicationRead(item) } }
  public func markTeamApplicationsRead() { for item in teamApplications where item.isUnread { markTeamApplicationRead(item) } }
  public func markApplicationRead(_ item: NEVerificationItem) {
    resetOnlineAccountIfNeeded()
    let ids = Set((item.rawIDs.isEmpty ? [item.id] : item.rawIDs).map(canonicalFriendID))
    submitRead(Dictionary(uniqueKeysWithValues: ids.map { ($0, applicationVersions[$0] ?? 0) }), isTeam: false)
  }
  public func markTeamApplicationRead(_ item: NETeamApplicationItem) {
    resetOnlineAccountIfNeeded()
    let ids = item.rawIDs.isEmpty ? [item.id] : item.rawIDs
    submitRead(Dictionary(uniqueKeysWithValues: ids.map { ($0, teamApplicationVersions[$0] ?? 0) }), isTeam: true)
  }

  private func teamLedgerKey(_ account: String) -> String {
    "ne.verification.team.read." + NEVerificationGrouping.identity([account])
  }
  private func loadTeamReadLedger(account: String?) {
    let record = account.flatMap { verificationDefaults.object(forKey: teamLedgerKey($0)) as? [String: Any] } ?? [:]
    let value = record["watermark"] as? Double ?? 0
    teamReadWatermark = value.isFinite ? value : 0
    teamReadFingerprints = record["ack"] as? [String: String] ?? [:]
    teamLateFingerprints = record["late"] as? [String: String] ?? [:]
  }
  private func saveTeamReadLedger() {
    guard let account = NEAccountContext.accountId, !account.isEmpty else { return }
    verificationDefaults.set(["watermark": teamReadWatermark, "ack": teamReadFingerprints,
                              "late": teamLateFingerprints] as [String: Any], forKey: teamLedgerKey(account))
  }

  private static func friendOperationKey(_ raw: V2NIMFriendAddApplication) -> String {
    NEVerificationGrouping.identity(["friend", raw.applicantAccountId ?? "", raw.recipientAccountId ?? ""])
  }
  private static func teamOperator(_ raw: V2NIMTeamJoinActionInfo) -> String {
    if !raw.operatorAccountId.isEmpty { return raw.operatorAccountId }
    if !raw.fromAccountId.isEmpty { return raw.fromAccountId }
    return teamApplicationId(raw)
  }
  private static func friendFingerprint(_ raw: V2NIMFriendAddApplication) -> String {
    NEVerificationGrouping.identity([raw.applicantAccountId ?? "", raw.recipientAccountId ?? "",
                                     String(raw.timestamp), String(raw.status.rawValue), raw.postscript ?? ""])
  }
  private static func teamOperationKey(_ raw: V2NIMTeamJoinActionInfo) -> String {
    NEVerificationGrouping.identity(Array(NEVerificationGrouping.teamKey(type: raw.teamType.rawValue,
                                                                         team: raw.teamId, operatorId: teamOperator(raw), target: raw.targetAccountId ?? "",
                                                                         action: raw.actionType.rawValue, status: raw.actionStatus.rawValue).dropLast()))
  }
  private static func teamFingerprint(_ raw: V2NIMTeamJoinActionInfo) -> String {
    NEVerificationGrouping.identity([teamApplicationId(raw), teamOperationKey(raw), String(raw.timestamp),
                                     String(raw.actionStatus.rawValue), String(raw.actionType.rawValue), raw.postscript ?? ""])
  }
  private func teamIsUnread(_ raw: V2NIMTeamJoinActionInfo) -> Bool {
    let id = Self.teamApplicationId(raw), fingerprint = Self.teamFingerprint(raw)
    if teamLateFingerprints[id] == fingerprint { return true }
    if teamReadFingerprints[id] == fingerprint { return false }
    return raw.timestamp.isFinite && raw.timestamp > teamReadWatermark
  }
  private func rebuildVerificationActivity() {
    handlingVerificationIds = Set(applications.filter { item in
      guard let raw = rawApplications[item.representativeRawID] else { return false }
      return pendingHandleTokens[Self.friendOperationKey(raw)] != nil
    }.map(\.id) + teamApplications.filter { item in
      guard let raw = rawTeamApplications[item.representativeRawID] else { return false }
      return pendingHandleTokens[Self.teamOperationKey(raw)] != nil
    }.map(\.id))
    verificationReadFailedIds = Set(applications.filter { !failedReadRawIDs.isDisjoint(with: $0.rawIDs) }.map(\.id)
      + teamApplications.filter { !failedReadRawIDs.isDisjoint(with: $0.rawIDs) }.map(\.id))
  }
  private func submitRead(_ requested: [String: Int], isTeam: Bool) {
    if !isTeam { applyProtectedFriendReads() }
    let requested = isTeam ? requested : canonicalFriendVersions(requested)
    var groups: [String: [String: Int]] = [:]
    for (id, version) in requested {
      if isTeam {
        guard let raw = rawTeamApplications[id], (teamApplicationVersions[id] ?? 0) == version, teamIsUnread(raw) else { continue }
        groups[Self.teamOperationKey(raw), default: [:]][id] = version
      } else {
        guard let raw = rawApplications[id], (applicationVersions[id] ?? 0) == version,
              raw.status == .FRIEND_ADD_APPLICATION_STATUS_INIT, !raw.read else { continue }
        let key = NEVerificationGrouping.identity(["friend-read", raw.applicantAccountId ?? ""])
        groups[key, default: [:]][id] = version
      }
    }
    for (key, ids) in groups {
      if pendingReadTokens[key] != nil {
        var queued = queuedReadRequests[key] ?? ReadRequest(ids: [:], isTeam: isTeam)
        queued.ids.merge(ids, uniquingKeysWith: max)
        queuedReadRequests[key] = queued
      } else { performRead(ids, key: key, isTeam: isTeam) }
    }
  }
  private func performRead(_ ids: [String: Int], key: String, isTeam: Bool) {
    let token = UUID(), account = NEAccountContext.accountId
    let session = NEAccountContext.generation, generation = onlineGeneration
    pendingReadTokens[key] = token
    failedReadRawIDs.subtract(ids.keys)
    rebuildVerificationActivity()
    let finish: (Bool) -> Void = { [weak self] success in
      Task { @MainActor in
        guard let self, account == NEAccountContext.accountId, session == NEAccountContext.generation,
              generation == self.onlineGeneration, self.pendingReadTokens[key] == token else { return }
        self.pendingReadTokens.removeValue(forKey: key)
        let completedIDs = isTeam ? ids : self.canonicalFriendVersions(ids)
        if success {
          if isTeam {
            let unchanged = ids.filter { (self.teamApplicationVersions[$0.key] ?? 0) == $0.value }
            let acknowledged = Set(unchanged.keys)
            // A cutoff never acknowledges unseen records, including older/equal-time arrivals.
            for (id, raw) in self.rawTeamApplications where !acknowledged.contains(id) && self.teamIsUnread(raw) {
              self.teamLateFingerprints[id] = Self.teamFingerprint(raw)
            }
            let cutoff = unchanged.keys.compactMap { self.rawTeamApplications[$0]?.timestamp }.filter(\.isFinite).max() ?? self.teamReadWatermark
            self.teamReadWatermark = max(self.teamReadWatermark, cutoff)
            for id in unchanged.keys {
              guard let raw = self.rawTeamApplications[id] else { continue }
              self.teamReadFingerprints[id] = Self.teamFingerprint(raw)
              self.teamLateFingerprints.removeValue(forKey: id)
              self.touchTeamApplication(id)
            }
            // Ack metadata only needs the boundary; older reads follow the watermark.
            self.teamReadFingerprints = self.teamReadFingerprints.filter { id, _ in
              (self.rawTeamApplications[id]?.timestamp ?? -.infinity) >= self.teamReadWatermark
            }
            self.saveTeamReadLedger()
            self.rebuildTeamApplications()
            self.teamApplicationUnread = self.teamUnreadTotal()
            self.refreshTeamApplicationUnread()
          } else {
            for (id, version) in completedIDs where (self.applicationVersions[id] ?? 0) == version {
              self.rawApplications[id]?.read = true
              self.friendProtectedUnread.removeValue(forKey: id)
              self.touchApplication(id)
            }
            self.rebuildApplications()
            self.refreshApplicationUnread()
          }
        } else {
          let stillCurrent = completedIDs.filter { id, version in
            if isTeam { return self.rawTeamApplications[id] != nil && (self.teamApplicationVersions[id] ?? 0) == version }
            return self.rawApplications[id] != nil && (self.applicationVersions[id] ?? 0) == version
          }
          self.failedReadRawIDs.formUnion(stillCurrent.keys)
        }
        self.rebuildVerificationActivity()
        if let queued = self.queuedReadRequests.removeValue(forKey: key) {
          self.submitRead(queued.ids, isTeam: queued.isTeam)
        }
      }
    }
    if isTeam {
      guard let raw = ids.keys.compactMap({ rawTeamApplications[$0] }).max(by: { $0.timestamp < $1.timestamp }) else {
        pendingReadTokens.removeValue(forKey: key); return
      }
      if let transport = verificationTransport { transport.markTeamRead(raw, { finish(true) }, { finish(false) }) }
      else { NIMSDK.shared().v2TeamService.setTeamJoinActionInfoRead(raw, success: { finish(true) }, failure: { _ in finish(false) }) }
    } else {
      guard let raw = ids.keys.compactMap({ rawApplications[$0] }).max(by: { $0.timestamp < $1.timestamp }) else {
        pendingReadTokens.removeValue(forKey: key); return
      }
      for (id, other) in rawApplications where other.applicantAccountId == raw.applicantAccountId
        && other.status == .FRIEND_ADD_APPLICATION_STATUS_INIT && !other.read {
        if ids[id] != (applicationVersions[id] ?? 0) { friendProtectedUnread[id] = Self.friendFingerprint(other) }
      }
      if let transport = verificationTransport { transport.markFriendRead(raw, { finish(true) }, { finish(false) }) }
      else { NIMSDK.shared().v2FriendService.setAddApplicationReadEx(raw, success: { finish(true) }, failure: { _ in finish(false) }) }
    }
  }

  public func clearApplications() {
    resetOnlineAccountIfNeeded()
    let account = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    let currentGeneration = onlineGeneration
    let revision = applicationsRevision
    if verificationTransport != nil {
      rawApplications = [:]; loadedFriendRawIDs = []; applicationsRevision += 1
      rebuildApplications(); refreshApplicationUnread(); return
    }
    NIMSDK.shared().v2FriendService.clearAllAddApplication { [weak self] in
      Task { @MainActor in
        guard let self, account == NEAccountContext.accountId, sessionGeneration == NEAccountContext.generation, currentGeneration == self.onlineGeneration else { return }
        self.rawApplications = self.rawApplications.filter { (self.applicationVersions[$0.key] ?? 0) > revision }
        self.applicationsRevision += 1
        self.rebuildApplications()
        self.refreshApplicationUnread()
        self.applicationOffset = 0
        self.applicationsGeneration = UUID()
        self.isLoadingApplications = false
        self.applicationsLoadFailed = false
        self.applicationsHasMore = false
      }
    } failure: { _ in
      Task { @MainActor in
        guard account == NEAccountContext.accountId, sessionGeneration == NEAccountContext.generation else { return }
        NEToast.show(NEL10n.text("common_failed"))
      }
    }
  }

  public func clearTeamApplications() {
    resetOnlineAccountIfNeeded()
    let account = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    let currentGeneration = onlineGeneration
    let revision = teamApplicationsRevision
    if verificationTransport != nil {
      rawTeamApplications = [:]; loadedTeamRawIDs = []; teamCountRawIDs = []; teamApplicationsRevision += 1
      teamLateFingerprints = [:]; teamReadFingerprints = [:]; saveTeamReadLedger()
      rebuildTeamApplications(); refreshTeamApplicationUnread(); return
    }
    NIMSDK.shared().v2TeamService.clearAllTeamJoinActionInfo { [weak self] in
      Task { @MainActor in
        guard let self, account == NEAccountContext.accountId, sessionGeneration == NEAccountContext.generation, currentGeneration == self.onlineGeneration else { return }
        self.rawTeamApplications = self.rawTeamApplications.filter { (self.teamApplicationVersions[$0.key] ?? 0) > revision }
        self.teamCountRawIDs = self.teamCountRawIDs.map { $0.intersection(self.rawTeamApplications.keys) }
        self.teamLateFingerprints = self.teamLateFingerprints.filter { self.rawTeamApplications[$0.key] != nil }
        self.teamReadFingerprints = self.teamReadFingerprints.filter { self.rawTeamApplications[$0.key] != nil }
        self.saveTeamReadLedger()
        self.teamApplicationsRevision += 1
        self.rebuildTeamApplications()
        self.refreshTeamApplicationUnread()
        self.teamApplicationOffset = 0
        self.teamApplicationsGeneration = UUID()
        self.isLoadingTeamApplications = false
        self.teamApplicationsLoadFailed = false
        self.teamApplicationsHasMore = false
      }
    } failure: { _ in
      Task { @MainActor in
        guard account == NEAccountContext.accountId, sessionGeneration == NEAccountContext.generation else { return }
        NEToast.show(NEL10n.text("common_failed"))
      }
    }
  }

  public func loadApplications() {
    resetOnlineAccountIfNeeded()
    applicationsGeneration = UUID()
    queryApplications(reset: true)
  }

  private func queryApplications(reset: Bool) {
    let request = applicationsGeneration
    let account = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    let offset = reset ? 0 : applicationOffset
    let revision = applicationsRevision
    isLoadingApplications = true
    applicationsLoadFailed = false
    if let verificationTransport, verificationTransport.queryFriendApplications == nil {
      isLoadingApplications = false; applicationsLoadFailed = false; applicationsHasMore = false
      rebuildApplications(); refreshApplicationUnread(); return
    }
    let option = V2NIMFriendAddApplicationQueryOption()
    option.offset = UInt(offset)
    option.limit = 100
    option.type = .FRIEND_ADD_APPLICATION_TYPE_ALL
    let finish: (V2NIMFriendAddApplicationResult) -> Void = { [weak self] result in
      let infos = result.infos ?? []
      Task { @MainActor in
        guard let self, self.applicationsGeneration == request, account == NEAccountContext.accountId, sessionGeneration == NEAccountContext.generation else { return }
        guard result.finished || Int(result.offset) > offset else {
          self.isLoadingApplications = false
          self.applicationsLoadFailed = true
          return
        }
        if reset {
          self.rawApplications = self.rawApplications.filter { (self.applicationVersions[$0.key] ?? 0) > revision }
          self.loadedFriendRawIDs = self.loadedFriendRawIDs.filter { (self.applicationVersions[$0] ?? 0) > revision }
        }
        for app in infos where Self.project(app) != nil {
          self.mergeFriendSnapshot(app, revision: revision)
          self.loadedFriendRawIDs.insert(self.canonicalFriendID(Self.applicationId(app)))
        }
        self.rebuildApplications()
        self.applicationOffset = Int(result.offset)
        self.applicationsHasMore = !result.finished && Int(result.offset) > offset
        self.refreshApplicationUnread()
        self.isLoadingApplications = false
      }
    }
    let fail: () -> Void = { [weak self] in
      Task { @MainActor in
        guard let self, self.applicationsGeneration == request, account == NEAccountContext.accountId, sessionGeneration == NEAccountContext.generation else { return }
        self.isLoadingApplications = false
        self.applicationsLoadFailed = true
      }
    }
    if let query = verificationTransport?.queryFriendApplications { query(option, finish, fail) }
    else { NIMSDK.shared().v2FriendService.getAddApplicationList(option, success: finish, failure: { _ in fail() }) }
  }

  public func accept(_ item: NEVerificationItem, completion: ((Bool) -> Void)? = nil) {
    handleApplication(item, accept: true, completion: completion)
  }

  public func reject(_ item: NEVerificationItem, completion: ((Bool) -> Void)? = nil) {
    handleApplication(item, accept: false, completion: completion)
  }

  private func handleApplication(_ item: NEVerificationItem, accept: Bool, completion: ((Bool) -> Void)?) {
    resetOnlineAccountIfNeeded()
    let rawID = canonicalFriendID(item.representativeRawID.isEmpty ? item.id : item.representativeRawID)
    guard let raw = rawApplications[rawID], Self.canHandle(raw) else { completion?(false); return }
    let key = Self.friendOperationKey(raw)
    guard pendingHandleTokens[key] == nil else { completion?(false); return }
    let token = UUID(), account = NEAccountContext.accountId
    let session = NEAccountContext.generation, generation = onlineGeneration
    let ids = Set((item.rawIDs.isEmpty ? [rawID] : item.rawIDs).map(canonicalFriendID))
    let versions = Dictionary(uniqueKeysWithValues: ids.compactMap { id -> (String, Int)? in
      guard let value = rawApplications[id], Self.friendOperationKey(value) == key, Self.canHandle(value) else { return nil }
      return (id, applicationVersions[id] ?? 0)
    })
    let applicant = raw.applicantAccountId
    pendingHandleTokens[key] = token
    rebuildVerificationActivity()
    let finish: (Bool) -> Void = { [weak self] success in
      Task { @MainActor in
        guard let self, account == NEAccountContext.accountId, session == NEAccountContext.generation,
              generation == self.onlineGeneration, self.pendingHandleTokens[key] == token else { return }
        self.pendingHandleTokens.removeValue(forKey: key)
        if success {
          let expectedStatus: V2NIMFriendAddApplicationStatus = accept ? .FRIEND_ADD_APPLICATION_STATUS_AGREED : .FRIEND_ADD_APPLICATION_STATUS_REJECED
          for (id, version) in self.canonicalFriendVersions(versions) where (self.applicationVersions[id] ?? 0) == version {
            guard let current = self.rawApplications[id], Self.friendOperationKey(current) == key,
                  current.status == .FRIEND_ADD_APPLICATION_STATUS_INIT || current.status == expectedStatus else { continue }
            if current.status == .FRIEND_ADD_APPLICATION_STATUS_INIT { current.status = expectedStatus }
            self.touchApplication(id)
          }
          if accept, self.verificationTransport == nil {
            self.reload()
            if let applicant, let conversation = V2NIMConversationIdUtil.p2pConversationId(applicant) {
              NEChatSender.sendText(NEL10n.text("let_us_chat"), to: conversation) { sent in
                if !sent { NEToast.show(NEL10n.text("contact_greeting_failed")) }
              }
            }
          }
        } else if raw.status != .FRIEND_ADD_APPLICATION_STATUS_INIT {
          // Identity promotion can replace the SDK object while this request
          // is outstanding. Preserve SDK failure compensation only for the
          // same unchanged semantic request, as for the unpromoted path.
          for (id, version) in self.canonicalFriendVersions(versions) where (self.applicationVersions[id] ?? 0) == version {
            guard let current = self.rawApplications[id], current !== raw,
                  current.status == .FRIEND_ADD_APPLICATION_STATUS_INIT else { continue }
            current.status = raw.status
            self.touchApplication(id)
          }
        }
        // SDK failure compensation may update the passed raw object's status.
        self.rebuildApplications()
        self.refreshApplicationUnread()
        self.rebuildVerificationActivity()
        completion?(success)
      }
    }
    if let transport = verificationTransport { transport.handleFriend(raw, accept, { finish(true) }, { finish(false) }) }
    else if accept { NIMSDK.shared().v2FriendService.accept(raw, success: { finish(true) }, failure: { _ in finish(false) }) }
    else { NIMSDK.shared().v2FriendService.reject(raw, postscript: "", success: { finish(true) }, failure: { _ in finish(false) }) }
  }

  private var teamApplicationOffset = 0

  public func loadMoreTeamApplications() {
    guard teamApplicationsHasMore, !isLoadingTeamApplications else { return }
    queryTeamApplications(reset: false)
  }

  public func loadTeamApplications() {
    resetOnlineAccountIfNeeded()
    teamApplicationsGeneration = UUID()
    queryTeamApplications(reset: true)
    refreshTeamApplicationUnread()
  }

  private func queryTeamApplications(reset: Bool, offsetOverride: Int? = nil, startingRevision: Int? = nil) {
    let request = teamApplicationsGeneration
    let account = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    let offset = offsetOverride ?? (reset ? 0 : teamApplicationOffset)
    let revision = startingRevision ?? teamApplicationsRevision
    isLoadingTeamApplications = true
    teamApplicationsLoadFailed = false
    if verificationTransport != nil {
      isLoadingTeamApplications = false; teamApplicationsLoadFailed = false; teamApplicationsHasMore = false
      rebuildTeamApplications(); refreshTeamApplicationUnread(); return
    }
    let option = V2NIMTeamJoinActionInfoQueryOption()
    option.types = [0, 1, 2, 3].map { NSNumber(value: $0) }
    option.limit = 100
    option.offset = offset
    NIMSDK.shared().v2TeamService.getTeamJoinActionInfoList(option) { [weak self] result in
      let infos = result.infos ?? []
      Task { @MainActor in
        guard let self, self.teamApplicationsGeneration == request, account == NEAccountContext.accountId, sessionGeneration == NEAccountContext.generation else { return }
        guard result.finished || result.offset > offset else {
          self.isLoadingTeamApplications = false
          self.teamApplicationsLoadFailed = true
          return
        }
        if !result.finished && !infos.contains(where: Self.supports) {
          self.queryTeamApplications(reset: reset, offsetOverride: result.offset, startingRevision: revision)
          return
        }
        if reset { self.loadedTeamRawIDs = self.loadedTeamRawIDs.filter { (self.teamApplicationVersions[$0] ?? 0) > revision } }
        for info in infos where Self.supports(info) {
          self.loadedTeamRawIDs.insert(Self.teamApplicationId(info))
          self.mergeTeamSnapshot(info, revision: revision)
        }
        self.rebuildTeamApplications()
        self.teamApplicationOffset = result.offset
        self.teamApplicationsHasMore = !result.finished && result.offset > offset
        self.isLoadingTeamApplications = false
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        guard let self, self.teamApplicationsGeneration == request, account == NEAccountContext.accountId, sessionGeneration == NEAccountContext.generation else { return }
        self.isLoadingTeamApplications = false
        self.teamApplicationsLoadFailed = true
      }
    }
  }

  public func acceptTeamApplication(_ item: NETeamApplicationItem, completion: ((Bool) -> Void)? = nil) {
    handleTeamApplication(item, accept: true, completion: completion)
  }

  public func rejectTeamApplication(_ item: NETeamApplicationItem, completion: ((Bool) -> Void)? = nil) {
    handleTeamApplication(item, accept: false, completion: completion)
  }

  private func handleTeamApplication(_ item: NETeamApplicationItem, accept: Bool, completion: ((Bool) -> Void)?) {
    resetOnlineAccountIfNeeded()
    let rawID = item.representativeRawID.isEmpty ? item.id : item.representativeRawID
    guard let raw = rawTeamApplications[rawID], Self.canHandle(raw) else { completion?(false); return }
    let key = Self.teamOperationKey(raw)
    guard pendingHandleTokens[key] == nil else { completion?(false); return }
    let token = UUID(), account = NEAccountContext.accountId
    let session = NEAccountContext.generation, generation = onlineGeneration
    let ids = item.rawIDs.isEmpty ? [rawID] : item.rawIDs
    let versions = Dictionary(uniqueKeysWithValues: ids.compactMap { id -> (String, Int)? in
      guard let value = rawTeamApplications[id], Self.teamOperationKey(value) == key, Self.canHandle(value) else { return nil }
      return (id, teamApplicationVersions[id] ?? 0)
    })
    pendingHandleTokens[key] = token
    rebuildVerificationActivity()
    let finish: (Bool) -> Void = { [weak self] success in
      Task { @MainActor in
        guard let self, account == NEAccountContext.accountId, session == NEAccountContext.generation,
              generation == self.onlineGeneration, self.pendingHandleTokens[key] == token else { return }
        self.pendingHandleTokens.removeValue(forKey: key)
        if success {
          let expectedStatus: V2NIMTeamJoinActionStatus = accept ? .TEAM_JOIN_ACTION_STATUS_AGREED : .TEAM_JOIN_ACTION_STATUS_REJECTED
          for (id, version) in versions where (self.teamApplicationVersions[id] ?? 0) == version {
            guard let current = self.rawTeamApplications[id], Self.teamOperationKey(current) == key,
                  current.actionStatus == .TEAM_JOIN_ACTION_STATUS_INIT || current.actionStatus == expectedStatus else { continue }
            if current.actionStatus == .TEAM_JOIN_ACTION_STATUS_INIT { current.actionStatus = expectedStatus }
            self.teamReadFingerprints[id] = Self.teamFingerprint(current)
            self.teamLateFingerprints.removeValue(forKey: id)
            self.touchTeamApplication(id)
          }
          self.saveTeamReadLedger()
        }
        // SDK failure compensation may mutate its NSObject before invoking failure.
        // Re-project current raw truth without overwriting any newer event/status.
        self.rebuildTeamApplications()
        self.teamApplicationUnread = self.teamUnreadTotal()
        self.refreshTeamApplicationUnread()
        self.rebuildVerificationActivity()
        completion?(success)
      }
    }
    if let transport = verificationTransport { transport.handleTeam(raw, accept, { finish(true) }, { finish(false) }) }
    else if raw.actionType == .TEAM_JOIN_ACTION_TYPE_INVITATION {
      if accept { NIMSDK.shared().v2TeamService.acceptInvitation(raw, success: { _ in finish(true) }, failure: { _ in finish(false) }) }
      else { NIMSDK.shared().v2TeamService.rejectInvitation(raw, postscript: "", success: { finish(true) }, failure: { _ in finish(false) }) }
    } else {
      if accept { NIMSDK.shared().v2TeamService.acceptJoinApplication(raw, success: { finish(true) }, failure: { _ in finish(false) }) }
      else { NIMSDK.shared().v2TeamService.rejectJoinApplication(raw, postscript: "", success: { finish(true) }, failure: { _ in finish(false) }) }
    }
  }

  public func loadBlacklist() {
    resetOnlineAccountIfNeeded()
    let request = UUID()
    blacklistGeneration = request
    let requestedAccount = NEAccountContext.accountId
    let requestedSessionGeneration = NEAccountContext.generation
    isLoadingBlacklist = true
    blacklistLoadFailed = false
    NIMSDK.shared().v2UserService.getBlockList { [weak self] accountIds in
      Task { @MainActor in
        guard let self, self.blacklistGeneration == request, requestedAccount == NEAccountContext.accountId, requestedSessionGeneration == NEAccountContext.generation else { return }
        let resolver = NEProfileResolver.shared
        // The block-list membership is authoritative even if optional profile lookup fails.
        self.blacklist = accountIds.map { id in
          NEContactItem(id: id, accountId: id, name: resolver.displayName(accountId: id), avatarURL: resolver.avatarURL(accountId: id))
        }
        self.isLoadingBlacklist = false
        await resolver.resolveUsers(accountIds)
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        guard let self, self.blacklistGeneration == request, requestedAccount == NEAccountContext.accountId, requestedSessionGeneration == NEAccountContext.generation else { return }
        self.isLoadingBlacklist = false
        self.blacklistLoadFailed = true
      }
    }
  }

  public func unblock(_ accountId: String, completion: ((Bool) -> Void)? = nil) {
    resetOnlineAccountIfNeeded()
    let requestedAccount = NEAccountContext.accountId
    let requestedSessionGeneration = NEAccountContext.generation
    let requestedGeneration = onlineGeneration
    NIMSDK.shared().v2UserService.removeUser(fromBlockList: accountId) { [weak self] in
      Task { @MainActor in
        guard let self, self.onlineGeneration == requestedGeneration, requestedAccount == NEAccountContext.accountId, requestedSessionGeneration == NEAccountContext.generation else {
          completion?(false)
          return
        }
        self.blacklistGeneration = UUID()
        self.isLoadingBlacklist = false
        self.blacklistLoadFailed = false
        self.blacklist.removeAll { $0.accountId == accountId }
        completion?(true)
      }
    } failure: { _ in
      Task { @MainActor in
        NEToast.show(NEL10n.text("common_failed"))
        completion?(false)
      }
    }
  }

  public func block(_ accountId: String, completion: ((Bool) -> Void)? = nil) {
    resetOnlineAccountIfNeeded()
    let requestedAccount = NEAccountContext.accountId
    let requestedSessionGeneration = NEAccountContext.generation
    let requestedGeneration = onlineGeneration
    NIMSDK.shared().v2UserService.addUser(toBlockList: accountId) { [weak self] in
      Task { @MainActor in
        guard let self, self.onlineGeneration == requestedGeneration, requestedAccount == NEAccountContext.accountId, requestedSessionGeneration == NEAccountContext.generation else {
          completion?(false)
          return
        }
        self.blacklistGeneration = UUID()
        if !self.blacklist.contains(where: { $0.accountId == accountId }) {
          let profile = NEProfileResolver.shared
          let item = self.items.first { $0.accountId == accountId }
            ?? NEContactItem(id: accountId, accountId: accountId, name: profile.displayName(accountId: accountId), avatarURL: profile.avatarURL(accountId: accountId), isOnline: false)
          self.blacklist.append(item)
        }
        self.loadBlacklist()
        completion?(true)
      }
    } failure: { _ in
      Task { @MainActor in
        NEToast.show(NEL10n.text("common_failed"))
        completion?(false)
      }
    }
  }

  public func searchUser(_ accountId: String) async -> NEContactItem? {
    try? await searchUserChecked(accountId)
  }

  /// An empty cloud result differs from a failed request; callers can preserve retry state.
  public func searchUserChecked(_ accountId: String) async throws -> NEContactItem? {
    try await withCheckedThrowingContinuation { continuation in
      NIMSDK.shared().v2UserService.getUserList(fromCloud: [accountId]) { users in
        guard let user = users.first, let accid = user.accountId else {
          continuation.resume(returning: nil)
          return
        }
        continuation.resume(returning: NEContactItem(
          id: accid,
          accountId: accid,
          name: user.name ?? accid,
          avatarURL: {
            guard let avatar = user.avatar, !avatar.isEmpty else { return nil }
            return URL(string: avatar)
          }(),
          isOnline: false,
          sign: user.sign ?? "",
          email: user.email ?? "",
          birthday: user.birthday ?? "",
          mobile: user.mobile ?? "",
          gender: user.gender
        ))
      } failure: { error in continuation.resume(throwing: NSError(domain: "NIMSDK", code: Int(error.code), userInfo: [NSLocalizedDescriptionKey: error.desc])) }
    }
  }

  /// Refreshes friendship explicitly so a cold contact list cannot offer Add to an existing friend.
  /// Query failure is not evidence that the account is a non-friend.
  public func refreshFriendship(for item: NEContactItem) async throws -> Bool {
    return try await refreshFriendship(for: item) {
      let relationships: [String: NSNumber] = try await withCheckedThrowingContinuation { continuation in
        NIMSDK.shared().v2FriendService.checkFriend([item.accountId]) { relationships in
          continuation.resume(returning: relationships)
        } failure: { error in continuation.resume(throwing: error.nserror) }
      }
      guard let isFriend = relationships[item.accountId] else {
        throw NSError(domain: "NEContactStore.Friendship", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "The friendship response did not include the requested account."])
      }
      guard isFriend.boolValue else { return nil }
      let friends: [V2NIMFriend] = try await withCheckedThrowingContinuation { continuation in
        NIMSDK.shared().v2FriendService.getFriendByIds([item.accountId]) { friends in
          continuation.resume(returning: friends)
        } failure: { error in continuation.resume(throwing: error.nserror) }
      }
      guard let friend = friends.first(where: { $0.accountId == item.accountId }) else {
        throw NSError(domain: "NEContactStore.Friendship", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "The friend response did not include the requested account."])
      }
      var refreshed = item
      refreshed.name = NEProfileResolver.preferredName(accountId: item.accountId,
                                                       nickname: friend.userProfile?.name ?? item.name, alias: friend.alias)
      return refreshed
    }
  }

  /// Shared commit boundary for the SDK lookup and offline lifecycle tests.
  internal func refreshFriendship(for item: NEContactItem,
                                  restartReload: ((NEContactStore) -> Void)? = nil,
                                  lookup: () async throws -> NEContactItem?) async throws -> Bool {
    resetOnlineAccountIfNeeded()
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    let relationshipGeneration = reloadGeneration
    let refreshed = try await lookup()
    try Task.checkCancellation()
    guard accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation,
          relationshipGeneration == reloadGeneration else {
      throw CancellationError()
    }
    var updated = items.filter { $0.accountId != item.accountId }
    if let refreshed { updated.append(refreshed) }
    let overlapsReload = isLoading
    if overlapsReload { reloadGeneration = UUID() }
    apply(updated)
    // An older complete snapshot must not overwrite this newer single-account result.
    // Keep the current rows and let one fresh full reload settle the overlapping load.
    if overlapsReload {
      if let restartReload { restartReload(self) }
      else { reload() }
    }
    return refreshed != nil
  }

  public func updateAlias(accountId: String, alias: String, completion: @escaping (Bool) -> Void) {
    resetOnlineAccountIfNeeded()
    let requestedAccount = NEAccountContext.accountId
    let requestedSessionGeneration = NEAccountContext.generation
    let requestedGeneration = onlineGeneration
    let params = V2NIMFriendSetParams()
    params.alias = alias
    NIMSDK.shared().v2FriendService.setFriendInfo(accountId, params: params) { [weak self] in
      NSLog("[NEContactStore] alias updated \(accountId) -> \(alias)")
      Task { @MainActor in
        guard let self, self.onlineGeneration == requestedGeneration, requestedAccount == NEAccountContext.accountId, requestedSessionGeneration == NEAccountContext.generation else {
          completion(false)
          return
        }
        if let index = self.items.firstIndex(where: { $0.accountId == accountId }) {
          self.items[index].name = NEProfileResolver.preferredName(
            accountId: accountId, nickname: NEProfileResolver.shared.userProfiles[accountId]?.name, alias: alias)
          self.apply(self.items)
        }
        self.reload()
        completion(true)
      }
    } failure: { _ in Task { @MainActor in completion(false) } }
  }

  public func addFriend(_ accountId: String, completion: ((Bool) -> Void)? = nil) {
    let params = V2NIMFriendAddParams()
    params.addMode = V2NIMFriendAddMode(rawValue: 2)!
    let account = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    NIMSDK.shared().v2FriendService.addFriend(accountId, params: params) { [weak self] in
      Task { @MainActor in
        guard account == NEAccountContext.accountId, sessionGeneration == NEAccountContext.generation else { completion?(false); return }
        self?.loadApplications()
        completion?(true)
      }
    } failure: { _ in Task { @MainActor in completion?(false) } }
  }

  public func deleteFriend(_ accountId: String, completion: ((Bool) -> Void)? = nil) {
    NIMSDK.shared().v2FriendService.deleteFriend(accountId, params: V2NIMFriendDeleteParams()) { [weak self] in
      Task { @MainActor in
        self?.reload()
        completion?(true)
      }
    } failure: { _ in
      Task { @MainActor in
        NEToast.show(NEL10n.text("common_failed"))
        completion?(false)
      }
    }
  }

  static func applicationId(_ app: V2NIMFriendAddApplication) -> String {
    if let id = app.serverId, !id.isEmpty { return "friend|" + id }
    return fallbackApplicationId(app)
  }

  private static func fallbackApplicationId(_ app: V2NIMFriendAddApplication) -> String {
    "friend|\(app.applicantAccountId ?? "")|\(app.recipientAccountId ?? "")|\(app.timestamp)"
  }

  static func teamApplicationId(_ info: V2NIMTeamJoinActionInfo) -> String {
    if let id = info.serverId as String?, !id.isEmpty { return "team|" + id }
    return "team|\(info.teamType.rawValue)|\(info.teamId)|\(info.actionType.rawValue)|\(info.fromAccountId)|\(info.targetAccountId ?? "")|\(info.timestamp)"
  }

  static func canHandle(_ app: V2NIMFriendAddApplication) -> Bool {
    guard let account = NEAccountContext.accountId, !account.isEmpty else { return false }
    return app.status == .FRIEND_ADD_APPLICATION_STATUS_INIT && app.recipientAccountId == account && app.applicantAccountId != account
  }

  private static func supports(_ info: V2NIMTeamJoinActionInfo) -> Bool {
    NETeamSupportPolicy.supportsTeamType(raw: info.teamType.rawValue)
      && [0, 1, 2, 3].contains(info.actionType.rawValue)
  }

  static func canHandle(_ info: V2NIMTeamJoinActionInfo) -> Bool {
    guard supports(info), [0, 2].contains(info.actionType.rawValue), info.actionStatus == .TEAM_JOIN_ACTION_STATUS_INIT,
          let account = NEAccountContext.accountId, !account.isEmpty else { return false }
    if info.actionType == .TEAM_JOIN_ACTION_TYPE_INVITATION { return info.targetAccountId == account && info.fromAccountId != account }
    return info.fromAccountId != account
  }

  private func touchApplication(_ id: String) {
    if let raw = rawApplications[id] { friendSemanticFingerprints[id] = Self.friendFingerprint(raw) }
    applicationsRevision += 1
    applicationVersions[id] = applicationsRevision
  }

  /// A locally cached historical application may not contain `serverId`,
  /// while a later listener/query payload does. Promote only that exact
  /// participant/timestamp fallback identity; never infer one server id from
  /// another or merge two server-identified requests.
  private func canonicalFriendID(_ id: String) -> String { friendApplicationAliases[id] ?? id }

  private func canonicalFriendVersions(_ versions: [String: Int]) -> [String: Int] {
    Dictionary(versions.map { (canonicalFriendID($0.key), $0.value) }, uniquingKeysWith: max)
  }

  @discardableResult
  private func reconcileFriendFallbackIdentity(for raw: V2NIMFriendAddApplication, serverID: String) -> Bool {
    let fallbackID = Self.fallbackApplicationId(raw)
    guard let server = raw.serverId, !server.isEmpty else {
      // A subsequent cached snapshot can still omit the id. Resolve it only
      // when one unambiguous exact server-backed record already exists.
      if friendApplicationAliases[fallbackID] == nil {
        let matches = rawApplications.filter { id, existing in
          existing.serverId?.isEmpty == false && Self.fallbackApplicationId(existing) == fallbackID
            && Self.friendFingerprint(existing) == Self.friendFingerprint(raw)
            && existing.updateTimestamp == raw.updateTimestamp
        }
        if matches.count == 1 { friendApplicationAliases[fallbackID] = matches.first!.key }
      }
      return false
    }
    guard serverID != fallbackID, friendApplicationAliases[fallbackID] == nil,
          let fallback = rawApplications[fallbackID],
          Self.friendFingerprint(fallback) == Self.friendFingerprint(raw),
          fallback.updateTimestamp == raw.updateTimestamp,
          rawApplications[serverID] == nil else { return false }
    friendApplicationAliases[fallbackID] = serverID
    raw.read = raw.read || fallback.read
    rawApplications.removeValue(forKey: fallbackID)
    rawApplications[serverID] = raw
    if loadedFriendRawIDs.remove(fallbackID) != nil { loadedFriendRawIDs.insert(serverID) }
    if let version = applicationVersions.removeValue(forKey: fallbackID) {
      applicationVersions[serverID] = max(applicationVersions[serverID] ?? 0, version)
    }
    friendSemanticFingerprints.removeValue(forKey: fallbackID)
    friendSemanticFingerprints[serverID] = Self.friendFingerprint(raw)
    if let fingerprint = friendProtectedUnread.removeValue(forKey: fallbackID) {
      friendProtectedUnread[serverID] = fingerprint
    }
    if failedReadRawIDs.remove(fallbackID) != nil { failedReadRawIDs.insert(serverID) }
    for key in observations.keys {
      guard var observation = observations[key], let version = observation.friends.removeValue(forKey: fallbackID) else { continue }
      observation.friends[serverID] = version
      observations[key] = observation
    }
    for key in queuedReadRequests.keys {
      guard var request = queuedReadRequests[key], !request.isTeam,
            let version = request.ids.removeValue(forKey: fallbackID) else { continue }
      request.ids[serverID] = version
      queuedReadRequests[key] = request
    }
    return true
  }

  private func touchTeamApplication(_ id: String) {
    if let raw = rawTeamApplications[id] { teamSemanticFingerprints[id] = Self.teamFingerprint(raw) }
    teamApplicationsRevision += 1
    teamApplicationVersions[id] = teamApplicationsRevision
  }

  static func project(_ app: V2NIMFriendAddApplication) -> NEVerificationItem? {
    guard let account = NEAccountContext.accountId,
          app.applicantAccountId == account || app.recipientAccountId == account else { return nil }
    let outgoing = app.applicantAccountId == account
    guard let peer = outgoing ? app.recipientAccountId : app.applicantAccountId, !peer.isEmpty else { return nil }
    let status: String
    switch app.status {
    case .FRIEND_ADD_APPLICATION_STATUS_INIT: status = NEL10n.text(outgoing ? "status_sent" : "status_pending")
    case .FRIEND_ADD_APPLICATION_STATUS_AGREED, .FRIEND_ADD_APPLICATION_STATUS_DIRECT_ADD: status = NEL10n.text("status_accepted")
    case .FRIEND_ADD_APPLICATION_STATUS_REJECED: status = NEL10n.text("status_rejected")
    case .FRIEND_ADD_APPLICATION_STATUS_EXPIRED: status = NEL10n.text("status_expired")
    default: status = NEL10n.text("status_pending")
    }
    let postscript = app.postscript ?? ""
    return NEVerificationItem(id: applicationId(app), accountId: peer, name: peer,
                              message: postscript.isEmpty ? NEL10n.text(outgoing ? "verification_request_sent" : "verification_request_received") : postscript,
                              statusText: status, timestamp: app.timestamp, isPending: canHandle(app), isUnread: app.status == .FRIEND_ADD_APPLICATION_STATUS_INIT && !app.read,
                              rawIDs: [applicationId(app)], representativeRawID: applicationId(app), totalCount: 1,
                              unreadCount: app.status == .FRIEND_ADD_APPLICATION_STATUS_INIT && !app.read ? 1 : 0)
  }

  private func applyProtectedFriendReads() {
    for (id, fingerprint) in friendProtectedUnread {
      if let raw = rawApplications[id], Self.friendFingerprint(raw) == fingerprint,
         raw.status == .FRIEND_ADD_APPLICATION_STATUS_INIT { raw.read = false }
    }
  }

  private func rebuildApplications() {
    applyProtectedFriendReads()
    let records = rawApplications.compactMap { id, raw -> NEVerificationGrouping.Record? in
      guard Self.project(raw) != nil else { return nil }
      return .init(rawID: id, key: NEVerificationGrouping.friendKey(
        applicant: raw.applicantAccountId ?? "", recipient: raw.recipientAccountId ?? "", status: raw.status.rawValue),
      timestamp: raw.timestamp, isUnread: raw.status == .FRIEND_ADD_APPLICATION_STATUS_INIT && !raw.read)
    }
    applications = NEVerificationGrouping.project(records).filter { !loadedFriendRawIDs.isDisjoint(with: $0.rawIDs) }.compactMap { group in
      guard let raw = rawApplications[group.representativeRawID], let item = Self.project(raw) else { return nil }
      return NEVerificationItem(id: group.id, accountId: item.accountId, name: item.name, message: item.message,
                                statusText: item.statusText, timestamp: item.timestamp, isPending: item.isPending, isUnread: group.unreadCount > 0,
                                rawIDs: group.rawIDs, representativeRawID: group.representativeRawID, totalCount: group.totalCount, unreadCount: group.unreadCount)
    }
    rebuildVerificationActivity()
  }

  private func rebuildTeamApplications() {
    let records = rawTeamApplications.values.filter(Self.supports).map { raw in
      NEVerificationGrouping.Record(rawID: Self.teamApplicationId(raw), key: NEVerificationGrouping.teamKey(
        type: raw.teamType.rawValue, team: raw.teamId, operatorId: Self.teamOperator(raw),
        target: raw.targetAccountId ?? "", action: raw.actionType.rawValue, status: raw.actionStatus.rawValue),
      timestamp: raw.timestamp, isUnread: teamIsUnread(raw))
    }
    teamApplications = NEVerificationGrouping.project(records).filter { !loadedTeamRawIDs.isDisjoint(with: $0.rawIDs) }.compactMap { group in
      guard let raw = rawTeamApplications[group.representativeRawID] else { return nil }
      return NETeamApplicationItem(id: group.id, teamId: raw.teamId, fromAccountId: raw.fromAccountId,
                                   postscript: raw.postscript ?? "", statusRaw: raw.actionStatus.rawValue, timestamp: raw.timestamp,
                                   isPending: Self.canHandle(raw), isUnread: group.unreadCount > 0, teamTypeRaw: raw.teamType.rawValue,
                                   actionTypeRaw: raw.actionType.rawValue, targetAccountId: raw.targetAccountId, rawIDs: group.rawIDs,
                                   representativeRawID: group.representativeRawID, totalCount: group.totalCount, unreadCount: group.unreadCount)
    }
    rebuildVerificationActivity()
  }

  private func mergeFriendSnapshot(_ raw: V2NIMFriendAddApplication, revision: Int) {
    guard Self.project(raw) != nil else { return }
    if reconcileFriendFallbackIdentity(for: raw, serverID: Self.applicationId(raw)) { return }
    let id = canonicalFriendID(Self.applicationId(raw))
    guard (applicationVersions[id] ?? 0) <= revision else { return }
    if let existing = rawApplications[id], existing.updateTimestamp > raw.updateTimestamp
      || (existing.timestamp >= raw.timestamp && existing.status != .FRIEND_ADD_APPLICATION_STATUS_INIT
        && raw.status == .FRIEND_ADD_APPLICATION_STATUS_INIT) { return }
    if friendProtectedUnread[id] == Self.friendFingerprint(raw) { raw.read = false }
    let previous = friendSemanticFingerprints[id]
    rawApplications[id] = raw
    friendSemanticFingerprints[id] = Self.friendFingerprint(raw)
    if let previous, previous != friendSemanticFingerprints[id] { touchApplication(id) }
  }

  private func mergeTeamSnapshot(_ raw: V2NIMTeamJoinActionInfo, revision: Int) {
    guard Self.supports(raw) else { return }
    let id = Self.teamApplicationId(raw)
    guard (teamApplicationVersions[id] ?? 0) <= revision else { return }
    if let existing = rawTeamApplications[id], existing.updateTimestamp > raw.updateTimestamp
      || (existing.timestamp >= raw.timestamp && existing.actionStatus != .TEAM_JOIN_ACTION_STATUS_INIT
        && raw.actionStatus == .TEAM_JOIN_ACTION_STATUS_INIT) { return }
    let previous = teamSemanticFingerprints[id]
    rawTeamApplications[id] = raw
    teamSemanticFingerprints[id] = Self.teamFingerprint(raw)
    if let previous, previous != teamSemanticFingerprints[id] { touchTeamApplication(id) }
  }

  private func refreshApplicationUnread() {
    applyProtectedFriendReads()
    if let verificationTransport, verificationTransport.queryFriendApplications == nil {
      applicationUnread = friendUnreadTotal()
      return
    }
    guard friendUnreadTask == nil else { friendUnreadRefreshPending = true; return }
    let account = NEAccountContext.accountId, session = NEAccountContext.generation
    let generation = onlineGeneration, revision = applicationsRevision
    let requestGeneration = UUID()
    applicationUnreadGeneration = requestGeneration
    friendUnreadTask = Task { @MainActor [weak self] in
      guard let self else { return }
      var offset: UInt = 0, complete = false
      var scanned: [V2NIMFriendAddApplication] = []
      while !Task.isCancelled {
        let option = V2NIMFriendAddApplicationQueryOption()
        option.type = .FRIEND_ADD_APPLICATION_TYPE_ALL
        option.status = []
        option.limit = 100
        option.offset = offset
        let result: V2NIMFriendAddApplicationResult? = await withCheckedContinuation { continuation in
          if let query = self.verificationTransport?.queryFriendApplications {
            query(option, { continuation.resume(returning: $0) }, { continuation.resume(returning: nil) })
          } else {
            NIMSDK.shared().v2FriendService.getAddApplicationList(option) { continuation.resume(returning: $0) }
              failure: { _ in continuation.resume(returning: nil) }
          }
        }
        guard !Task.isCancelled, account == NEAccountContext.accountId, session == NEAccountContext.generation,
              generation == self.onlineGeneration, requestGeneration == self.applicationUnreadGeneration else { return }
        guard let result, result.finished || result.offset > offset else { break }
        scanned += result.infos ?? []
        if result.finished { complete = true; break }
        offset = result.offset
      }
      guard generation == self.onlineGeneration, account == NEAccountContext.accountId,
            session == NEAccountContext.generation, requestGeneration == self.applicationUnreadGeneration else { return }
      if revision == self.applicationsRevision {
        if complete { self.applyFriendUnreadSnapshot(scanned) }
      } else { self.friendUnreadRefreshPending = true }
      self.friendUnreadTask = nil
      if self.friendUnreadRefreshPending {
        self.friendUnreadRefreshPending = false
        self.refreshApplicationUnread()
      }
    }
  }

  /// The complete SDK projection is authoritative for both raw state and its
  /// pending/unread count. Listener payloads can come from legacy and server
  /// sources with different identities; stale cached records are not a lower
  /// bound on SDK truth and must not survive a successful complete snapshot.
  private func applyFriendUnreadSnapshot(_ scanned: [V2NIMFriendAddApplication]) {
    let loadedGroups = Set(rawApplications.compactMap { id, raw in
      loadedFriendRawIDs.contains(id) ? NEVerificationGrouping.identity(NEVerificationGrouping.friendKey(
        applicant: raw.applicantAccountId ?? "", recipient: raw.recipientAccountId ?? "", status: raw.status.rawValue)) : nil
    })
    var replacement: [String: V2NIMFriendAddApplication] = [:]
    for raw in scanned where Self.project(raw) != nil {
      // Keep only already-proven exact aliases; this is not cross-source
      // guessing. The fresh SDK object remains the state/field authority.
      let id = canonicalFriendID(Self.applicationId(raw))
      if let existing = rawApplications[id], existing.updateTimestamp > raw.updateTimestamp
        || (existing.timestamp >= raw.timestamp && existing.status != .FRIEND_ADD_APPLICATION_STATUS_INIT
          && raw.status == .FRIEND_ADD_APPLICATION_STATUS_INIT) {
        if replacement[id] == nil { replacement[id] = existing }
        continue
      }
      if let existing = replacement[id] {
        if existing.updateTimestamp > raw.updateTimestamp { continue }
        if existing.updateTimestamp == raw.updateTimestamp {
          if existing.status != .FRIEND_ADD_APPLICATION_STATUS_INIT && raw.status == .FRIEND_ADD_APPLICATION_STATUS_INIT { continue }
          raw.read = raw.read || existing.read
        }
      }
      replacement[id] = raw
    }
    let removedIDs = Set(rawApplications.keys).subtracting(replacement.keys)
    applicationsRevision += 1
    for id in removedIDs { applicationVersions[id] = applicationsRevision }
    for (id, raw) in replacement {
      if let previous = friendSemanticFingerprints[id], previous != Self.friendFingerprint(raw) {
        applicationVersions[id] = applicationsRevision
      }
    }
    rawApplications = replacement
    friendSemanticFingerprints = replacement.mapValues(Self.friendFingerprint)
    friendApplicationAliases = friendApplicationAliases.filter { replacement[$0.value] != nil && replacement[$0.key] == nil }
    friendProtectedUnread = friendProtectedUnread.filter { id, fingerprint in
      replacement[id].map { Self.friendFingerprint($0) == fingerprint } ?? false
    }
    // Retain only already-visible groups. A dual-source identity replacement
    // may change their raw IDs; a home unread scan never loads unrelated rows.
    loadedFriendRawIDs.formIntersection(replacement.keys)
    for (id, raw) in replacement {
      let group = NEVerificationGrouping.identity(NEVerificationGrouping.friendKey(
        applicant: raw.applicantAccountId ?? "", recipient: raw.recipientAccountId ?? "", status: raw.status.rawValue))
      if loadedGroups.contains(group) { loadedFriendRawIDs.insert(id) }
    }
    failedReadRawIDs = failedReadRawIDs.filter { replacement[$0] != nil || rawTeamApplications[$0] != nil }
    rebuildApplications()
    applicationUnread = friendUnreadTotal()
  }

  private func friendUnreadTotal() -> Int {
    // The SDK branch counts DISTINCT notification.source, while
    // each grouped row still exposes its complete raw unread count.
    Set(rawApplications.values.compactMap { raw -> String? in
      guard Self.project(raw) != nil, raw.status == .FRIEND_ADD_APPLICATION_STATUS_INIT, !raw.read else { return nil }
      if let source = raw.operatorAccountId, !source.isEmpty { return source }
      guard let source = raw.applicantAccountId, !source.isEmpty else { return nil }
      return source
    }).count
  }

  private func teamUnreadTotal() -> Int {
    (teamCountRawIDs ?? Set(rawTeamApplications.keys)).compactMap { rawTeamApplications[$0] }
      .filter { Self.supports($0) && teamIsUnread($0) }.count
  }

  private func refreshTeamApplicationUnread() {
    if verificationTransport != nil {
      teamApplicationUnread = rawTeamApplications.values.filter { Self.supports($0) && teamIsUnread($0) }.count
      return
    }
    guard teamUnreadTask == nil else { teamUnreadRefreshPending = true; return }
    let account = NEAccountContext.accountId, session = NEAccountContext.generation
    let generation = onlineGeneration, revision = teamApplicationsRevision
    teamApplicationUnreadLoadFailed = false
    teamUnreadTask = Task { @MainActor [weak self] in
      guard let self else { return }
      var offset = 0, complete = false
      var scanned: [V2NIMTeamJoinActionInfo] = []
      while !Task.isCancelled {
        let option = V2NIMTeamJoinActionInfoQueryOption()
        option.types = [0, 1, 2, 3].map { NSNumber(value: $0) }; option.limit = 100; option.offset = offset
        let result: V2NIMTeamJoinActionInfoResult? = await withCheckedContinuation { continuation in
          NIMSDK.shared().v2TeamService.getTeamJoinActionInfoList(option) { continuation.resume(returning: $0) }
            failure: { _ in continuation.resume(returning: nil) }
        }
        guard !Task.isCancelled, generation == self.onlineGeneration, account == NEAccountContext.accountId,
              session == NEAccountContext.generation else { return }
        guard let result, result.finished || result.offset > offset else { break }
        scanned += result.infos ?? []
        if result.finished { complete = true; break }
        offset = result.offset
      }
      guard generation == self.onlineGeneration, account == NEAccountContext.accountId, session == NEAccountContext.generation else { return }
      if revision == self.teamApplicationsRevision {
        if complete {
          let scannedIDs = Set(scanned.filter(Self.supports).map(Self.teamApplicationId))
          self.rawTeamApplications = self.rawTeamApplications.filter {
            scannedIDs.contains($0.key) || (self.teamApplicationVersions[$0.key] ?? 0) > revision
          }
          for raw in scanned { self.mergeTeamSnapshot(raw, revision: revision) }
          self.teamSemanticFingerprints = self.teamSemanticFingerprints.filter { self.rawTeamApplications[$0.key] != nil }
          self.teamReadFingerprints = self.teamReadFingerprints.filter { self.rawTeamApplications[$0.key] != nil }
          self.teamLateFingerprints = self.teamLateFingerprints.filter { self.rawTeamApplications[$0.key] != nil }
          self.saveTeamReadLedger()
          self.teamCountRawIDs = scannedIDs
          self.teamApplicationUnread = self.teamUnreadTotal()
          self.rebuildTeamApplications()
        }
        self.teamApplicationUnreadLoadFailed = !complete
      } else { self.teamUnreadRefreshPending = true }
      self.teamUnreadTask = nil
      if self.teamUnreadRefreshPending { self.teamUnreadRefreshPending = false; self.refreshTeamApplicationUnread() }
    }
  }


}

extension NEContactStore: V2NIMUserListener {
  public func onUserProfileChanged(_ users: [V2NIMUser]) {
    // Profile resolution already owns nickname/avatar projection through its publisher.
  }

  public func onBlockListAdded(_ user: V2NIMUser) {
    resetOnlineAccountIfNeeded()
    guard let accountId = user.accountId else { return }
    blacklistGeneration = UUID()
    isLoadingBlacklist = false
    blacklistLoadFailed = false
    if !blacklist.contains(where: { $0.accountId == accountId }) {
      let resolver = NEProfileResolver.shared
      blacklist.append(NEContactItem(id: accountId, accountId: accountId,
                                     name: NEProfileResolver.preferredName(accountId: accountId, nickname: user.name, alias: resolver.userProfiles[accountId]?.alias),
                                     avatarURL: user.avatar.flatMap(URL.init(string:))))
    }
    // Refresh the complete membership after invalidating an older in-flight snapshot.
    loadBlacklist()
  }

  public func onBlockListRemoved(_ accountId: String) {
    resetOnlineAccountIfNeeded()
    blacklistGeneration = UUID()
    isLoadingBlacklist = false
    blacklistLoadFailed = false
    blacklist.removeAll { $0.accountId == accountId }
    loadBlacklist()
  }
}

extension NEContactStore: V2NIMSubscribeListener {
  public func onUserStatusChanged(_ data: [V2NIMUserStatus]) {
    resetOnlineAccountIfNeeded()
    for status in data {
      onlineStates[status.accountId] = NEOnlinePresenceProjection.isOnline(
        statusTypeRaw: status.statusType.rawValue, serverExtension: status.serverExtension)
    }
    // Rebuild both projections, so Contacts sections and conversation/header rows see the same event.
    apply(items)
  }
}

extension NEContactStore: V2NIMFriendListener {
  public func onFriendAdded(_ friend: V2NIMFriend) {
    resetOnlineAccountIfNeeded()
    if let peer = friend.accountId, let account = NEAccountContext.accountId {
      for (id, app) in rawApplications where app.status == .FRIEND_ADD_APPLICATION_STATUS_INIT {
        if (app.applicantAccountId == account && app.recipientAccountId == peer)
          || (app.recipientAccountId == account && app.applicantAccountId == peer) {
          app.status = .FRIEND_ADD_APPLICATION_STATUS_AGREED
          touchApplication(id)
        }
      }
      rebuildApplications()
    }
    reload()
  }

  public func onFriendDeleted(_ accountId: String, deletionType: V2NIMFriendDeletionType) {
    reload()
  }

  public func onFriendInfoChanged(_ friend: V2NIMFriend) {
    reload()
  }

  public func onFriendAddApplication(_ application: V2NIMFriendAddApplication) {
    resetOnlineAccountIfNeeded()
    guard Self.project(application) != nil else { return }
    if reconcileFriendFallbackIdentity(for: application, serverID: Self.applicationId(application)) {
      rebuildApplications()
      refreshApplicationUnread()
      return
    }
    let id = canonicalFriendID(Self.applicationId(application))
    if let existing = rawApplications[id], existing.updateTimestamp > application.updateTimestamp
      || (existing.updateTimestamp == application.updateTimestamp && existing.timestamp >= application.timestamp
        && existing.status != .FRIEND_ADD_APPLICATION_STATUS_INIT && application.status == .FRIEND_ADD_APPLICATION_STATUS_INIT) { return }
    let fingerprint = Self.friendFingerprint(application)
    if friendProtectedUnread[id] == fingerprint { application.read = false }
    if friendSemanticFingerprints[id] == fingerprint, let existing = rawApplications[id] {
      if application.read, !existing.read, friendProtectedUnread[id] != fingerprint {
        existing.read = true; rebuildApplications()
      }
      refreshApplicationUnread()
      return
    }
    let readKey = NEVerificationGrouping.identity(["friend-read", application.applicantAccountId ?? ""])
    if pendingReadTokens[readKey] != nil, application.status == .FRIEND_ADD_APPLICATION_STATUS_INIT, !application.read {
      friendProtectedUnread[id] = Self.friendFingerprint(application)
    }
    loadedFriendRawIDs.insert(id)
    rawApplications[id] = application
    touchApplication(id)
    rebuildApplications()
    // Reconcile against complete SDK pages. Dual-source listener records may
    // have different ids or timestamps and cannot inflate the global count.
    refreshApplicationUnread()
  }

  public func onFriendAddRejected(_ rejectionInfo: V2NIMFriendAddApplication) {
    resetOnlineAccountIfNeeded()
    if Self.project(rejectionInfo) != nil {
      rejectionInfo.status = .FRIEND_ADD_APPLICATION_STATUS_REJECED
      onFriendAddApplication(rejectionInfo)
      return
    }
    // Older payloads without participant identity cannot select a raw request.
    // Refresh SDK truth instead of rewriting every historical record for the peer.
    loadApplications()
    refreshApplicationUnread()
  }

}

extension NEContactStore: V2NIMTeamListener {
  public func onReceive(_ joinActionInfo: V2NIMTeamJoinActionInfo) {
    resetOnlineAccountIfNeeded()
    guard Self.supports(joinActionInfo) else { return }
    let id = Self.teamApplicationId(joinActionInfo)
    if let existing = rawTeamApplications[id], existing.updateTimestamp > joinActionInfo.updateTimestamp
      || (existing.updateTimestamp == joinActionInfo.updateTimestamp && existing.timestamp >= joinActionInfo.timestamp
        && existing.actionStatus != .TEAM_JOIN_ACTION_STATUS_INIT && joinActionInfo.actionStatus == .TEAM_JOIN_ACTION_STATUS_INIT) { return }
    if teamSemanticFingerprints[id] == Self.teamFingerprint(joinActionInfo) { return }
    let wasUnread = rawTeamApplications[id].map(teamIsUnread) ?? false
    let previousFingerprint = teamSemanticFingerprints[id]
    let fingerprint = Self.teamFingerprint(joinActionInfo)
    if previousFingerprint != fingerprint, joinActionInfo.timestamp <= teamReadWatermark,
       teamReadFingerprints[id] != fingerprint {
      teamLateFingerprints[id] = fingerprint
      saveTeamReadLedger()
    }
    loadedTeamRawIDs.insert(id)
    if teamCountRawIDs != nil { teamCountRawIDs?.insert(id) }
    rawTeamApplications[id] = joinActionInfo
    touchTeamApplication(id)
    rebuildTeamApplications()
    let nowUnread = teamIsUnread(joinActionInfo)
    teamApplicationUnread = max(0, teamApplicationUnread + (nowUnread ? 1 : 0) - (wasUnread ? 1 : 0))
    refreshTeamApplicationUnread()
  }
}
