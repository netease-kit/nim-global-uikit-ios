import SwiftUI
import NEChatCoreKitOS

/// Single public entry point for chat and team modules.
public enum NEChatUIModule {
  @MainActor
  public static func view(route: NERoute, appState: NEAppState) -> AnyView {
    guard supports(route: route) else {
      return AnyView(NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("team_type_unsupported"), message: ""))
    }
    switch route {
    case .chat(let conversationId, let type):
      return AnyView(ChatView(conversationId: conversationId, conversationType: type, teamStore: appState.teamStore, contactStore: appState.contactStore, settingsStore: appState.settingsStore))
    case .chatSearch(let conversationId, let type):
      return AnyView(ChatHistorySearchPage(conversationId: conversationId, conversationType: type))
    case .chatSearchTab(let conversationId, let type, let tab):
      return AnyView(ChatHistorySearchPage(conversationId: conversationId, conversationType: type, initialTab: tab))
    case .mergedForward(let conversationId, let type, let message):
      return AnyView(MergedForwardView(conversationId: conversationId, conversationType: type,
        source: message, settingsStore: appState.settingsStore))
    case .readStatus(let context):
      return AnyView(ChatReadStatusPage(context: context, teamStore: appState.teamStore))
    case .teamList:
      return AnyView(TeamListView(store: appState.teamStore))
    case .teamSearch:
      return AnyView(TeamSearchView(store: appState.teamStore))
    case .teamProfile(let teamId, let teamTypeRaw), .teamManagement(let teamId, let teamTypeRaw):
      return AnyView(TeamProfileView(store: appState.teamStore, conversationStore: appState.conversationStore, teamId: teamId, teamTypeRaw: teamTypeRaw))
    case .teamCard(let teamId, let teamTypeRaw):
      return AnyView(TeamJoinProfileView(store: appState.teamStore, teamId: teamId, teamTypeRaw: teamTypeRaw))
    case .teamSetting(let teamId, let teamTypeRaw):
      return AnyView(TeamSettingView(teamStore: appState.teamStore, conversationStore: appState.conversationStore, teamId: teamId, teamTypeRaw: teamTypeRaw))
    case .teamMembers(let teamId, let teamTypeRaw):
      return AnyView(TeamMemberListView(store: appState.teamStore, teamId: teamId, teamTypeRaw: teamTypeRaw))
    case .teamMemberPicker(let teamId, let teamTypeRaw):
      return AnyView(TeamMemberPickerView(contacts: appState.contactStore, teamStore: appState.teamStore, teamId: teamId, teamTypeRaw: teamTypeRaw))
    case .teamAdmins(let teamId, let teamTypeRaw):
      return AnyView(TeamAdminListView(store: appState.teamStore, teamId: teamId, teamTypeRaw: teamTypeRaw))
    case .teamAdminPicker(let teamId, let teamTypeRaw):
      return AnyView(TeamAdminPickerView(store: appState.teamStore, teamId: teamId, teamTypeRaw: teamTypeRaw))
    case .pinned(let conversationId, let conversationTypeRaw):
      return AnyView(PinnedMessagesView(conversationId: conversationId, conversationTypeRaw: conversationTypeRaw))
    case .collection:
      return AnyView(CollectionListView(store: appState.collectionStore))
    case .collectionDetail(let item, let accountId):
      return AnyView(CollectionDetailView(item: item, sourceAccountId: accountId, settingsStore: appState.settingsStore))
    default:
      return AnyView(EmptyView())
    }
  }

  public static func supports(route: NERoute) -> Bool {
    switch route {
    case .chat(let id, _), .chatSearch(let id, _), .chatSearchTab(let id, _, _), .mergedForward(let id, _, _), .pinned(let id, _):
      return NETeamSupportPolicy.supportsConversationId(id)
    case .readStatus(let context):
      return NETeamSupportPolicy.supportsConversationId(context.conversationId)
    case .teamProfile(_, let raw), .teamManagement(_, let raw), .teamCard(_, let raw),
         .teamSetting(_, let raw), .teamMembers(_, let raw), .teamMemberPicker(_, let raw), .teamAdmins(_, let raw),
         .teamAdminPicker(_, let raw):
      return NETeamSupportPolicy.supportsTeamType(raw: raw)
    default: return true
    }
  }

}

#if OVERSEAS_UI_TESTING
extension NEChatUIModule {
  /// Production permission rows and bottom-sheet content, using only local fake callbacks.
  @MainActor
  public static func popupAnchorFixture(onSelect: @escaping (String, Int) -> Void) -> AnyView {
    AnyView(NETeamPermissionPopupFixture(onSelect: onSelect))
  }

  /// Production composer content with isolated drafts and only local callback counters.
  @MainActor
  public static func mutedComposerFixture() -> AnyView {
    AnyView(NEChatMutedComposerFixture())
  }

  /// The real input and message bridge, isolated from login and SDK submission.
  @MainActor
  public static func sendFocusFixture() -> AnyView {
    AnyView(NEComposerSendFocusFixture())
  }
}

@MainActor
private struct NEComposerSendFocusFixture: View {
  @Environment(\.neSkin) private var skin
  @StateObject private var store: NEChatStore
  @State private var composerHeight: CGFloat = 64
  @State private var sends = 0
  @State private var messages: [NEChatMessageItem] = (0..<24).map { index in
    NEChatMessageItem(id: "send-focus-history-\(index)", text: "Focus fixture history \(index)",
      isSelf: false, senderId: "fixture-peer", createTime: TimeInterval(index + 1),
      isFailed: false, isSending: false)
  }
  private let defaultsDomain: String

  init() {
    let domain = "ne.send-focus-fixture." + UUID().uuidString
    defaultsDomain = domain
    let defaults = UserDefaults(suiteName: domain)!
    // The team store is never started and the callback below never calls SDK send.
    _store = StateObject(wrappedValue: NEChatStore(conversationId: "fixture-owner|2|send-focus-ui-fixture",
      conversationType: .team, draftStore: defaults))
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("Send focus fixture").accessibilityIdentifier("sendFocus.fixture.title")
        Text(verbatim: String(sends)).accessibilityIdentifier("sendFocus.fixture.sends")
        Text(verbatim: String((store.draft as NSString).length))
          .accessibilityIdentifier("sendFocus.fixture.draftLength")
      }
      .font(.system(size: 11))
      .padding(8)
      messageList
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
          ChatInputBar(store: store, initialText: "", showsEmoji: false, showsMore: false,
            isRecording: false, onEmoji: {}, onCamera: {}, onMic: {}, onMore: {},
            onSend: send, onMention: {})
            .background(ChatGlassBackground(edge: .bottom).ignoresSafeArea(edges: .bottom))
            .background(GeometryReader { geometry in
              Color.clear.preference(key: ChatComposerHeightKey.self, value: geometry.size.height)
            })
        }
    }
    .foregroundColor(skin.colors.textPrimary)
    .background(skin.colors.canvas)
    .background(NEKeyboardDismissInstaller().allowsHitTesting(false))
    .onPreferenceChange(ChatComposerHeightKey.self) { height in
      if height > 0, abs(composerHeight - height) > 0.5 { composerHeight = height }
    }
    .onDisappear { UserDefaults.standard.removePersistentDomain(forName: defaultsDomain) }
  }

  private var messageList: NEUIKitMessageList {
    NEUIKitMessageList(messages: messages, reactions: [:], showsAvatars: false, avatars: [:], names: [:],
      isSelecting: false, selectedIds: [], hasMore: false, playingMessageId: nil, scrollTarget: nil,
      pinnedIds: [], translations: [:], readMap: [:], readCounts: [:], readTotals: [:],
      readReceiptsEnabled: false, fontScale: 1, bottomObstruction: composerHeight,
      uploadProgress: [:], downloadProgress: [:], onLoadMore: {}, onScrolled: { _ in },
      onToggleSelection: { _ in })
  }

  private func send() {
    let draft = store.draft
    guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    sends += 1
    messages.append(NEChatMessageItem(id: "local-send-focus-\(sends)", text: draft,
      isSelf: true, senderId: "fixture-owner", createTime: TimeInterval(100 + sends),
      isFailed: false, isSending: true))
    store.draft = ""
  }
}

@MainActor
private struct NEChatMutedComposerFixture: View {
  @Environment(\.neSkin) private var skin
  @StateObject private var store: NEChatStore
  @State private var muted = true
  @State private var showsEmoji = false
  @State private var showsMore = false
  @State private var focusRequest = 0
  @State private var events: [String] = []
  private let defaultsDomain: String

  init() {
    let domain = "ne.muted-composer-fixture." + UUID().uuidString
    defaultsDomain = domain
    let defaults = UserDefaults(suiteName: domain)!
    _store = StateObject(wrappedValue: NEChatStore(conversationId: "fixture-owner|2|muted-ui-fixture",
      conversationType: .team, draftStore: defaults))
  }

  var body: some View {
    VStack(spacing: 12) {
      Text("Muted composer fixture")
        .font(.system(size: 17, weight: .semibold))
        .accessibilityIdentifier("muted.fixture.title")
      VStack(spacing: 8) {
        HStack(spacing: 12) {
          Button("Toggle muted", action: toggleMuted)
            .accessibilityIdentifier("muted.fixture.toggle")
          Button("Seed long @ draft", action: seedDraft)
            .accessibilityIdentifier("muted.fixture.seed")
        }
        HStack(spacing: 12) {
          Button("Request focus") { focusRequest += 1 }
            .accessibilityIdentifier("muted.fixture.focus")
          Button("Clear callbacks") { events = [] }
            .accessibilityIdentifier("muted.fixture.clear")
        }
      }
      .font(.system(size: 12))
      .buttonStyle(.bordered)
      .tint(skin.colors.accent)
      Text(verbatim: muted ? "muted" : "active")
        .accessibilityIdentifier("muted.fixture.state")
      Text(verbatim: "\(events.count)|\(events.last ?? "none")")
        .accessibilityIdentifier("muted.fixture.events")
      Text(verbatim: documentSummary)
        .font(.system(size: 10))
        .lineLimit(3)
        .accessibilityIdentifier("muted.fixture.document")
      Spacer(minLength: 0)
      composer
        .background(ChatGlassBackground(edge: .bottom).ignoresSafeArea(edges: .bottom))
    }
    .padding(.top, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .foregroundColor(skin.colors.textPrimary)
    .background(skin.colors.canvas)
    .onDisappear { UserDefaults.standard.removePersistentDomain(forName: defaultsDomain) }
  }

  private var documentSummary: String {
    let document = store.mentionDocument
    return "chars=\((document.text as NSString).length); tokens=\(document.validTokens().count); "
      + "ids=\(document.validTokens().map(\.accountId).joined(separator: ",")); "
      + "selection=\(document.selection.location),\(document.selection.length)"
  }

  private var composer: ChatRegularComposer {
    ChatRegularComposer(hasMentionNavigation: false,
      mentionNavigation: { ChatMentionNavigation(count: 0, isLocating: false, onLocate: {}) },
      reply: { nil }, peerTyping: false, isChatMuted: muted, unavailableText: nil,
      showsVoiceInput: false,
      recordingPanel: {
        ChatRecordingContent(bar: ChatRecordingBar(levels: [], elapsed: 0, isRecording: false,
          onCancel: { record("record.cancel") }, onSend: { record("record.send") }))
      }, inputBar: { inputBar }, showsMore: showsMore,
      morePanel: { ChatMorePanel(onPhotos: { record("photos") }, onFile: { record("file") }) },
      showsEmoji: showsEmoji,
      emojiPanel: { ChatEmojiPanel(canDelete: !store.draft.isEmpty, onSelect: { glyph in
        var document = store.mentionDocument
        document.replaceCharacters(in: document.selection, with: glyph)
        store.mentionDocument = document
        record("emoji.insert")
      }, onDelete: {
        var document = store.mentionDocument
        document.deleteBackward()
        store.mentionDocument = document
        record("emoji.delete")
      }) })
  }

  private var inputBar: ChatInputBar {
    ChatInputBar(store: store, initialText: "", showsEmoji: showsEmoji, showsMore: showsMore,
      isRecording: false, onEmoji: {
        showsEmoji.toggle()
        showsMore = false
        record("emoji")
      }, onCamera: { record("camera") }, onMic: { record("mic") }, onMore: {
        showsMore.toggle()
        showsEmoji = false
        record("more")
      }, onSend: { record("send") }, onMention: { record("mention") },
      focusRequest: focusRequest, onKeyboardFocus: {
        showsEmoji = false
        showsMore = false
        record("focus")
      }, isMuted: muted)
  }

  private func toggleMuted() {
    muted.toggle()
    if muted { showsEmoji = false; showsMore = false }
  }

  private func seedDraft() {
    var document = NEMentionDocument()
    document.insertMention(accountId: "fixture-peer", name: "Fixture Sender")
    document.replaceCharacters(in: document.selection,
      with: String(repeating: "Preserved draft line 😀\n", count: 14) + "TAIL")
    document.selection = NSRange(location: (document.text as NSString).length - 3, length: 2)
    store.mentionDocument = document
  }

  private func record(_ event: String) { events.append(event) }
}

private struct NETeamPermissionPopupFixture: View {
  let onSelect: (String, Int) -> Void
  @State private var pendingPermission: NETeamPermissionRequest?
  @State private var inviteMode = 0
  @State private var editMode = 0

  private var owner: NETeamPermissionOwner {
    NETeamPermissionOwner(teamId: "popup-permission-fixture", teamTypeRaw: 1,
      accountId: NEAccountContext.accountId, sessionGeneration: NEAccountContext.generation)
  }

  var body: some View {
    VStack(spacing: 0) {
      NETeamPermissionMenu(title: NEL10n.text("team_invite_permission"),
        value: NEL10n.text(inviteMode == 1 ? "team_everyone" : "team_owner"),
        identifier: "group.permission.invite") { open(.invite) }
      NETeamPermissionMenu(title: NEL10n.text("team_edit_permission"),
        value: NEL10n.text(editMode == 1 ? "team_everyone" : "team_owner"),
        identifier: "group.permission.edit") { open(.editInfo) }
    }
    .background {
      NETeamPermissionSheet(request: pendingPermission,
        selectedValue: pendingPermission?.kind == .invite ? inviteMode : editMode,
        isEnabled: pendingPermission?.owner == owner,
        onSelect: select, onCancel: cancel)
    }
    .onChange(of: owner) { _ in pendingPermission = nil }
    .onDisappear { pendingPermission = nil }
  }

  private func open(_ kind: NETeamPermissionKind) {
    guard pendingPermission == nil else { return }
    pendingPermission = NETeamPermissionRequest(kind: kind, owner: owner)
  }

  private func cancel(_ request: NETeamPermissionRequest) {
    guard pendingPermission?.id == request.id else { return }
    pendingPermission = nil
  }

  private func select(_ request: NETeamPermissionRequest, value: Int) {
    guard pendingPermission?.id == request.id else { return }
    pendingPermission = nil
    guard request.owner == owner else { return }
    if request.kind == .invite { inviteMode = value }
    else { editMode = value }
    onSelect(request.kind.identifier, value)
  }
}
#endif
