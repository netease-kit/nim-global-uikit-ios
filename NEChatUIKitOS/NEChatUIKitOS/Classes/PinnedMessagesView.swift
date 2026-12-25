import SwiftUI
import NEChatCoreKitOS
struct PinnedMessagesView: View {
  let conversationId: String
  let conversationTypeRaw: Int
  @StateObject private var store: NEChatStore
  @ObservedObject private var profiles = NEProfileResolver.shared
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin

  init(conversationId: String, conversationTypeRaw: Int) {
    self.conversationId = conversationId
    self.conversationTypeRaw = conversationTypeRaw
    _store = StateObject(wrappedValue: NEChatStore(conversationId: conversationId,
      conversationType: conversationTypeRaw == 2 ? .team : .p2p))
  }

  var body: some View {
    GeometryReader { viewport in
      Group {
        if store.isLoadingPinned && store.pinned.isEmpty {
          NELoadingView(style: .skeleton(rows: 5))
        } else if store.pinnedLoadFailed && store.pinned.isEmpty {
          NEEmptyStateView(assetIcon: "pin", title: NEL10n.text("common_failed"),
            message: NEL10n.text("list_load_failed_message"), actionTitle: NEL10n.text("common_retry"),
            action: { store.loadPinned() })
        } else if store.pinned.isEmpty {
          NEEmptyStateView(assetIcon: "pin", title: NEL10n.text("pinned_empty_title"), message: NEL10n.text("pinned_empty_message"))
        } else {
          ScrollView {
            LazyVStack(spacing: skin.spacing.m) {
              ForEach(store.pinned) { message in
                NEPinnedMessageCard(message: message,
                  senderName: profiles.displayName(accountId: message.senderId),
                  avatarURL: profiles.avatarURL(accountId: message.senderId),
                  viewportWidth: viewport.size.width,
                  onReveal: { reveal(message) }, onUnpin: { store.unpin(message) },
                  onCopy: {
                    UIPasteboard.general.string = message.text
                    NEToast.show(NEL10n.text("common_copied"))
                  }, onForward: {
                    appState.forwardTask = NEForwardTask(source: store, item: message)
                    appState.router.push(.picker(mode: .forward))
                  })
                  .accessibilityIdentifier("pinned.message.\(message.id)")
              }
              if store.pinnedLoadFailed {
                Button(NEL10n.text("common_retry")) { store.loadPinned() }
                  .foregroundColor(skin.colors.accent)
              }
            }
            .padding(skin.spacing.m)
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("pinned_title"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .task(id: Set(store.pinned.map(\.senderId))) {
      await profiles.resolveUsers(store.pinned.map(\.senderId))
    }
    .onAppear { store.startPinnedUpdates() }
    .onDisappear { store.stop() }
  }

  private func reveal(_ message: NEChatMessageItem) {
    guard let account = appState.authStore.currentAccountId else { return }
    let type: NEConversationType = conversationTypeRaw == 2 ? .team : .p2p
    appState.pendingChatAnchor = NEChatAnchorRequest(accountId: account, conversationId: conversationId,
      messageId: message.id, messageIds: store.messageIdentifiers(for: message), type: type)
    let route = NERoute.chat(conversationId: conversationId, type: type)
    if appState.router.path.contains(route) { appState.router.popTo(route) }
    else { appState.router.push(route) }
  }
}

/// Mark and Favorite reuse the same typed content while preserving their list chrome.
struct NEPinnedMessageCard: View {
  let message: NEChatMessageItem
  let senderName: String
  let avatarURL: URL?
  var viewportWidth: CGFloat? = nil
  var onReveal: (() -> Void)? = nil
  var onUnpin: (() -> Void)? = nil
  var onCopy: (() -> Void)? = nil
  var onForward: (() -> Void)? = nil
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(alignment: .leading, spacing: NEPinnedMessageStyle.sectionSpacing) {
      HStack(spacing: skin.spacing.s) {
        Button { onReveal?() } label: {
          HStack(spacing: skin.spacing.s) {
          NEAvatarView(url: avatarURL, name: senderName, accountId: message.senderId, size: 40)
            .accessibilityIdentifier("pinned.avatar.\(message.id)")
          VStack(alignment: .leading, spacing: skin.spacing.xs) {
            Text(senderName)
              .font(Font(ne: skin.fonts.body))
              .foregroundColor(skin.colors.textPrimary)
              .lineLimit(1)
              .frame(minHeight: NEPinnedMessageStyle.nameLineHeight, alignment: .leading)
            Text(NEDateFormat.chatTimelineTime(Date(timeIntervalSince1970: message.createTime),
              language: NELocalizationManager.shared.language))
              .font(Font(ne: skin.fonts.caption))
              .foregroundColor(skin.colors.textSecondary)
              .lineLimit(1)
              .frame(minHeight: NEPinnedMessageStyle.dateLineHeight, alignment: .leading)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .buttonStyle(.plain)
        if onUnpin != nil {
          // The system menu belongs to this exact source button, including after scrolling.
          Menu {
            ForEach(NEPinnedMessageMenuAction.actions(for: message.kind), id: \.self) { action in
              Button(NEL10n.text(action.rawValue)) { perform(action) }
                .accessibilityIdentifier("pinned.action.\(action.rawValue).\(message.id)")
            }
          } label: {
            NEIconView(skin.icons.more, size: 20, color: skin.colors.textPrimary)
              .frame(width: 32, height: 40)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(NEL10n.text("chat_more_actions"))
          .accessibilityIdentifier("pinned.more.\(message.id)")
        }
      }
      .padding(.leading, skin.spacing.xs)
      .padding(.trailing, NEPinnedMessageStyle.headerTrailingInset)

      Rectangle()
        .fill(skin.colors.separator)
        .frame(height: skin.size.hairline)

      Button { onReveal?() } label: {
        NESavedMessagePreview(message: message, viewportWidth: viewportWidth)
          .lineSpacing(max(0, NEPinnedMessageStyle.bodyLineHeight - skin.fonts.body.lineHeight))
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .buttonStyle(.plain)
    }
    .padding(skin.spacing.m)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: skin.radius.bubble, style: .continuous)
      .fill(skin.colors.surfaceAlt))
    .contentShape(RoundedRectangle(cornerRadius: skin.radius.bubble, style: .continuous))
  }

  private func perform(_ action: NEPinnedMessageMenuAction) {
    switch action {
    case .unpin: onUnpin?()
    case .copy: onCopy?()
    case .forward: onForward?()
    }
  }
}

/// PIN actions retain the configured order while unsupported operations disappear.
enum NEPinnedMessageMenuAction: String {
  case unpin = "action_unpin"
  case copy = "action_copy"
  case forward = "action_forward"

  static func actions(for kind: NEChatMessageKind) -> [Self] {
    var actions: [Self] = [.unpin]
    if kind == .text { actions.append(.copy) }
    if kind != .audio { actions.append(.forward) }
    return actions
  }
}

private enum NEPinnedMessageStyle {
  static let sectionSpacing: CGFloat = 10
  static let nameLineHeight: CGFloat = 23
  static let dateLineHeight: CGFloat = 16
  static let bodyLineHeight: CGFloat = 22.5
  static let headerTrailingInset: CGFloat = 0
}
