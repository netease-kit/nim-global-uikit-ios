import SwiftUI
import NEChatCoreKitOS
/// Search and history share the chat store's committed snapshots. The tabs only
/// change the projection shown here; SDK requests remain owned by the store.
enum NEHistoryMediaMenuAction {
  case findInChat
  case forward
  case collect
}

private struct NEHistoryMediaFrameKey: PreferenceKey {
  static let defaultValue: [String: CGRect] = [:]
  static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
    value.merge(nextValue(), uniquingKeysWith: { _, next in next })
  }
}

struct ChatHistorySearchView: View {
  /// Uses a four-column media grid with a 92:88 tile ratio.
  /// The grid width is adaptive, but the tile ratio must not collapse to a
  /// square on devices whose width differs from the available content area.
  private static let mediaTileAspectRatio: CGFloat = 92.0 / 88.0

  private struct MediaMonthSection: Identifiable {
    let id: String
    let title: String
    var items: [NEChatMessageItem]
  }

  @ObservedObject var store: NEChatStore
  let initialTab: NEChatSearchTab
  let onSelect: (NEChatMessageItem) -> Void
  let onCancel: () -> Void
  let onMore: ((NEChatMessageItem) -> Void)?
  let onLongPress: ((NEChatMessageItem) -> Void)?
  let onOpenMedia: ((NEChatMessageItem) -> Void)?
  let onOpenFile: ((NEChatMessageItem) -> Void)?
  let onMediaMenuAction: ((NEChatMessageItem, NEHistoryMediaMenuAction) -> Void)?
  let embedsNavigation: Bool
  @Environment(\.neSkin) private var skin
  @ObservedObject private var profiles = NEProfileResolver.shared
  @State private var keyword = ""
  @State private var selectedTab: NEChatSearchTab = .messages
  @State private var suppressedTapMessageId: String?
  @State private var mediaMenuMessageId: String?
  @State private var mediaFrames: [String: CGRect] = [:]

  init(store: NEChatStore, onSelect: @escaping (NEChatMessageItem) -> Void,
       initialTab: NEChatSearchTab = .messages,
       onCancel: @escaping () -> Void, onMore: ((NEChatMessageItem) -> Void)? = nil,
       onLongPress: ((NEChatMessageItem) -> Void)? = nil,
       onOpenMedia: ((NEChatMessageItem) -> Void)? = nil,
       onOpenFile: ((NEChatMessageItem) -> Void)? = nil,
       onMediaMenuAction: ((NEChatMessageItem, NEHistoryMediaMenuAction) -> Void)? = nil,
       embedsNavigation: Bool = true) {
    self.store = store
    self.initialTab = initialTab
    self.onSelect = onSelect
    self.onCancel = onCancel
    self.onMore = onMore
    self.onLongPress = onLongPress
    self.onOpenMedia = onOpenMedia
    self.onOpenFile = onOpenFile
    self.onMediaMenuAction = onMediaMenuAction
    _selectedTab = State(initialValue: initialTab)
    self.embedsNavigation = embedsNavigation
  }

  private var trimmedKeyword: String { keyword.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var isQueryEmpty: Bool { trimmedKeyword.isEmpty }
  private var isDefaultMediaQuery: Bool {
    isQueryEmpty && (selectedTab == .files || selectedTab == .photosVideos)
  }
  private var queryIsCommitted: Bool {
    store.canSelectSearchResults(keyword: trimmedKeyword, tab: selectedTab)
  }

  private var sourceMessages: [NEChatMessageItem] {
    // The redesigned history page starts with the empty search state. Results
    // are committed only after a keyword is entered; the chat window itself
    // remains the source of the conversation timeline.
    isQueryEmpty && !isDefaultMediaQuery ? [] : store.searchResults
  }

  private var displayed: [NEChatMessageItem] {
    sourceMessages.filter(matchesSelectedTab).sorted {
      if $0.createTime != $1.createTime { return $0.createTime > $1.createTime }
      return $0.id > $1.id
    }
  }

  /// Media results are grouped by the localized `ym` header used by this module.
  private var mediaMonthSections: [MediaMonthSection] {
    guard selectedTab == .photosVideos else { return [] }
    var sections: [MediaMonthSection] = []
    var sectionIndex: [String: Int] = [:]
    var calendar = Calendar.current
    calendar.timeZone = .current
    let language = NELocalizationManager.shared.language
    for message in displayed {
      let date = Date(timeIntervalSince1970: message.createTime)
      let components = calendar.dateComponents([.year, .month], from: date)
      let year = components.year ?? 0
      let month = components.month ?? 0
      let id = "\(year)-\(month)"
      if let index = sectionIndex[id] {
        sections[index].items.append(message)
      } else {
        sectionIndex[id] = sections.count
        sections.append(MediaMonthSection(
          id: id,
          title: NEDateFormat.monthSeparator(date, language: language),
          items: [message]))
      }
    }
    return sections
  }

  var body: some View {
    Group {
      if embedsNavigation {
        NavigationView { pageContent }
      } else {
        pageContent
      }
    }
  }

  private var pageContent: some View {
      ZStack(alignment: .topLeading) {
        VStack(spacing: 0) {
        if embedsNavigation {
          EmptyView()
        } else {
          searchHeader
        }
        tabBar
        NESearchResultsContainer(isLoading: (isQueryEmpty && !isDefaultMediaQuery) ?
          (displayed.isEmpty && store.isLoading) : store.isSearching) {
          content
        }
        }
        .onPreferenceChange(NEHistoryMediaFrameKey.self) { frames in
          mediaFrames = frames
        }
        if let messageId = mediaMenuMessageId,
           let message = displayed.first(where: { $0.id == messageId }),
           let source = mediaFrames[messageId] {
          NEHistoryMediaMenuOverlay(source: source, message: message,
                                     onAction: { action in
                                       onMediaMenuAction?(message, action)
                                       mediaMenuMessageId = nil
                                     },
                                     onDismiss: { mediaMenuMessageId = nil })
        }
      }
      .coordinateSpace(name: "history.page")
      .background(skin.colors.canvas)
      .navigationTitle(NEL10n.text("chat_history"))
      .navigationBarTitleDisplayMode(.inline)
      .navigationBarHidden(!embedsNavigation)
      .tint(skin.colors.accent)
      .onAppear {
        store.searchMessages(keyword: keyword, tab: selectedTab)
      }
      .onChange(of: keyword) { value in store.searchMessages(keyword: value, tab: selectedTab) }
      .onChange(of: selectedTab) { tab in
        store.searchMessages(keyword: keyword, tab: tab)
      }
      .task(id: Set(displayed.map(\.senderId))) {
        await profiles.resolveUsers(Array(Set(displayed.map(\.senderId))))
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Group {
            if embedsNavigation {
              Button(NEL10n.text("common_cancel"), action: onCancel)
                .foregroundColor(skin.colors.accent)
                .accessibilityIdentifier("history.cancel")
            }
          }
        }
      }
  }

  private var searchHeader: some View {
    HStack(spacing: skin.spacing.s) {
      Button(action: onCancel) {
        NEIconView(skin.icons.back, size: 24, color: skin.colors.textPrimary)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
          .modifier(NEGlassCircleControl())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(NEL10n.text("common_back"))
      .accessibilityIdentifier("history.back")

              // Use the history-specific search label rather than the conversation-list label.
      NESearchBar(text: $keyword, placeholder: NEL10n.text("common_search"))
        .accessibilityIdentifier("history.search")
    }
    .padding(.horizontal, skin.spacing.m)
    .padding(.vertical, skin.spacing.s)
  }

  private var tabBar: some View {
    HStack(spacing: 0) {
      ForEach(NEChatSearchTab.allCases) { tab in
        Button {
          guard selectedTab != tab else { return }
          selectedTab = tab
        } label: {
          VStack(spacing: 8) {
            Text(NEL10n.text(tab.titleKey))
              .font(Font(ne: skin.fonts.body))
              // Selected text and underline use the primary ink; inactive tabs use secondary ink.
              .foregroundColor(selectedTab == tab ? skin.searchTabSelectedInk : skin.searchTabInactiveInk)
              .lineLimit(1)
              .minimumScaleFactor(0.75)
            Capsule()
              .fill(selectedTab == tab ? skin.searchTabSelectedInk : .clear)
              .frame(height: 2)
          }
          .frame(maxWidth: .infinity)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("history.tab.\(tab.rawValue)")
        .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
      }
    }
    .padding(.horizontal, skin.spacing.m)
    .padding(.top, skin.spacing.xs)
    .background(skin.colors.surface)
    .overlay(alignment: .bottom) { Rectangle().fill(skin.colors.separator).frame(height: 1) }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("history.tabs")
  }

  @ViewBuilder
  private var content: some View {
    if displayed.isEmpty, (isDefaultMediaQuery || !isQueryEmpty) && store.isSearching {
      Color.clear
    } else if displayed.isEmpty, (isDefaultMediaQuery || !isQueryEmpty) && store.searchFailed {
      NEEmptyStateView(assetIcon: "search", title: NEL10n.text("common_failed"),
        message: NEL10n.text("list_load_failed_message"), actionTitle: NEL10n.text("common_retry"),
        action: { store.searchMessages(keyword: keyword, tab: selectedTab) })
    } else if displayed.isEmpty, isQueryEmpty, selectedTab == .messages {
      VStack(spacing: skin.spacing.s) {
        Image("chat_search_empty", bundle: NEAssets.bundle)
          .resizable()
          .scaledToFit()
          .frame(width: 122, height: 91)
        Text(NEL10n.text("chat_search_empty"))
          .font(Font(ne: skin.fonts.body))
          .foregroundColor(skin.colors.textSecondary)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(skin.colors.canvas)
    } else if displayed.isEmpty {
      NEEmptyStateView(assetIcon: "search",
        title: NEL10n.text(isQueryEmpty && !isDefaultMediaQuery ? "chat_history_empty" : "no_results"),
        message: isQueryEmpty && !isDefaultMediaQuery ? "" : NEL10n.text("try_different_keyword"))
    } else {
      if selectedTab == .photosVideos {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(mediaMonthSections) { section in
              VStack(spacing: 0) {
                HStack {
                  Text(section.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(skin.colors.textPrimary)
                  Spacer(minLength: 0)
                }
                .frame(height: 40)
                .padding(.horizontal, skin.spacing.l)
                .background(skin.colors.surface)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 4), spacing: 2) {
                  ForEach(section.items) { message in mediaGridItem(message) }
                }
                .padding(.horizontal, skin.spacing.m)
              }
            }
            paginationRow
          }
        }
        .background(skin.colors.canvas)
      } else {
        List {
          ForEach(displayed) { message in resultRow(message) }
          paginationRow
        }
        .listStyle(.plain)
      }
    }
  }

  @ViewBuilder
  private var paginationRow: some View {
    if (isDefaultMediaQuery || !isQueryEmpty) && store.searchFailed {
      Button(NEL10n.text("common_retry")) {
        store.searchMessages(keyword: keyword, loadMore: store.searchRetryLoadsMore, tab: selectedTab)
      }
      .foregroundColor(skin.colors.accent)
    } else if (isDefaultMediaQuery || !isQueryEmpty) && store.searchHasMore && queryIsCommitted {
      Button(NEL10n.text("common_load_more")) {
        store.searchMessages(keyword: keyword, loadMore: true, tab: selectedTab)
      }
      .foregroundColor(skin.colors.accent)
      .accessibilityIdentifier("history.loadMore")
    }
  }

  private func mediaGridItem(_ message: NEChatMessageItem) -> some View {
    Button {
      guard queryIsCommitted else { return }
      guard !consumeSuppressedTap(for: message) else { return }
      if message.kind == .image || message.kind == .video {
        if let onOpenMedia { onOpenMedia(message) } else { onSelect(message) }
      } else {
        onSelect(message)
      }
    } label: {
      ZStack {
        if let url = message.thumbURL ?? message.imageURL {
          NEPreviewImage(url: url, tint: skin.colors.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          VStack(spacing: 6) {
            Image(systemName: message.kind == .video ? "video" : "photo")
              .font(.system(size: 24, weight: .medium))
            Text(NEChatStore.summary(message))
              .font(.system(size: 11))
              .lineLimit(1)
          }
          .foregroundColor(skin.colors.textSecondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(skin.colors.surfaceAlt)
        }
        if message.kind == .video {
          Image(systemName: "play.circle.fill")
            .font(.system(size: 28))
            .foregroundColor(.white)
            .shadow(radius: 2)
        }
      }
      .frame(maxWidth: .infinity)
      .aspectRatio(Self.mediaTileAspectRatio, contentMode: .fit)
      .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
      .clipped()
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!queryIsCommitted)
    .background {
      GeometryReader { geometry in
        Color.clear.preference(key: NEHistoryMediaFrameKey.self,
                               value: [message.id: geometry.frame(in: .named("history.page"))])
      }
    }
    .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
      guard queryIsCommitted else { return }
      suppressTap(for: message)
      mediaMenuMessageId = message.id
    })
    .accessibilityIdentifier("history.result.\(message.id)")
  }

  private func resultRow(_ message: NEChatMessageItem) -> some View {
    HStack(alignment: .top, spacing: skin.spacing.s) {
      Button {
        guard queryIsCommitted else { return }
        guard !consumeSuppressedTap(for: message) else { return }
        if message.kind == .file {
          if let onOpenFile { onOpenFile(message) } else { onSelect(message) }
        } else if message.kind == .image || message.kind == .video {
          if let onOpenMedia { onOpenMedia(message) } else { onSelect(message) }
        } else {
          onSelect(message)
        }
      } label: {
        resultContent(message)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(!queryIsCommitted)
      .highPriorityGesture(
        message.kind == .file
          ? LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            suppressTap(for: message)
            onLongPress?(message)
          }
          : nil
      )
      .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
        guard message.kind == .image || message.kind == .video, queryIsCommitted else { return }
        suppressTap(for: message)
        mediaMenuMessageId = message.id
      })
      .background {
        GeometryReader { geometry in
          Color.clear.preference(key: NEHistoryMediaFrameKey.self,
                                 value: [message.id: geometry.frame(in: .named("history.page"))])
        }
      }

      if message.kind == .file, let onMore {
        Button { onMore(message) } label: {
          Image(systemName: "ellipsis")
            .font(.system(size: 16, weight: .medium))
            .foregroundColor(skin.colors.textSecondary)
            .frame(width: 28, height: 32)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NEL10n.text("chat_more_actions"))
        .accessibilityIdentifier("history.more.\(message.id)")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
    .listRowBackground(skin.colors.surface)
    .accessibilityIdentifier("history.result.\(message.id)")
  }

  private func textResultContent(_ message: NEChatMessageItem) -> some View {
    let senderName = profiles.displayName(accountId: message.senderId)
    let query = isQueryEmpty ? "" : store.searchResultsKeyword
    return HStack(alignment: .top, spacing: skin.spacing.s) {
      NEAvatarView(url: profiles.avatarURL(accountId: message.senderId), name: senderName,
                   accountId: message.senderId, size: 40)
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          Text(senderName)
            .font(.system(size: 13))
            .foregroundColor(skin.colors.textSecondary)
            .lineLimit(1)
          Spacer(minLength: 0)
          Text(NEDateFormat.sessionTime(Date(timeIntervalSince1970: message.createTime),
            language: NELocalizationManager.shared.language))
            .font(.system(size: 12))
            .foregroundColor(skin.colors.textSecondary)
        }
        NEKeywordWindowText(NEChatStore.summary(message), query: query,
          font: skin.fonts.body, foreground: skin.colors.textPrimary,
          highlight: skin.colors.accent, lineLimit: 1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder
  private func resultContent(_ message: NEChatMessageItem) -> some View {
    if message.kind == .text {
      textResultContent(message)
    } else if message.kind == .file {
      let sender = profiles.displayName(accountId: message.senderId)
      let time = NEDateFormat.sessionTime(Date(timeIntervalSince1970: message.createTime),
        language: NELocalizationManager.shared.language)
      ChatMessagePreview(message: message, highlightQuery: isQueryEmpty ? "" : store.searchResultsKeyword,
                         summaryLineLimit: 1,
                         fileMetadataSuffix: [sender, time].filter { !$0.isEmpty }.joined(separator: " · "),
                         fileDetailStyle: .historySearch)
    } else {
      VStack(alignment: .leading, spacing: skin.spacing.xs) {
        ChatMessagePreview(message: message, highlightQuery: isQueryEmpty ? "" : store.searchResultsKeyword,
                           summaryLineLimit: message.kind == .file ? 1 : 3)
        Text(NEDateFormat.sessionTime(Date(timeIntervalSince1970: message.createTime),
          language: NELocalizationManager.shared.language))
          .font(Font(ne: skin.fonts.tiny))
          .foregroundColor(skin.colors.textSecondary)
      }
    }
  }

  private func matchesSelectedTab(_ message: NEChatMessageItem) -> Bool {
    switch selectedTab {
    case .messages:
      return message.kind == .text || message.kind == .audio || message.kind == .call || message.kind == .custom
    case .documents, .files:
      return message.kind == .file
    case .photosVideos:
      return message.kind == .image || message.kind == .video
    case .links:
      return containsLink(message.text)
    }
  }

  private func containsLink(_ text: String) -> Bool {
    NEConversationStatsService.containsLink(text)
  }

  private func suppressTap(for message: NEChatMessageItem) {
    suppressedTapMessageId = message.id
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      if suppressedTapMessageId == message.id { suppressedTapMessageId = nil }
    }
  }

  private func consumeSuppressedTap(for message: NEChatMessageItem) -> Bool {
    guard suppressedTapMessageId == message.id else { return false }
    suppressedTapMessageId = nil
    return true
  }

}

private struct NEHistoryMediaMenuOverlay: View {
  let source: CGRect
  let message: NEChatMessageItem
  let onAction: (NEHistoryMediaMenuAction) -> Void
  let onDismiss: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    GeometryReader { geometry in
      let width: CGFloat = 188
      let height: CGFloat = 3 * 44 + 16
      let x = min(max(source.midX - width / 2, 12), max(12, geometry.size.width - width - 12))
      let below = source.maxY + 8
      let y = below + height <= geometry.size.height - 12 ? below : max(12, source.minY - height - 8)
      ZStack(alignment: .topLeading) {
        Color.clear
          .contentShape(Rectangle())
          .onTapGesture { onDismiss() }
        VStack(spacing: 0) {
          historyButton("chat_find_in_chat", .findInChat)
          historyButton("action_forward", .forward)
          historyButton("action_collect", .collect)
        }
        .padding(.vertical, 8)
        .frame(width: width, height: height)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
        .position(x: x + width / 2, y: y + height / 2)
      }
    }
    .zIndex(100)
    .accessibilityIdentifier("history.mediaMenu.\(message.id)")
  }

  private func historyButton(_ titleKey: String, _ action: NEHistoryMediaMenuAction) -> some View {
    Button(NEL10n.text(titleKey)) { onAction(action) }
      .font(Font(ne: skin.fonts.body))
      .foregroundColor(skin.colors.textPrimary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 16)
      .frame(height: 44)
      .buttonStyle(.plain)
  }
}
