import SwiftUI
import UIKit
import NEChatCoreKitOS
enum ConversationCreateMenuMetrics {
  static let width: CGFloat = 250
  static let rowHeight: CGFloat = 48
  static let verticalPadding: CGFloat = 8
  static let height = rowHeight * 4 + verticalPadding * 2
  static let gap: CGFloat = 8
}

struct ConversationCreateMenuLayout: Equatable {
  var container: CGRect
  var source: CGRect
  var safeArea: EdgeInsets

  static let zero = ConversationCreateMenuLayout(container: .zero, source: .zero,
                                                  safeArea: EdgeInsets())

  static func == (lhs: ConversationCreateMenuLayout, rhs: ConversationCreateMenuLayout) -> Bool {
    lhs.container == rhs.container && lhs.source == rhs.source
      && lhs.safeArea.top == rhs.safeArea.top && lhs.safeArea.leading == rhs.safeArea.leading
      && lhs.safeArea.bottom == rhs.safeArea.bottom && lhs.safeArea.trailing == rhs.safeArea.trailing
  }

  func menuFrame(layoutDirection: LayoutDirection) -> CGRect {
    let horizontalInset: CGFloat = 20
    // EdgeInsets are semantic (leading/trailing), while CGRect uses physical
    // left/right coordinates. Resolve them once in the same coordinate space.
    let leftInset = layoutDirection == .rightToLeft ? safeArea.trailing : safeArea.leading
    let rightInset = layoutDirection == .rightToLeft ? safeArea.leading : safeArea.trailing
    let available = container.inset(by: UIEdgeInsets(top: safeArea.top, left: leftInset,
                                                      bottom: safeArea.bottom, right: rightInset))
    let width = min(ConversationCreateMenuMetrics.width, max(0, available.width - horizontalInset * 2))
    let height = min(ConversationCreateMenuMetrics.height, max(0, available.height))
    let proposedX = layoutDirection == .rightToLeft
      ? available.minX + horizontalInset
      : available.maxX - horizontalInset - width
    let x = max(available.minX, min(proposedX, available.maxX - width))
    // The design panel begins just below the plus source's top edge, so it
    // overlaps the header/search boundary instead of dropping below the icon.
    let below = source.minY + ConversationCreateMenuMetrics.gap
    let above = source.minY - ConversationCreateMenuMetrics.gap - height
    let proposedY = below + height <= available.maxY ? below : above
    let y = max(available.minY, min(proposedY, available.maxY - height))
    return CGRect(x: x, y: y, width: width, height: height)
  }
}

private struct ConversationCreateMenuLayoutKey: PreferenceKey {
  static let defaultValue = ConversationCreateMenuLayout.zero
  static func reduce(value: inout ConversationCreateMenuLayout, nextValue: () -> ConversationCreateMenuLayout) {
    let next = nextValue()
    if next.container != .zero { value.container = next.container; value.safeArea = next.safeArea }
  }
}

private struct ConversationCreateMenuSourceKey: PreferenceKey {
  static let defaultValue = CGRect.zero
  static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
    // Ignore empty sibling contributions. SwiftUI starts each reduction from
    // defaultValue, so removing the actual source still publishes zero.
    let next = nextValue()
    if next != .zero { value = next }
  }
}

struct ConversationListView: View {
  @ObservedObject var store: NEConversationStore
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @Environment(\.scenePhase) private var scenePhase

  @State private var onlineScope = "conversations.\(UUID().uuidString)"
  @State private var isPageVisible = false
  @State private var pendingDeletion: PendingDeletion?
  @State private var showsCreateMenu = false
  @State private var createMenuLayout = ConversationCreateMenuLayout.zero
  @State private var createMenuSource = CGRect.zero

  private var activeCreateMenuLayout: ConversationCreateMenuLayout {
    ConversationCreateMenuLayout(container: createMenuLayout.container,
                                  source: createMenuSource,
                                  safeArea: createMenuLayout.safeArea)
  }

  private struct PendingDeletion {
    let item: NEConversationItem
    let accountId: String
  }

  private var showsDeleteConfirmation: Binding<Bool> {
    Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } })
  }
  private var filtered: [NEConversationItem] { store.items }

  var body: some View {
    ZStack(alignment: .topLeading) {
      VStack(spacing: 0) {
        conversationHeader

        NESearchBar(text: .constant(""), placeholder: NEL10n.text("common_search"),
                    onActivate: { appState.router.push(.globalSearch) })
          .accessibilityIdentifier("conversation.globalSearch")
          .accessibilityAddTraits(.isButton)
          .padding(.horizontal, 20)
          .padding(.vertical, 12)

        content
      }
      .accessibilityHidden(showsCreateMenu)

      if showsCreateMenu {
        Color.clear
          .contentShape(Rectangle())
          .ignoresSafeArea()
          .accessibilityIdentifier("conversation.createMenu.dismiss")
          .accessibilityLabel(NEL10n.text("common_close"))
          .accessibilityAddTraits(.isButton)
          .accessibilityAction(.escape) { dismissCreateMenu() }
          .onTapGesture { dismissCreateMenu() }
          .zIndex(10)
        if activeCreateMenuLayout.container != .zero, activeCreateMenuLayout.source != .zero {
          ConversationCreateMenuLayer(
            frame: activeCreateMenuLayout.menuFrame(layoutDirection: layoutDirection),
            contentDirection: layoutDirection,
            onAddContact: { openCreateRoute(.addFriend) },
            onJoinGroup: { openCreateRoute(.teamSearch) },
            onNewDiscussion: {
              appState.pendingCreateDiscussion = true
              dismissCreateMenu()
              appState.router.push(.picker(mode: .multiple))
            },
            onNewGroup: {
              appState.pendingCreateDiscussion = false
              dismissCreateMenu()
              appState.router.push(.picker(mode: .multiple))
            },
            onDismiss: dismissCreateMenu)
          .zIndex(11)
        }
      }
    }
    .background {
      GeometryReader { proxy in
        Color.clear.preference(key: ConversationCreateMenuLayoutKey.self,
          // This page is already laid out inside the hosting controller's
          // safe-area content rect. Use its local bounds once; its background
          // reader also reports inherited window insets, which must not be
          // subtracted again from these already constrained bounds.
          value: ConversationCreateMenuLayout(container: CGRect(origin: .zero, size: proxy.size),
                                               source: .zero, safeArea: EdgeInsets()))
      }
    }
    .coordinateSpace(name: "conversation.createMenu")
    .onPreferenceChange(ConversationCreateMenuLayoutKey.self) { value in
      if value.container != .zero {
        createMenuLayout.container = value.container
        createMenuLayout.safeArea = value.safeArea
      }
    }
    .onPreferenceChange(ConversationCreateMenuSourceKey.self) { value in
      createMenuSource = value
      if value == .zero { dismissCreateMenu() }
    }
    .background(skin.colors.canvas)
    .background {
      NEBottomSheetPresenter(isPresented: showsDeleteConfirmation, preferredHeight: 276,
        backgroundColor: UIColor(skin.colors.surface)) {
        if let pendingDeletion {
          NEConversationDeleteConfirmation(name: pendingDeletion.item.title, onConfirm: confirmDelete,
                                            onCancel: { self.pendingDeletion = nil })
        }
      }
    }
    .onChange(of: appState.authStore.currentAccountId) { _ in
      pendingDeletion = nil
      dismissCreateMenu()
    }
    .onChange(of: appState.router.path) { _ in dismissCreateMenu() }
    .onChange(of: appState.router.presented) { _ in dismissCreateMenu() }
    .onChange(of: scenePhase) { phase in
      if phase != .active { dismissCreateMenu() }
    }
    .onAppear {
      isPageVisible = true
      store.start()
      if store.loadFailed { store.retry() }
      appState.contactStore.reload()
      syncOnlineSubscriptions()
    }
    .onDisappear {
      isPageVisible = false
      dismissCreateMenu()
      pendingDeletion = nil
      appState.contactStore.clearOnlineStatusSubscriptions(scope: onlineScope)
    }
    .onChange(of: store.items.map { $0.type == .p2p ? $0.targetId : "" }) { _ in
      syncOnlineSubscriptions()
    }

  }

  private func syncOnlineSubscriptions() {
    guard isPageVisible else { return }
    let ids = store.items.compactMap { item in item.type == .p2p ? item.targetId : nil }
    appState.contactStore.clearOnlineStatusSubscriptions(scope: onlineScope)
    appState.contactStore.subscribeOnlineStatus(accountIds: ids, scope: onlineScope)
  }

  @Environment(\.layoutDirection) private var layoutDirection

  private var conversationHeader: some View {
    HStack(spacing: 12) {
      Text(NEL10n.text("tab_chat"))
        .font(.system(size: 32, weight: .semibold))
        .foregroundColor(skin.colors.textTitle)
      Spacer()
      Button { showsCreateMenu.toggle() } label: {
        NEIconView(skin.icons.plus, size: 24, color: skin.colors.textPrimary)
          .frame(width: 40, height: 40)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(NEL10n.text("conversation_new"))
      .accessibilityIdentifier("conversation.createMenu")
      .background {
        GeometryReader { proxy in
          Color.clear.preference(key: ConversationCreateMenuSourceKey.self,
            value: proxy.frame(in: .named("conversation.createMenu")))
        }
      }
    }
    .padding(.horizontal, 20)
    .frame(height: 60)
  }

  private func openCreateRoute(_ route: NERoute) {
    dismissCreateMenu()
    appState.router.push(route)
  }

  private func dismissCreateMenu() {
    showsCreateMenu = false
  }

  private func confirmDelete() {
    guard let pendingDeletion else { return }
    self.pendingDeletion = nil
    guard isPageVisible, pendingDeletion.accountId == appState.authStore.currentAccountId,
          let current = store.items.first(where: { $0.id == pendingDeletion.item.id }) else { return }
    store.delete(current)
  }

  /// Position on one physical axis; only the menu content mirrors for RTL.
  private struct ConversationCreateMenuLayer: View {
    let frame: CGRect
    let contentDirection: LayoutDirection
    let onAddContact: () -> Void
    let onJoinGroup: () -> Void
    let onNewDiscussion: () -> Void
    let onNewGroup: () -> Void
    let onDismiss: () -> Void

    var body: some View {
      GeometryReader { _ in
        ConversationCreateMenu(onAddContact: onAddContact, onJoinGroup: onJoinGroup,
          onNewDiscussion: onNewDiscussion, onNewGroup: onNewGroup)
          .environment(\.layoutDirection, contentDirection)
          .frame(width: frame.width, height: frame.height)
          .position(x: frame.midX, y: frame.midY)
          .accessibilityAddTraits(.isModal)
          .accessibilityAction(.escape, onDismiss)
      }
      .environment(\.layoutDirection, .leftToRight)
    }
  }

  /// The creation menu is source-anchored but rendered locally so the leading
  /// glyphs, row rhythm and compact width stay aligned with the current design.
  private struct ConversationCreateMenu: View {
    let onAddContact: () -> Void
    let onJoinGroup: () -> Void
    let onNewDiscussion: () -> Void
    let onNewGroup: () -> Void
    @Environment(\.neSkin) private var skin
    @ScaledMetric(relativeTo: .body) private var menuFontSize: CGFloat = 16

    var body: some View {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 0) {
          item(title: NEL10n.text("friend_add"), icon: "conversation_add_friend",
               identifier: "conversation.menu.addContact", action: onAddContact)
          item(title: NEL10n.text("join_group"), icon: "conversation_join_group",
               identifier: "conversation.menu.joinGroup", action: onJoinGroup)
          item(title: NEL10n.text("new_discussion"), icon: "conversation_discussion",
               identifier: "conversation.menu.newDiscussion", action: onNewDiscussion)
          item(title: NEL10n.text("new_group"), icon: "conversation_advanced_group",
               identifier: "conversation.menu.newGroup", action: onNewGroup)
        }
        .padding(.vertical, ConversationCreateMenuMetrics.verticalPadding)
        .frame(maxWidth: .infinity)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(skin.colors.surface)
      .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
      .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8)
      .accessibilityElement(children: .contain)
    }

    private func item(title: String, icon: String, identifier: String,
                      action: @escaping () -> Void) -> some View {
      Button(action: action) {
        HStack(spacing: 14) {
          NEIconView(.init(asset: icon), size: 24, color: skin.colors.textPrimary)
          Text(title)
            .font(.system(size: menuFontSize))
            .foregroundColor(skin.colors.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: ConversationCreateMenuMetrics.rowHeight,
               alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(identifier)
    }
  }

  @ViewBuilder
  private var content: some View {
    if store.isLoading && store.items.isEmpty {
      NELoadingView(style: .skeleton(rows: 8))
    } else if store.loadFailed && store.items.isEmpty {
      VStack(spacing: 16) {
        Text(NEL10n.text("common_failed")).foregroundColor(skin.colors.textSecondary)
        Button(NEL10n.text("common_retry")) { store.retry() }.foregroundColor(skin.colors.accent)
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if filtered.isEmpty {
      NEEmptyStateView(
        assetIcon: "tab_chat",
        title: NEL10n.text("conversation_empty_title"),
        message: NEL10n.text("conversation_empty_message")
      )
    } else {
      List {
        ForEach(filtered) { item in
          Button {
            store.clearLocalUnread(item)
            appState.router.push(.chat(conversationId: item.id, type: item.type))
          } label: {
            ConversationRowView(
              item: item,
              contacts: appState.contactStore,
              hasMention: item.hasMention,
              showsOnline: appState.settingsStore.onlineStatusVisible
            )
          }
          .buttonStyle(.plain)
          .onAppear {
            if item.id == store.items.last?.id, !store.loadFailed { store.loadMore() }
          }
          .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
          .listRowSeparator(.hidden)
          .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Native trailing actions are laid out from the outer edge inward:
            // visual order is Mute, Pin, Delete in a left-to-right conversation.
            Button(role: .destructive) {
              guard let accountId = appState.authStore.currentAccountId else { return }
              pendingDeletion = PendingDeletion(item: item, accountId: accountId)
            } label: {
              Image("conversation_swipe_delete", bundle: NEAssets.bundle).renderingMode(.template)
            }
            .tint(skin.colors.danger)
            .accessibilityLabel(NEL10n.text("action_delete"))
            .accessibilityIdentifier("conversation.swipe.delete")
            Button {
              store.setPinned(item, pinned: !item.isPinned)
            } label: {
              Image(NEConversationSwipePinStyle.iconName(isPinned: item.isPinned), bundle: NEAssets.bundle)
                .renderingMode(.template)
            }
            .tint(NEConversationSwipePinStyle.background(skin: skin, isPinned: item.isPinned))
            .accessibilityLabel(item.isPinned ? NEL10n.text("swipe_unpin") : NEL10n.text("swipe_pin"))
            .accessibilityIdentifier("conversation.swipe.pin")
            Button {
              store.setMuted(item, muted: !item.isMuted)
            } label: {
              Image(item.isMuted ? (skin.icons.bell.assetName ?? "bell") : "conversation_swipe_mute",
                    bundle: NEAssets.bundle).renderingMode(.template)
            }
            .tint(skin.conversationSwipeMuteBackground)
            .accessibilityLabel(item.isMuted ? NEL10n.text("swipe_unmute") : NEL10n.text("swipe_mute"))
            .accessibilityIdentifier("conversation.swipe.mute")
          }

        }
        if store.loadFailed {
          Button(NEL10n.text("common_retry")) { store.retry() }
            .foregroundColor(skin.colors.accent)
        } else if store.isLoading {
          ProgressView().frame(maxWidth: .infinity)
        }
      }
      .listStyle(.plain)
      // SwiftUI updates the environment, but the UIKit-backed List can retain
      // the previous semantic axis when the app switches Arabic ↔ English in
      // place. Recreate only this list backend on a direction change; the page,
      // store, route and surrounding state remain intact.
      .id(layoutDirection == .rightToLeft ? "conversation-list-rtl" : "conversation-list-ltr")
      .transaction { transaction in
        transaction.animation = nil
      }
      .neDismissKeyboardOnScroll()
      .refreshable { store.reload() }
    }
  }
}

struct ConversationRowView: View {
  static let onlineIndicatorStyle: NEAvatarView.OnlineIndicatorStyle = .chatHeader
  let item: NEConversationItem
  @ObservedObject var contacts: NEContactStore
  var hasMention = false
  var showsOnline = true

  private var isOnline: Bool {
    showsOnline && item.type == .p2p && contacts.onlineStatus(for: item.targetId) == true
  }
  @Environment(\.neSkin) private var skin

  private var messageSummary: Text {
    let body = item.lastMessageText
    let summary = Text((hasMention ? "·" : "") + body)
      .font(.system(size: 13))
      .foregroundColor(skin.colors.textSecondary)
    guard hasMention else { return summary }
    return Text(NEL10n.text("you_were_mentioned"))
      .font(Font(ne: skin.mentionSummaryFont))
      .foregroundColor(skin.mentionSummaryText) + summary
  }

  var body: some View {
    HStack(spacing: 12) {
      ZStack(alignment: .topTrailing) {
        NEAvatarView(
          url: item.avatarURL,
          name: item.avatarName,
          accountId: item.targetId,
          kind: item.type == .team ? .team : .person,
          size: skin.size.avatar,
          isOnline: isOnline,
          showOnlineDot: isOnline,
          onlineIndicatorStyle: Self.onlineIndicatorStyle
        )
        if item.unreadCount > 0 && !item.isMuted {
          Text(item.unreadCount > 99 ? "99+" : "\(item.unreadCount)")
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Capsule().fill(skin.colors.unread))
            .offset(x: 4, y: -4)
        }
        if item.unreadCount > 0 && item.isMuted {
          // 8pt red dot without a white ring at the avatar's top trailing corner, 2pt from the top and trailing edges.
          Circle()
            .fill(skin.colors.unread)
            .frame(width: skin.unreadDotSize, height: skin.unreadDotSize)
            .offset(x: NEConversationRowMuteLayout.dotOffsetX, y: NEConversationRowMuteLayout.dotOffsetY)
            .accessibilityHidden(true)
        }
      }

      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: skin.spacing.xs) {
          Text(item.title)
            .font(.system(size: 16))
            .foregroundColor(skin.colors.textPrimary)
            .lineLimit(1)
          Spacer(minLength: 0)
          Text(NEDateFormat.sessionTime(Date(timeIntervalSince1970: item.lastMessageTime), language: NELocalizationManager.shared.language))
            .font(.system(size: 12))
            .foregroundColor(skin.colors.textSecondary)
        }

        HStack(spacing: skin.spacing.xs) {
          messageSummary
            .lineLimit(1)
            .accessibilityIdentifier(hasMention ? "conversation.mention.\(item.id)" : "conversation.summary.\(item.id)")
          Spacer(minLength: 0)
          if item.isMuted {
            // Align the muted icon with the summary row; the 10pt path sits inside a 16pt icon frame.
            NEIconView(
              skin.icons.conversationMuteMark,
              size: NEConversationRowMuteLayout.trailingIconSize,
              color: skin.colors.textSecondary
            )
          }
        }
      }
    }
    .padding(.horizontal, 12)
    .frame(height: 64)
    .background(item.isPinned ? skin.colors.surfaceAlt : skin.colors.canvas)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(skin.colors.separator)
        .frame(height: 0.5)
        .padding(.leading, 52)
    }
    .contentShape(Rectangle())
  }
}

/// Muted-state geometry for a conversation row.
enum NEConversationRowMuteLayout {
  /// Move the dot 2pt left from avatar topTrailing, leaving 2pt from the avatar's trailing edge.
  static let dotOffsetX: CGFloat = -2
  /// Move the dot 2pt down from avatar topTrailing, leaving 2pt from the avatar's top edge.
  static let dotOffsetY: CGFloat = 2
  /// Muted icon frame is 16pt; the visible asset path is 10pt.
  static let trailingIconSize: CGFloat = 16
}

/// Icons and backgrounds for pinning and unpinning a conversation by swipe.
enum NEConversationSwipePinStyle {
  static func iconName(isPinned: Bool) -> String {
    isPinned ? "conversation_swipe_unpin" : "conversation_swipe_pin"
  }

  static func background(skin: NESkinToken, isPinned: Bool) -> Color {
    isPinned ? skin.conversationSwipeUnpinBackground : skin.colors.accent
  }
}

/// Reuses the shared bottom-sheet presenter and profile confirmation button styling.
struct NEConversationDeleteConfirmation: View {
  let name: String
  let onConfirm: () -> Void
  let onCancel: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        VStack(spacing: 8) {
          Text(NEL10n.text("conversation_delete_title"))
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(skin.colors.textPrimary)
          Text(NEL10n.format("conversation_delete_confirmation", name))
            .font(.system(size: 17))
            .foregroundColor(skin.colors.textPrimary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 80)
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 20)
        VStack(spacing: 16) {
          Button(action: onConfirm) {
            Text(NEL10n.text("action_delete"))
              .foregroundColor(skin.colors.dangerInk)
              .frame(maxWidth: .infinity, minHeight: 40)
              .background(Capsule().fill(skin.colors.inputBackground))
          }
          .accessibilityIdentifier("conversation.delete.confirm")
          Button(action: onCancel) {
            Text(NEL10n.text("common_cancel"))
              .foregroundColor(skin.colors.textPrimary)
              .frame(maxWidth: .infinity, minHeight: 40)
              .background(Capsule().fill(skin.colors.inputBackground))
          }
          .accessibilityIdentifier("conversation.delete.cancel")
        }
        .font(.system(size: 17))
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
      }
    }
    .background(skin.colors.surface)
    .ignoresSafeArea(.container, edges: .bottom)
  }
}
