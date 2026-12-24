import Combine
import SwiftUI
import NIMSDK

public enum NESharedContentKind: String, Identifiable, CaseIterable {
  case media
  case files
  case links

  public var id: String { rawValue }

  public var titleKey: String {
    switch self {
    case .media: return "friend_media"
    case .files: return "friend_files"
    case .links: return "friend_links"
    }
  }
}

/// Shared Content for friend and team profiles; query the local message store by type instead of using an empty placeholder.
@MainActor
public final class NESharedContentStore: ObservableObject {
  @Published public private(set) var items: [NEChatMessageItem] = []
  @Published public private(set) var isLoading = false
  @Published public private(set) var hasMore = false
  private var nextToken = ""
  private var generation = UUID()
  public let previewStore: NEChatStore

  public init(conversationId: String = "") {
    previewStore = NEChatStore(conversationId: conversationId,
      conversationType: conversationId.split(separator: "|").dropFirst().first == "2" ? .team : .p2p)
  }

  public func load(conversationId: String, kind: NESharedContentKind) {
    generation = UUID()
    items = []
    nextToken = ""
    hasMore = false
    loadPage(conversationId: conversationId, kind: kind, token: "")
  }

  public func loadMore(conversationId: String, kind: NESharedContentKind) {
    guard hasMore, !isLoading else { return }
    loadPage(conversationId: conversationId, kind: kind, token: nextToken)
  }

  private func loadPage(conversationId: String, kind: NESharedContentKind, token: String) {
    isLoading = true
    let requestGeneration = generation
    let account = NEAccountContext.accountId
    let params = V2NIMMessageSearchExParams()
    params.conversationId = conversationId
    switch kind {
    case .media:
      params.messageTypes = [NSNumber(value: 1), NSNumber(value: 3)]
    case .files:
      params.messageTypes = [NSNumber(value: 6)]
    case .links:
      params.messageTypes = [NSNumber(value: 0)]
    }
    params.limit = 100
    params.pageToken = token
    params.direction = V2NIMSearchDirection(rawValue: 0)!
    NIMSDK.shared().v2MessageService.searchLocalMessages(params) { [weak self] result in
      let raw = result.items.flatMap { $0.messages ?? [] }
      let mapped = raw.map { NEChatStore.map($0) }
      let filtered: [NEChatMessageItem]
      if kind == .links {
        filtered = mapped.filter { item in
          NEConversationStatsService.containsLink(item.text)
        }
      } else {
        filtered = mapped
      }
      Task { @MainActor in
        guard let self, self.generation == requestGeneration, account == NEAccountContext.accountId else { return }
        self.previewStore.cachePreviewMessages(raw)
        self.items = NEChatStore.uniqueMessages(self.items + filtered)
        let next = result.nextPageToken ?? ""
        self.hasMore = result.hasMore && !next.isEmpty && next != token
        self.nextToken = next
        self.isLoading = false
        // A page of ordinary text can contain no links; keep searching until the first result.
        if self.items.isEmpty, self.hasMore {
          self.loadMore(conversationId: conversationId, kind: kind)
        }
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        guard let self, self.generation == requestGeneration, account == NEAccountContext.accountId else { return }
        self.isLoading = false
        NEToast.show(NEL10n.text("common_failed"))
      }
    }
  }
}

public struct NESharedContentListView: View {
  private let conversationId: String
  private let kind: NESharedContentKind
  private let title: String

  @StateObject private var store: NESharedContentStore
  @ObservedObject private var mediaStore: NEChatStore
  @Environment(\.neSkin) private var skin
  @Environment(\.openURL) private var openURL
  @State private var imagePreview: SharedImagePreview?
  @State private var videoPreview: SharedURLPreview?
  @State private var filePreview: SharedFilePreview?
  @State private var pendingFile: SharedPendingFilePreview?
  @State private var isPageVisible = false

  public init(conversationId: String, kind: NESharedContentKind, title: String) {
    self.conversationId = conversationId
    self.kind = kind
    self.title = title
    let store = NESharedContentStore(conversationId: conversationId)
    _store = StateObject(wrappedValue: store)
    _mediaStore = ObservedObject(wrappedValue: store.previewStore)
  }

  public var body: some View {
    Group {
      if store.isLoading {
        NELoadingView(style: .skeleton(rows: 5))
      } else if store.items.isEmpty {
        NEEmptyStateView(
          icon: "tray",
          title: NEL10n.text("friend_shared_empty"),
          message: NEL10n.text("friend_shared_empty_hint")
        )
      } else if kind == .media {
        mediaContent
      } else {
        List {
          ForEach(displayedItems) { item in
            contentRow(item)
          }
          if store.hasMore {
            Button(NEL10n.text("common_load_more")) {
              store.loadMore(conversationId: conversationId, kind: kind)
            }
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.accent)
            .frame(maxWidth: .infinity)
            .onAppear {
              store.loadMore(conversationId: conversationId, kind: kind)
            }
          }
        }
        .listStyle(.plain)
      }
    }
    .background(skin.colors.canvas)
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      isPageVisible = true
      store.load(conversationId: conversationId, kind: kind)
    }
    .onDisappear {
      isPageVisible = false
      pendingFile = nil
    }
    .onReceive(mediaStore.$downloadedURLs) { urls in
      guard let pendingFile, urls[pendingFile.message.id] != nil else { return }
      // Published emits before its property's stored value changes.
      Task { @MainActor in resolvePendingFilePreview() }
    }
    .onReceive(mediaStore.$downloadProgress) { progress in
      guard let pendingFile, progress[pendingFile.message.id] == nil else { return }
      // A successful download clears progress before it publishes the URL.
      Task { @MainActor in resolvePendingFilePreview() }
    }
    .fullScreenCover(item: $imagePreview) { preview in
      NEImagePagerView(urls: preview.urls, start: preview.start) { imagePreview = nil }
    }
    .fullScreenCover(item: $videoPreview) { preview in
      NEVideoPreviewView(url: preview.url) { videoPreview = nil }
    }
    .fullScreenCover(item: $filePreview) { preview in
      NEFilePreviewView(url: preview.url, fileName: preview.fileName) { filePreview = nil }
    }
  }

  private var displayedItems: [NEChatMessageItem] {
    store.items.sorted {
      if $0.createTime != $1.createTime { return $0.createTime > $1.createTime }
      return $0.id > $1.id
    }
  }

  private var mediaSections: [SharedMediaMonthSection] {
    var sections: [SharedMediaMonthSection] = []
    var indices: [String: Int] = [:]
    var calendar = Calendar.current
    calendar.timeZone = .current
    let language = NELocalizationManager.shared.language
    for item in displayedItems where item.kind == .image || item.kind == .video {
      let date = Date(timeIntervalSince1970: item.createTime)
      let components = calendar.dateComponents([.year, .month], from: date)
      let id = "\(components.year ?? 0)-\(components.month ?? 0)"
      if let index = indices[id] {
        sections[index].items.append(item)
      } else {
        indices[id] = sections.count
        sections.append(SharedMediaMonthSection(
          id: id,
          title: NEDateFormat.monthSeparator(date, language: language),
          items: [item]))
      }
    }
    return sections
  }

  private var mediaContent: some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        ForEach(mediaSections) { section in
          VStack(spacing: 0) {
            HStack {
              Text(section.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(skin.colors.textPrimary)
              Spacer(minLength: 0)
            }
            .frame(height: 40)
            .padding(.horizontal, 16)
            .background(skin.colors.surface)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 4), spacing: 2) {
              ForEach(section.items) { item in
                sharedMediaGridItem(item)
              }
            }
            .padding(.horizontal, 12)
          }
        }
        if store.hasMore {
          Button(NEL10n.text("common_load_more")) {
            store.loadMore(conversationId: conversationId, kind: kind)
          }
          .font(Font(ne: skin.fonts.caption))
          .foregroundColor(skin.colors.accent)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 12)
          .onAppear {
            store.loadMore(conversationId: conversationId, kind: kind)
          }
        }
      }
    }
    .background(skin.colors.canvas)
  }

  private func sharedMediaGridItem(_ item: NEChatMessageItem) -> some View {
    Button { open(item) } label: {
      ZStack {
        if let url = item.kind == .image ? item.imageDisplayURL : (item.thumbURL ?? item.imageURL) {
          NERemoteImage(url: url) {
            Rectangle().fill(skin.colors.surfaceAlt)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          Rectangle().fill(skin.colors.surfaceAlt)
            .overlay {
              NEIconView(item.kind == .video ? NESkinToken.NEIcon(system: "video") : NESkinToken.NEIcon(system: "photo"),
                         size: 24, color: skin.colors.textSecondary)
            }
        }
        if item.kind == .video {
          Image(systemName: "play.circle.fill")
            .font(.system(size: 28))
            .foregroundColor(.white)
            .shadow(radius: 2)
        }
      }
      .frame(maxWidth: .infinity)
      .aspectRatio(92.0 / 88.0, contentMode: .fit)
      .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("sharedContent.item.\(item.id)")
  }

  @ViewBuilder
  private func contentRow(_ item: NEChatMessageItem) -> some View {
    let urls = kind == .links ? NESharedContentLinks.urls(in: item.text) : []
    if urls.count > 1 {
      styledRow(NESharedContentLinkMenu(urls: urls, onOpen: { url in
        pendingFile = nil
        openURL(url)
      }) { rowLabel(item) }, item: item)
    } else {
      styledRow(Button { open(item) } label: { rowLabel(item) }, item: item)
    }
  }

  private func styledRow<Content: View>(_ content: Content, item: NEChatMessageItem) -> some View {
    content
      .buttonStyle(.plain)
      .accessibilityIdentifier("sharedContent.item.\(item.id)")
      .listRowBackground(skin.colors.surface)
  }

  private func rowLabel(_ item: NEChatMessageItem) -> some View {
    HStack(spacing: 12) {
      thumbnail(item)
      VStack(alignment: .leading, spacing: 3) {
        if item.kind == .file {
          NEFileMessageDetails(name: displayText(item), byteCount: item.fileSize)
        } else {
          Text(displayText(item))
            .font(Font(ne: skin.fonts.body))
            .foregroundColor(skin.colors.textPrimary)
            .lineLimit(2)
        }
        Text(NEDateFormat.messageTime(
          Date(timeIntervalSince1970: item.createTime),
          language: NELocalizationManager.shared.language
        ))
        .font(Font(ne: skin.fonts.tiny))
        .foregroundColor(skin.colors.textSecondary)
      }
      Spacer(minLength: 0)
      if pendingFile?.message.id == item.id, mediaStore.downloadProgress[item.id] != nil {
        ProgressView()
      }
    }
    .contentShape(Rectangle())
  }

  private func open(_ item: NEChatMessageItem) {
    pendingFile = nil
    switch item.kind {
    case .image:
      let urls = store.items.filter { $0.kind == .image }.compactMap { mediaStore.mediaURL(for: $0) ?? $0.imageURL }
      guard let url = mediaStore.mediaURL(for: item) ?? item.imageURL, let index = urls.firstIndex(of: url) else {
        NEToast.show(NEL10n.text("common_failed")); return
      }
      imagePreview = SharedImagePreview(urls: urls, start: index)
    case .video:
      guard let url = mediaStore.mediaURL(for: item) else {
        NEToast.show(NEL10n.text("common_failed")); return
      }
      videoPreview = SharedURLPreview(url: url)
    case .file:
      if let url = mediaStore.availableDownloadedURL(for: item) {
        filePreview = SharedFilePreview(url: url, fileName: item.fileName)
      } else {
        pendingFile = SharedPendingFilePreview(message: item, accountId: NEAccountContext.accountId)
        mediaStore.download(item)
        resolvePendingFilePreview()
      }
    default:
      let urls = NESharedContentLinks.urls(in: item.text)
      if urls.count == 1, let url = urls.first { openURL(url) }
      else { NEToast.show(NEL10n.text("common_failed")) }
    }
  }

  @MainActor
  private func resolvePendingFilePreview() {
    guard let pending = pendingFile else { return }
    guard isPageVisible, pending.accountId == NEAccountContext.accountId else {
      pendingFile = nil
      return
    }
    if let url = mediaStore.availableDownloadedURL(for: pending.message) {
      pendingFile = nil
      filePreview = SharedFilePreview(url: url, fileName: pending.message.fileName)
    } else if mediaStore.downloadProgress[pending.message.id] == nil {
      pendingFile = nil
    }
  }

  @ViewBuilder
  private func thumbnail(_ item: NEChatMessageItem) -> some View {
    if item.kind == .file {
      NEFileIcon(fileName: item.fileName, fileExtension: item.mediaFileExtension, size: 40)
        .frame(width: 56, height: 56)
    } else if let url = item.kind == .image ? item.imageDisplayURL : (item.thumbURL ?? item.imageURL) {
      NERemoteImage(url: url) {
        Rectangle().fill(skin.colors.surfaceAlt)
      }
      .frame(width: 56, height: 56)
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    } else {
      ZStack {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(skin.colors.surfaceAlt)
        NEIconView(kind == .files ? NESkinToken.NEIcon(system: "doc") : NESkinToken.NEIcon(system: "link"), size: 22, color: skin.colors.textSecondary)
      }
      .frame(width: 56, height: 56)
    }
  }

  private func displayText(_ item: NEChatMessageItem) -> String {
    switch item.kind {
    case .image: return NEL10n.text("msg_image")
    case .video: return NEL10n.text("msg_video")
    case .file: return item.fileName.isEmpty ? NEL10n.text("msg_file") : item.fileName
    default: return item.text.isEmpty ? NEL10n.text("msg_custom") : item.text
    }
  }
}

/// One file identity/size presentation for history, Mark, collections and shared files.
/// Search matches retain their existing keyword-first window; other names keep both ends.
@MainActor
public struct NEFileMessageDetails: View {
  public enum Style {
    case standard, savedList, historySearch
  }

  private let name: String
  private let byteCount: Int64
  private let highlightQuery: String
  private let style: Style
  private let metadataSuffix: String?
  @Environment(\.neSkin) private var skin

  public init(name: String, byteCount: Int64, highlightQuery: String = "", style: Style = .standard,
              metadataSuffix: String? = nil) {
    self.name = name
    self.byteCount = byteCount
    self.highlightQuery = highlightQuery
    self.style = style
    self.metadataSuffix = metadataSuffix
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: style == .historySearch ? 2 : (style == .savedList ? 5 : 4)) {
      if NEKeywordHighlighter.contains(name, query: highlightQuery) {
        NEKeywordWindowText(name, query: highlightQuery, font: nameFont,
          foreground: skin.colors.textPrimary, highlight: skin.colors.accent, lineLimit: 1)
          .frame(height: nameHeight, alignment: .leading)
      } else {
        Text(name)
          .font(Font(ne: nameFont))
          .foregroundColor(skin.colors.textPrimary)
          .lineLimit(1)
          .truncationMode(.middle)
          .frame(height: nameHeight, alignment: .leading)
      }
      Text(verbatim: metadata)
        .font(Font(ne: metadataFont))
        .foregroundColor(skin.colors.textSecondary)
        .lineLimit(1)
        .frame(height: style == .historySearch ? 16 : (style == .savedList ? 10 : nil), alignment: .leading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var nameFont: UIFont {
    switch style {
    case .standard: return skin.fonts.body
    case .savedList: return skin.fonts.body.withSize(14)
    case .historySearch: return skin.fonts.body.withSize(15)
    }
  }

  private var nameHeight: CGFloat? {
    style == .historySearch ? 23 : (style == .savedList ? 18 : nil)
  }

  private var metadataFont: UIFont {
    switch style {
    case .standard: return skin.fonts.caption
    case .savedList: return skin.fonts.caption.withSize(10)
    case .historySearch: return skin.fonts.caption.withSize(13)
    }
  }

  private var metadata: String {
    let size = NEDateFormat.chatFileSize(byteCount)
    guard let suffix = metadataSuffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty else { return size }
    return size + " · " + suffix
  }
}

private struct SharedMediaMonthSection: Identifiable {
  let id: String
  let title: String
  var items: [NEChatMessageItem]
}

private struct SharedURLPreview: Identifiable {
  let id = UUID()
  let url: URL
}

private struct SharedImagePreview: Identifiable {
  let id = UUID()
  let urls: [URL]
  let start: Int
}

/// Link rows may contain several URLs and arbitrary Unicode before them.
enum NESharedContentLinks {
  static func urls(in text: String) -> [URL] {
    let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    let matches = detector?.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) ?? []
    var seen = Set<URL>()
    return matches.compactMap(\.url).filter { seen.insert($0).inserted }
  }
}


private struct SharedFilePreview: Identifiable {
  let id = UUID()
  let url: URL
  let fileName: String
}

private struct SharedPendingFilePreview {
  let message: NEChatMessageItem
  let accountId: String?
}


/// Native Menu owns its label's geometry. The page and its shared presenter use this
/// component, so neither needs a page-wide presenter or a second choice state.
struct NESharedContentLinkMenu<Label: View>: View {
  let urls: [URL]
  let onOpen: (URL) -> Void
  private let label: Label

  init(urls: [URL], onOpen: @escaping (URL) -> Void, @ViewBuilder label: () -> Label) {
    self.urls = urls
    self.onOpen = onOpen
    self.label = label()
  }

  var body: some View {
    Menu {
      ForEach(urls, id: \.absoluteString) { url in
        Button(url.absoluteString) { onOpen(url) }
          .accessibilityIdentifier("sharedContent.link.option.\(url.absoluteString)")
      }
    } label: { label }
  }
}

#if OVERSEAS_UI_TESTING
public enum NESharedContentPopupTestFactory {
  @MainActor
  public static func menu(urls: [URL], onOpen: @escaping (URL) -> Void) -> some View {
    NESharedContentLinkMenu(urls: urls, onOpen: onOpen) {
      HStack {
        Text(NEL10n.text("friend_links"))
        Spacer()
        Image(systemName: "link")
      }
      .frame(minHeight: 56)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("popup.fixture.shared.links")
  }
}
#endif
