import SwiftUI
import NEChatCoreKitOS
/// Keeps a submitted query valid when SwiftUI delivers its matching text change
/// after onSubmit. Only a different query, account or request may reject a callback.
struct NEPeopleSearchRequestContext {
  struct Request: Equatable {
    let id: UUID
    let query: String
    let accountId: String?
  }

  private(set) var request: Request?

  mutating func begin(query: String, accountId: String?) -> Request {
    let next = Request(id: UUID(), query: Self.normalized(query), accountId: accountId)
    request = next
    return next
  }

  @discardableResult
  mutating func inputDidChange(_ query: String) -> Bool {
    guard request?.query != Self.normalized(query) else { return false }
    invalidate()
    return true
  }

  mutating func invalidate() { request = nil }

  func accepts(_ candidate: Request, query: String, accountId: String?) -> Bool {
    request == candidate && candidate.query == Self.normalized(query) && candidate.accountId == accountId
  }

  private static func normalized(_ query: String) -> String {
    query.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

struct AddFriendView: View {
  @ObservedObject var store: NEContactStore
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin

  @State private var accountId = ""
  @State private var result: NEContactItem?
  @State private var isSearching = false
  @State private var isAddingFriend = false
  @State private var requestContext = NEPeopleSearchRequestContext()
  @State private var hasSearched = false
  @State private var message: String?
  @State private var isPageActive = false

  var body: some View {
    VStack(spacing: 0) {
      NESearchBar(text: $accountId, placeholder: NEL10n.text("contact_search_people")) { _ in search() }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .accessibilityIdentifier("people.search")
      NESearchResultsContainer(isLoading: isSearching) {
        VStack(spacing: 0) {
          if let result {
            NEPeopleSearchResultRow(item: result,
              isFriend: result.accountId == appState.authStore.currentAccountId
                || store.items.contains { $0.accountId == result.accountId },
              isAdding: isAddingFriend, onOpen: { openProfile(result.accountId) },
              onAdd: { addFriend(result) })
            .padding(.horizontal, 20)
          } else if hasSearched {
            NEEmptyStateView(assetIcon: "search", title: NEL10n.text("no_results"), message: NEL10n.text("add_friend_check_id"))
          }
          if let message {
            Text(message).font(Font(ne: skin.fonts.caption)).foregroundColor(skin.colors.textSecondary)
              .padding(.horizontal, 20).padding(.top, 12)
          }
          Spacer(minLength: 0)
        }
      }
    }
    .background(skin.colors.canvas)
    .onAppear { isPageActive = true }
    .onDisappear { isPageActive = false; requestContext.invalidate(); isSearching = false; isAddingFriend = false }
    .onChange(of: appState.authStore.currentAccountId) { _ in
      requestContext.invalidate()
      isSearching = false
      isAddingFriend = false
      result = nil
      hasSearched = false
      message = nil
    }
    .onChange(of: accountId) { query in
      guard requestContext.inputDidChange(query) else { return }
      isSearching = false
      isAddingFriend = false
      result = nil
      hasSearched = false
      message = nil
    }
    .navigationTitle(NEL10n.text("contact_search_people"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
  }

  private func search() {
    let target = accountId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !target.isEmpty, !isSearching else { return }
    if let friend = store.items.first(where: { $0.accountId == target }) {
      requestContext.invalidate()
      message = nil
      hasSearched = true
      result = friend
      return
    }
    guard NENetworkMonitor.shared.isConnected else { NEToast.show(NEL10n.text("network_error")); return }
    let originalAccount = appState.authStore.currentAccountId
    let request = requestContext.begin(query: target, accountId: originalAccount)
    isSearching = true
    message = nil
    Task { @MainActor in
      do {
        let found = try await store.searchUserChecked(target)
        guard !Task.isCancelled, isPageActive,
              requestContext.accepts(request, query: accountId, accountId: appState.authStore.currentAccountId) else { return }
        if let found, found.accountId != originalAccount {
          _ = try await store.refreshFriendship(for: found)
        }
        guard !Task.isCancelled, isPageActive,
              requestContext.accepts(request, query: accountId, accountId: appState.authStore.currentAccountId) else { return }
        isSearching = false
        hasSearched = true
        result = found
        guard found != nil else { message = NEL10n.text("add_friend_not_found"); return }
      } catch {
        guard isPageActive,
              requestContext.accepts(request, query: accountId, accountId: appState.authStore.currentAccountId) else { return }
        isSearching = false
        // Retrying the same query must not discard its last confirmed result.
        // Editing the query already clears that result via requestContext.
        message = NEL10n.text("common_failed")
        NEToast.show(NEL10n.text("common_failed"))
      }
    }
  }

  private func addFriend(_ item: NEContactItem) {
    guard !isAddingFriend else { return }
    if item.accountId == appState.authStore.currentAccountId || store.items.contains(where: { $0.accountId == item.accountId }) {
      openProfile(item.accountId)
      return
    }
    guard NENetworkMonitor.shared.isConnected else { NEToast.show(NEL10n.text("network_error")); return }
    let originalAccount = appState.authStore.currentAccountId
    let request = requestContext.begin(query: accountId, accountId: originalAccount)
    isAddingFriend = true
    Task { @MainActor in
      do {
        let isFriend = try await store.refreshFriendship(for: item)
        guard isPageActive,
              requestContext.accepts(request, query: accountId, accountId: appState.authStore.currentAccountId),
              result?.accountId == item.accountId else { return }
        if isFriend || store.items.contains(where: { $0.accountId == item.accountId }) {
          isAddingFriend = false
          openProfile(item.accountId)
          return
        }
        store.addFriend(item.accountId) { ok in
          Task { @MainActor in
            guard isPageActive,
                  requestContext.accepts(request, query: accountId, accountId: appState.authStore.currentAccountId),
                  result?.accountId == item.accountId else { return }
            isAddingFriend = false
            message = NEL10n.text(ok ? "friend_request_sent" : "friend_request_failed")
          }
        }
      } catch {
        guard isPageActive,
              requestContext.accepts(request, query: accountId, accountId: appState.authStore.currentAccountId) else { return }
        isAddingFriend = false
        message = NEL10n.text("common_failed")
        NEToast.show(NEL10n.text("common_failed"))
      }
    }
  }

  private func openProfile(_ target: String) {
    appState.router.push(target == appState.authStore.currentAccountId ? .personalProfile : .contact(accountId: target))
  }
}

/// The result uses the shared identity row while keeping its Add action independent.
struct NEPeopleSearchResultRow: View {
  let item: NEContactItem
  var isFriend: Bool = false
  let isAdding: Bool
  let onOpen: () -> Void
  let onAdd: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 4) {
      Button(action: onOpen) {
        let detail = item.mobile.trimmingCharacters(in: .whitespacesAndNewlines)
        NEContactSearchResultLabel(name: item.name, avatarURL: item.avatarURL, accountId: item.accountId,
          detail: detail.isEmpty ? NEL10n.format("contact_search_id_format", item.accountId) : detail)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("people.result.\(item.accountId)")
      if !isFriend {
        Button(action: onAdd) {
          HStack(spacing: 4) {
            if isAdding { ProgressView().tint(skin.colors.accent) }
            Text(NEL10n.text("friend_add"))
          }
          .font(Font(ne: skin.fonts.body))
          .foregroundColor(skin.colors.accent)
          .padding(.horizontal, 12)
          .frame(minHeight: 31)
          .background(Capsule().fill(skin.colors.inputBackground.opacity(0.8)))
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(isAdding)
        .accessibilityIdentifier("people.result.add")
      }
    }
    .frame(height: NEContactSearchMetrics.peopleResultHeight)
    .overlay(alignment: .bottom) {
      Rectangle().fill(skin.colors.separator).frame(height: skin.size.hairline).padding(.leading, 52)
    }
  }
}

struct NEContactProfileAliasSheet: View {
  @Binding var aliasText: String
  let onCancel: () -> Void
  let onSave: (String) -> Void

  var body: some View {
    NEFieldEditView(title: NEL10n.text("friend_edit_remark"), placeholder: NEL10n.text("friend_edit_remark"), text: $aliasText,
                    characterLimit: 30, onCancel: onCancel) {
      onSave(aliasText)
    }
  }
}

struct NEContactProfileContent: View {
  let avatarURL: URL?
  let name: String
  let accountId: String
  let subtitle: String
  let signature: String?
  let isOnline: Bool
  let message: String?
  let isFriend: Bool
  let profileFields: [(String, String)]
  let blockActionTitle: String
  let isUpdatingBlock: Bool
  let isAddingFriend: Bool
  let isLoading: Bool
  let onMessage: () -> Void
  let onVideo: () -> Void
  let onAudio: () -> Void
  let onSearch: () -> Void
  let onShared: (NESharedContentKind) -> Void
  let onPinnedMessages: () -> Void
  let onBlock: () -> Void
  let onAddFriend: () -> Void
  @Environment(\.neSkin) private var skin
  @State private var profileBodyHeight: CGFloat?
  @State private var addButtonHeight: CGFloat?

  private static let addButtonTopSpacing: CGFloat = 20
  private static let addButtonBottomSpacing: CGFloat = 40

  static func shouldPinAddButton(profileHeight: CGFloat?, buttonHeight: CGFloat?, viewportHeight: CGFloat) -> Bool {
    guard let profileHeight, let buttonHeight,
          profileHeight.isFinite, buttonHeight.isFinite, viewportHeight.isFinite,
          profileHeight >= 0, buttonHeight > 0, viewportHeight > 0 else { return false }
    return profileHeight + addButtonTopSpacing + buttonHeight + addButtonBottomSpacing > viewportHeight + 0.5
  }

  var body: some View {
    GeometryReader { viewport in
      let pinAddButton = !isFriend && Self.shouldPinAddButton(
        profileHeight: profileBodyHeight, buttonHeight: addButtonHeight ?? 40,
        viewportHeight: viewport.size.height)
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          profileBody
            .background {
              if !isFriend {
                GeometryReader { bodyGeometry in
                  Color.clear.preference(key: NEContactProfileBodyHeightKey.self,
                    value: bodyGeometry.size.height)
                }
              }
            }
          if !isFriend && !pinAddButton {
            addFriendButton
          }
        }
      }
      .background {
        NEProfileBackdropView(background: skin.colors.surfaceAlt, artworkAsset: "team_profile_backdrop", artworkHeight: 364)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if !isFriend && pinAddButton {
          addFriendButton
            .background(skin.colors.surfaceAlt)
        }
      }
      .onPreferenceChange(NEContactProfileBodyHeightKey.self) { height in
        if !isFriend, height > 0, height.isFinite { profileBodyHeight = height }
      }
      .onPreferenceChange(NEContactProfileAddButtonHeightKey.self) { height in
        guard !isFriend, height > 0, height.isFinite else { return }
        addButtonHeight = height
      }
      .onChange(of: isFriend) { friend in
        if friend {
          profileBodyHeight = nil
          addButtonHeight = nil
        }
      }
    }
  }

  private var profileBody: some View {
    VStack(alignment: .leading, spacing: 0) {
      NEContactProfileHero(avatarURL: avatarURL, name: name, accountId: accountId,
        subtitle: subtitle, signature: signature, isFriend: isFriend, isOnline: isOnline)
      if let message {
        Text(message).font(Font(ne: skin.fonts.caption))
          .foregroundColor(skin.colors.textSecondary)
          .padding(.horizontal, 20).padding(.top, 8)
      }
      if isFriend {
        NEContactProfileActions(onMessage: onMessage, onVideo: onVideo, onAudio: onAudio, onSearch: onSearch)
          .padding(.horizontal, 12)
        NEContactProfileCards(profileFields: profileFields,
          blockActionTitle: blockActionTitle, isUpdatingBlock: isUpdatingBlock,
          onShared: onShared, onPinnedMessages: onPinnedMessages,
          onBlock: onBlock)
          .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 40)
      }
    }
  }

  private var addFriendButton: some View {
    Button(NEL10n.text("friend_add"), action: onAddFriend)
      .font(Font(ne: skin.pickerTitleFont))
      .foregroundColor(skin.colors.onAccent)
      .frame(maxWidth: .infinity, minHeight: 40)
      .background(Capsule().fill(skin.colors.accent))
      .buttonStyle(.plain)
      .disabled(isAddingFriend || isLoading)
      .opacity(isAddingFriend || isLoading ? skin.colors.disabledOpacity : 1)
      .background {
        GeometryReader { buttonGeometry in
          Color.clear.preference(key: NEContactProfileAddButtonHeightKey.self,
            value: buttonGeometry.size.height)
        }
      }
      .padding(.horizontal, 20)
      .padding(.top, Self.addButtonTopSpacing)
      .padding(.bottom, Self.addButtonBottomSpacing)
      .accessibilityIdentifier("friend.add")
  }
}

private struct NEContactProfileBodyHeightKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    let next = nextValue()
    if next > 0 { value = next }
  }
}

private struct NEContactProfileAddButtonHeightKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    let next = nextValue()
    if next > 0 { value = next }
  }
}

struct NEContactProfileActions: View {
  let onMessage: () -> Void
  let onVideo: () -> Void
  let onAudio: () -> Void
  let onSearch: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 12) {
      actionButton(NEL10n.text("friend_message"), icon: skin.icons.profileMessage, action: onMessage)
        .accessibilityIdentifier("friend.action.message")
      actionButton(NEL10n.text("friend_video"), icon: skin.icons.profileVideo, action: onVideo)
      actionButton(NEL10n.text("friend_audio"), icon: skin.icons.phone, action: onAudio)
      actionButton(NEL10n.text("friend_search"), icon: skin.icons.search, action: onSearch)
    }
  }

  private func actionButton(_ title: String, icon: NESkinToken.NEIcon, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 2) {
        NEIconView(icon, size: 24, color: skin.colors.textPrimary)
        Text(title)
          .font(.system(size: 12))
          .foregroundColor(skin.colors.textTitle)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity)
      .frame(height: 66)
      .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(skin.colors.surface))
    }
    .buttonStyle(.plain)
  }
}

struct NEContactProfileCards: View {
  let profileFields: [(String, String)]
  let blockActionTitle: String
  let isUpdatingBlock: Bool
  let onShared: (NESharedContentKind) -> Void
  let onPinnedMessages: () -> Void
  let onBlock: () -> Void

  var body: some View {
    VStack(spacing: 12) {
      if !profileFields.isEmpty {
        NEContactProfileBasicCard(fields: profileFields)
      }
      NEContactProfileMoreCard(onShared: onShared, onPinnedMessages: onPinnedMessages)
      NEContactProfileBlockCard(title: blockActionTitle, isUpdating: isUpdatingBlock, onBlock: onBlock)
    }
  }
}

struct NEContactProfileBasicCard: View {
  let fields: [(String, String)]

  var body: some View {
    VStack(spacing: 8) {
      NEContactProfileSectionTitle(text: NEL10n.text("friend_basic_information"))
      VStack(spacing: 0) {
        ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
          NEContactProfileFieldRow(title: field.0, value: field.1)
        }
      }
    }
    .modifier(NEProfileSectionCard())
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("friend.card.basic")
  }
}

struct NEContactProfileMoreCard: View {
  let onShared: (NESharedContentKind) -> Void
  let onPinnedMessages: () -> Void

  var body: some View {
    VStack(spacing: 8) {
      NEContactProfileSectionTitle(text: NEL10n.text("friend_more_actions"))
      NEContactProfileMoreRows(onShared: onShared, onPinnedMessages: onPinnedMessages)
    }
    .modifier(NEProfileSectionCard())
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("friend.card.more")
  }
}

struct NEContactProfileMoreRows: View {
  let onShared: (NESharedContentKind) -> Void
  let onPinnedMessages: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      NEContactProfileSharedRow(title: NEL10n.text("friend_media"), kind: .media, onShared: onShared)
      NEContactProfileSharedRow(title: NEL10n.text("friend_files"), kind: .files, onShared: onShared)
      NEContactProfileSettingRow(title: NEL10n.text("friend_pinned_messages"), action: onPinnedMessages)
    }
  }
}

struct NEContactProfileBlockCard: View {
  let title: String
  let isUpdating: Bool
  let onBlock: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    Button(role: .destructive, action: onBlock) {
      Text(title)
        .font(Font(ne: skin.fonts.body))
        .foregroundColor(skin.colors.dangerInk)
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, minHeight: 40)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(isUpdating)
    .opacity(isUpdating ? skin.colors.disabledOpacity : 1)
    .modifier(NEProfileSectionCard())
    .accessibilityIdentifier("friend.blockToggle")
  }
}

struct NEContactProfileSettingRow: View {
  let title: String
  let action: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    Button(action: action) {
      HStack {
        Text(title).font(Font(ne: skin.fonts.body)).foregroundColor(skin.colors.textPrimary)
        Spacer()
        NEIconView(skin.icons.chevron, size: 18, color: skin.colors.textPlaceholder)
      }
      .frame(minHeight: 56)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

struct NEContactProfileSectionTitle: View {
  let text: String
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(spacing: 0) {
      Text(text)
        .font(Font(ne: skin.pickerTitleFont))
        .foregroundColor(skin.colors.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 42)
      NEContactProfileDivider()
    }
    .frame(height: 43)
  }
}

struct NEContactProfileDivider: View {
  @Environment(\.neSkin) private var skin

  var body: some View {
    Rectangle().fill(skin.colors.separator).frame(height: 0.5)
  }
}

struct NEContactProfileSharedRow: View {
  let title: String
  let kind: NESharedContentKind
  let onShared: (NESharedContentKind) -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    Button { onShared(kind) } label: {
      HStack {
        Text(title)
          .font(Font(ne: skin.profileRowFont))
          .foregroundColor(skin.colors.textPrimary)
        Spacer()
        NEIconView(skin.icons.chevron, size: 18, color: skin.colors.textPlaceholder)
      }
      .frame(height: 56)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("friend.shared.\(kind.rawValue)")
  }
}

struct NEContactProfileFieldRow: View {
  let title: String
  let value: String
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack {
      Text(title).font(Font(ne: skin.profileRowFont)).foregroundColor(skin.colors.textPrimary)
      Spacer(minLength: 16)
      Text(value).font(Font(ne: skin.profileRowFont)).foregroundColor(skin.profileValueInk)
        .lineLimit(1).truncationMode(.tail)
    }
    .frame(height: 56)
  }
}

struct ContactProfileView: View {
  @ObservedObject var store: NEContactStore
  @ObservedObject var conversationStore: NEConversationStore
  @ObservedObject private var profiles = NEProfileResolver.shared
  let accountId: String
  @ObservedObject private var settingsStore: NESettingsStore

  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @State private var profile: NEContactItem?
  @State private var message: String?
  @State private var showsAliasSheet = false
  @State private var aliasText = ""
  @State private var showsBlockConfirm = false
  @State private var showsDeleteConfirm = false
  @State private var isAddingFriend = false
  @State private var isUpdatingBlock = false

  @State private var onlineScope = "contact.profile.\(UUID().uuidString)"
  @State private var isPageVisible = false
  @State private var profileGeneration = UUID()

  @MainActor
  init(store: NEContactStore, conversationStore: NEConversationStore, accountId: String,
       settingsStore: NESettingsStore? = nil) {
    self.store = store
    self.conversationStore = conversationStore
    self.accountId = accountId
    _settingsStore = ObservedObject(wrappedValue: settingsStore ?? .shared)
  }

  private var isBlocked: Bool {
    store.blacklist.contains { $0.accountId == accountId }
  }

  private var blockActionTitle: String {
    NEL10n.format(isBlocked ? "friend_unblock_name" : "friend_block_name", displayName)
  }

  private var isFriend: Bool {
    store.items.contains { $0.accountId == accountId }
  }

  private var displayName: String {
    if let item = store.items.first(where: { $0.accountId == accountId }) { return item.name }
    if profiles.userProfiles[accountId] != nil { return profiles.displayName(accountId: accountId) }
    return NEProfileResolver.preferredName(accountId: accountId, nickname: profile?.name, alias: nil)
  }

  private var currentRemark: String {
    if let alias = profiles.profile(accountId: accountId)?.alias, !alias.isEmpty {
      return alias
    }
    let nickname = profiles.profile(accountId: accountId)?.name ?? profile?.name ?? ""
    guard let item = store.items.first(where: { $0.accountId == accountId }),
          !item.name.isEmpty, !nickname.isEmpty, item.name != nickname else { return "" }
    return item.name
  }

  private var displayAvatarURL: URL? {
    profiles.avatarURL(accountId: accountId)
      ?? store.items.first(where: { $0.accountId == accountId })?.avatarURL
      ?? profile?.avatarURL
  }

  private var profileMobile: String {
    (profile ?? store.items.first { $0.accountId == accountId })?.mobile
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
  }

  var body: some View {
    NEContactProfileContent(
      avatarURL: displayAvatarURL, name: displayName, accountId: accountId,
      subtitle: profileMobile,
      signature: profile?.sign,
      isOnline: settingsStore.onlineStatusVisible && store.onlineStatus(for: accountId) == true,
      message: message, isFriend: isFriend,
      profileFields: profileFields,
      blockActionTitle: blockActionTitle, isUpdatingBlock: isUpdatingBlock,
      isAddingFriend: isAddingFriend, isLoading: store.isLoading,
      onMessage: openChat,
      onVideo: { call(video: true) }, onAudio: { call(video: false) },
      onSearch: { appState.router.push(.chatSearch(conversationId: p2pConversationId, type: .p2p)) },
      onShared: { kind in
        let tab: NEChatSearchTab = kind == .media ? .photosVideos : .files
        appState.router.push(.chatSearchTab(conversationId: p2pConversationId, type: .p2p, tab: tab))
      },
      onPinnedMessages: {
        appState.router.push(.pinned(conversationId: p2pConversationId, conversationTypeRaw: 1))
      },
      onBlock: {
        guard !isUpdatingBlock else { return }
        if isBlocked { setBlocked(false) }
        else { showsBlockConfirm = true }
      },
      onAddFriend: addFriend
    )
    .accessibilityIdentifier("friend.profile")
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Group {
          if isFriend {
            Menu {
              Button(NEL10n.text("friend_edit_remark")) {
                aliasText = currentRemark
                showsAliasSheet = true
              }
              if isFriend {
                Button(NEL10n.text("friend_delete"), role: .destructive) {
                  showsDeleteConfirm = true
                }
              }
            } label: {
              NEIconView(skin.icons.more, size: 24, color: skin.colors.textPrimary)
                .modifier(NEGlassCircleControl(placement: .nativeToolbar))
            }
            .accessibilityLabel(NEL10n.text("chat_more_actions"))
            .accessibilityIdentifier("friend.profile.menu")
          }
        }
      }
    }
    .onAppear {
      isPageVisible = true
      refreshOnlineSubscription()
    }
    .onDisappear {
      isPageVisible = false
      profileGeneration = UUID()
      store.clearOnlineStatusSubscriptions(scope: onlineScope)
    }
    .onChange(of: settingsStore.onlineStatusVisible) { _ in refreshOnlineSubscription() }
    .onChange(of: accountId) { _ in
      profile = nil
      store.clearOnlineStatusSubscriptions(scope: onlineScope)
      refreshOnlineSubscription()
    }
    .onChange(of: appState.authStore.currentAccountId) { _ in
      profileGeneration = UUID()
      profile = nil
      store.clearOnlineStatusSubscriptions(scope: onlineScope)
      refreshOnlineSubscription()
    }
    .task(id: "\(appState.authStore.currentAccountId ?? "")|\(accountId)") {
      let generation = UUID()
      profileGeneration = generation
      let owner = appState.authStore.currentAccountId
      let target = accountId
      store.loadBlacklist()
      let value = await store.searchUser(target)
      guard !Task.isCancelled, profileGeneration == generation,
            owner == appState.authStore.currentAccountId, target == accountId else { return }
      profile = value
    }
    .fullScreenCover(isPresented: $showsAliasSheet) {
      NEContactProfileAliasSheet(
        aliasText: $aliasText,
        onCancel: { showsAliasSheet = false },
        onSave: { alias in
          store.updateAlias(accountId: accountId, alias: alias) { ok in
            Task { @MainActor in
              message = NEL10n.text(ok ? "friend_remark_saved" : "friend_remark_failed")
              if ok { showsAliasSheet = false }
              else { NEToast.show(NEL10n.text("friend_remark_failed")) }
            }
          }
        }
      )
    }
    .background {
      NEBottomSheetPresenter(isPresented: $showsBlockConfirm, preferredHeight: 318,
        backgroundColor: UIColor(skin.colors.surface)) {
        NEContactActionConfirmation(
          avatarURL: displayAvatarURL, name: displayName, accountId: accountId,
          action: .block,
          onConfirm: {
            showsBlockConfirm = false
            setBlocked(true)
          }, onCancel: { showsBlockConfirm = false })
      }
    }
    .background {
      NEBottomSheetPresenter(isPresented: $showsDeleteConfirm, preferredHeight: 318,
        backgroundColor: UIColor(skin.colors.surface)) {
        NEContactActionConfirmation(
          avatarURL: displayAvatarURL, name: displayName, accountId: accountId, action: .delete,
          onConfirm: {
            showsDeleteConfirm = false
            store.deleteFriend(accountId) { ok in
              if ok { appState.router.pop() }
            }
          }, onCancel: { showsDeleteConfirm = false })
      }
    }
  }

  private func setBlocked(_ blocked: Bool) {
    guard !isUpdatingBlock, isBlocked != blocked else { return }
    isUpdatingBlock = true
    let completion: (Bool) -> Void = { ok in
      isUpdatingBlock = false
      if ok { message = NEL10n.text(blocked ? "friend_blocked" : "friend_unblocked") }
    }
    if blocked { store.block(accountId, completion: completion) }
    else { store.unblock(accountId, completion: completion) }
  }

  private func addFriend() {
    guard !isAddingFriend else { return }
    guard NENetworkMonitor.shared.isConnected else {
      NEToast.show(NEL10n.text("network_error"))
      return
    }
    isAddingFriend = true
    let sendRequest = {
      store.addFriend(accountId) { ok in
        Task { @MainActor in
          isAddingFriend = false
          message = NEL10n.text(ok ? "friend_request_sent" : "friend_request_failed")
          NEToast.show(NEL10n.text(ok ? "friend_request_sent" : "friend_request_failed"))
        }
      }
    }
    if store.blacklist.contains(where: { $0.accountId == accountId }) {
      store.unblock(accountId) { ok in
        if ok { sendRequest() }
        else { isAddingFriend = false }
      }
    } else {
      sendRequest()
    }
  }

  private var p2pConversationId: String {
    "\(NEAccountContext.accountId ?? "")|1|\(accountId)"
  }


  private func refreshOnlineSubscription() {
    guard isPageVisible, settingsStore.onlineStatusVisible,
          appState.authStore.currentAccountId != nil, !accountId.isEmpty else {
      store.clearOnlineStatusSubscriptions(scope: onlineScope)
      return
    }
    store.subscribeOnlineStatus(accountIds: [accountId], scope: onlineScope)
  }

  private var profileFields: [(String, String)] {
    let value = profile
    var rows: [(String, String)] = []
    rows.append((NEL10n.text("profile_account_id"), value?.accountId ?? accountId))
    let gender: String
    switch value?.gender {
    case 1: gender = NEL10n.text("profile_male")
    case 2: gender = NEL10n.text("profile_female")
    default: gender = ""
    }
    rows.append((NEL10n.text("profile_gender"), gender))
    rows.append((NEL10n.text("profile_birthday"), value?.birthday ?? ""))
    rows.append((NEL10n.text("profile_email"), value?.email ?? ""))
    return rows
  }

  private func openChat() {
    if let myAccount = NEAccountContext.accountId {
      appState.router.push(.chat(conversationId: "\(myAccount)|1|\(accountId)", type: .p2p))
    }
  }

  private func call(video: Bool) {
    NECallBridge.call(accountId: accountId, name: displayName, avatar: displayAvatarURL?.absoluteString, video: video)
  }
}

/// The friend/nonfriend header shares layout geometry and the real avatar renderer.
struct NEContactProfileHero: View {
  static let onlineIndicatorStyle: NEAvatarView.OnlineIndicatorStyle = .profile
  let avatarURL: URL?
  let name: String
  let accountId: String
  let subtitle: String
  let signature: String?
  let isFriend: Bool
  let isOnline: Bool
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: 12) {
        NEAvatarView(url: avatarURL, name: name, accountId: accountId, size: 80,
          isOnline: isOnline, showOnlineDot: isOnline, onlineIndicatorStyle: Self.onlineIndicatorStyle)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(name)
          .accessibilityValue(isOnline ? NEL10n.text("chat_online") : "")
          .accessibilityIdentifier("friend.avatar")
        VStack(alignment: .leading, spacing: 0) {
          Text(name).font(Font(ne: skin.profileTitleFont)).foregroundColor(skin.colors.textPrimary)
            .lineLimit(2)
            .accessibilityIdentifier("friend.name")
          if !subtitle.isEmpty {
            Text(subtitle).font(Font(ne: skin.personListFont).weight(.medium))
              .foregroundColor(skin.colors.textPrimary)
              .lineLimit(1).truncationMode(.tail)
              .accessibilityIdentifier("friend.mobile")
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.vertical, 8)
      .frame(minHeight: 120)
      if let signature, !signature.isEmpty {
        Text(signature).font(Font(ne: skin.profileRowFont))
          .foregroundColor(skin.colors.textTitle)
          .frame(maxWidth: .infinity, alignment: .leading)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.vertical, isFriend ? 4 : 0)
          .frame(minHeight: isFriend ? 31 : nil)
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
  }
}

struct VerificationListView: View {
  @ObservedObject var store: NEContactStore
  @ObservedObject private var profiles = NEProfileResolver.shared
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @Environment(\.scenePhase) private var scenePhase
  @State private var tab = 0
  @State private var verificationScope = "verification.\(UUID().uuidString)"
  @State private var showsClearConfirm = false

  var body: some View {
    VStack(spacing: 0) {
      Picker(NEL10n.text("verification_title"), selection: Binding(get: { tab }, set: { next in
        guard next != tab else { return }
        store.commitVerificationRead(scope: verificationScope)
        tab = next
      })) {
        Text(NEL10n.text("contact_tab_friends")).tag(0)
        Text(NEL10n.text("contact_tab_groups")).tag(1)
      }
      .pickerStyle(.segmented)
      .padding(skin.spacing.m)

      if tab == 0 {
        friendList
      } else {
        groupList
      }
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("contacts_new"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Button(NEL10n.text("common_clear")) { showsClearConfirm = true }
          .disabled(tab == 0 ? store.applications.isEmpty : store.teamApplications.isEmpty)
      }
    }
    .neConfirmDialog(
      isPresented: $showsClearConfirm,
      title: NEL10n.text("clear_verification"),
      message: NEL10n.text("clear_verification_hint"),
      confirmTitle: NEL10n.text("common_clear"),
      cancelTitle: NEL10n.text("common_cancel"),
      destructive: true
    ) {
      if tab == 0 {
        store.clearApplications()
      } else {
        store.clearTeamApplications()
      }
    }
    .task(id: store.applications.map(\.accountId) + store.teamApplications.map(\.fromAccountId)) {
      await profiles.resolveUsers(store.applications.map(\.accountId) + store.teamApplications.map(\.fromAccountId))
    }
    .task(id: store.teamApplications.map { "\($0.teamTypeRaw)|\($0.teamId)" }) {
      for item in store.teamApplications {
        guard !Task.isCancelled else { return }
        await profiles.resolveTeam(teamId: item.teamId, typeRaw: item.teamTypeRaw)
      }
    }
    .onAppear {
      store.beginVerificationScope(verificationScope)
      store.loadApplications()
      store.loadTeamApplications()
      appState.teamStore.load()
    }
    .onDisappear { store.endVerificationScope(verificationScope) }
    .onChange(of: scenePhase) { phase in
      if phase == .background { store.commitVerificationRead(scope: verificationScope) }
    }
  }

  private func verificationName(_ item: NEVerificationItem) -> String {
    if profiles.userProfiles[item.accountId] != nil { return profiles.displayName(accountId: item.accountId) }
    return NEProfileResolver.preferredName(accountId: item.accountId, nickname: item.name, alias: nil)
  }

  @ViewBuilder
  private var friendList: some View {
    if store.isLoadingApplications && store.applications.isEmpty {
      NELoadingView(style: .skeleton(rows: 5))
    } else if store.applicationsLoadFailed && store.applications.isEmpty {
      listError { store.loadApplications() }
    } else if store.applications.isEmpty {
      NEEmptyStateView(assetIcon: "add_person", title: NEL10n.text("verification_empty_title"), message: NEL10n.text("verification_empty_message"))
    } else {
      List {
        ForEach(store.applications) { item in
          NEVerificationRequestRow(name: verificationName(item),
            avatarURL: profiles.avatarURL(accountId: item.accountId), accountId: item.accountId,
            detail: NEL10n.format("contact_search_id_format", item.accountId), unreadCount: item.unreadCount) {
            if item.isPending {
              NEVerificationConfirmButton {
                store.accept(item) { ok in
                  if !ok { NEToast.show(NEL10n.text("common_failed")) }
                }
              }
              .accessibilityIdentifier("verification.friend.confirm.\(item.id)")
            } else {
              Text(item.statusText)
                .font(Font(ne: skin.fonts.caption))
                .foregroundColor(skin.colors.textSecondary)
            }
          }
          .disabled(store.handlingVerificationIds.contains(item.id))
          .onAppear { store.observeApplication(item, scope: verificationScope) }
          .onChange(of: item) { if $0.isUnread { store.observeApplication($0, scope: verificationScope) } }
          .listRowBackground(VerificationRowBackground(isUnread: item.isUnread))
          .listRowInsets(NEVerificationRowMetrics.listInsets)
          .listRowSeparator(.hidden)
          if store.verificationReadFailedIds.contains(item.id) {
            Button(NEL10n.text("common_retry")) { store.markApplicationRead(item) }
              .foregroundColor(skin.colors.accent)
          }
        }
        if store.applicationsLoadFailed {
          retryRow {
            if store.applicationsHasMore { store.loadMoreApplications() }
            else { store.loadApplications() }
          }
        } else if store.isLoadingApplications {
          ProgressView().frame(maxWidth: .infinity)
        } else if store.applicationsHasMore {
          Button(NEL10n.text("common_load_more")) { store.loadMoreApplications() }
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.accent)
        }
      }
      .listStyle(.plain)
    }
  }

  @ViewBuilder
  private var groupList: some View {
    if store.isLoadingTeamApplications && store.teamApplications.isEmpty {
      NELoadingView(style: .skeleton(rows: 5))
    } else if (store.teamApplicationsLoadFailed || store.teamApplicationUnreadLoadFailed) && store.teamApplications.isEmpty {
      listError { store.loadTeamApplications() }
    } else if store.teamApplications.isEmpty {
      NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("group_verification_empty_title"), message: NEL10n.text("group_verification_empty_message"))
    } else {
      List {
        ForEach(store.teamApplications) { item in
          NEVerificationRequestRow(
            name: profiles.teamName(teamId: item.teamId, typeRaw: item.teamTypeRaw),
            avatarURL: profiles.teamAvatarURL(teamId: item.teamId, typeRaw: item.teamTypeRaw),
            accountId: item.teamId, kind: .team,
            detail: NEL10n.text(item.isInvitation ? "verification_group_invitation" : "verification_group_application")
              + " · " + (item.postscript.isEmpty ? profiles.displayName(accountId: item.fromAccountId) : item.postscript),
            unreadCount: item.unreadCount) {
            VerificationTeamActions(item: item, store: store, teamStore: appState.teamStore)
          }
          .onAppear { store.observeTeamApplication(item, scope: verificationScope) }
          .onChange(of: item) { if $0.isUnread { store.observeTeamApplication($0, scope: verificationScope) } }
          .listRowBackground(VerificationRowBackground(isUnread: item.isUnread))
          .listRowInsets(NEVerificationRowMetrics.listInsets)
          .listRowSeparator(.hidden)
          if store.verificationReadFailedIds.contains(item.id) {
            Button(NEL10n.text("common_retry")) { store.markTeamApplicationRead(item) }
              .foregroundColor(skin.colors.accent)
          }
        }
        if (store.teamApplicationsLoadFailed || store.teamApplicationUnreadLoadFailed) {
          retryRow {
            if store.teamApplicationsHasMore && !store.teamApplicationUnreadLoadFailed { store.loadMoreTeamApplications() }
            else { store.loadTeamApplications() }
          }
        } else if store.isLoadingTeamApplications {
          ProgressView().frame(maxWidth: .infinity)
        } else if store.teamApplicationsHasMore {
          Button(NEL10n.text("common_load_more")) { store.loadMoreTeamApplications() }
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.accent)
        }
      }
      .listStyle(.plain)
    }
  }

  private func listError(retry: @escaping () -> Void) -> some View {
    NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("common_failed"),
      message: NEL10n.text("list_load_failed_message"), actionTitle: NEL10n.text("common_retry"), action: retry)
  }

  private func retryRow(retry: @escaping () -> Void) -> some View {
    Button(action: retry) {
      HStack {
        Text(NEL10n.text("list_load_failed_message"))
        Spacer()
        Text(NEL10n.text("common_retry"))
      }
      .font(Font(ne: skin.fonts.caption))
      .foregroundColor(skin.colors.accent)
    }
  }

  private func statusText(_ raw: Int) -> String {
    switch raw {
    case 1: return NEL10n.text("status_accepted")
    case 2: return NEL10n.text("status_rejected")
    case 3: return NEL10n.text("status_expired")
    default: return NEL10n.text("status_pending")
    }
  }
}

/// Geometry shared by both request tabs. The design's outer8 + row12/4
/// gives20pt leading and12pt trailing; removing dismiss also removes its slot.
enum NEVerificationRowMetrics {
  static let nameLineHeight: CGFloat = 23
  static let detailLineHeight: CGFloat = 16
  static let verticalPadding: CGFloat = 12
  static let rowMinHeight: CGFloat = 67
  static let listInsets = EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 12)
}

/// Reuses the contact identity row; lifecycle and request handling stay in the page.
struct NEVerificationRequestRow<Action: View>: View {
  let name: String
  let avatarURL: URL?
  let accountId: String
  var kind: NEAvatarView.Kind = .person
  let detail: String
  let unreadCount: Int
  @ViewBuilder var action: () -> Action

  var body: some View {
    HStack(spacing: 12) {
      NEContactSearchResultLabel(name: name, avatarURL: avatarURL, accountId: accountId,
        kind: kind, detail: detail, style: .verification, verificationUnreadCount: unreadCount)
        .padding(.vertical, NEVerificationRowMetrics.verticalPadding)
      VStack(alignment: .trailing, spacing: 4, content: action)
        .fixedSize(horizontal: true, vertical: false)
    }
    .frame(minHeight: NEVerificationRowMetrics.rowMinHeight)
  }
}

struct NEVerificationConfirmButton: View {
  let action: () -> Void
  @Environment(\.neSkin) private var skin
  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    Button(action: action) {
      Text(NEL10n.text("common_confirm"))
        .font(Font(ne: skin.fonts.body))
        .foregroundColor(skin.colors.onAccent)
        .frame(minWidth: 56, minHeight: 23)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Capsule().fill(skin.colors.accent))
        .opacity(isEnabled ? 1 : skin.colors.disabledOpacity)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

/// Both verification lists retain the shared avatar and badge presentation.
struct VerificationUnreadAvatarBadge: ViewModifier {
  let unreadCount: Int

  func body(content: Content) -> some View {
    content.overlay(alignment: .topTrailing) {
      if unreadCount > 1 {
        NEBadgeView(count: unreadCount)
          .accessibilityIdentifier("verification.unreadBadge")
          .offset(x: 4, y: -4)
      }
    }
  }
}

struct VerificationRowBackground: View {
  let isUnread: Bool
  @Environment(\.neSkin) private var skin

  var body: some View {
    (isUnread ? skin.verificationUnreadBackground : skin.colors.surface)
      .accessibilityIdentifier("verification.rowBackground")
  }
}

/// Reuses the team's exact-role authority. A normal member never sees application actions.
private struct VerificationTeamActions: View {
  let item: NETeamApplicationItem
  @ObservedObject var store: NEContactStore
  @ObservedObject var teamStore: NETeamStore
  @Environment(\.neSkin) private var skin

  private var canHandle: Bool {
    guard item.isPending, item.actionTypeRaw == 0 || item.actionTypeRaw == 2 else { return false }
    if item.isInvitation { return item.targetAccountId == NEAccountContext.accountId }
    guard let account = NEAccountContext.accountId,
          let role = teamStore.ownRole(in: item.teamId, typeRaw: item.teamTypeRaw, accountId: account) else { return false }
    return role == 1 || role == 2
  }

  var body: some View {
    Group {
      if canHandle {
        NEVerificationConfirmButton {
          guard canHandle else { return }
          store.acceptTeamApplication(item) { if !$0 { NEToast.show(NEL10n.text("common_failed")) } }
        }
        .accessibilityIdentifier("verification.group.confirm.\(item.id)")
      } else {
        Text(NEL10n.text(item.actionTypeRaw == 1 || item.actionTypeRaw == 3 ? "status_rejected" : item.statusRaw == 1 ? "status_accepted" : item.statusRaw == 2 ? "status_rejected" : item.statusRaw == 3 ? "status_expired" : "status_pending"))
          .foregroundColor(skin.colors.textSecondary)
        if item.actionTypeRaw == 0, item.isPending,
           teamStore.ownRoleLoadFailed(in: item.teamId, typeRaw: item.teamTypeRaw) {
          Button(NEL10n.text("common_retry")) { refreshRole() }.foregroundColor(skin.colors.accent)
        }
      }
    }
    .font(Font(ne: skin.fonts.caption))
    .buttonStyle(.borderless)
    .disabled(store.handlingVerificationIds.contains(item.id))
    .task(id: "\(item.teamTypeRaw)|\(item.teamId)|\(item.isPending)") {
      if item.actionTypeRaw == 0, item.isPending { refreshRole() }
    }
  }

  private func refreshRole() {
    teamStore.refreshSendPermission(teamId: item.teamId, typeRaw: item.teamTypeRaw, invalidatingKnownRole: false)
  }
}

struct BlacklistView: View {
  @ObservedObject var store: NEContactStore
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @State private var showsAdd = false
  @State private var selectionAccountId: String?
  @State private var failedAddIds: [String] = []
  @State private var isAdding = false
  @State private var blockGeneration = UUID()

  var body: some View {
    Group {
      if store.isLoadingBlacklist && store.blacklist.isEmpty {
        NELoadingView(style: .skeleton(rows: 5))
      } else if store.blacklistLoadFailed && store.blacklist.isEmpty {
        NEEmptyStateView(assetIcon: "lock", title: NEL10n.text("common_failed"),
          message: NEL10n.text("list_load_failed_message"), actionTitle: NEL10n.text("common_retry"), action: { store.loadBlacklist() })
      } else if store.blacklist.isEmpty {
        NEEmptyStateView(assetIcon: "lock", title: NEL10n.text("blacklist_empty_title"), message: NEL10n.text("blacklist_empty_message"))
      } else {
        List {
      ForEach(store.blacklist) { item in
        HStack(spacing: skin.spacing.m) {
          NEAvatarView(url: item.avatarURL, name: item.name, accountId: item.accountId)
          Text(item.name).font(Font(ne: skin.fonts.body)).foregroundColor(skin.colors.textPrimary)
          Spacer()
          Button(NEL10n.text("contact_unblock")) { store.unblock(item.accountId) }
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.accent)
        }
        .listRowBackground(skin.colors.surface)
      }
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .bottom) {
          if store.blacklistLoadFailed {
            Button(NEL10n.text("common_retry")) { store.loadBlacklist() }
              .foregroundColor(skin.colors.accent)
              .frame(maxWidth: .infinity, minHeight: 44)
              .background(skin.colors.surface)
          }
        }
      }
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("contacts_blacklist"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Button {
          guard NENetworkMonitor.shared.isConnected else {
            NEToast.show(NEL10n.text("network_error"))
            return
          }
          guard !isAdding, let accountId = appState.authStore.currentAccountId else { return }
          selectionAccountId = accountId
          showsAdd = true
        } label: {
          NEIconView(skin.icons.plus, size: 24, color: skin.colors.textPrimary)
            .modifier(NEGlassCircleControl(placement: .nativeToolbar))
        }
        .disabled(isAdding)
        .accessibilityLabel(NEL10n.text("contact_add_to_blacklist"))
        .accessibilityIdentifier("blacklist.add")
      }
    }
    .sheet(isPresented: $showsAdd) {
      NEContactUIModule.selectionView(configuration: NEContactSelectionConfiguration(
        mode: .multiple, limit: Int.max, excludedAccountIds: Set(store.blacklist.map(\.accountId))
      ), appState: appState) { ids in
        guard showsAdd, let accountId = selectionAccountId,
              accountId == appState.authStore.currentAccountId else { return }
        showsAdd = false
        addToBlacklist(ids, accountId: accountId)
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if isAdding {
        ProgressView().tint(skin.colors.accent).frame(maxWidth: .infinity, minHeight: 44)
          .background(skin.colors.surface)
      } else if !failedAddIds.isEmpty {
        HStack {
          Text(NEL10n.format("blacklist_add_failed_format", failedAddIds.count))
            .font(Font(ne: skin.fonts.caption)).foregroundColor(skin.colors.textSecondary)
          Spacer()
          Button(NEL10n.text("common_retry")) {
            guard let accountId = appState.authStore.currentAccountId else { return }
            addToBlacklist(failedAddIds, accountId: accountId)
          }
          .foregroundColor(skin.colors.accent)
          .accessibilityIdentifier("blacklist.add.retry")
        }
        .padding(12).background(skin.colors.surface)
      }
    }
    .onAppear {
      store.loadBlacklist()
      store.reload()
    }
    .onChange(of: appState.authStore.currentAccountId) { _ in
      blockGeneration = UUID()
      isAdding = false
      failedAddIds = []
      selectionAccountId = nil
      showsAdd = false
    }
    .onDisappear {
      // Sheet completion starts its own generation; leaving the owning page rejects
      // UI callbacks from a batch that has already been submitted.
      blockGeneration = UUID()
      isAdding = false
    }
  }

  private func addToBlacklist(_ ids: [String], accountId: String) {
    guard !isAdding, accountId == appState.authStore.currentAccountId else { return }
    guard NENetworkMonitor.shared.isConnected else { NEToast.show(NEL10n.text("network_error")); return }
    let blocked = Set(store.blacklist.map(\.accountId))
    var seen: Set<String> = []
    let pending = ids.filter { $0 != accountId && !blocked.contains($0) && seen.insert($0).inserted }
    guard !pending.isEmpty else { failedAddIds = []; return }
    let generation = UUID()
    blockGeneration = generation
    isAdding = true
    failedAddIds = []
    var remaining = pending.count
    var failed: Set<String> = []
    for id in pending {
      store.block(id) { ok in
        Task { @MainActor in
          guard blockGeneration == generation, accountId == appState.authStore.currentAccountId else { return }
          if !ok { failed.insert(id) }
          remaining -= 1
          if remaining == 0 {
            isAdding = false
            failedAddIds = pending.filter { failed.contains($0) }
          }
        }
      }
    }
  }
}

/// The contact card shares one avatar-led confirmation sheet for contact actions.
/// SDK mutations remain with the owning page; this component only presents intent.
struct NEContactActionConfirmation: View {
  enum Action {
    case block, delete

    var titleKey: String {
      switch self {
      case .block: return "friend_block_confirm_name"
      case .delete: return "friend_delete_confirm_name"
      }
    }

    var confirmKey: String {
      switch self {
      case .block: return "friend_block"
      case .delete: return "common_delete"
      }
    }

    var accessibilityPrefix: String {
      self == .delete ? "friend.deleteConfirmation" : "friend.blockConfirmation"
    }
  }

  let avatarURL: URL?
  let name: String
  let accountId: String
  let action: Action
  let onConfirm: () -> Void
  let onCancel: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        VStack(spacing: 16) {
          NEAvatarView(url: avatarURL, name: name, accountId: accountId, size: 80)
          Text(NEL10n.format(action.titleKey, name))
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(skin.colors.textPrimary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 26)
        }
        .padding(.top, 40)
        .padding(.bottom, 20)
        .padding(.horizontal, 20)
        VStack(spacing: 16) {
          Button(action: onConfirm) {
            Text(NEL10n.text(action.confirmKey))
              .foregroundColor(skin.colors.dangerInk)
              .frame(maxWidth: .infinity, minHeight: 40)
              .background(Capsule().fill(skin.colors.inputBackground))
          }
          .accessibilityIdentifier(action.accessibilityPrefix + ".confirm")
          Button(action: onCancel) {
            Text(NEL10n.text("common_cancel"))
              .foregroundColor(skin.colors.textPrimary)
              .frame(maxWidth: .infinity, minHeight: 40)
              .background(Capsule().fill(skin.colors.inputBackground))
          }
          .accessibilityIdentifier(action.accessibilityPrefix + ".cancel")
        }
        .font(.system(size: 17))
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
      }
    }
    .background(skin.colors.surface)
    .ignoresSafeArea(.container, edges: .bottom)
    .accessibilityIdentifier(action.accessibilityPrefix)
  }
}
