import SwiftUI
import NEChatCoreKitOS
struct CollectionListView: View {
  @ObservedObject var store: NECollectionStore
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin

  var body: some View {
    GeometryReader { viewport in
      Group {
        if !store.isCurrentAccountSnapshot {
          Color.clear
        } else if store.isLoading && store.items.isEmpty {
          NELoadingView(style: .skeleton(rows: 5))
        } else if store.loadFailed && store.items.isEmpty {
          NEEmptyStateView(icon: "bookmark", title: NEL10n.text("common_failed"),
            message: NEL10n.text("list_load_failed_message"), actionTitle: NEL10n.text("common_retry"),
            action: store.retry)
        } else if store.items.isEmpty {
          NEEmptyStateView(icon: "bookmark", title: NEL10n.text("collection_empty_title"), message: NEL10n.text("collection_empty_message"))
        } else {
          List {
            ForEach(store.items) { item in
              Button {
                guard let accountId = appState.authStore.currentAccountId,
                      accountId == NEAccountContext.accountId,
                      store.isCurrentAccountSnapshot, item.isCurrentAccountSession else { return }
                appState.router.push(.collectionDetail(item: item, accountId: accountId))
              } label: {
                VStack(alignment: .leading, spacing: 4) {
                  if let message = item.message {
                    NESavedMessagePreview(message: message, viewportWidth: viewport.size.width)
                  } else {
                    Text(item.text.isEmpty ? NEL10n.text("msg_custom") : item.text)
                      .font(Font(ne: skin.fonts.body))
                      .foregroundColor(skin.colors.textPrimary)
                      .lineLimit(3)
                  }
                  Text(NEDateFormat.chatTimelineTime(
                    Date(timeIntervalSince1970: item.createTime),
                    language: NELocalizationManager.shared.language
                  ))
                  .font(Font(ne: skin.fonts.tiny))
                  .foregroundColor(skin.colors.textSecondary)
                }
              }
              .buttonStyle(.plain)
              .accessibilityIdentifier("collection.item.\(item.id)")
              .listRowBackground(skin.colors.surface)
              .onAppear {
                if item.id == store.items.last?.id, store.hasMore, !store.loadFailed { store.loadMore() }
              }
              .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(NEL10n.text("action_forward")) {
                  guard store.isCurrentAccountSnapshot, item.isCurrentAccountSession else { return }
                  appState.pendingCollectionForward = item
                  appState.router.push(.picker(mode: .forward))
                }
                .tint(skin.colors.accent)
                Button(NEL10n.text("common_delete"), role: .destructive) {
                  store.remove(item)
                }
              }
            }
            .onDelete { indexSet in
              let selected = indexSet.compactMap { store.items.indices.contains($0) ? store.items[$0] : nil }
              selected.forEach(store.remove)
            }
            if store.isLoading {
              ProgressView().frame(maxWidth: .infinity)
                .listRowBackground(skin.colors.surface)
            } else if store.loadFailed {
              Button(NEL10n.text("common_retry"), action: store.retry)
                .foregroundColor(skin.colors.accent)
                .listRowBackground(skin.colors.surface)
            }
          }
          .listStyle(.plain)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("settings_collection"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .onAppear { store.load() }
    .onReceive(appState.authStore.$state) { state in
      let accountId: String?
      if case .loggedIn(let id) = state { accountId = id } else { accountId = nil }
      if store.loadedAccountId != accountId || !store.isCurrentAccountSnapshot { store.resetForAccountChange() }
    }
  }
}


/// A collection is an immutable saved message. This store only owns local preview state;
/// it never starts an active conversation, marks messages read or subscribes to chat events.
struct CollectionDetailView: View {
  let item: NECollectionItem
  @StateObject private var store: NEChatStore
  @ObservedObject private var settingsStore: NESettingsStore
  @ObservedObject private var profiles = NEProfileResolver.shared
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  private let sourceAccountId: String
  @State private var isPageVisible = false
  @State private var sourceAccountIsActive = true
  @State private var imagePager: ImagePager?
  @State private var videoItem: VideoItem?
  @State private var filePreview: ChatFilePreviewItem?
  @State private var pendingFilePreview: NEChatMessageItem?

  @MainActor
  init(item: NECollectionItem, sourceAccountId: String, settingsStore: NESettingsStore) {
    self.item = item
    self.sourceAccountId = sourceAccountId
    _settingsStore = ObservedObject(wrappedValue: settingsStore)
    _store = StateObject(wrappedValue: NEChatStore(conversationId: "collection." + item.id, conversationType: .p2p))
  }

  var body: some View {
    Group {
      if !sourceAccountIsActive || sourceAccountId != NEAccountContext.accountId || !item.isCurrentAccountSession {
        Color.clear
      } else if let message = item.detailMessage, hasAvailableContent(message) {
        messageList(message)
      } else {
        NEEmptyStateView(icon: "bookmark", title: NEL10n.text("settings_collection"),
          message: NEL10n.text("collection_content_unavailable"))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("settings_collection"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .accessibilityIdentifier("collection.detail.page")
    .onAppear { isPageVisible = true }
    .onDisappear {
      isPageVisible = false
      pendingFilePreview = nil
      store.stop()
    }
    .task(id: item.detailMessage?.senderId) {
      guard sourceAccountId == NEAccountContext.accountId, item.isCurrentAccountSession,
            let message = item.detailMessage else { return }
      await profiles.resolveUsers([message.senderId, message.replySenderId].filter { !$0.isEmpty })
    }
    .onReceive(store.$downloadedURLs) { _ in
      Task { @MainActor in resolvePendingFile() }
    }
    .onReceive(store.$downloadProgress) { _ in
      Task { @MainActor in resolvePendingFile() }
    }
    .onReceive(appState.authStore.$state) { state in
      let accountId: String?
      if case .loggedIn(let id) = state { accountId = id } else { accountId = nil }
      sourceAccountIsActive = accountId == sourceAccountId && item.isCurrentAccountSession
      guard !sourceAccountIsActive else { return }
      isPageVisible = false
      pendingFilePreview = nil
      imagePager = nil
      videoItem = nil
      filePreview = nil
      store.stop()
    }
    .fullScreenCover(item: $imagePager) { pager in
      NEImagePagerView(urls: pager.urls, start: pager.start) { imagePager = nil }
    }
    .fullScreenCover(item: $videoItem) { item in
      NEVideoPreviewView(url: item.url) { videoItem = nil }
    }
    .fullScreenCover(item: $filePreview) { item in
      NEFilePreviewView(url: item.url, fileName: item.fileName) { filePreview = nil }
    }
  }

  private var canInteract: Bool {
    isPageVisible && sourceAccountIsActive && sourceAccountId == NEAccountContext.accountId && item.isCurrentAccountSession
  }

  private func hasAvailableContent(_ message: NEChatMessageItem) -> Bool {
    switch message.kind {
    case .image, .audio, .video, .file: return store.mediaURL(for: message) != nil
    case .mergedForward: return message.mergeURL != nil
    case .custom, .other: return false
    default: return !message.text.isEmpty
    }
  }

  private func messageList(_ message: NEChatMessageItem) -> some View {
    let ids = Set([message.senderId, message.replySenderId].filter { !$0.isEmpty })
    let names = Dictionary(uniqueKeysWithValues: ids.map { ($0, profiles.displayName(accountId: $0)) })
    let avatars = Dictionary(uniqueKeysWithValues: ids.compactMap { id in
      profiles.avatarURL(accountId: id).map { (id, $0) }
    })
    return NEUIKitMessageList(messages: [message], reactions: [:], showsAvatars: !message.senderId.isEmpty,
      avatars: avatars, names: names, isSelecting: false, selectedIds: [], hasMore: false, hasMoreNewer: false,
      playingMessageId: store.playingMessageId, scrollTarget: nil, pinnedIds: [], translations: [:],
      readMap: [:], readCounts: [:], readTotals: [:], readReceiptsEnabled: false,
      fontScale: CGFloat(settingsStore.fontScale), bottomObstruction: 0,
      uploadProgress: [:], downloadProgress: store.downloadProgress,
      onLoadMore: {}, onLoadMoreNewer: {}, onScrolled: { _ in }, onToggleSelection: { _ in },
      actions: NEUIKitMessageActions(
        react: { _, _ in }, reply: { _ in }, forward: { _ in }, copy: { _ in }, delete: { _ in }, revoke: { _ in },
        previewImages: { _, _ in
          guard canInteract else { return }
          guard let url = store.mediaURL(for: message) else { unavailable(); return }
          imagePager = ImagePager(urls: [url], start: 0)
        },
        playAudio: { message in
          guard canInteract else { return }
          guard store.mediaURL(for: message) != nil else { unavailable(); return }
          store.playAudio(message)
        },
        playVideo: { message in
          guard canInteract else { return }
          guard let url = store.mediaURL(for: message) else { unavailable(); return }
          videoItem = VideoItem(url: url)
        }, openFile: openFile,
        openMerged: { message in
          guard canInteract else { return }
          guard message.mergeURL != nil else { unavailable(); return }
          appState.router.push(.mergedForward(conversationId: store.conversationId, type: .p2p, message: message))
        },
        openProfile: openProfile, copyMessage: { _ in }, selectMessage: { _ in }, openEmojiPicker: {},
        pin: { _ in }, unpin: { _ in }, collect: { _ in }, resend: { _ in },
        call: { _ in if canInteract { unavailable() } },
        jumpToReply: jumpToReply, readDetail: { _ in },
        audioWaveform: { message in
          guard sourceAccountId == NEAccountContext.accountId, item.isCurrentAccountSession else { return nil }
          let levels = await store.audioWaveform(for: message)
          guard sourceAccountId == NEAccountContext.accountId, item.isCurrentAccountSession else { return nil }
          return levels
        }),
      isReadOnly: true, allowsMessageInteractions: canInteract, audioPlayback: store.audioPlayback)
      .accessibilityIdentifier("collection.detail.message")
  }

  private func openProfile(_ accountId: String) {
    guard canInteract else { return }
    guard !accountId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { unavailable(); return }
    appState.router.push(.contact(accountId: accountId))
  }

  private func jumpToReply(_ messageId: String) {
    guard canInteract else { return }
    guard !messageId.isEmpty, let original = item.originalConversation,
          sourceAccountId == appState.authStore.currentAccountId else { unavailable(); return }
    appState.pendingChatAnchor = NEChatAnchorRequest(accountId: sourceAccountId, conversationId: original.id,
      messageId: messageId, type: original.type)
    let route = NERoute.chat(conversationId: original.id, type: original.type)
    if appState.router.path.contains(route) { appState.router.popTo(route) }
    else { appState.router.push(route) }
  }

  private func unavailable() {
    NEToast.show(NEL10n.text("collection_content_unavailable"))
  }

  private func openFile(_ message: NEChatMessageItem) {
    guard canInteract else { return }
    pendingFilePreview = nil
    if let item = ChatFilePreviewItem(url: store.availableDownloadedURL(for: message), message: message,
                                     accountId: sourceAccountId) {
      filePreview = item
      return
    }
    guard store.mediaURL(for: message) != nil else { unavailable(); return }
    pendingFilePreview = message
    store.download(message)
    resolvePendingFile()
    if pendingFilePreview != nil, store.downloadProgress[message.id] != nil {
      NEToast.show(NEL10n.text("chat_downloading"))
    }
  }

  private func resolvePendingFile() {
    guard let message = pendingFilePreview else { return }
    guard canInteract else { pendingFilePreview = nil; return }
    if let item = ChatFilePreviewItem(url: store.availableDownloadedURL(for: message), message: message,
                                     accountId: sourceAccountId) {
      pendingFilePreview = nil
      filePreview = item
    } else if store.downloadProgress[message.id] == nil {
      pendingFilePreview = nil
    }
  }
}
