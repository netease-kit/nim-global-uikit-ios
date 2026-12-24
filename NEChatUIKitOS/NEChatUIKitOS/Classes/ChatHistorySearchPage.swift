import SwiftUI
import UIKit
import NEChatCoreKitOS
/// The history search route owns its own search store and is placed on the
/// navigation stack. A result can return to the existing chat through the
/// account-scoped anchor consumed by ChatView.
struct ChatHistorySearchPage: View {
  let conversationId: String
  let conversationType: NEConversationType
  let initialTab: NEChatSearchTab

  @StateObject private var store: NEChatStore
  @EnvironmentObject private var appState: NEAppState
  @State private var actionMessage: NEChatMessageItem?
  @State private var imagePager: ImagePager?
  @State private var videoItem: VideoItem?
  @State private var filePreview: ChatFilePreviewItem?
  @State private var pendingFileMessage: NEChatMessageItem?

  init(conversationId: String, conversationType: NEConversationType,
       initialTab: NEChatSearchTab = .messages) {
    self.conversationId = conversationId
    self.conversationType = conversationType
    self.initialTab = initialTab
    _store = StateObject(wrappedValue: NEChatStore(
      conversationId: conversationId, conversationType: conversationType))
  }

  var body: some View {
    ChatHistorySearchView(
      store: store,
      onSelect: openInChat,
      initialTab: initialTab,
      onCancel: { appState.router.pop() },
      onMore: { actionMessage = $0 },
      onLongPress: { actionMessage = $0 },
      onOpenMedia: openMedia,
      onOpenFile: openFile,
      onMediaMenuAction: { message, action in
        switch action {
        case .findInChat:
          openInChat(message)
        case .forward:
          appState.forwardTask = NEForwardTask(source: store, item: message)
          appState.router.push(.picker(mode: .forward))
        case .collect:
          store.collect(message)
        }
      },
      embedsNavigation: false
    )
    .onReceive(store.$downloadedURLs) { _ in
      Task { @MainActor in resolvePendingFile() }
    }
    .onReceive(store.$downloadProgress) { _ in
      Task { @MainActor in resolvePendingFile() }
    }
    .confirmationDialog(
      NEL10n.text("chat_more_actions"),
      isPresented: Binding(get: { actionMessage != nil }, set: { if !$0 { actionMessage = nil } }),
      titleVisibility: .visible
    ) {
      if let item = actionMessage {
        if item.kind == .image || item.kind == .video {
          Button(NEL10n.text("chat_find_in_chat")) { openInChat(item) }
        }
        Button(NEL10n.text("action_forward")) {
          appState.forwardTask = NEForwardTask(source: store, item: item)
          appState.router.push(.picker(mode: .forward))
          actionMessage = nil
        }
        Button(NEL10n.text("action_collect")) {
          store.collect(item)
          actionMessage = nil
        }
      }
      Button(NEL10n.text("common_cancel"), role: .cancel) { actionMessage = nil }
    }
    // iOS 26+ may adapt a confirmation dialog to a source popover when the
    // long-press originated in a lazy grid cell. Force the compact sheet
    // adaptation so the action menu stays owned by the page container and is
    // never positioned from a recycled media-cell anchor.
    .modifier(HistoryCompactActionDialogModifier())
    .fullScreenCover(item: $imagePager) { pager in
      NEImagePagerView(urls: pager.urls, start: pager.start) { imagePager = nil }
    }
    .fullScreenCover(item: $videoItem) { item in
      NEVideoPreviewView(url: item.url) { videoItem = nil }
    }
    .fullScreenCover(item: $filePreview) { item in
      NEFilePreviewView(url: item.url, fileName: item.fileName) { filePreview = nil }
    }
    .onDisappear { store.stop() }
  }

  private func openInChat(_ message: NEChatMessageItem) {
    guard let accountId = appState.authStore.currentAccountId,
          !accountId.isEmpty else { return }
    // The search field may still own the keyboard when a result is selected.
    // Release it before returning to chat so the composer keeps its normal
    // bottom position while the anchor window is being loaded.
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                    to: nil, from: nil, for: nil)
    actionMessage = nil
    appState.pendingChatAnchor = NEChatAnchorRequest(
      accountId: accountId,
      conversationId: conversationId,
      messageId: message.id,
      messageIds: store.searchMessageIdentifiers(for: message),
      type: conversationType)
    let route = NERoute.chat(conversationId: conversationId, type: conversationType)
    if appState.router.path.contains(route) {
      appState.router.popTo(route)
    } else {
      appState.router.replaceTop(route)
    }
  }

  @MainActor
  private func openMedia(_ message: NEChatMessageItem) {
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

  @MainActor
  private func openFile(_ message: NEChatMessageItem) {
    if let item = ChatFilePreviewItem(url: store.availableDownloadedURL(for: message),
                                      message: message, accountId: appState.authStore.currentAccountId) {
      filePreview = item
      return
    }
    pendingFileMessage = message
    store.download(message)
    resolvePendingFile()
  }

  @MainActor
  private func resolvePendingFile() {
    guard let message = pendingFileMessage else { return }
    guard let accountId = appState.authStore.currentAccountId else {
      pendingFileMessage = nil
      return
    }
    if let item = ChatFilePreviewItem(url: store.availableDownloadedURL(for: message),
                                      message: message, accountId: accountId) {
      pendingFileMessage = nil
      filePreview = item
    } else if store.downloadProgress[message.id] == nil {
      pendingFileMessage = nil
    }
  }
}

private struct HistoryCompactActionDialogModifier: ViewModifier {
  @ViewBuilder
  func body(content: Content) -> some View {
    if #available(iOS 16.4, *) {
      content.presentationCompactAdaptation(.sheet)
    } else {
      content
    }
  }
}
