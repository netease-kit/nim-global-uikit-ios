import AVKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import NEChatCoreKitOS
struct ChatView: View {
  private static let pendingAnchorMarker = "__ne_pending_chat_anchor__"
  let conversationId: String
  let conversationType: NEConversationType

  @StateObject private var store: NEChatStore
  @ObservedObject private var teamStore: NETeamStore
  @ObservedObject private var contactStore: NEContactStore
  @ObservedObject private var settingsStore: NESettingsStore
  @ObservedObject private var profiles = NEProfileResolver.shared
  @EnvironmentObject private var appState: NEAppState
  @ObservedObject private var configuration = NEChatConfiguration.shared
  @State private var pendingMessageConfirmation: ChatMessageConfirmation?
  @State private var isPageVisible = false
  @ObservedObject private var network = NENetworkMonitor.shared
  @Environment(\.neSkin) private var skin
  @State private var imagePager: ImagePager?
  @State private var pendingMediaForward: ChatMediaForwardIntent?
  @State private var composerHeight: CGFloat = 64
  @State private var wallpaper: UIImage?
  @State private var reactionPickerMessageId: String?
  @State private var filePreview: ChatFilePreviewItem?
  @State private var pendingFilePreview: ChatPendingFilePreview?
  @State private var showsSearch = false
  @State private var searchActionMessage: NEChatMessageItem?
  @State private var searchText = ""
  @State private var searchTarget: String?
  @State private var showsMentionPicker = false
  @State private var mentionTriggerRange: NSRange?
  @State private var composerFocusRequest = 0
  @State private var isLocatingMention = false
  @Environment(\.scenePhase) private var scenePhase
  @State private var videoItem: VideoItem?
  @State private var showsMore = false
  @State private var showsEmoji = false
  @State private var photoPickerRequest: ChatMediaPickerRequest?
  @State private var showsCamera = false
  @State private var showsFileImporter = false
  @State private var showsVoiceInput = false
  @State private var selectionGeneration = UUID()
  @State private var isSelecting = false
  @State private var isDeletingSelection = false
  @State private var selectedMessages: Set<String> = []
  @State private var resolvedTitle: String?
  @State private var onlineScope = "chat.\(UUID().uuidString)"

  @MainActor
  init(conversationId: String, conversationType: NEConversationType, teamStore: NETeamStore, contactStore: NEContactStore, startWithSearch: Bool = false, settingsStore: NESettingsStore? = nil) {
    self.conversationId = conversationId
    self.conversationType = conversationType
    self.teamStore = teamStore
    self.contactStore = contactStore
    _settingsStore = ObservedObject(wrappedValue: settingsStore ?? .shared)
    _store = StateObject(wrappedValue: NEChatStore(conversationId: conversationId, conversationType: conversationType))
    _showsSearch = State(initialValue: startWithSearch)
  }

  private var title: String {
    if conversationType == .p2p {
      let name = profiles.displayName(accountId: teamId)
      if name != teamId { return name }
    }
    if let resolvedTitle, !resolvedTitle.isEmpty { return resolvedTitle }
    if conversationType == .team,
       let team = teamStore.teams.first(where: { $0.id == teamId }) {
      return team.name
    }
    if conversationType == .p2p,
       let peer = contactStore.items.first(where: { $0.accountId == teamId }) {
      return peer.name
    }
    return appState.conversationStore.items.first { $0.id == conversationId }?.title ?? teamId
  }

  var body: some View {
    ChatListAndComposer(messageList: { messageListHost }, composer: { composer })
    .onPreferenceChange(ChatComposerHeightKey.self) { height in
      if height > 0, abs(composerHeight - height) > 0.5 { composerHeight = height }
    }
    .overlay(alignment: .top) {
      chatHeader
    }
    .background {
      ZStack {
        skin.colors.canvas
        if let wallpaper {
          Image(uiImage: wallpaper)
            .resizable()
            .scaledToFill()
            .ignoresSafeArea()
            .overlay(skin.colors.canvas.opacity(0.15))
        }
      }
      .ignoresSafeArea()
    }
    .ignoresSafeArea(.keyboard, edges: showsEmoji || showsMore ? .bottom : [])
    .ignoresSafeArea(.container, edges: showsEmoji ? .bottom : [])
    .sheet(isPresented: $showsSearch) {
      chatSearchSheet
    }
    .confirmationDialog(NEL10n.text("chat_more_actions"),
                        isPresented: Binding(get: { searchActionMessage != nil },
                                             set: { if !$0 { searchActionMessage = nil } }),
                        titleVisibility: .visible) {
      if let item = searchActionMessage {
        if item.kind == .image || item.kind == .video {
          Button(NEL10n.text("chat_find_in_chat")) {
            locateSearchMessage(item)
          }
        } else if !item.text.isEmpty {
          Button(NEL10n.text("common_copy")) {
            UIPasteboard.general.string = item.text
            NEToast.show(NEL10n.text("common_copied"))
            searchActionMessage = nil
          }
        }
        Button(NEL10n.text("action_forward")) {
          messageActions.forward(item)
          searchActionMessage = nil
        }
        Button(NEL10n.text("action_collect")) {
          store.collect(item)
          searchActionMessage = nil
        }
      }
      Button(NEL10n.text("common_cancel"), role: .cancel) { searchActionMessage = nil }
    }
    .onChange(of: store.isRecording) { recording in
      if !recording { showsVoiceInput = false }
    }
    .onChange(of: isChatMuted) { muted in
      if muted {
        hideKeyboard()
        showsMentionPicker = false
        mentionTriggerRange = nil
        photoPickerRequest = nil
        showsCamera = false
        showsFileImporter = false
        store.cancelRecording()
        showsVoiceInput = false
        showsMore = false
        showsEmoji = false
      }
    }
    .onChange(of: scenePhase) { phase in
      if phase == .active {
        store.refreshMentionNavigation()
      }
    }
    .onChange(of: network.isConnected) { connected in
      if connected {
        store.refreshMentionNavigation()
        store.loadLatest()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: ChatWallpaperStore.changedNotification)) { _ in
      wallpaper = ChatWallpaperStore.resolvedImage(for: conversationId)
    }
    .task(id: Set(store.pinnedOperators.values)) {
      await profiles.resolveUsers(Array(Set(store.pinnedOperators.values)))
    }
    .onChange(of: store.messages) { _ in
      Task { await store.resolveMessageProfiles() }
    }
    .onChange(of: invalidTeamReason) { reason in
      guard reason != nil else { return }
      store.cancelRecording()
      hideKeyboard()
      showsMentionPicker = false
      photoPickerRequest = nil
      showsCamera = false
      showsFileImporter = false
      showsMore = false
      showsEmoji = false
      showsVoiceInput = false
      pendingMediaForward = nil
      pendingMessageConfirmation = nil
    }
    .onChange(of: store.draft) { value in
      store.sendTyping(isTyping: !value.isEmpty)
    }
    .onReceive(store.$downloadedURLs) { urls in
      guard let pending = pendingFilePreview, urls[pending.message.id] != nil else { return }
      // Published sends before its stored value changes; resolve after the setter.
      Task { @MainActor in resolvePendingFilePreview() }
    }
    .onReceive(store.$downloadProgress) { progress in
      guard let pending = pendingFilePreview, progress[pending.message.id] == nil else { return }
      // Success clears progress before publishing its URL. Wait for both writes
      // before deciding whether completion succeeded or failed.
      Task { @MainActor in resolvePendingFilePreview() }
    }
    .onReceive(appState.authStore.$state) { state in
      let accountId: String?
      if case .loggedIn(let value) = state { accountId = value }
      else { accountId = nil }
      if pendingFilePreview?.accountId != accountId { pendingFilePreview = nil }
      if filePreview?.accountId != accountId { filePreview = nil }
      if photoPickerRequest?.accountId != accountId { photoPickerRequest = nil }
      if let pendingMessageConfirmation,
         accountId != pendingMessageConfirmation.accountId || !pendingMessageConfirmation.isCurrentSession {
        self.pendingMessageConfirmation = nil
      }
    }
    .onAppear {
      isPageVisible = true
      store.start()
      // Navigation transitions briefly report an intermediate container
      // height. Wait for the chat host and composer safe-area geometry to
      // settle before replacing the history window and scrolling to an anchor.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
        guard isPageVisible else { return }
        consumePendingAnchor()
      }
      wallpaper = ChatWallpaperStore.resolvedImage(for: conversationId)
      if store.draft.isEmpty, let legacyDraft = appState.viewStateStore.draft(for: "chat.\(conversationId)") {
        store.draft = legacyDraft
      }
      appState.viewStateStore.setDraft(nil, for: "chat.\(conversationId)")
      Task { await profiles.resolveUsers([teamId]) }
      if conversationType == .p2p {
        contactStore.reload()
        contactStore.subscribeOnlineStatus(accountIds: [teamId], scope: onlineScope)
      } else {
        Task { await profiles.resolveTeam(teamId: teamId, typeRaw: teamTypeRaw) }
        teamStore.load()
        teamStore.loadMembers(teamId: teamId, typeRaw: teamTypeRaw)
      }
      appState.conversationStore.reload()
      if ProcessInfo.processInfo.arguments.contains("-NETypingShow") {
        store.simulatePeerTyping()
      }
      if ProcessInfo.processInfo.arguments.contains("-NETypingTest") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
          store.sendTyping()
        }
      }
      if let callArg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-NETestCall=") })?
        .split(separator: "=").last {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
          startCall(video: callArg == "video")
        }
      }
      if ProcessInfo.processInfo.arguments.contains("-NEMergeTest") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
          let items = Array(store.messages.prefix(2))
          if !items.isEmpty {
            store.mergeForward(items, to: [conversationId])
          }
        }
      }
      if ProcessInfo.processInfo.arguments.contains("-NESendImageTest") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
          let renderer = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 160))
          let image = renderer.image { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
          }
          store.sendImage(image)
        }
      }
      if ProcessInfo.processInfo.arguments.contains("-NEDownloadTest") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
          if let file = store.messages.first(where: { $0.kind == .file }) {
            store.download(file)
          }
        }
      }
      if ProcessInfo.processInfo.arguments.contains("-NEReplyTest") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
          if let target = store.messages.first(where: { !$0.isSelf }) {
            store.beginReply(target)
            store.sendText("reply test")
          }
        }
      }
      if let text = ProcessInfo.processInfo.arguments
        .first(where: { $0.hasPrefix("-NESendText=") })?
        .split(separator: "=").last.map(String.init) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
          store.sendText(text)
        }
      }
    }
    .onDisappear {
      isPageVisible = false
      photoPickerRequest = nil
      if pendingFilePreview?.origin == .chat { pendingFilePreview = nil }
      pendingMessageConfirmation = nil
      contactStore.clearOnlineStatusSubscriptions(scope: onlineScope)
      let preservesReadDetail: Bool
      if case .readStatus(let context)? = appState.router.path.last {
        preservesReadDetail = context.source === store && context.isCurrentSession
      } else {
        preservesReadDetail = false
      }
      store.stop(preservingReadDetail: preservesReadDetail)
    }
    .onChange(of: appState.pendingChatAnchor?.id) { _ in
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
        guard isPageVisible else { return }
        consumePendingAnchor()
      }
    }
    .onChange(of: store.messages.filter { NEMessageSelectionPolicy.canSelect($0) }.map(\.id)) { ids in
      if isSelecting { selectedMessages.formIntersection(Set(ids)) }
      if let pendingMessageConfirmation,
         case .deleteSelection(let messageIds, _) = pendingMessageConfirmation.action,
         messageIds != Set(selectionItems(for: .delete).map(\.id)) {
        self.pendingMessageConfirmation = nil
      }
    }
    // One native presenter owns all message confirmations. Stacking item
    // alerts on this view lets the final Delete alert shadow Unsend.
    .alert(item: $pendingMessageConfirmation) { confirmation in
      Alert(title: Text(NEL10n.text(confirmation.titleKey)),
            message: Text(confirmation.message),
            primaryButton: .destructive(Text(NEL10n.text(confirmation.titleKey))) {
              confirmMessageAction(confirmation)
            },
            secondaryButton: .cancel(Text(NEL10n.text("common_cancel"))))
    }
    .onReceive(teamStore.$teams) { teams in
      guard conversationType == .team,
            let team = teams.first(where: { $0.id == teamId }),
            !team.name.isEmpty else { return }
      resolvedTitle = team.name
    }
    .onReceive(appState.conversationStore.$items) { items in
      guard let item = items.first(where: { $0.id == conversationId }),
            !item.title.isEmpty else { return }
      resolvedTitle = item.title
    }
    .fullScreenCover(item: $imagePager, onDismiss: finishMediaForward) { pager in
      NEImagePagerView(urls: pager.urls, start: pager.start, onForward: imageForwardAction(pager)) {
        imagePager = nil
      }
    }
    .fullScreenCover(item: $videoItem, onDismiss: finishMediaForward) { item in
      NEVideoPreviewView(url: item.url, onForward: videoForwardAction(item)) { videoItem = nil }
    }
    .fullScreenCover(item: $filePreview) { item in
      NEFilePreviewView(url: item.url, fileName: item.fileName) { filePreview = nil }
    }
    .background {
      NEBottomSheetPresenter(isPresented: $showsMentionPicker, backgroundColor: UIColor(skin.colors.surface), onDismiss: {
        if !showsMentionPicker {
          let restoresComposerFocus = mentionTriggerRange != nil
          mentionTriggerRange = nil
          if restoresComposerFocus, canSendFromComposer, !isSelecting { composerFocusRequest += 1 }
        }
      }) {
        mentionPicker
      }
    }
    .sheet(item: $photoPickerRequest) { request in
      ChatMediaPicker(request: request, canSubmit: {
        photoPickerRequest?.id == request.id && request.accountId == NEAccountContext.accountId
          && request.replyMessageId == store.replyTo?.id
          && canSendFromComposer && !isSelecting
      }, onPick: { batch in
        guard photoPickerRequest?.id == request.id, request.accountId == NEAccountContext.accountId,
              request.replyMessageId == store.replyTo?.id,
              canSendFromComposer, !isSelecting else { throw NEChatMediaError.contextChanged }
        try store.sendMedia(batch)
      }, onClose: {
        if photoPickerRequest?.id == request.id { photoPickerRequest = nil }
      })
      .id(request.id)
    }
    .sheet(isPresented: $showsCamera) {
      ImagePicker(sourceType: .camera, onPick: { if canSendFromComposer { store.sendImage($0) } }, onVideo: { if canSendFromComposer { store.sendVideo(from: $0) } })
    }
    .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
      if canSendFromComposer, case .success(let urls) = result, let url = urls.first {
        store.sendFile(from: url)
      }
    }
  }

  private var messageListHost: ChatMessageListHost {
    ChatMessageListHost(
      messages: store.displayMessages,
      reactions: store.quickComments,
      ownReactions: store.ownQuickComments,
      receivedReactionGroups: store.receivedReactionGroups,
      showsAvatars: conversationType == .team,
      avatars: messageAvatars,
      names: messageNames,
      isSelecting: isSelecting,
      selectedIds: selectedMessages,
      hasMore: store.hasMore,
      hasMoreNewer: store.hasMoreNewer,
      playingMessageId: store.playingMessageId,
      scrollTarget: searchTarget,
      pinnedIds: Set(store.pinned.map(\.id)),
      pinnedOperators: store.pinnedOperators.mapValues { profiles.displayName(accountId: $0) },
      translations: [:],
      readMap: store.readMap,
      readCounts: store.readCounts,
      readTotals: store.readTotals,
      readReceiptsEnabled: settingsStore.readReceiptsEnabled,
      showP2PMessageStatus: configuration.showP2PMessageStatus,
      showTeamMessageStatus: configuration.showTeamMessageStatus,
      maxReadingNum: configuration.maxReadingNum,
      teamMemberCount: teamStore.teams.first { $0.id == teamId }?.memberCount ?? 0,
      fontScale: CGFloat(settingsStore.fontScale),
      bottomObstruction: composerHeight,
      uploadProgress: store.uploadProgress,
      downloadProgress: store.downloadProgress,
      onLoadMore: { store.loadMore() },
      onLoadMoreNewer: { store.loadMoreNewer() },
      onScrolled: { _ in },
      onToggleSelection: { id in
        if selectedMessages.contains(id) { selectedMessages.remove(id) } else { selectedMessages.insert(id) }
      },
      actions: messageActions,
      audioPlayback: store.audioPlayback)
  }

  private var messageActions: NEUIKitMessageActions {
    NEUIKitMessageActions(
      react: { message, index in store.react(message, index: index) },
      reply: { if !isChatMuted { store.beginReply($0) } },
      forward: {
        appState.forwardTask = NEForwardTask(source: store, item: $0)
        appState.router.push(.picker(mode: .forward))
      },
      copy: { UIPasteboard.general.string = $0.text },
      delete: { item in
        requestMessageConfirmation(.delete(item))
      },
      revoke: { requestMessageConfirmation(.revoke($0)) },
      previewImages: { urls, start in
        guard urls.indices.contains(start) else { return }
        let images = store.displayMessages.filter { $0.kind == .image && ($0.imageURL ?? $0.thumbURL) != nil }
        imagePager = ImagePager(urls: urls, start: start,
          messages: images.compactMap { $0.imageURL ?? $0.thumbURL } == urls ? images : [],
          sourceAccountId: appState.authStore.currentAccountId)
      },
      playAudio: { store.playAudio($0) },
      playVideo: { message in
        if let url = store.mediaURL(for: message) {
          videoItem = VideoItem(url: url, message: message, sourceAccountId: appState.authStore.currentAccountId)
        }
      },
      openFile: { message in
        openFilePreview(message)
      },
      openMerged: { message in
        appState.router.push(.mergedForward(conversationId: conversationId, type: conversationType, message: message))
      },
      openProfile: { accountId in
        appState.router.push(.contact(accountId: accountId))
      },
      copyMessage: { message in
        UIPasteboard.general.string = message.text
        NEToast.show(NEL10n.text("common_copied"))
      },
      selectMessage: { message in
        guard NEMessageSelectionPolicy.canSelect(message) else { return }
        hideKeyboard()
        showsEmoji = false
        showsMore = false
        selectionGeneration = UUID()
        isSelecting = true
        selectedMessages = [message.id]
      },
      openEmojiPicker: {
        hideKeyboard()
        showsEmoji = true
        showsMore = false
      },
      pin: { store.pin($0) },
      unpin: { store.unpin($0) },
      collect: { store.collect($0) },
      resend: { if !isChatMuted { store.resend($0) } },
      call: { message in startCall(video: message.callIsVideo) },
      jumpToReply: { id in
        if let resolved = store.resolvedMessageId(for: id) {
          searchTarget = nil
          DispatchQueue.main.async { searchTarget = resolved }
          return
        }
        searchTarget = Self.pendingAnchorMarker
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        store.loadAround(messageId: id) { ok in
          if ok { searchTarget = store.resolvedMessageId(for: id) ?? id }
          else { searchTarget = nil; NEToast.show(NEL10n.text("common_failed")) }
        }
      },
      readDetail: { message in
        guard isPageVisible, conversationType == .team, message.sendState == .sent,
          appState.router.path.last == .chat(conversationId: conversationId, type: conversationType),
          let accountId = NEAccountContext.accountId, !accountId.isEmpty else { return }
        let ownsMembers = teamStore.membersTeamId == teamId && teamStore.membersTeamTypeRaw == teamTypeRaw
          && !teamStore.isLoadingMembers && !teamStore.membersHasMore && !teamStore.membersLoadFailed
        let ids = ownsMembers ? Set(teamStore.members.map(\.accountId)) : []
        hideKeyboard()
        showsEmoji = false
        showsMore = false
        appState.router.push(.readStatus(context: NEReadStatusContext(
          source: store, message: message, memberAccountIds: ids)))
      },
      mentionUser: { accountId in insertMention(accountId: accountId) },
      reedit: { item in
        guard !isChatMuted, !isSelecting else { return }
        if store.reedit(item) { composerFocusRequest += 1 }
      },
      backgroundTap: {
        hideKeyboard()
        showsEmoji = false
        showsMore = false
      },
      audioWaveform: { await store.audioWaveform(for: $0) }
    )
  }

  @MainActor
  private func openFilePreview(_ message: NEChatMessageItem) {
    pendingFilePreview = nil
    let item = ChatFilePreviewItem(url: store.availableDownloadedURL(for: message), message: message,
                                   accountId: NEAccountContext.accountId)
    if let item {
      filePreview = item
      return
    }
    pendingFilePreview = ChatPendingFilePreview(message: message, accountId: NEAccountContext.accountId, origin: .chat)
    store.download(message)
    resolvePendingFilePreview()
    if pendingFilePreview != nil, store.downloadProgress[message.id] != nil {
      NEToast.show(NEL10n.text("chat_downloading"))
    }
  }

  @MainActor
  private func resolvePendingFilePreview() {
    guard let pending = pendingFilePreview else { return }
    let visible = isPageVisible && pending.origin == .chat
    guard visible, pending.accountId == NEAccountContext.accountId else {
      pendingFilePreview = nil
      return
    }
    if let item = ChatFilePreviewItem(url: store.availableDownloadedURL(for: pending.message), message: pending.message,
                                      accountId: pending.accountId) {
      pendingFilePreview = nil
      filePreview = item
    } else if store.downloadProgress[pending.message.id] == nil {
      pendingFilePreview = nil
    }
  }


  private var recordingPanel: ChatRecordingContent {
    ChatRecordingContent(bar: ChatRecordingBar(
      levels: store.recordingLevels,
      elapsed: store.recordingDuration,
      isRecording: store.isRecording,
      onCancel: {
        store.cancelRecording()
        showsVoiceInput = false
      },
      onSend: {
        guard canSendFromComposer else { store.cancelRecording(); showsVoiceInput = false; return }
        store.stopRecordingAndSend()
        showsVoiceInput = false
      }
    ))
  }

  private func beginVoiceRecording() {
    guard canSendFromComposer else { return }
    hideKeyboard()
    showsMore = false
    showsEmoji = false
    showsVoiceInput = true
    store.startRecording { started in
      if !started { showsVoiceInput = false }
    }
  }


  private var invalidTeamReason: NETeamInvalidReason? {
    guard conversationType == .team else { return nil }
    return teamStore.invalidReason(in: teamId, typeRaw: teamTypeRaw)
  }

  private var canSendFromComposer: Bool {
    guard !isChatMuted, let accountId = NEAccountContext.accountId else { return false }
    let parts = conversationId.split(separator: "|", omittingEmptySubsequences: false)
    guard parts.count < 3 || parts.first.map(String.init) == accountId else { return false }
    return appState.router.path.last == .chat(conversationId: conversationId, type: conversationType)
      || appState.router.path.last == .chatSearch(conversationId: conversationId, type: conversationType)
      || (appState.router.path.last.map { route in
        if case .chatSearchTab(let id, let type, _) = route {
          return id == conversationId && type == conversationType
        }
        return false
      } ?? false)
  }

  private var isChatMuted: Bool {
    invalidTeamReason != nil || (conversationType == .team && teamStore.mutedTeamIds.contains(teamId))
  }

  private var memberCountText: String {
    let count = teamStore.teams.first { $0.id == teamId }?.memberCount
      ?? teamStore.members.count
    return count == 1 ? NEL10n.text("team_member_count_one") : NEL10n.format("team_members_count", count)
  }

  private func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
  }

  private func imageForwardAction(_ pager: ImagePager) -> ((Int) -> Void)? {
    guard !pager.messages.isEmpty, let accountId = pager.sourceAccountId else { return nil }
    return { index in
      guard pager.messages.indices.contains(index) else { return }
      pendingMediaForward = ChatMediaForwardIntent(message: pager.messages[index], accountId: accountId,
        conversationId: conversationId, conversationType: conversationType)
      imagePager = nil
    }
  }

  private func videoForwardAction(_ video: VideoItem) -> (() -> Void)? {
    guard let message = video.message, let accountId = video.sourceAccountId else { return nil }
    return {
      pendingMediaForward = ChatMediaForwardIntent(message: message, accountId: accountId,
        conversationId: conversationId, conversationType: conversationType)
      videoItem = nil
    }
  }

  private func finishMediaForward() {
    guard let intent = pendingMediaForward else { return }
    pendingMediaForward = nil
    guard intent.matches(accountId: appState.authStore.currentAccountId, route: appState.router.path.last),
          let current = store.displayMessages.first(where: { $0.id == intent.message.id }),
          let message = NEMessageSelectionPolicy.eligibleMessages(in: [current], for: .forward).first else { return }
    appState.forwardTask = NEForwardTask(source: store, item: message)
    appState.router.push(.picker(mode: .forward))
  }

  private func useEmoji(_ emoji: String) {
    var document = store.mentionDocument
    document.replaceCharacters(in: document.selection, with: emoji)
    store.mentionDocument = document
  }

  private var emojiPanel: ChatEmojiPanel {
    ChatEmojiPanel(canDelete: !store.mentionDocument.text.isEmpty,
      onSelect: useEmoji, onDelete: {
        var document = store.mentionDocument
        document.deleteBackward()
        store.mentionDocument = document
      })
  }

  private var chatHeader: ChatHeaderBar {
    ChatHeaderBar(
      title: title,
      avatarURL: headerAvatarURL,
      accountId: teamId,
      kind: conversationType == .team ? .team : .person,
      subtitle: conversationType == .team ? memberCountText : nil,
      subtitleColor: peerOnline == true ? skin.colors.success : skin.colors.textSecondary,
      onBack: {
        if isSelecting { selectionGeneration = UUID(); isSelecting = false; selectedMessages.removeAll() }
        else { appState.router.pop() }
      },
      onTitle: {
        if conversationType == .team {
          appState.router.push(.teamProfile(teamId: teamId, teamTypeRaw: teamTypeRaw))
        } else {
          appState.router.push(.contact(accountId: teamId))
        }
      },
      onMore: {
        if isSelecting {
          selectionGeneration = UUID()
          isSelecting = false
          selectedMessages.removeAll()
        } else if conversationType == .team {
          appState.router.push(.teamProfile(teamId: teamId, teamTypeRaw: teamTypeRaw))
        } else {
          appState.router.push(.contact(accountId: teamId))
        }
      },
      selectionCount: isSelecting ? selectedMessages.count : nil,
      onAudioCall: conversationType == .p2p ? { startCall(video: false) } : nil,
      onVideoCall: conversationType == .p2p ? { startCall(video: true) } : nil,
      isOnline: peerOnline
    )
  }

  private var messageNames: [String: String] {
    let ids = Set((store.messages.flatMap { [$0.senderId, $0.replySenderId] } + Array(store.pinnedOperators.values)).filter { !$0.isEmpty })
    let members: [String: String] = conversationType == .team
      && teamStore.membersTeamId == teamId && teamStore.membersTeamTypeRaw == teamTypeRaw
      ? Dictionary(teamStore.members.map { ($0.accountId, $0.teamNick) }, uniquingKeysWith: { first, _ in first }) : [:]
    return Dictionary(uniqueKeysWithValues: ids.map { id in
      (id, profiles.displayName(accountId: id, teamNick: members[id]))
    })
  }

  private var messageAvatars: [String: URL] {
    let ids = Set(store.messages.flatMap { [$0.senderId, $0.replySenderId] }.filter { !$0.isEmpty })
    let memberAvatars = conversationType == .team && teamStore.membersTeamId == teamId
      && teamStore.membersTeamTypeRaw == teamTypeRaw ? teamStore.memberAvatars : [:]
    let friendAvatars = Dictionary(contactStore.items.compactMap { contact in
      contact.avatarURL.map { (contact.accountId, $0) }
    }, uniquingKeysWith: { _, new in new })
    var avatars: [String: URL] = [:]
    for id in ids {
      if let profile = profiles.profile(accountId: id) {
        // A resolved nil is an avatar removal, never an invitation to revive an old fallback.
        avatars[id] = profile.avatarURL
      } else { avatars[id] = friendAvatars[id] ?? memberAvatars[id] }
    }
    return avatars
  }

  private var headerAvatarURL: URL? {
    if conversationType == .team {
      return profiles.teamAvatarURL(teamId: teamId, typeRaw: teamTypeRaw)
        ?? teamStore.teams.first { $0.id == teamId }?.avatarURL
        ?? appState.conversationStore.items.first { $0.id == conversationId }?.avatarURL
    }
    if let profile = profiles.profile(accountId: teamId) { return profile.avatarURL }
    return contactStore.items.first { $0.accountId == teamId }?.avatarURL
      ?? appState.conversationStore.items.first { $0.id == conversationId }?.avatarURL
  }

  private var peerOnline: Bool? {
    guard conversationType == .p2p, settingsStore.onlineStatusVisible else { return nil }
    return contactStore.onlineStatus(for: teamId)
  }

  private var teamId: String {
    conversationId.split(separator: "|").last.map(String.init) ?? conversationId
  }

  private var teamTypeRaw: Int {
    // Historical conversations may no longer appear in the joined-team cache.
    let parts = conversationId.split(separator: "|", omittingEmptySubsequences: false)
    if parts.count >= 3 { return parts[parts.count - 2] == "3" ? 2 : 1 }
    return teamStore.teams.first { $0.id == teamId }?.teamTypeRaw ?? 1
  }

  private var mentionPicker: some View {
    ChatMentionPicker(teamStore: teamStore, teamId: teamId, teamTypeRaw: teamTypeRaw,
      currentAccountId: appState.authStore.currentAccountId ?? "",
      onSelect: { accountId, name in
        guard conversationType == .team, !isChatMuted, !isSelecting else { showsMentionPicker = false; return }
        var document = store.mentionDocument
        let trigger = mentionTriggerRange.flatMap { range -> NSRange? in
          let body = document.text as NSString
          guard range.location >= 0, range.length == 1, NSMaxRange(range) <= body.length,
                body.substring(with: range) == "@" else { return nil }
          return range
        }
        document.insertMention(accountId: accountId, name: name, replacing: trigger)
        store.mentionDocument = document
        showsMentionPicker = false
      })
  }

  private func insertMention(accountId: String) {
    guard conversationType == .team, !isChatMuted, !isSelecting,
          !accountId.isEmpty, accountId != appState.authStore.currentAccountId else { return }
    UIApplication.shared.sendAction(#selector(ChatInputTextView.commitCompositionForAction), to: nil, from: nil, for: nil)
    let member = teamStore.members.first { $0.accountId == accountId }
    let name = profiles.displayName(accountId: accountId, teamNick: member?.teamNick, showAlias: false)
    var document = store.mentionDocument
    document.insertMention(accountId: accountId, name: name)
    store.mentionDocument = document
    showsMore = false
    showsEmoji = false
    composerFocusRequest += 1
  }

  private var mentionNavigation: ChatMentionNavigation {
    ChatMentionNavigation(count: store.pendingMentionNavigation.count,
      isLocating: isLocatingMention, onLocate: locateMention)
  }

  private func locateMention() {
    guard let reference = store.pendingMentionNavigation.first, !isLocatingMention else { return }
    isLocatingMention = true
    searchTarget = Self.pendingAnchorMarker
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    func finish(_ success: Bool) {
      Task { @MainActor in
        isLocatingMention = false
        let resolved = store.resolvedMessageId(for: reference.messageId)
          ?? reference.serverMessageId.flatMap { store.resolvedMessageId(for: $0) }
        if success, let resolved {
          searchTarget = resolved
          store.consumeMentionNavigation(messageId: reference.messageId)
        } else {
          searchTarget = nil
          NEToast.show(NEL10n.text("common_failed"))
        }
      }
    }
    if let resolved = store.resolvedMessageId(for: reference.messageId)
      ?? reference.serverMessageId.flatMap({ store.resolvedMessageId(for: $0) }) {
      isLocatingMention = false
      searchTarget = nil
      DispatchQueue.main.async { searchTarget = resolved }
      store.consumeMentionNavigation(messageId: reference.messageId)
      return
    }
    let cancelled: () -> Void = {
      Task { @MainActor in
        isLocatingMention = false
        searchTarget = nil
      }
    }
    store.loadAround(messageId: reference.messageId, onCancelled: cancelled) { success in
      if !success, let serverId = reference.serverMessageId, serverId != reference.messageId {
        store.loadAround(messageId: serverId, onCancelled: cancelled, completion: finish)
      } else { finish(success) }
    }
  }

  private static func quickEmoji(_ index: Int) -> String {
    switch index {
    case 1: return "👍"
    case 2: return "❤️"
    case 3: return "🥲"
    case 4: return "😄"
    case 5: return "🤩"
    case 6: return "😆"
    default: return "👍"
    }
  }

  private func presentCamera() {
    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
      NEToast.show(NEL10n.text("chat_camera_unavailable"))
      return
    }
    showsCamera = true
  }

  private func presentAlbum() {
    guard canSendFromComposer, !isSelecting, let accountId = NEAccountContext.accountId else { return }
    hideKeyboard()
    showsEmoji = false
    showsMore = false
    photoPickerRequest = ChatMediaPickerRequest(accountId: accountId, conversationId: conversationId,
      replyMessageId: store.replyTo?.id)
  }

  private func startCall(video: Bool) {
    let peer = contactStore.items.first { $0.accountId == teamId }
    let name = peer?.name ?? title
    NECallBridge.call(accountId: teamId, name: name, avatar: peer?.avatarURL?.absoluteString, video: video)
  }

  private func moreButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 4) {
        Image(systemName: icon)
          .font(.system(size: 22))
          .foregroundColor(skin.colors.accent)
        Text(title)
          .font(Font(ne: skin.fonts.tiny))
          .foregroundColor(skin.colors.textSecondary)
      }
    }
    .buttonStyle(.plain)
  }

  private var chatSearchSheet: some View {
    ChatHistorySearchView(store: store, onSelect: { message in
      if let resolved = store.resolvedMessageId(for: message.id) {
        searchTarget = nil
        DispatchQueue.main.async { searchTarget = resolved }
        showsSearch = false
        return
      }
      searchTarget = Self.pendingAnchorMarker
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
      store.loadAround(message) { ok in
        if ok { searchTarget = store.resolvedMessageId(for: message.id) ?? message.id; showsSearch = false }
        else { searchTarget = nil; NEToast.show(NEL10n.text("common_failed")) }
      }
    }, onCancel: { showsSearch = false },
    onMore: { searchActionMessage = $0 },
    onLongPress: { searchActionMessage = $0 },
    onOpenMedia: { message in
      showsSearch = false
      openSearchMedia(message)
    },
    onOpenFile: { message in
      showsSearch = false
      openFilePreview(message)
    },
    onMediaMenuAction: { message, action in
      switch action {
      case .findInChat:
        locateSearchMessage(message)
      case .forward:
        messageActions.forward(message)
      case .collect:
        store.collect(message)
      }
    })
  }

  @MainActor
  private func openSearchMedia(_ message: NEChatMessageItem) {
    guard let url = store.mediaURL(for: message) else {
      NEToast.show(NEL10n.text("chat_download_failed"))
      return
    }
    if message.kind == .video {
      videoItem = VideoItem(url: url, message: message, sourceAccountId: appState.authStore.currentAccountId)
    } else {
      imagePager = ImagePager(urls: [url], start: 0, messages: [message],
                              sourceAccountId: appState.authStore.currentAccountId)
    }
  }

  private func locateSearchMessage(_ message: NEChatMessageItem) {
    searchActionMessage = nil
    if let resolved = store.resolvedMessageId(for: message.id) {
      searchTarget = nil
      DispatchQueue.main.async { searchTarget = resolved }
      showsSearch = false
      return
    }
    searchTarget = Self.pendingAnchorMarker
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    store.loadAround(message) { ok in
      if ok {
        searchTarget = store.resolvedMessageId(for: message.id) ?? message.id
        showsSearch = false
      } else {
        searchTarget = nil
        NEToast.show(NEL10n.text("common_failed"))
      }
    }
  }

  private func consumePendingAnchor() {
    guard isPageVisible, let request = appState.pendingChatAnchor,
          request.conversationId == conversationId else { return }
    appState.pendingChatAnchor = nil
    guard request.accountId == appState.authStore.currentAccountId else { return }
    if let resolved = store.resolvedMessageId(for: request.messageId)
      ?? request.messageIds.dropFirst().compactMap({ store.resolvedMessageId(for: $0) }).first {
      searchTarget = nil
      DispatchQueue.main.async { searchTarget = resolved }
      return
    }
    searchTarget = Self.pendingAnchorMarker
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    store.loadAround(messageIds: request.messageIds) { ok in
      guard request.accountId == appState.authStore.currentAccountId else { return }
      if ok { searchTarget = store.resolvedMessageId(for: request.messageId) ?? request.messageId }
      else { searchTarget = nil; NEToast.show(NEL10n.text("common_failed")) }
    }
  }

  private var composer: ChatComposerContent {
    ChatComposerContent(isSelecting: isSelecting,
      selection: { ChatSelectionToolbar(
        canMerge: !selectionItems(for: .mergeForward).isEmpty,
        canForward: !selectionItems(for: .forward).isEmpty,
        canDelete: !selectionItems(for: .delete).isEmpty,
        isBusy: isDeletingSelection,
        onMerge: { beginSelectionForward(merge: true) },
        onForward: { beginSelectionForward(merge: false) },
        onDelete: {
          if let items = validatedSelection(for: .delete) {
            requestMessageConfirmation(.deleteSelection(messageIds: Set(items.map(\.id)), generation: selectionGeneration))
          }
        }) },
      regular: { regularComposer })
  }

  private func selectionItems(for action: NEMessageSelectionAction) -> [NEChatMessageItem] {
    eligibleSelection(store.messages.filter { selectedMessages.contains($0.id) }, for: action)
  }

  private func validatedSelection(for action: NEMessageSelectionAction) -> [NEChatMessageItem]? {
    let selected = store.messages.filter { selectedMessages.contains($0.id) && NEMessageSelectionPolicy.canSelect($0) }
    let limit = NEMessageSelectionPolicy.limit(for: action)
    guard selected.count <= limit else { NEToast.show(NEL10n.format("chat_selection_limit", limit)); return nil }
    let items = eligibleSelection(selected, for: action)
    if items.count != selected.count {
      selectedMessages = Set(items.map(\.id))
      NEToast.show(NEL10n.text("chat_selection_filtered"))
      return nil
    }
    guard !items.isEmpty else { NEToast.show(NEL10n.text("chat_selection_no_eligible")); return nil }
    return items
  }

  private func eligibleSelection(_ messages: [NEChatMessageItem], for action: NEMessageSelectionAction) -> [NEChatMessageItem] {
    let items = NEMessageSelectionPolicy.eligibleMessages(in: messages, for: action)
    if case .mergeForward = action { return items.filter { store.canMergeForward($0) } }
    return items
  }

  private func beginSelectionForward(merge: Bool) {
    guard let items = validatedSelection(for: merge ? .mergeForward : .forward) else { return }
    let selecting = $isSelecting
    let selection = $selectedMessages
    let generation = selectionGeneration
    let currentGeneration = $selectionGeneration
    let task = NEForwardTask(source: store, items: items, onSuccess: {
      guard currentGeneration.wrappedValue == generation else { return }
      selecting.wrappedValue = false
      selection.wrappedValue.removeAll()
    })
    if merge { appState.mergeForwardTask = task }
    else { appState.forwardTask = task }
    appState.router.push(.picker(mode: .forward))
  }

  private func deleteSelection() {
    guard !isDeletingSelection, let items = validatedSelection(for: .delete) else { return }
    let account = NEAccountContext.accountId
    isDeletingSelection = true
    let busy = $isDeletingSelection
    let selecting = $isSelecting
    let selection = $selectedMessages
    let generation = selectionGeneration
    let currentGeneration = $selectionGeneration
    var remaining = items.count
    var allSucceeded = true
    for item in items {
      store.delete(item) { success in
        if success {
          if currentGeneration.wrappedValue == generation { selection.wrappedValue.remove(item.id) }
        } else { allSucceeded = false }
        remaining -= 1
        if remaining == 0 {
          busy.wrappedValue = false
          if !allSucceeded, account == NEAccountContext.accountId { NEToast.show(NEL10n.text("common_failed")) }
          if allSucceeded, currentGeneration.wrappedValue == generation, selection.wrappedValue.isEmpty {
            selecting.wrappedValue = false
          }
        }
      }
    }
  }

  private func requestMessageConfirmation(_ action: ChatMessageConfirmation.Action) {
    guard isPageVisible, let confirmation = ChatMessageConfirmation(action) else { return }
    let invalidReason = invalidTeamReason
    // The menu removes its overlay after invoking the action. Wait until the
    // next main turn before asking the chat page to present its native alert.
    DispatchQueue.main.async {
      guard isPageVisible, confirmation.isCurrentSession, invalidTeamReason == invalidReason else { return }
      pendingMessageConfirmation = confirmation
    }
  }

  private func confirmMessageAction(_ confirmation: ChatMessageConfirmation) {
    guard isPageVisible, confirmation.isCurrentSession,
          appState.authStore.currentAccountId == confirmation.accountId else { return }
    // Use the captured intent: SwiftUI may already have cleared the binding
    // before invoking this button's handler.
    switch confirmation.action {
    case .revoke(let item): store.revoke(item)
    case .delete(let item): store.delete(item)
    case .deleteSelection(let messageIds, let generation):
      guard generation == selectionGeneration,
            messageIds == Set(selectionItems(for: .delete).map(\.id)) else { return }
      deleteSelection()
    }
  }

  private var regularComposer: ChatRegularComposer {
    ChatRegularComposer(
      hasMentionNavigation: !store.pendingMentionNavigation.isEmpty,
      mentionNavigation: { mentionNavigation },
      reply: { store.replyTo.map { reply in
        ChatComposerReplyPreview(
          name: contactStore.items.first { $0.accountId == reply.senderId }?.name
            ?? teamStore.members.first { $0.accountId == reply.senderId }?.name
            ?? reply.senderId,
          summary: NEChatStore.summary(reply),
          onCancel: { store.replyTo = nil })
      } },
      peerTyping: store.peerTyping,
      isChatMuted: isChatMuted,
      unavailableText: invalidTeamReason.map { NEL10n.text("team_invalid_\($0.rawValue)") },
      showsVoiceInput: showsVoiceInput,
      recordingPanel: { recordingPanel },
      inputBar: { inputBar },
      showsMore: showsMore,
      morePanel: { ChatMorePanel(onPhotos: presentAlbum, onFile: {
        guard canSendFromComposer else { return }
        showsFileImporter = true
      }) },
      showsEmoji: showsEmoji,
      emojiPanel: { emojiPanel })
  }

  private var inputBar: ChatInputBar {
    ChatInputBar(
      store: store,
      initialText: store.draft,
      showsEmoji: showsEmoji,
      showsMore: showsMore,
      isRecording: store.isRecording,
      onEmoji: {
        guard canSendFromComposer else { return }
        hideKeyboard()
        showsEmoji.toggle()
        if showsEmoji { showsMore = false }
      },
      onCamera: { if canSendFromComposer { presentCamera() } },
      onMic: {
        beginVoiceRecording()
      },
      onMore: {
        guard canSendFromComposer else { return }
        hideKeyboard()
        showsMore.toggle()
        showsEmoji = false
      },
      onSend: {
        guard canSendFromComposer else { return }
        store.sendText(store.draft)
        appState.viewStateStore.setDraft(nil, for: "chat.\(conversationId)")
      },
      onMention: {},
      onMentionAtRange: { range in
        guard conversationType == .team, !isChatMuted, !isSelecting else { return }
        mentionTriggerRange = range
        hideKeyboard()
        showsMore = false
        showsEmoji = false
        showsMentionPicker = true
      },
      focusRequest: composerFocusRequest,
      onKeyboardFocus: {
        showsEmoji = false
        showsMore = false
      },
      isMuted: isChatMuted
    )
  }
}


/// Immutable identity for the chat page's single destructive-confirmation slot.
struct ChatMessageConfirmation: Identifiable {
  enum Action {
    case revoke(NEChatMessageItem)
    case delete(NEChatMessageItem)
    case deleteSelection(messageIds: Set<String>, generation: UUID)
  }

  let id = UUID()
  let action: Action
  let accountId: String
  private let accountGeneration: UUID

  init?(_ action: Action) {
    guard let accountId = NEAccountContext.accountId, !accountId.isEmpty else { return nil }
    self.action = action
    self.accountId = accountId
    accountGeneration = NEAccountContext.generation
  }

  var isCurrentSession: Bool {
    accountId == NEAccountContext.accountId && accountGeneration == NEAccountContext.generation
  }

  var titleKey: String {
    if case .revoke = action { return "action_unsend" }
    return "common_delete"
  }

  @MainActor var message: String {
    switch action {
    case .revoke: return NEL10n.text("chat_revoke_confirm")
    case .delete: return NEL10n.text("chat_message_delete_confirm")
    case .deleteSelection(let messageIds, _):
      return NEL10n.format("chat_selection_delete_confirm", messageIds.count)
    }
  }
}

struct ChatListAndComposer: View {
  let messageList: () -> ChatMessageListHost
  let composer: () -> ChatComposerContent

  var body: some View {
    VStack(spacing: 0) {
      messageList()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .overlay(alignment: .bottom) {
      composer()
        .background(ChatGlassBackground(edge: .bottom).ignoresSafeArea(edges: .bottom))
        .background(GeometryReader { geometry in
          Color.clear.preference(key: ChatComposerHeightKey.self, value: geometry.size.height)
        })
    }
  }
}

struct ChatMessageListHost: View {
  let messages: [NEChatMessageItem]
  let reactions: [String: [Int]]
  let ownReactions: [String: Set<Int>]
  let receivedReactionGroups: [String: [NEUnicodeReactionGroup]]
  let showsAvatars: Bool
  let avatars: [String: URL]
  let names: [String: String]
  let isSelecting: Bool
  let selectedIds: Set<String>
  let hasMore: Bool
  let hasMoreNewer: Bool
  let playingMessageId: String?
  let scrollTarget: String?
  let pinnedIds: Set<String>
  let pinnedOperators: [String: String]
  let translations: [String: String]
  let readMap: [String: Bool]
  let readCounts: [String: Int]
  let readTotals: [String: Int]
  let readReceiptsEnabled: Bool
  let showP2PMessageStatus: Bool
  let showTeamMessageStatus: Bool
  let maxReadingNum: Int
  let teamMemberCount: Int
  let fontScale: CGFloat
  let bottomObstruction: CGFloat
  let uploadProgress: [String: Double]
  let downloadProgress: [String: Double]
  let onLoadMore: () -> Void
  let onLoadMoreNewer: () -> Void
  let onScrolled: (Bool) -> Void
  let onToggleSelection: (String) -> Void
  let actions: NEUIKitMessageActions
  let audioPlayback: NEAudioPlaybackMeter?

  var body: some View {
    NEUIKitMessageList(
      messages: messages, reactions: reactions, ownReactions: ownReactions,
      receivedReactionGroups: receivedReactionGroups, showsAvatars: showsAvatars,
      avatars: avatars, names: names, isSelecting: isSelecting, selectedIds: selectedIds,
      hasMore: hasMore, hasMoreNewer: hasMoreNewer, playingMessageId: playingMessageId, scrollTarget: scrollTarget,
      pinnedIds: pinnedIds, pinnedOperators: pinnedOperators, translations: translations,
      readMap: readMap, readCounts: readCounts, readTotals: readTotals,
      readReceiptsEnabled: readReceiptsEnabled, showP2PMessageStatus: showP2PMessageStatus,
      showTeamMessageStatus: showTeamMessageStatus, maxReadingNum: maxReadingNum,
      teamMemberCount: teamMemberCount, fontScale: fontScale,
      bottomObstruction: bottomObstruction, uploadProgress: uploadProgress,
      downloadProgress: downloadProgress, onLoadMore: onLoadMore, onLoadMoreNewer: onLoadMoreNewer, onScrolled: onScrolled,
      onToggleSelection: onToggleSelection, actions: actions, audioPlayback: audioPlayback)
  }
}


/// These boundaries keep compositor metadata off the chat page's main-thread
/// body evaluation. State, presentation and all event handling stay in ChatView.
struct ChatComposerContent: View {
  let isSelecting: Bool
  let selection: () -> ChatSelectionToolbar
  let regular: () -> ChatRegularComposer

  @ViewBuilder var body: some View {
    if isSelecting { selection() }
    else { regular() }
  }
}

struct ChatRegularComposer: View {
  let hasMentionNavigation: Bool
  let mentionNavigation: () -> ChatMentionNavigation
  let reply: () -> ChatComposerReplyPreview?
  let peerTyping: Bool
  let isChatMuted: Bool
  let unavailableText: String?
  let showsVoiceInput: Bool
  let recordingPanel: () -> ChatRecordingContent
  let inputBar: () -> ChatInputBar
  let showsMore: Bool
  let morePanel: () -> ChatMorePanel
  let showsEmoji: Bool
  let emojiPanel: () -> ChatEmojiPanel
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(spacing: 0) {
      if hasMentionNavigation { mentionNavigation() }
      if let reply = reply() { reply }
      if peerTyping {
        Text(NEL10n.text("chat_typing"))
          .font(Font(ne: skin.fonts.tiny))
          .foregroundColor(skin.colors.textSecondary)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, skin.spacing.m)
      }
      if let unavailableText {
        Text(unavailableText)
          .font(Font(ne: skin.fonts.body))
          .foregroundColor(skin.colors.textSecondary)
          .frame(maxWidth: .infinity, minHeight: 56)
          .background(skin.colors.surface)
      } else if showsVoiceInput && !isChatMuted {
        recordingPanel()
      } else {
        inputBar()
        if showsMore && !isChatMuted { morePanel() }
        if showsEmoji && !isChatMuted {
          emojiPanel()
            .transition(.identity)
            .accessibilityIdentifier("chat.emojiPanel")
        }
      }
    }
  }
}

struct ChatRecordingContent: View {
  let bar: ChatRecordingBar

  var body: some View {
    bar
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
  }
}

struct ChatMorePanel: View {
  let onPhotos: () -> Void
  let onFile: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 18) {
      item(NEL10n.text("chat_more_photos"), icon: skin.icons.inputAlbum, action: onPhotos)
      item(NEL10n.text("chat_more_file"), icon: skin.icons.inputFile, action: onFile)
    }
    .padding(.horizontal, 16)
    .padding(.top, 16)
    .padding(.bottom, 12)
    .frame(maxWidth: .infinity)
    .background(skin.colors.canvas)
    .transition(.identity)
    .accessibilityIdentifier("chat.morePanel")
  }

  private func item(_ title: String, icon: NESkinToken.NEIcon, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 8) {
        NEIconView(icon, size: 36)
          .frame(width: 64, height: 64)
          .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(skin.colors.surfaceAlt))
        Text(title)
          .font(.system(size: 12))
          .foregroundColor(skin.colors.textPrimary)
          .lineLimit(2)
          .multilineTextAlignment(.center)
      }
    }
    .buttonStyle(.plain)
  }
}

struct ChatMentionNavigation: View {
  let count: Int
  let isLocating: Bool
  let onLocate: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack {
      Spacer()
      Button(action: onLocate) {
        HStack(spacing: 6) {
          if isLocating { ProgressView().tint(skin.colors.accent) }
          else { Image(systemName: "at") }
          Text(NEL10n.text("chat_mention_jump"))
          Text("\(count)").monospacedDigit()
        }
        .font(Font(ne: skin.fonts.caption))
        .foregroundColor(skin.colors.accent)
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(Capsule().fill(skin.colors.surface))
        .overlay(Capsule().stroke(skin.colors.separator, lineWidth: 0.5))
      }
      .buttonStyle(.plain)
      .disabled(isLocating)
      .accessibilityIdentifier("chat.mention.jump")
    }
    .padding(.horizontal, 12)
    .padding(.bottom, 6)
  }
}


/// A native navigation destination retains the original message store and its raw receipt source.
struct ChatReadStatusPage: View {
  let context: NEReadStatusContext
  @ObservedObject private var store: NEChatStore
  @ObservedObject private var teamStore: NETeamStore
  @ObservedObject private var profiles = NEProfileResolver.shared
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @State private var hasLoaded = false
  @State private var hasRequestedMembers = false

  init(context: NEReadStatusContext, teamStore: NETeamStore) {
    self.context = context
    _store = ObservedObject(wrappedValue: context.source)
    _teamStore = ObservedObject(wrappedValue: teamStore)
  }

  var body: some View {
    ChatReadDetailContent(state: displayState,
      read: context.isCurrentSession ? store.readDetailRead : [],
      unread: context.isCurrentSession ? store.readDetailUnread : [], retry: retry, memberRow: memberRow)
      .navigationTitle(NEL10n.text("read_status"))
      .navigationBarTitleDisplayMode(.inline)
      .tint(skin.colors.accent)
      .task(id: context.id) {
        guard !invalidateStaleVisit() else { return }
        guard isCurrentPage else { return }
        if waitsForMembers {
          hasRequestedMembers = true
          teamStore.loadMembersIfNeeded(teamId: teamId, typeRaw: teamTypeRaw)
        }
        loadIfReady()
      }
      .task(id: store.readDetailRead + store.readDetailUnread) {
        guard context.isCurrentSession else { return }
        await profiles.resolveUsers(store.readDetailRead + store.readDetailUnread)
      }
      .onChange(of: teamStore.isLoadingMembers) { _ in loadIfReady() }
      .onChange(of: teamStore.membersPagingKey) { _ in loadIfReady() }
      .onReceive(appState.authStore.$state) { _ in invalidateStaleVisit() }
      .onDisappear { cancelIfUnowned() }
  }

  private var isCurrentPage: Bool {
    context.isCurrentSession && appState.router.path.last == .readStatus(context: context)
  }

  private var teamId: String { context.conversationId.split(separator: "|").last.map(String.init) ?? context.conversationId }
  private var teamTypeRaw: Int { context.conversationId.contains("|3|") ? 2 : 1 }
  private var ownsMembers: Bool { teamStore.membersTeamId == teamId && teamStore.membersTeamTypeRaw == teamTypeRaw }
  private var waitsForMembers: Bool { !hasLoaded && context.memberAccountIds.isEmpty && context.conversationType == .team }

  private var displayState: NEReadDetailState {
    guard context.isCurrentSession else { return .idle }
    if waitsForMembers {
      if hasRequestedMembers && ownsMembers && !teamStore.isLoadingMembers
        && (teamStore.membersLoadFailed || teamStore.members.isEmpty) { return .failed }
      return .loading
    }
    return store.readDetailState
  }

  private func loadIfReady() {
    guard !hasLoaded, isCurrentPage else { return }
    let members: Set<String>
    if !context.memberAccountIds.isEmpty {
      members = context.memberAccountIds
    } else {
      guard ownsMembers, !teamStore.isLoadingMembers, !teamStore.membersLoadFailed else { return }
      if teamStore.membersHasMore {
        teamStore.loadMoreMembers(teamId: teamId, typeRaw: teamTypeRaw)
        return
      }
      members = Set(teamStore.members.map(\.accountId))
      guard !members.isEmpty else { return }
    }
    hasLoaded = true
    store.loadReadDetail(context.message, memberAccountIds: members)
  }

  private func retry() {
    guard isCurrentPage else { return }
    if waitsForMembers {
      hasRequestedMembers = true
      teamStore.retryMembers(teamId: teamId, typeRaw: teamTypeRaw)
      loadIfReady()
    } else {
      store.retryReadDetail()
    }
  }

  @discardableResult
  private func invalidateStaleVisit() -> Bool {
    guard !context.isCurrentSession else { return false }
    cancelIfUnowned()
    if appState.router.path.last == .readStatus(context: context) { appState.router.pop() }
    return true
  }

  private func cancelIfUnowned() {
    guard !context.isCurrentSession || !appState.router.path.contains(.readStatus(context: context)) else { return }
    let hasReplacement = appState.router.path.contains { route in
      if case .readStatus(let other) = route {
        return other != context && other.source === store && other.isCurrentSession
      }
      return false
    }
    if !hasReplacement { store.cancelReadDetail() }
  }

  private func memberRow(_ accountId: String) -> some View {
    let member = context.conversationType == .team && ownsMembers
      ? teamStore.members.first { $0.accountId == accountId } : nil
    let name = profiles.displayName(accountId: accountId, teamNick: member?.teamNick)
    return HStack(spacing: 12) {
      NEAvatarView(url: profiles.avatarURL(accountId: accountId), name: name, accountId: accountId, size: 36)
      Text(name).font(.system(size: 16)).foregroundColor(skin.colors.textPrimary)
      Spacer()
    }
    .frame(height: 56)
  }
}

enum ChatReadDetailTab: String, CaseIterable, Hashable {
  case unread, read
  var titleKey: String { self == .unread ? "unread_members" : "read_members" }
  var emptyMessageKey: String { self == .unread ? "read_detail_unread_empty_message" : "read_detail_read_empty_message" }
}

/// Both tabs consume one receipt request; their independent Lists retain their scroll positions.
struct ChatReadDetailContent<MemberRow: View>: View {
  let state: NEReadDetailState
  let read: [String]
  let unread: [String]
  let retry: () -> Void
  let memberRow: (String) -> MemberRow
  @Environment(\.neSkin) private var skin
  @State private var selectedTab = ChatReadDetailTab.unread

  var body: some View {
    VStack(spacing: 0) {
      Picker(NEL10n.text("read_status"), selection: $selectedTab) {
        ForEach(ChatReadDetailTab.allCases, id: \.self) { tab in
          Text(NEL10n.format(tab.titleKey, members(for: tab).count)).tag(tab)
        }
      }
      .pickerStyle(.segmented)
      .padding(skin.spacing.m)
      .accessibilityIdentifier("chat.readDetail.tabs")
      TabView(selection: $selectedTab) {
        ForEach(ChatReadDetailTab.allCases, id: \.self) { tab in
          tabContent(tab)
            .tag(tab)
            .accessibilityHidden(selectedTab != tab)
        }
      }
      .tabViewStyle(.page(indexDisplayMode: .never))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(skin.colors.canvas)
    .tint(skin.colors.accent)
  }

  private func members(for tab: ChatReadDetailTab) -> [String] { tab == .unread ? unread : read }

  private func tabContent(_ tab: ChatReadDetailTab) -> some View {
    Group {
      switch state {
      case .idle, .loading:
        NELoadingView(style: .skeleton(rows: 5))
          .accessibilityIdentifier("chat.readDetail.loading")
      case .failed:
        NEEmptyStateView(icon: "person.2", title: NEL10n.text("common_failed"),
          message: NEL10n.text("list_load_failed_message"), actionTitle: NEL10n.text("common_retry"), action: retry)
          .accessibilityIdentifier("chat.readDetail.error")
      case .loaded:
        if members(for: tab).isEmpty {
          NEEmptyStateView(icon: "person.2", title: NEL10n.text(tab == .unread ? "chat_unread" : "chat_read"),
            message: NEL10n.text(tab.emptyMessageKey))
            .accessibilityIdentifier("chat.readDetail.\(tab.rawValue).empty")
        } else {
          List {
            ForEach(members(for: tab), id: \.self, content: memberRow)
          }
          .listStyle(.plain)
          .accessibilityIdentifier("chat.readDetail.\(tab.rawValue).list")
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(skin.colors.canvas)
    .tint(skin.colors.accent)
  }
}

struct VideoItem: Identifiable {
  let id = UUID()
  let url: URL
  var message: NEChatMessageItem? = nil
  var sourceAccountId: String? = nil
}

struct ImagePager: Identifiable {
  let id = UUID()
  let urls: [URL]
  let start: Int
  var messages: [NEChatMessageItem] = []
  var sourceAccountId: String? = nil
}

/// A media cover may finish dismissing after its source account or route has changed.
/// Preserve the opening context until UIKit's real dismissal completion.
struct ChatMediaForwardIntent {
  let message: NEChatMessageItem
  let accountId: String
  let conversationId: String
  let conversationType: NEConversationType

  func matches(accountId currentAccountId: String?, route: NERoute?) -> Bool {
    guard currentAccountId == accountId else { return false }
    return route == .chat(conversationId: conversationId, type: conversationType)
      || route == .chatSearch(conversationId: conversationId, type: conversationType)
      || (route.map { value in
        if case .chatSearchTab(let id, let type, _) = value {
          return id == conversationId && type == conversationType
        }
        return false
      } ?? false)
  }
}

enum ChatFilePreviewOrigin { case chat, merged }

struct ChatPendingFilePreview {
  let message: NEChatMessageItem
  let accountId: String?
  let origin: ChatFilePreviewOrigin
}

struct ChatFilePreviewItem: Identifiable {
  let id = UUID()
  let url: URL
  let fileName: String
  let accountId: String?

  init?(url: URL?, message: NEChatMessageItem, accountId: String?) {
    guard let url else { return nil }
    self.url = url
    fileName = message.fileName
    self.accountId = accountId
  }
}

struct ChatComposerHeightKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Shared typed content for history, search results, and pinned messages.
struct ChatMessagePreview: View {
  let message: NEChatMessageItem
  var highlightQuery: String = ""
  var summaryLineLimit: Int = 3
  var fileMetadataSuffix: String? = nil
  var fileDetailStyle: NEFileMessageDetails.Style = .standard
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if message.kind == .image || message.kind == .video,
         let url = message.thumbURL ?? (message.kind == .image ? message.imageURL : nil) {
        ZStack {
          NEPreviewImage(url: url, tint: skin.colors.textSecondary)
            .frame(width: 200, height: 150)
            .clipped()
          if message.kind == .video {
            Image(systemName: "play.circle.fill").font(.system(size: 36)).foregroundColor(.white)
          }
        }
        .background(skin.colors.surfaceAlt)
        .clipShape(RoundedRectangle(cornerRadius: 16))
      }
      HStack(spacing: 8) {
        if message.kind == .file {
          NEFileIcon(fileName: message.fileName, fileExtension: message.mediaFileExtension, size: 40)
          // File lists identify an attachment by its filename. The message text can
          // contain an existing caption, so it is only a fallback when the SDK did not
          // provide a filename.
          let displayName = message.fileName.isEmpty ? summary : message.fileName
          NEFileMessageDetails(name: displayName, byteCount: message.fileSize, highlightQuery: highlightQuery,
                               style: fileDetailStyle, metadataSuffix: fileMetadataSuffix)
        } else {
          if let icon { Image(systemName: icon).foregroundColor(skin.colors.accent) }
          NEKeywordWindowText(summary, query: highlightQuery, font: skin.fonts.body,
                            foreground: skin.colors.textPrimary, highlight: skin.colors.accent,
                            lineLimit: summaryLineLimit)
        }
      }
    }
  }

  private var icon: String? {
    switch message.kind {
    case .image: return "photo"
    case .video: return "video"
    case .audio: return "waveform"
    case .file: return nil
    case .call: return message.callIsVideo ? "video" : "phone"
    case .mergedForward: return "text.bubble"
    default: return nil
    }
  }

  private var summary: String {
    if message.kind == .audio, message.text.isEmpty {
      return NEChatStore.summary(message) + " " + String(format: "%d:%02d", message.duration / 60, message.duration % 60)
    }
    return NEChatStore.summary(message)
  }
}

/// List-only content for Mark and Favorite. The owning card/row retains its
/// navigation action; the history/search preview above keeps its existing UI.
struct NESavedMessagePreview: View {
  let message: NEChatMessageItem
  var viewportWidth: CGFloat? = nil

  @ViewBuilder var body: some View {
    switch message.kind {
    case .image, .video:
      NESavedMediaPreview(message: message)
    case .audio:
      NESavedAudioPreview(message: message, viewportWidth: viewportWidth)
    case .file:
      NESavedFilePreview(message: message)
    case .mergedForward:
      NESavedMergedPreview(message: message)
    default:
      ChatMessagePreview(message: message)
    }
  }
}

  /// Message models determine these preferred dimensions. SwiftUI's
/// parent proposal remains the width authority when a list is narrower.
enum NESavedMessagePreviewMetrics {
  static func mediaSize(original: CGSize) -> CGSize {
    guard original.width.isFinite, original.height.isFinite,
          original.width > 0, original.height > 0 else { return CGSize(width: 150, height: 200) }
    if original.width > original.height {
      let width = min(150, original.width)
      return CGSize(width: width, height: max(40, width * (original.height / original.width)))
    }
    let height = min(200, original.height)
    return CGSize(width: max(40, height * (original.width / original.height)), height: height)
  }

  static func audioWidth(seconds: Int, viewportWidth: CGFloat? = nil) -> CGFloat {
    let maximum: CGFloat
    if let viewportWidth, viewportWidth.isFinite, viewportWidth > 0, viewportWidth <= 325 {
      maximum = 230
    } else {
      maximum = 265
    }
    return seconds > 2 ? min(maximum, 96 + CGFloat(seconds) * 8) : 96
  }
}

private struct NESavedMediaPreview: View {
  let message: NEChatMessageItem
  @Environment(\.neSkin) private var skin

  private var thumbnailURL: URL? {
    message.thumbURL ?? (message.kind == .image ? message.imageURL : nil)
  }

  var body: some View {
    let size = NESavedMessagePreviewMetrics.mediaSize(original: message.mediaSize)
    ZStack {
      skin.colors.surfaceAlt
      if let url = thumbnailURL {
        NERemoteImage(url: url, contentMode: .scaleAspectFill) {
          NEIconView(message.kind == .video ? skin.icons.video : NESkinToken.NEIcon(system: "photo"),
            size: 28, color: skin.colors.textSecondary)
        }
      } else {
        NEIconView(message.kind == .video ? skin.icons.video : NESkinToken.NEIcon(system: "photo"),
          size: 28, color: skin.colors.textSecondary)
      }
    }
    .aspectRatio(size, contentMode: .fit)
    .frame(maxWidth: size.width, maxHeight: size.height)
    .overlay {
      if message.kind == .video {
        NEIconView(skin.icons.play, size: 60, color: .white)
          .accessibilityHidden(true)
      }
    }
    .overlay(alignment: .bottomTrailing) {
      if message.kind == .video, message.duration > 0 {
        Text(String(format: "%d:%02d", message.duration / 60, message.duration % 60))
          .font(Font(ne: skin.fonts.caption.withSize(10)))
          .foregroundColor(.white)
          .padding(.horizontal, 4)
          .padding(.vertical, 2)
          .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.6)))
          .padding(7)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 8))
    .accessibilityIdentifier("saved.preview.media.\(message.id)")
  }
}

private struct NESavedAudioPreview: View {
  let message: NEChatMessageItem
  let viewportWidth: CGFloat?
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 12) {
      NEIconView(skin.icons.play, size: 28, color: skin.colors.textPrimary)
        .accessibilityHidden(true)
      Text("\(max(0, message.duration))s")
        .font(Font(ne: skin.fonts.body.withSize(14)))
        .foregroundColor(skin.colors.textPrimary)
        .lineLimit(1)
      Spacer(minLength: 0)
    }
    .padding(.leading, 16)
    .padding(.trailing, 12)
    .frame(height: 40)
    .frame(maxWidth: NESavedMessagePreviewMetrics.audioWidth(seconds: message.duration, viewportWidth: viewportWidth),
      alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 8).fill(skin.colors.inputBackground))
    .accessibilityIdentifier("saved.preview.audio.\(message.id)")
  }
}

private struct NESavedFilePreview: View {
  let message: NEChatMessageItem
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(alignment: .top, spacing: 15) {
      NEFileIcon(fileName: message.fileName, fileExtension: message.mediaFileExtension, size: 32)
      NEFileMessageDetails(name: message.fileName.isEmpty ? NEChatStore.summary(message) : message.fileName,
        byteCount: message.fileSize, style: .savedList)
    }
    .padding(10)
    .frame(maxWidth: 254, alignment: .leading)
    .frame(height: 56, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: 8).fill(skin.colors.surface))
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(skin.colors.separator, lineWidth: 1))
    .accessibilityIdentifier("saved.preview.file.\(message.id)")
  }
}

private struct NESavedMergedPreview: View {
  let message: NEChatMessageItem
  @Environment(\.neSkin) private var skin

  private var summaries: [String] {
    Array((message.mergedSummaries.isEmpty ? [NEL10n.text("chat_merged_hint")] : message.mergedSummaries).prefix(3))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(message.mergedTitle.isEmpty ? NEL10n.text("chat_history") : message.mergedTitle)
        .font(Font(ne: skin.fonts.body.withSize(14)))
        .foregroundColor(skin.colors.textPrimary)
        .lineLimit(1)
        .frame(height: 22, alignment: .leading)
        .padding(.bottom, 2)
      Text(summaries.joined(separator: "\n"))
        .font(Font(ne: skin.fonts.body.withSize(14)))
        .foregroundColor(skin.colors.textSecondary)
        .lineLimit(3)
        .truncationMode(.tail)
        .lineSpacing(max(0, 20 - skin.fonts.body.withSize(14).lineHeight))
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 60, alignment: .topLeading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 16)
    .padding(.top, 10)
    .padding(.bottom, 6)
    .frame(maxWidth: 276, alignment: .leading)
    .frame(height: 100, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: 8).fill(skin.colors.surface))
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(skin.colors.separator, lineWidth: 1))
    .accessibilityIdentifier("saved.preview.merged.\(message.id)")
  }
}
