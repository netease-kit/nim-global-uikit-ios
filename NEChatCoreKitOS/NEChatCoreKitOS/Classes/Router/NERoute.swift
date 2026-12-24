import Foundation

public enum NEConversationType: String, Codable, Hashable {
  case p2p
  case team
}

public enum NEPickerMode: String, Codable, Hashable {
  case single
  case multiple
  case forward
}

/// One read-status visit owns its selected message and the source store's
/// existing receipt query. UUID identity keeps repeated visits independent.
public final class NEReadStatusContext: Hashable {
  public let id: UUID
  public let source: NEChatStore
  public let conversationId: String
  public let conversationType: NEConversationType
  public let message: NEChatMessageItem
  public let memberAccountIds: Set<String>
  public let accountId: String?
  public let accountGeneration: UUID

  @MainActor
  public init(source: NEChatStore, message: NEChatMessageItem, memberAccountIds: Set<String>) {
    id = UUID()
    self.source = source
    conversationId = source.conversationId
    conversationType = source.conversationType
    self.message = message
    self.memberAccountIds = memberAccountIds
    accountId = NEAccountContext.accountId
    accountGeneration = NEAccountContext.generation
  }

  @MainActor
  public var isCurrentSession: Bool {
    guard let accountId, !accountId.isEmpty else { return false }
    return accountId == NEAccountContext.accountId && accountGeneration == NEAccountContext.generation
  }

  public static func == (lhs: NEReadStatusContext, rhs: NEReadStatusContext) -> Bool {
    lhs.id == rhs.id
  }

  public func hash(into hasher: inout Hasher) {
    hasher.combine(id)
  }
}

/// Strongly typed routes. UI modules depend on routes instead of importing views from other modules.
public enum NERoute: Hashable {
  case conversationList
  case chat(conversationId: String, type: NEConversationType)
  case chatSearch(conversationId: String, type: NEConversationType)
  case chatSearchTab(conversationId: String, type: NEConversationType, tab: NEChatSearchTab)
  case mergedForward(conversationId: String, type: NEConversationType, message: NEChatMessageItem)
  case readStatus(context: NEReadStatusContext)
  case contact(accountId: String)
  case teamSetting(teamId: String, teamTypeRaw: Int)
  case teamMembers(teamId: String, teamTypeRaw: Int)
  case teamAdmins(teamId: String, teamTypeRaw: Int)
  case teamAdminPicker(teamId: String, teamTypeRaw: Int)
  case teamMemberPicker(teamId: String, teamTypeRaw: Int)
  case teamManagement(teamId: String, teamTypeRaw: Int)
  case pinned(conversationId: String, conversationTypeRaw: Int)
  case globalSearch
  case friendSearch
  case verification
  case addFriend
  case blacklist
  case collection
  case collectionDetail(item: NECollectionItem, accountId: String)
  case teamList
  case teamSearch
  case teamProfile(teamId: String, teamTypeRaw: Int)
  case teamCard(teamId: String, teamTypeRaw: Int)
  case picker(mode: NEPickerMode)
  case appearance
  case language
  case notifications
  case storage
  case about
  case accountSecurity
  case personalProfile
  case privacy
  case chatSettings
  case help
}

public extension NERoute {
  /// Conversation, chat, and global search use a custom header and hide the system navigation bar.
  var hidesNavigationBar: Bool {
    switch self {
    case .chat, .chatSearch, .chatSearchTab:
      return true
    default:
      return self == .conversationList || self == .globalSearch || self == .friendSearch
    }
  }
}
