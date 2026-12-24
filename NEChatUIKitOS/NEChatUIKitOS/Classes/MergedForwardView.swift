import SwiftUI
import NEChatCoreKitOS

/// One native navigation destination owns one immutable archive and its media state.
/// Parent destinations stay mounted so nested archives preserve their content and position.
struct MergedForwardView: View {
  let conversationId: String
  let conversationType: NEConversationType
  let source: NEChatMessageItem
  @StateObject private var store: NEChatStore
  @ObservedObject private var settingsStore: NESettingsStore
  @ObservedObject private var profiles = NEProfileResolver.shared
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @State private var requested = false
  @State private var isPageVisible = false
  @State private var loadedAccountId: String?

  @MainActor
  init(conversationId: String, conversationType: NEConversationType, source: NEChatMessageItem,
       settingsStore: NESettingsStore) {
    self.conversationId = conversationId
    self.conversationType = conversationType
    self.source = source
    _settingsStore = ObservedObject(wrappedValue: settingsStore)
    _store = StateObject(wrappedValue: NEChatStore(conversationId: conversationId, conversationType: conversationType))
  }

  var body: some View {
    Group {
      if loadedAccountId != appState.authStore.currentAccountId {
        Color.clear
      } else if store.mergedLoading {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if store.mergedLoadFailed {
        NEEmptyStateView(icon: "doc.text", title: NEL10n.text("common_failed"),
          message: NEL10n.text("list_load_failed_message"), actionTitle: NEL10n.text("common_retry"),
          action: load)
      } else {
        messageList
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("chat_history"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .accessibilityIdentifier("merged.detail.page")
    .onAppear {
      isPageVisible = true
      if !requested { load() }
    }
    .onDisappear {
      isPageVisible = false
      store.stop()
      // A child or media cover preserves a completed archive. If loading was
      // interrupted, allow this same destination to retry when it becomes visible.
      if store.mergedMessages.isEmpty && !store.mergedLoadFailed { requested = false }
    }
    .task(id: Set(store.mergedMessages.flatMap { [$0.senderId, $0.replySenderId] })) {
      await profiles.resolveUsers(Array(Set(store.mergedMessages.flatMap { [$0.senderId, $0.replySenderId] }
        .filter { !$0.isEmpty })))
    }
    .onReceive(appState.authStore.$state) { state in
      let account: String?
      if case .loggedIn(let id) = state { account = id } else { account = nil }
      guard account != loadedAccountId else { return }
      store.stop()
    }

  }

  private var messageList: some View {
    let messages = store.mergedMessages.map { $0.historyPreview() }
    let ids = Set(messages.flatMap { [$0.senderId, $0.replySenderId] }.filter { !$0.isEmpty })
    let names = Dictionary(uniqueKeysWithValues: ids.map { ($0, profiles.displayName(accountId: $0)) })
    let avatars = Dictionary(uniqueKeysWithValues: ids.compactMap { id in
      profiles.avatarURL(accountId: id).map { (id, $0) }
    })
    return NEUIKitMessageList(messages: messages, reactions: [:], showsAvatars: true,
      avatars: avatars, names: names, isSelecting: false, selectedIds: [], hasMore: false, hasMoreNewer: false,
      playingMessageId: store.playingMessageId, scrollTarget: nil, pinnedIds: [], translations: [:],
      readMap: [:], readCounts: [:], readTotals: [:], readReceiptsEnabled: false,
      fontScale: CGFloat(settingsStore.fontScale), bottomObstruction: 0,
      uploadProgress: [:], downloadProgress: store.downloadProgress,
      onLoadMore: {}, onLoadMoreNewer: {}, onScrolled: { _ in }, onToggleSelection: { _ in },
      actions: nil, isReadOnly: true, allowsMessageInteractions: false)
      .accessibilityIdentifier("merged.messageList")
  }

  private func load() {
    guard isPageVisible else { return }
    loadedAccountId = appState.authStore.currentAccountId
    requested = true
    store.openMergedForward(source)
  }

}
