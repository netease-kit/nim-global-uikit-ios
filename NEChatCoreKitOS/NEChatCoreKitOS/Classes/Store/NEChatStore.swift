import AVFoundation
import Combine
import CryptoKit
import Foundation
import UIKit
import UniformTypeIdentifiers
import NIMSDK

/// Internal injection point; production and tests use the same query commit path.
typealias NEQuickCommentFetcher = ([V2NIMMessage],
                                   @escaping ([String: [V2NIMMessageQuickComment]]?, V2NIMError?) -> Void) -> Void

public enum NEChatMessageKind: String {
  case text, image, audio, video, file, notification, tip, call, custom, mergedForward, other
}

public enum NEChatSearchTab: String, CaseIterable, Identifiable, Hashable {
  case messages, documents, files, photosVideos, links
  /// Documents and links remain source-compatible for older callers. The
  /// current history page exposes only Messages, Files and Photos/Videos.
  public static var allCases: [NEChatSearchTab] { [.messages, .files, .photosVideos] }
  public var id: String { rawValue }
  public var titleKey: String {
    switch self {
    case .messages: return "chat_search_messages"
    case .documents: return "chat_search_documents"
    case .files: return "chat_search_files"
    case .photosVideos: return "chat_search_photos_videos"
    case .links: return "chat_search_links"
    }
  }
}

/// The visible search page and its highlight belong to one committed result.
/// An in-flight replacement never relabels older messages as its own results.
private struct NEChatSearchSnapshot {
  let items: [NEChatMessageItem]
  let keyword: String
  let accountId: String?
}

/// Uses the store's existing request generation, query and page cursor. SDK
/// callbacks and deterministic tests pass through the same commit boundary.
struct NEChatMessageSearchRequest {
  let id: UUID
  let keyword: String
  let accountId: String?
  let loadMore: Bool
  let pageToken: String
  let tab: NEChatSearchTab
}

private struct NEChatSearchCacheKey: Hashable {
  let tab: NEChatSearchTab
  let keyword: String
}

private struct NEChatSearchCacheEntry {
  let items: [NEChatMessageItem]
  let nextToken: String
  let hasMore: Bool
}

/// Recognizes creation tips persisted by older clients so they can be hidden
/// without matching localized prose or removing other system messages.
enum NEGroupCreationNotice {
  static let localExtension = #"{"overseas_ui_notice":"group_created_v1"}"#
  static func matches(_ value: String?) -> Bool {
    guard let data = value?.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
    return object["overseas_ui_notice"] as? String == "group_created_v1"
  }
}

/// Notification text and UTF-16 nickname ranges are built together, before
/// identity is lost to localized prose. Colors remain a UI/skin concern.
struct NEChatNoticeText {
  let text: String
  let nicknameRanges: [NSRange]

  init(text: String, nicknameRanges: [NSRange] = []) {
    self.text = text
    self.nicknameRanges = nicknameRanges
  }

  static func nickname(_ name: String) -> Self {
    Self(text: name, nicknameRanges: name.isEmpty ? [] : [NSRange(location: 0, length: (name as NSString).length)])
  }

  static func joined(_ values: [Self], separator: String) -> Self {
    var text = ""
    var ranges: [NSRange] = []
    for (index, value) in values.enumerated() {
      if index > 0 { text += separator }
      let offset = (text as NSString).length
      text += value.text
      ranges += value.nicknameRanges.map { NSRange(location: offset + $0.location, length: $0.length) }
    }
    return Self(text: text, nicknameRanges: ranges)
  }

  @MainActor
  static func localized(_ key: String, arguments: [Self] = []) -> Self {
    formatted(NEL10n.text(key), arguments: arguments, locale: NELocalizationManager.shared.language.locale)
  }

  static func formatted(_ template: String, arguments: [Self], locale: Locale? = nil) -> Self {
    guard !arguments.isEmpty else { return Self(text: template) }
    let original = String(format: template, locale: locale, arguments: arguments.map { $0.text as CVarArg })
    // Real arguments must participate in the same Foundation formatting call:
    // replacing them with markers alone loses automatic bidi isolation. Tag
    // their boundaries, then expand each owned pair once without searching prose.
    var prefix: String
    repeat { prefix = "\u{E000}notice-\(UUID().uuidString)-" }
    while template.contains(prefix) || arguments.contains(where: { $0.text.contains(prefix) })
    let starts = arguments.indices.map { prefix + String($0) + "-start\u{E001}" }
    let ends = arguments.indices.map { prefix + String($0) + "-end\u{E001}" }
    let tagged = arguments.indices.map { starts[$0] + arguments[$0].text + ends[$0] }
    let formatted = String(format: template, locale: locale, arguments: tagged.map { $0 as CVarArg }) as NSString
    var matches: [(range: NSRange, argument: Int)] = []
    for (index, marker) in starts.enumerated() {
      var start = 0
      while start < formatted.length {
        let range = formatted.range(of: marker, options: .literal,
                                    range: NSRange(location: start, length: formatted.length - start))
        guard range.location != NSNotFound else { break }
        let contentStart = range.location + range.length
        let end = formatted.range(of: ends[index], options: .literal,
                                  range: NSRange(location: contentStart, length: formatted.length - contentStart))
        guard end.location != NSNotFound,
              formatted.substring(with: NSRange(location: contentStart, length: end.location - contentStart))
              .utf16.elementsEqual(arguments[index].text.utf16) else { return Self(text: original) }
        let pairEnd = end.location + end.length
        matches.append((NSRange(location: range.location, length: pairEnd - range.location), index))
        start = pairEnd
      }
    }
    var result = ""
    var ranges: [NSRange] = []
    var cursor = 0
    for match in matches.sorted(by: { $0.range.location < $1.range.location }) {
      guard match.range.location >= cursor else { return Self(text: original) }
      result += formatted.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
      let value = arguments[match.argument]
      let offset = (result as NSString).length
      result += value.text
      ranges += value.nicknameRanges.map { NSRange(location: offset + $0.location, length: $0.length) }
      cursor = match.range.location + match.range.length
    }
    result += formatted.substring(from: cursor)
    // Future precision/width formats may truncate tags or change padding. Keep
    // the exact original copy rather than applying uncertain ranges in that case.
    guard result.utf16.elementsEqual(original.utf16) else { return Self(text: original) }
    return Self(text: result, nicknameRanges: ranges)
  }
}

/// A display projection of the SDK send state and its successful-send error code.
public enum NEChatMessageSendState: Hashable {
  case sent, sending, failed, rejected
}

public struct NEChatMessageItem: Identifiable, Hashable {
  public let id: String
  public let text: String
  public let isSelf: Bool
  public let senderId: String
  public let createTime: TimeInterval
  public let isFailed: Bool
  public let isSending: Bool
  public let sendErrorCode: Int
  public var sendState: NEChatMessageSendState {
    if isSending { return .sending }
    if isFailed { return .failed }
    // V2NIM_ERROR_CODE_SUCCESS is 200. Keep zero for local display items
    // whose SDK result has not been populated; neither is a server rejection.
    return sendErrorCode == 0 || sendErrorCode == 200 ? .sent : .rejected
  }
  public let kind: NEChatMessageKind
  public let imageURL: URL?
  public let thumbURL: URL?
  public let mediaSize: CGSize
  public let fileName: String
  public let mediaFileExtension: String
  public let fileSize: Int64
  /// Display duration in seconds; SDK attachments use milliseconds.
  public let duration: Int
  public let replySenderId: String
  public let replyMessageId: String
  public let replyText: String
  public let replyThumbnailURL: URL?
  /// Resolved type of the quoted message, independent of its localized summary.
  public let replyKind: NEChatMessageKind?
  public let mergeURL: URL?
  public let mergeMD5: String?
  public let mergedTitle: String
  public let mergedSummaries: [String]
  public let callIsVideo: Bool
  public let callStatusRaw: Int
  public let mentions: [NEMentionToken]
  public let readReceiptEnabled: Bool?
  public let reeditDocument: NEMentionDocument?
  public let reeditExpiresAt: TimeInterval?
  public let reeditOriginalMessage: String?
  public let isGroupCreationNotice: Bool
  /// Marks the first visible message after a hidden creation notice so sender
  /// grouping cannot bridge across the removed system row.
  public var startsNewSenderGroup: Bool
  /// UTF-16 nickname ranges in text, projected from structured notification arguments.
  public let noticeNicknameRanges: [NSRange]

  public init(
    id: String,
    text: String,
    isSelf: Bool,
    senderId: String,
    createTime: TimeInterval,
    isFailed: Bool,
    isSending: Bool,
    kind: NEChatMessageKind = .text,
    imageURL: URL? = nil,
    thumbURL: URL? = nil,
    mediaSize: CGSize = .zero,
    fileName: String = "",
    mediaFileExtension: String = "",
    fileSize: Int64 = 0,
    duration: Int = 0,
    replySenderId: String = "",
    replyMessageId: String = "",
    replyText: String = "",
    replyThumbnailURL: URL? = nil,
    replyKind: NEChatMessageKind? = nil,
    mergeURL: URL? = nil,
    mergeMD5: String? = nil,
    mergedTitle: String = "",
    mergedSummaries: [String] = [],
    callIsVideo: Bool = false,
    callStatusRaw: Int = 0,
    mentions: [NEMentionToken] = [],
    readReceiptEnabled: Bool? = nil,
    reeditDocument: NEMentionDocument? = nil,
    reeditExpiresAt: TimeInterval? = nil,
    reeditOriginalMessage: String? = nil,
    isGroupCreationNotice: Bool = false,
    startsNewSenderGroup: Bool = false,
    noticeNicknameRanges: [NSRange] = [],
    sendErrorCode: Int = 0
  ) {
    self.id = id
    self.text = text
    self.isSelf = isSelf
    self.senderId = senderId
    self.createTime = createTime
    self.isFailed = isFailed
    self.isSending = isSending
    self.sendErrorCode = sendErrorCode
    self.kind = kind
    self.imageURL = imageURL
    self.thumbURL = thumbURL
    self.mediaSize = mediaSize
    self.fileName = fileName
    self.mediaFileExtension = mediaFileExtension
    self.fileSize = fileSize
    self.duration = duration
    self.replySenderId = replySenderId
    self.replyMessageId = replyMessageId
    self.replyText = replyText
    self.replyThumbnailURL = replyThumbnailURL
    self.replyKind = replyKind
    self.mergeURL = mergeURL
    self.mergeMD5 = mergeMD5
    self.mergedTitle = mergedTitle
    self.mergedSummaries = mergedSummaries
    self.callIsVideo = callIsVideo
    self.callStatusRaw = callStatusRaw
    self.mentions = mentions
    self.readReceiptEnabled = readReceiptEnabled
    self.reeditDocument = reeditDocument
    self.reeditExpiresAt = reeditExpiresAt
    self.reeditOriginalMessage = reeditOriginalMessage
    self.isGroupCreationNotice = isGroupCreationNotice
    self.startsNewSenderGroup = startsNewSenderGroup
    self.noticeNicknameRanges = noticeNicknameRanges
  }
  func withSenderGroupBoundary() -> Self {
    var copy = self
    copy.startsNewSenderGroup = true
    return copy
  }

  /// Keep the complete message projection while changing only the local send state.
  /// Forward failures use this instead of rebuilding attachment-specific fields in UI code.
  func withLocalSendState(id: String? = nil, isSelf: Bool? = nil, senderId: String? = nil,
                          createTime: TimeInterval? = nil, isFailed: Bool, isSending: Bool,
                          sendErrorCode: Int = 0) -> Self {
    NEChatMessageItem(
      id: id ?? self.id, text: text, isSelf: isSelf ?? self.isSelf,
      senderId: senderId ?? self.senderId, createTime: createTime ?? self.createTime,
      isFailed: isFailed, isSending: isSending, kind: kind, imageURL: imageURL, thumbURL: thumbURL,
      mediaSize: mediaSize, fileName: fileName, mediaFileExtension: mediaFileExtension,
      fileSize: fileSize, duration: duration, replySenderId: replySenderId,
      replyMessageId: replyMessageId, replyText: replyText, replyThumbnailURL: replyThumbnailURL,
      replyKind: replyKind, mergeURL: mergeURL, mergeMD5: mergeMD5, mergedTitle: mergedTitle,
      mergedSummaries: mergedSummaries, callIsVideo: callIsVideo, callStatusRaw: callStatusRaw,
      mentions: mentions, readReceiptEnabled: readReceiptEnabled, reeditDocument: reeditDocument,
      reeditExpiresAt: reeditExpiresAt, reeditOriginalMessage: reeditOriginalMessage,
      isGroupCreationNotice: isGroupCreationNotice, startsNewSenderGroup: startsNewSenderGroup,
      noticeNicknameRanges: noticeNicknameRanges, sendErrorCode: sendErrorCode
    )
  }
  func withReply(senderId: String, messageId: String, text: String, thumbnailURL: URL? = nil,
                 kind: NEChatMessageKind? = nil) -> NEChatMessageItem {
    NEChatMessageItem(id: id, text: self.text, isSelf: isSelf, senderId: self.senderId,
                      createTime: createTime, isFailed: isFailed, isSending: isSending, kind: self.kind,
                      imageURL: imageURL, thumbURL: thumbURL, mediaSize: mediaSize, fileName: fileName,
                      mediaFileExtension: mediaFileExtension, fileSize: fileSize,
                      duration: duration, replySenderId: senderId, replyMessageId: messageId, replyText: text,
                      replyThumbnailURL: thumbnailURL, replyKind: kind,
                      mergeURL: mergeURL, mergeMD5: mergeMD5, mergedTitle: mergedTitle, mergedSummaries: mergedSummaries, callIsVideo: callIsVideo, callStatusRaw: callStatusRaw, mentions: mentions, readReceiptEnabled: readReceiptEnabled,
                      reeditDocument: reeditDocument, reeditExpiresAt: reeditExpiresAt, reeditOriginalMessage: reeditOriginalMessage,
                      isGroupCreationNotice: isGroupCreationNotice, startsNewSenderGroup: startsNewSenderGroup,
                      noticeNicknameRanges: noticeNicknameRanges,
                      sendErrorCode: sendErrorCode)
  }

  /// The merged transcript keeps attachment and reply identity, while all rows use incoming chrome.
  public func historyPreview() -> NEChatMessageItem {
    NEChatMessageItem(id: id, text: text, isSelf: false, senderId: senderId, createTime: createTime,
                      isFailed: false, isSending: false, kind: kind, imageURL: imageURL, thumbURL: thumbURL,
                      mediaSize: mediaSize, fileName: fileName, mediaFileExtension: mediaFileExtension, fileSize: fileSize, duration: duration,
                      replySenderId: replySenderId, replyMessageId: replyMessageId, replyText: replyText,
                      replyThumbnailURL: replyThumbnailURL, replyKind: replyKind,
                      mergeURL: mergeURL, mergeMD5: mergeMD5, mergedTitle: mergedTitle,
                      mergedSummaries: mergedSummaries, callIsVideo: callIsVideo, callStatusRaw: callStatusRaw,
                      mentions: mentions, readReceiptEnabled: false, isGroupCreationNotice: isGroupCreationNotice,
                      startsNewSenderGroup: startsNewSenderGroup, noticeNicknameRanges: noticeNicknameRanges)
  }

  public func hash(into hasher: inout Hasher) {
    // Stable message identity is sufficient for hashing; synthesized equality
    // still compares the complete projection, including attachment metadata.
    hasher.combine(id)
  }

  /// Thumbnail services may flatten GIF/APNG. Only known JPEGs use the remote
  /// thumbnail; preserve other/unknown originals and already-downloaded files.
  public var imageDisplayURL: URL? {
    guard kind == .image else { return thumbURL ?? imageURL }
    guard let original = imageURL else { return thumbURL }
    if original.isFileURL {
      return FileManager.default.isReadableFile(atPath: original.path) ? original : thumbURL
    }
    let declared = mediaFileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
    let fileExtension = !declared.isEmpty ? declared : (fileName as NSString).pathExtension
    let format = (fileExtension.isEmpty ? original.pathExtension : fileExtension).lowercased()
    return ["jpg", "jpeg", "jpe"].contains(format) ? (thumbURL ?? original) : original
  }
}

struct NEMergedForwardLoadRequest: Equatable {
  let id: UUID
  let accountId: String?
}

/// Owns one history-location intent across ID resolution and both surrounding-page queries.
/// Cancellation is distinct from lookup failure so a cancelled @ lookup cannot retry over a new one.
@MainActor
final class NEChatHistoryNavigation {
  var windowGeneration: UUID
  var ownsLoadingWindow = false
  private var completion: ((Bool) -> Void)?
  private var onCancelled: (() -> Void)?
  private(set) var isFinished = false

  init(windowGeneration: UUID, onCancelled: (() -> Void)?, completion: ((Bool) -> Void)?) {
    self.windowGeneration = windowGeneration
    self.onCancelled = onCancelled
    self.completion = completion
  }

  func finish(_ success: Bool) {
    guard !isFinished else { return }
    isFinished = true
    let callback = completion
    completion = nil
    onCancelled = nil
    callback?(success)
  }

  func cancel() {
    guard !isFinished else { return }
    isFinished = true
    let cancellation = onCancelled
    let fallback = completion
    completion = nil
    onCancelled = nil
    if let cancellation { cancellation() } else { fallback?(false) }
  }
}

/// Identity of one explicit play intent, including a not-yet-finished download.
struct NEAudioPlaybackRequest: Equatable {
  let id: UUID
  let messageId: String
  let accountId: String?
  let visit: UUID
}

/// The real recorder and deterministic paths share this exact cancellation path.
protocol NEAudioRecording: AnyObject {
  var url: URL { get }
  var isMeteringEnabled: Bool { get set }
  var currentTime: TimeInterval { get }
  func record() -> Bool
  func updateMeters()
  func averagePower(forChannel channel: Int) -> Float
  func stop()
}

extension AVAudioRecorder: NEAudioRecording {}

struct NEAudioRecordingEnvironment {
  var requestPermission: (@escaping (Bool) -> Void) -> Void
  var activateSession: () throws -> Void
  var makeRecorder: (URL, [String: Any]) throws -> NEAudioRecording

  static var live: Self {
    Self(requestPermission: { AVAudioSession.sharedInstance().requestRecordPermission($0) },
         activateSession: {
           let session = AVAudioSession.sharedInstance()
           try session.setCategory(.playAndRecord, mode: .default)
           try session.setActive(true)
         },
         makeRecorder: { try AVAudioRecorder(url: $0, settings: $1) })
  }
}

public enum NEReadDetailState: Equatable {
  case idle, loading, loaded, failed
}

struct NEReadDetailRequest: Equatable {
  let id: UUID
  let accountId: String?
  let accountGeneration: UUID
  let messageId: String
  let memberAccountIds: Set<String>
}

/// Single-conversation message store for history, sending, receiving, recall/deletion, and read state.
@MainActor
public final class NEChatStore: NSObject, ObservableObject, NEStore, AVAudioPlayerDelegate {
  public let conversationId: String
  public let conversationType: NEConversationType

  @Published public private(set) var messages: [NEChatMessageItem] = []
  @Published public var playingMessageId: String?
  public let audioPlayback = NEAudioPlaybackMeter()
  @Published public private(set) var recordingDuration: TimeInterval = 0
  @Published public var recordingLevels: [CGFloat] = []
  @Published public private(set) var isRecording = false
  @Published public var quickComments: [String: [Int]] = [:]
  @Published public private(set) var ownQuickComments: [String: Set<Int>] = [:]
  @Published public private(set) var receivedReactionGroups: [String: [NEUnicodeReactionGroup]] = [:]
  private var reactionReadSnapshots: [String: NEUnicodeReactionReadResult] = [:]
  private var reactingMessageIds: Set<String> = []
  private var recordingRequest: UUID?
  private(set) var recordingTimer: Timer?
  @Published public private(set) var isLoading = false
  @Published public private(set) var hasMore = true
  /// Older messages are loaded at the top of an anchored history window.
  @Published public private(set) var hasMoreNewer = false
  @Published public var mentionDocument: NEMentionDocument {
    didSet { persistMentionDraft() }
  }
  /// Plain-text compatibility projects the one structured composer document.
  public var draft: String {
    get { mentionDocument.text }
    set {
      guard newValue != mentionDocument.text else { return }
      var document = mentionDocument
      document.reconcileText(newValue)
      mentionDocument = document
    }
  }
  @Published public private(set) var pendingMentionNavigation: [NEMentionReference] = []
  private let mentionDraftStore: UserDefaults
  private let mentionDraftStorageKey: String
  private var reeditStorageKey: String { "ne.chat.reedit." + conversationId }
  private var isStarted = false
  private var isPinnedObserver = false
  private var mentionNavigationTask: Task<Void, Never>?
  private var mentionNavigationVisit = UUID()
  private var mentionNavigationReady = false
  @Published public private(set) var translations: [String: String] = [:]
  @Published public private(set) var readMap: [String: Bool] = [:]
  @Published public private(set) var readCounts: [String: Int] = [:]
  @Published public private(set) var readTotals: [String: Int] = [:]
  @Published public private(set) var readDetailState: NEReadDetailState = .idle
  @Published public private(set) var readDetailRead: [String] = []
  @Published public private(set) var readDetailUnread: [String] = []
  @Published public private(set) var pinned: [NEChatMessageItem] = [] {
    didSet {
      let surviving = Set(pinned.map(\.id))
      pinnedOperators = pinnedOperators.filter { surviving.contains($0.key) }
    }
  }
  /// Pin actor IDs come from the same SDK snapshot as `pinned`, never the message sender.
  @Published public private(set) var pinnedOperators: [String: String] = [:]
  @Published public private(set) var downloadProgress: [String: Double] = [:]
  @Published public private(set) var downloadedURLs: [String: URL] = [:]
  private var downloadRequests: [String: UUID] = [:]
  private var audioPlayAfterDownload: [String: NEChatMessageItem] = [:]
  @Published public private(set) var uploadProgress: [String: Double] = [:]
  @Published public private(set) var mergedMessages: [NEChatMessageItem] = []
  @Published public private(set) var mergedLoading = false
  @Published public private(set) var mergedLoadFailed = false
  private var mergedLoadRequest: NEMergedForwardLoadRequest?
  @Published public private(set) var peerTyping = false
  @Published public var replyTo: NEChatMessageItem?
  @Published private var searchSnapshot = NEChatSearchSnapshot(items: [], keyword: "", accountId: nil)
  private var searchCache: [NEChatSearchCacheKey: NEChatSearchCacheEntry] = [:]
  @Published public private(set) var searchTab: NEChatSearchTab = .messages
  public var searchResults: [NEChatMessageItem] {
    searchSnapshot.accountId == NEAccountContext.accountId ? searchSnapshot.items : []
  }
  public var searchResultsKeyword: String {
    searchSnapshot.accountId == NEAccountContext.accountId ? searchSnapshot.keyword : ""
  }
  @Published public private(set) var searchHasMore = false
  @Published public private(set) var searchFailed = false
  @Published public private(set) var isSearching = false
  @Published public private(set) var isLoadingPinned = false
  @Published public private(set) var pinnedLoadFailed = false
  private var searchNextToken = ""
  private var searchKeyword = ""
  private var mutationIds = Set<String>()
  private var pinnedRequest = UUID()
  private var searchRaw: [String: V2NIMMessage] = [:]
  private var searchRawCache: [NEChatSearchCacheKey: [String: V2NIMMessage]] = [:]
  private var readDetailRequest: NEReadDetailRequest?

  private var latestRequest = UUID()
  private var latestInFlight = false
  private var windowGeneration = UUID()
  private var historyNavigation: NEChatHistoryNavigation?
  private var receiptRequestTokens: [String: UUID] = [:]
  private var receiptRevisions: [String: UInt64] = [:]
  private var receiptRevision: UInt64 = 0
  private var latestP2PReadTime: TimeInterval = 0
  private var suppressedMessageIds = Set<String>()
  private var recalledMessages: [String: NEChatMessageItem] = [:]
  private var clearedThroughTime: TimeInterval = -1
  private var isAnchoredHistory = false
  private let pageSize = 100
  private var rawMessages: [String: V2NIMMessage] = [:]
  var readDetailFetcher: (V2NIMMessage, Set<String>, @escaping ([String]?, [String]?) -> Void) -> Void = { message, members, completion in
    NIMSDK.shared().v2MessageService.getTeamMessageReceiptDetail(message, memberAccountIds: members) { detail in
      completion(detail.readAccountList ?? [], detail.unreadAccountList ?? [])
    } failure: { _ in completion(nil, nil) }
  }
  private var quickCommentFetcher: NEQuickCommentFetcher = { messages, completion in
    NIMSDK.shared().v2MessageService.getQuickCommentList(messages) { completion($0, nil) }
      failure: { completion(nil, $0) }
  }
  // Keep SDK submission replaceable for deterministic callback/session tests.
  var collectionAdder: (V2NIMAddCollectionParams, @escaping (Bool) -> Void) -> Void = { params, completion in
    NIMSDK.shared().v2MessageService.addCollection(params) { _ in completion(true) }
      failure: { _ in completion(false) }
  }

  // Replace only SDK submission in offline lifecycle tests. All result,
  // progress and failure handling stays in dispatch/dispatchReply below.
  var messageSubmitter: (V2NIMMessage, V2NIMMessage?, String, V2NIMSendMessageParams,
                         @escaping V2NIMSendMessageSuccess, @escaping V2NIMFailureCallback,
                         @escaping V2NIMProgressCallback) -> Void = { message, reply, conversationId, params, success, failure, progress in
    if let reply {
      NIMSDK.shared().v2MessageService.reply(message, reply: reply, params: params,
                                             success: success, failure: failure, progress: progress)
    } else {
      NIMSDK.shared().v2MessageService.send(message, conversationId: conversationId, params: params,
                                            success: success, failure: failure, progress: progress)
    }
  }

  var messageListFetcher: (V2NIMMessageListOption, @escaping V2NIMGetMessageListSuccess,
                           @escaping V2NIMFailureCallback) -> Void = { option, success, failure in
    NIMSDK.shared().v2MessageService.getMessageList(option, success: success, failure: failure)
  }

  private func cacheRawMessages(_ messages: [V2NIMMessage]) {
    for message in messages {
      for id in [message.messageClientId, message.messageServerId].compactMap({ $0 })
        where !id.isEmpty && id != "0" {
        rawMessages[id] = message
      }
    }
  }

  /// Keep one visible row while SDK snapshots echo a locally submitted message.
  /// Its local ID still owns upload progress until finishSend adopts the SDK ID.
  private func pendingLocalMessage(matching message: V2NIMMessage) -> NEChatMessageItem? {
    guard message.conversationId == conversationId else { return nil }
    let ids = Set(Self.identifiers(message))
    return messages.first { item in
      guard item.isSelf, item.id.hasPrefix("local-"), let raw = rawMessages[item.id] else { return false }
      return raw === message || !ids.isDisjoint(with: Self.identifiers(raw))
    }
  }

  private func mapWindowMessage(_ message: V2NIMMessage) -> NEChatMessageItem {
    pendingLocalMessage(matching: message) ?? Self.map(message)
  }
  private var audioPlayer: AVAudioPlayer?
  private var activeAudioRequest: NEAudioPlaybackRequest?
  private var pendingAudioRequest: NEAudioPlaybackRequest?
  private var audioVisit = UUID()
  private var audioMeterTimer: Timer?
  private var audioNotifications: [NSObjectProtocol] = []
  private var recorder: NEAudioRecording?
  var recordingEnvironment: NEAudioRecordingEnvironment = .live
  private var lastTypingSent: Date?
  private var typingResetTask: Task<Void, Never>?
  private var searchRequest = UUID()
  private var quickCommentsRequest = UUID()
  private var quickCommentsVisit = UUID()

  private var peerAccountId: String? {
    guard conversationType == .p2p else { return nil }
    return conversationId.split(separator: "|").last.map(String.init)
  }

  public init(conversationId: String, conversationType: NEConversationType, draftStore: UserDefaults = .standard) {
    self.conversationId = conversationId
    self.conversationType = conversationType
    mentionDraftStore = draftStore
    mentionDraftStorageKey = "ne.chat.mentionDraft.\(conversationId)"
    if let data = draftStore.data(forKey: mentionDraftStorageKey),
       let saved = try? JSONDecoder().decode(NEMentionDocument.self, from: data) {
      mentionDocument = NEMentionDocument(text: saved.text, tokens: saved.validTokens(), selection: saved.selection)
    } else {
      mentionDocument = NEMentionDocument()
    }
    super.init()
    installAudioNotifications()
    if let data = draftStore.data(forKey: reeditStorageKey),
       let saved = try? JSONDecoder().decode([NEReeditSnapshot].self, from: data) {
      for value in saved where value.expiresAt > Date().timeIntervalSince1970 {
        recalledMessages[value.id] = value.message
        suppressedMessageIds.insert(value.id)
      }
      persistReeditSnapshots()
    }
  }

  deinit {
    audioMeterTimer?.invalidate()
    audioPlayer?.stop()
    for observer in audioNotifications { NotificationCenter.default.removeObserver(observer) }
    let meter = audioPlayback
    Task { @MainActor in meter.publish(NEAudioPlaybackSnapshot()) }
  }

  convenience init(conversationId: String, conversationType: NEConversationType,
                   draftStore: UserDefaults = .standard,
                   quickCommentFetcher: @escaping NEQuickCommentFetcher) {
    self.init(conversationId: conversationId, conversationType: conversationType, draftStore: draftStore)
    self.quickCommentFetcher = quickCommentFetcher
  }

  private func persistReeditSnapshots() {
    let now = Date().timeIntervalSince1970
    let records = recalledMessages.values.compactMap { NEReeditSnapshot(message: $0, now: now) }
    if records.isEmpty { mentionDraftStore.removeObject(forKey: reeditStorageKey) }
    else if let data = try? JSONEncoder().encode(records) { mentionDraftStore.set(data, forKey: reeditStorageKey) }
  }

  private func persistMentionDraft() {
    if mentionDocument.text.isEmpty {
      mentionDraftStore.removeObject(forKey: mentionDraftStorageKey)
    } else if let data = try? JSONEncoder().encode(mentionDocument) {
      mentionDraftStore.set(data, forKey: mentionDraftStorageKey)
    }
  }

  /// A late recovery cannot clear unread state from a later page visit or another account.
  public func refreshMentionNavigation() {
    guard isStarted else { return }
    if conversationType == .team { prepareMentionNavigation() }
    else { markRead() }
  }

  private func mergeMentionNavigation(_ references: [NEMentionReference]) {
    let existing = Set(pendingMentionNavigation.map(\.messageId))
    pendingMentionNavigation.append(contentsOf: references.filter { !existing.contains($0.messageId) })
    pendingMentionNavigation.sort {
      $0.createTime == $1.createTime ? $0.messageId < $1.messageId : $0.createTime < $1.createTime
    }
  }

  private func prepareMentionNavigation() {
    guard mentionNavigationTask == nil else { return }
    mentionNavigationReady = false
    let visit = mentionNavigationVisit
    let accountId = NEAccountContext.accountId
    let targetConversation = conversationId
    mentionNavigationTask = Task { @MainActor [weak self] in
      let references = await NEMentionTracker.shared.prepareNavigation(conversationId: targetConversation)
      guard let self, !Task.isCancelled, self.isStarted, self.mentionNavigationVisit == visit,
            accountId == NEAccountContext.accountId else { return }
      self.mentionNavigationTask = nil
      guard UIApplication.shared.applicationState == .active, let references else { return }
      self.mergeMentionNavigation(references)
      self.mentionNavigationReady = true
      self.markRead()
    }
  }

  public func consumeMentionNavigation(messageId: String) {
    pendingMentionNavigation.removeAll { $0.messageId == messageId }
  }

  /// A server-id lookup can resolve to a client-id row after the SDK returns an anchored window.
  public func resolvedMessageId(for referenceId: String) -> String? {
    guard !referenceId.isEmpty else { return nil }
    if messages.contains(where: { $0.id == referenceId }) { return referenceId }
    if let raw = rawMessages[referenceId] ?? searchRaw[referenceId],
       let id = Self.identifier(raw), messages.contains(where: { $0.id == id }) { return id }
    for item in messages {
      guard let raw = rawMessages[item.id] else { continue }
      if raw.messageClientId == referenceId || raw.messageServerId == referenceId { return item.id }
    }
    return nil
  }

  /// Returns every SDK identity known for a message. Search, pin and chat
  /// pages can hold different Store instances, so the raw message itself
  /// cannot be handed across a route boundary.
  public func messageIdentifiers(for item: NEChatMessageItem) -> [String] {
    if let raw = rawMessages[item.id] ?? searchRaw[item.id] {
      return [raw.messageClientId, raw.messageServerId]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty && $0 != "0" }
    }
    return item.id.isEmpty ? [] : [item.id]
  }

  public func searchMessageIdentifiers(for item: NEChatMessageItem) -> [String] {
    messageIdentifiers(for: item)
  }

  private func loadedMessageId(for ids: [String]) -> String? {
    if let item = messages.first(where: { ids.contains($0.id) }) { return item.id }
    for item in messages {
      guard let raw = rawMessages[item.id] else { continue }
      if ids.contains(raw.messageClientId ?? "") || ids.contains(raw.messageServerId ?? "") {
        return item.id
      }
    }
    return nil
  }

  private var isConversationVisible: Bool {
    isStarted && UIApplication.shared.applicationState == .active
  }

  private var canMarkRead: Bool {
    isConversationVisible && (conversationType != .team || mentionNavigationReady)
  }

  /// Notification copy is a presentation projection, refreshed when shared profiles arrive.
  public var displayMessages: [NEChatMessageItem] {
    Self.visibleMessagesAfterCreationNotices(messages).map { item in
      guard item.kind == .notification, let raw = rawMessages[item.id] else { return item }
      let mapped = Self.map(raw)
      return item.startsNewSenderGroup ? mapped.withSenderGroupBoundary() : mapped
    }
  }

  static func visibleMessagesAfterCreationNotices(_ messages: [NEChatMessageItem]) -> [NEChatMessageItem] {
    var visible: [NEChatMessageItem] = []
    var startsNewSenderGroup = false
    for message in messages {
      if message.isGroupCreationNotice {
        startsNewSenderGroup = true
        continue
      }
      visible.append(startsNewSenderGroup ? message.withSenderGroupBoundary() : message)
      startsNewSenderGroup = false
    }
    return visible
  }

  public func resolveMessageProfiles() async {
    var ids = Set(messages.flatMap { [$0.senderId, $0.replySenderId] }.filter { !$0.isEmpty && $0 != "me" })
    for raw in rawMessages.values {
      if let notice = raw.attachment as? V2NIMMessageNotificationAttachment {
        ids.formUnion(notice.targetIds ?? [])
      }
    }
    await NEProfileResolver.shared.resolveUsers(Array(ids))
  }

  public func start() {
    guard !isStarted else { return }
    isStarted = true
    mentionNavigationVisit = UUID()
    mentionNavigationReady = conversationType != .team
    NEMentionTracker.shared.start()
    pendingMentionNavigation = []
    if conversationType == .team { prepareMentionNavigation() }
    NEListenerHub.shared.addMessageListener(self)
    if conversationType == .p2p {
      NEListenerHub.shared.addNotificationListener(self)
    }
    restoreForwardFailures()
    loadLatest(reset: messages.isEmpty)
    markRead()
    loadPinned()
  }

  /// Restore forwards rejected before the SDK created a history row. They are
  /// regular local messages, so the existing retry button and send-state UI
  /// handle them without a special forwarding view.
  private func restoreForwardFailures() {
    let pending = NEForwardFailureStore.shared.entries(for: conversationId)
    guard !pending.isEmpty else { return }
    for entry in pending where !messages.contains(where: { $0.id == entry.id }) {
      rawMessages[entry.id] = entry.message
      messages.append(entry.item)
    }
    messages = Self.uniqueMessages(messages)
  }

  public func startPinnedUpdates() {
    guard !isStarted, !isPinnedObserver else { return }
    isPinnedObserver = true
    NEListenerHub.shared.addMessageListener(self)
    loadPinned()
  }

  public func stop() {
    stop(preservingReadDetail: false)
  }

  public func stop(preservingReadDetail: Bool) {
    audioVisit = UUID()
    stopAudio()
    audioPlayAfterDownload.removeAll()
    isStarted = false
    isPinnedObserver = false
    mergedLoadRequest = nil
    mergedLoading = false
    quickCommentsVisit = UUID()
    quickCommentsRequest = UUID()
    reactingMessageIds.removeAll()
    windowGeneration = UUID()
    invalidateLatest()
    isLoading = false
    hasMoreNewer = false
    isAnchoredHistory = false
    pinnedRequest = UUID()
    isLoadingPinned = false
    if !preservingReadDetail { cancelReadDetail() }
    if let request = historyNavigation {
      if request.ownsLoadingWindow, request.windowGeneration == windowGeneration { isLoading = false }
      request.cancel()
    }
    historyNavigation = nil
    mentionNavigationVisit = UUID()
    mentionNavigationTask?.cancel()
    mentionNavigationTask = nil
    mentionNavigationReady = false
    cancelRecording()
    sendTyping(isTyping: false)
    NEListenerHub.shared.removeMessageListener(self)
    NEListenerHub.shared.removeNotificationListener(self)
    typingResetTask?.cancel()
  }

  public func loadLatest(reset: Bool = false) {
    latestRequest = UUID()
    let request = latestRequest
    latestInFlight = true
    if reset {
      windowGeneration = UUID()
      hasMoreNewer = false
      isAnchoredHistory = false
    }
    isLoading = true
    let option = V2NIMMessageListOption()
    option.conversationId = conversationId
    option.limit = pageSize
    option.direction = V2NIMQueryDirection(rawValue: 0)!
    messageListFetcher(option, { [weak self] result in
      let ordered = result.reversed()
      Task { @MainActor in
        guard let self, self.latestRequest == request else { return }
        self.latestInFlight = false
        let validRaw = ordered.filter(self.isVisibleRaw)
        self.cacheRawMessages(validRaw)
        self.prefetchAudio(validRaw)
        let retained = reset ? self.messages.filter { $0.id.hasPrefix("local-") } : self.messages
        let wasEmpty = self.messages.isEmpty
        self.messages = Self.mergedWindow(existing: retained, incoming: validRaw.map(self.mapWindowMessage),
                                          suppressedIds: self.suppressedMessageIds, recalled: self.recalledMessages, clearedThrough: self.clearedThroughTime)
        self.refreshReplyPreviews()
        self.sendReadReceipts(Array(ordered))
        self.loadQuickComments()
        self.refreshReadReceipts(loaded: validRaw)
        if reset || wasEmpty {
          self.hasMore = result.count >= self.pageSize
          self.hasMoreNewer = false
          self.isAnchoredHistory = false
        }
        self.isLoading = false
      }
    }, { [weak self] _ in
      Task { @MainActor in
        guard let self, self.latestRequest == request else { return }
        self.latestInFlight = false
        self.isLoading = false
      }
    })
  }

  /// One contribution per operator/index, groups ordered by their first reaction.
  nonisolated static func projectQuickComments(_ comments: [V2NIMMessageQuickComment], accountId: String?)
    -> (indices: [Int], own: Set<Int>) {
    struct Key: Hashable { let account: String; let index: Int }
    var unique: [Key: V2NIMMessageQuickComment] = [:]
    for comment in comments {
      guard comment.index.isFinite, comment.index >= 0, comment.index < Double(Int.max),
            comment.index.rounded(.towardZero) == comment.index else { continue }
      let key = Key(account: comment.operatorId ?? "", index: Int(comment.index))
      if let previous = unique[key], previous.createTime <= comment.createTime { continue }
      unique[key] = comment
    }
    let grouped = Dictionary(grouping: unique.values, by: { Int($0.index) })
    let order = grouped.keys.sorted { lhs, rhs in
      let left = grouped[lhs]?.map(\.createTime).min() ?? 0
      let right = grouped[rhs]?.map(\.createTime).min() ?? 0
      return left == right ? lhs < rhs : left < right
    }
    let indices = order.flatMap { index in Array(repeating: index, count: grouped[index]?.count ?? 0) }
    let own = Set(unique.values.filter { accountId != nil && $0.operatorId == accountId }.map { Int($0.index) })
    return (indices, own)
  }

  /// Partition only after validating and deduplicating the complete raw ledger.
  /// One raw key's observations always travel together into exactly one UI path.
  nonisolated static func projectReceivedQuickComments(_ comments: [V2NIMMessageQuickComment], accountId: String?)
    -> (indices: [Int], own: Set<Int>, groups: [NEUnicodeReactionGroup], snapshot: NEUnicodeReactionReadResult) {
    let raw = comments.map(NEReactionRawContribution.init(quickComment:))
    let snapshot = NEUnicodeReactionReader.project(raw)
    let typedKeys = Set(snapshot.ledger.filter { entry in
      entry.hasConflict || entry.observations.contains { !$0.serverExtension.isEmpty }
        || !NEEmojiCatalog.supportsReactionIndex(Int(entry.key.index))
    }.map(\.key))
    let legacy = comments.filter { comment in
      guard let key = NEUnicodeReactionReader.rawKey(for: NEReactionRawContribution(quickComment: comment)) else { return false }
      return !typedKeys.contains(key)
    }
    let typed = snapshot.ledger.filter { typedKeys.contains($0.key) }.flatMap(\.observations)
    let legacyProjection = projectQuickComments(legacy, accountId: accountId)
    return (legacyProjection.indices, legacyProjection.own, NEUnicodeReactionReader.project(typed).groups, snapshot)
  }

  func isReceivedReactionReadOnly(messageId: String, index: Int, accountId: String?) -> Bool {
    guard let accountId else { return false }
    return (receivedReactionGroups[messageId] ?? []).contains { group in
      group.rawKeys.contains { $0.operatorId == accountId && $0.index == Int64(index) }
    }
  }

  func loadQuickComments(loaded: [V2NIMMessage]? = nil) {
    quickCommentsRequest = UUID()
    let request = quickCommentsRequest
    let account = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    let visit = quickCommentsVisit
    let window = windowGeneration
    var seen = Set<String>()
    let raws = (loaded ?? messages.compactMap { rawMessages[$0.id] }).filter { raw in
      guard raw.conversationId == conversationId, isVisibleRaw(raw),
            raw.createTime.isFinite, raw.createTime > 0,
            raw.conversationType == .CONVERSATION_TYPE_P2P || raw.conversationType == .CONVERSATION_TYPE_TEAM,
            raw.sendingState == .MESSAGE_SENDING_STATE_SUCCEEDED,
            raw.messageServerId?.isEmpty == false,
            let id = raw.messageClientId, !id.isEmpty,
            ![V2NIMMessageType.MESSAGE_TYPE_NOTIFICATION, .MESSAGE_TYPE_TIP, .MESSAGE_TYPE_ROBOT,
              .MESSAGE_TYPE_INVALID].contains(raw.messageType) else { return false }
      return seen.insert(id).inserted
    }
    // Follow the underlying SDK's documented batch contract.
    // Every batch shares one generation; one batch must not cancel another.
    for offset in stride(from: 0, to: raws.count, by: 20) {
      fetchQuickComments(Array(raws[offset..<min(offset + 20, raws.count)]),
                         request: request, account: account, accountGeneration: accountGeneration, visit: visit, window: window, allowsFallback: true)
    }
  }

  private func fetchQuickComments(_ raws: [V2NIMMessage], request: UUID, account: String?, accountGeneration: UUID,
                                  visit: UUID, window: UUID, allowsFallback: Bool) {
    guard !raws.isEmpty else { return }
    quickCommentFetcher(raws) { [weak self] result, error in
      Task { @MainActor in
        guard let self, self.quickCommentsRequest == request, self.quickCommentsVisit == visit,
              self.windowGeneration == window, NEAccountContext.accountId == account,
              NEAccountContext.generation == accountGeneration else { return }
        var missing: [V2NIMMessage] = []
        for raw in raws {
          guard self.isVisibleRaw(raw), let id = raw.messageClientId else { continue }
          guard error == nil, let comments = result?[id] else {
            missing.append(raw)
            continue
          }
          // Missing keys represent failed rows, while an explicit [] confirms
          // zero comments. Merge only confirmed rows and preserve pending taps.
          guard !self.reactingMessageIds.contains(id) else { continue }
          let projection = Self.projectReceivedQuickComments(comments, accountId: account)
          self.reactionReadSnapshots[id] = projection.snapshot
          if self.receivedReactionGroups[id] != projection.groups { self.receivedReactionGroups[id] = projection.groups }
          if self.quickComments[id] != projection.indices { self.quickComments[id] = projection.indices }
          if self.ownQuickComments[id] != projection.own { self.ownQuickComments[id] = projection.own }
        }
        guard allowsFallback else { return }
        for raw in missing {
          self.fetchQuickComments([raw], request: request, account: account, accountGeneration: accountGeneration, visit: visit,
                                  window: window, allowsFallback: false)
        }
      }
    }
  }

  public func searchMessages(keyword: String, loadMore: Bool = false,
                             tab: NEChatSearchTab = .messages) {
    guard let request = beginMessageSearch(keyword: keyword, loadMore: loadMore, tab: tab) else { return }
    let params = V2NIMMessageSearchExParams()
    params.conversationId = conversationId
    params.keywordList = request.keyword.isEmpty ? [] : [request.keyword]
    switch request.tab {
    case .messages, .links:
      params.messageTypes = [NSNumber(value: 0)]
    case .documents, .files:
      params.messageTypes = [NSNumber(value: 6)]
    case .photosVideos:
      params.messageTypes = [NSNumber(value: 1), NSNumber(value: 3)]
    }
    params.tokenize = false
    params.limit = 100
    params.pageToken = request.pageToken
    params.direction = V2NIMSearchDirection(rawValue: 0)!
    NIMSDK.shared().v2MessageService.searchLocalMessages(params) { [weak self] result in
      Task { @MainActor in
        guard let self, self.acceptsMessageSearch(request) else { return }
        let raw = result.items.flatMap { $0.messages ?? [] }.filter { $0.conversationId == self.conversationId }
        if !request.loadMore { self.searchRaw = [:] }
        for value in raw { if let id = Self.identifier(value) { self.searchRaw[id] = value } }
        self.completeMessageSearch(request, items: raw.map(Self.map),
                                   nextToken: result.nextPageToken ?? "", hasMore: result.hasMore)
      }
    } failure: { [weak self] _ in
      Task { @MainActor in self?.failMessageSearch(request) }
    }
  }

  /// Retained snapshots are visible during replacement but cannot be selected
  /// under a different query, or while the replacement is still pending.
  public func canSelectSearchResults(keyword: String, tab: NEChatSearchTab? = nil) -> Bool {
    let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    let allowsEmpty = (tab ?? searchTab) == .files || (tab ?? searchTab) == .photosVideos
    return !isSearching && (allowsEmpty || !trimmed.isEmpty) && trimmed == searchKeyword
      && (tab == nil || searchTab == tab)
      && searchSnapshot.accountId == NEAccountContext.accountId && searchSnapshot.keyword == trimmed
  }

  /// A failed next page keeps its original cursor. A failed replacement starts
  /// again from page one, even when an older visible snapshot still exists.
  public var searchRetryLoadsMore: Bool {
    searchFailed && searchHasMore && canSelectSearchResults(keyword: searchKeyword)
  }

  func beginMessageSearch(keyword: String, loadMore: Bool = false,
                          tab: NEChatSearchTab = .messages) -> NEChatMessageSearchRequest? {
    let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    let account = NEAccountContext.accountId
    if searchSnapshot.accountId != account {
      searchSnapshot = NEChatSearchSnapshot(items: [], keyword: "", accountId: account)
      searchCache.removeAll()
      searchRawCache.removeAll()
      searchRaw = [:]
    }
    if loadMore {
      guard tab == searchTab, trimmed == searchKeyword, searchSnapshot.keyword == trimmed,
            searchHasMore, !isSearching else { return nil }
    } else {
      let key = NEChatSearchCacheKey(tab: tab, keyword: trimmed)
      if let cached = searchCache[key] {
        searchRequest = UUID()
        searchKeyword = trimmed
        searchTab = tab
        searchSnapshot = NEChatSearchSnapshot(items: cached.items, keyword: trimmed, accountId: account)
        searchNextToken = cached.nextToken
        searchHasMore = cached.hasMore
        searchFailed = false
        isSearching = false
        searchRaw = searchRawCache[key] ?? [:]
        return nil
      }
      searchRequest = UUID()
      searchKeyword = trimmed
      searchTab = tab
      searchNextToken = ""
      searchHasMore = false
      searchCache[key] = nil
      searchRawCache[key] = nil
      searchRaw = [:]
    }
    searchFailed = false
    let allowsEmpty = tab == .files || tab == .photosVideos
    guard !trimmed.isEmpty || allowsEmpty else {
      searchSnapshot = NEChatSearchSnapshot(items: [], keyword: "", accountId: account)
      searchRaw = [:]
      isSearching = false
      return nil
    }
    isSearching = true
    return NEChatMessageSearchRequest(id: searchRequest, keyword: trimmed, accountId: account,
                                      loadMore: loadMore, pageToken: loadMore ? searchNextToken : "", tab: tab)
  }

  private func acceptsMessageSearch(_ request: NEChatMessageSearchRequest) -> Bool {
    searchRequest == request.id && searchKeyword == request.keyword && searchTab == request.tab
      && request.accountId == NEAccountContext.accountId
  }

  @discardableResult
  func completeMessageSearch(_ request: NEChatMessageSearchRequest, items: [NEChatMessageItem],
                             nextToken: String, hasMore: Bool) -> Bool {
    guard acceptsMessageSearch(request) else { return false }
    let typed = items.filter { item in
      switch request.tab {
      case .messages: return item.kind == .text
      case .documents, .files: return item.kind == .file
      case .photosVideos: return item.kind == .image || item.kind == .video
      case .links: return item.kind == .text && NEConversationStatsService.containsLink(item.text)
      }
    }
    let merged = Self.uniqueMessages((request.loadMore ? searchSnapshot.items : []) + typed)
    let ordered = merged.enumerated().sorted {
      $0.element.createTime == $1.element.createTime ? $0.offset < $1.offset
        : $0.element.createTime > $1.element.createTime
    }.map(\.element)
    searchSnapshot = NEChatSearchSnapshot(
      items: ordered,
      keyword: request.keyword, accountId: request.accountId)
    searchHasMore = hasMore && !nextToken.isEmpty && nextToken != request.pageToken
    searchNextToken = nextToken
    let key = NEChatSearchCacheKey(tab: request.tab, keyword: request.keyword)
    searchCache[key] = NEChatSearchCacheEntry(items: ordered, nextToken: nextToken,
                                              hasMore: searchHasMore)
    searchRawCache[key] = searchRaw
    isSearching = false
    return true
  }

  @discardableResult
  func failMessageSearch(_ request: NEChatMessageSearchRequest) -> Bool {
    guard acceptsMessageSearch(request) else { return false }
    isSearching = false
    searchFailed = true
    return true
  }

  /// Replacing an intent immediately releases its caller, even while its SDK callbacks remain in flight.
  func beginHistoryNavigation(onCancelled: (() -> Void)? = nil, completion: ((Bool) -> Void)? = nil) -> NEChatHistoryNavigation {
    let previous = historyNavigation
    let request = NEChatHistoryNavigation(windowGeneration: windowGeneration, onCancelled: onCancelled, completion: completion)
    historyNavigation = request
    if let previous {
      if !previous.isFinished, previous.ownsLoadingWindow, previous.windowGeneration == windowGeneration { isLoading = false }
      previous.cancel()
    }
    return request
  }

  func acceptsHistoryNavigation(_ request: NEChatHistoryNavigation) -> Bool {
    guard historyNavigation === request, !request.isFinished,
          request.windowGeneration == windowGeneration else {
      request.cancel()
      return false
    }
    return true
  }

  @discardableResult
  func activateHistoryNavigationWindow(_ request: NEChatHistoryNavigation) -> Bool {
    guard acceptsHistoryNavigation(request) else { return false }
    invalidateLatest()
    windowGeneration = UUID()
    request.windowGeneration = windowGeneration
    request.ownsLoadingWindow = true
    isLoading = true
    return true
  }

  /// Resolve a quoted/PIN/search message even when it lies outside the loaded history window.
  public func loadAround(messageId: String, onCancelled: (() -> Void)? = nil, completion: ((Bool) -> Void)? = nil) {
    loadAround(messageIds: [messageId], onCancelled: onCancelled, completion: completion)
  }

  /// Loads a history window around a message addressed by either SDK identity.
  /// A search result may expose only a client id in its UI projection while the
  /// SDK lookup requires the server id, so try all identities as one request.
  public func loadAround(messageIds: [String], onCancelled: (() -> Void)? = nil, completion: ((Bool) -> Void)? = nil) {
    let ids = messageIds
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && $0 != "0" }
    guard !ids.isEmpty else {
      completion?(false)
      return
    }
    let request = beginHistoryNavigation(onCancelled: onCancelled, completion: completion)
    if loadedMessageId(for: ids) != nil {
      request.finish(true)
      return
    }
    if let raw = ids.lazy.compactMap({ self.rawMessages[$0] ?? self.searchRaw[$0] }).first {
      for id in [raw.messageClientId, raw.messageServerId].compactMap({ $0 }) { rawMessages[id] = raw }
      loadAround(Self.map(raw), request: request)
      return
    }
    let references = rawMessages.values.compactMap(Self.replyReference).filter {
      ids.contains($0.messageClientId ?? "") || ids.contains($0.messageServerId ?? "")
    }
    let handle: ([V2NIMMessage]) -> Void = { [weak self] result in
      Task { @MainActor in
        guard let self else { request.cancel(); return }
        guard self.acceptsHistoryNavigation(request) else { return }
        guard let raw = result.first(where: { raw in
          guard raw.conversationId == self.conversationId else { return false }
          return ids.contains(raw.messageClientId ?? "") || ids.contains(raw.messageServerId ?? "")
        }) else {
          request.finish(false)
          return
        }
        for id in [raw.messageClientId, raw.messageServerId].compactMap({ $0 }) { self.rawMessages[id] = raw }
        self.loadAround(Self.map(raw), request: request)
      }
    }
    let failure: () -> Void = { [weak self] in
      Task { @MainActor in
        guard let self else { request.cancel(); return }
        guard self.acceptsHistoryNavigation(request) else { return }
        request.finish(false)
      }
    }
    if !references.isEmpty {
      NIMSDK.shared().v2MessageService.getMessageList(by: references, success: handle) { _ in failure() }
    } else {
      NIMSDK.shared().v2MessageService.getMessageList(byIds: ids, success: handle) { _ in failure() }
    }
  }

  /// Jumps from a search result to chat history by anchoring on the hit and loading both directions when needed.
  public func loadAround(_ item: NEChatMessageItem, onCancelled: (() -> Void)? = nil, completion: ((Bool) -> Void)? = nil) {
    let request = beginHistoryNavigation(onCancelled: onCancelled, completion: completion)
    if loadedMessageId(for: [item.id]) != nil {
      request.finish(true)
      return
    }
    loadAround(item, request: request)
  }

  private func loadAround(_ item: NEChatMessageItem, request: NEChatHistoryNavigation) {
    guard acceptsHistoryNavigation(request) else { return }
    guard let anchor = searchRaw[item.id] ?? rawMessages[item.id] else {
      request.finish(false)
      return
    }
    guard activateHistoryNavigationWindow(request) else { return }
    // Replace the current window when an external anchor is not
    // loaded. This prevents stale rows from winning the subsequent scroll.
    messages.removeAll()
    hasMore = false
    hasMoreNewer = false
    isAnchoredHistory = true
    let group = DispatchGroup()
    var older: [V2NIMMessage] = []
    var newer: [V2NIMMessage] = []
    let lock = NSLock()

    func query(direction: Int, into isOlder: Bool) {
      let option = V2NIMMessageListOption()
      option.conversationId = conversationId
      option.limit = 100
      option.anchorMessage = anchor
      option.direction = V2NIMQueryDirection(rawValue: direction)!
      messageListFetcher(option, { result in
        lock.lock()
        if isOlder { older = result } else { newer = result }
        lock.unlock()
        group.leave()
      }, { _ in
        group.leave()
      })
    }

    group.enter()
    query(direction: 0, into: true)
    group.enter()
    query(direction: 1, into: false)
    group.notify(queue: .main) { [weak self] in
      guard let self else { request.cancel(); return }
      guard self.acceptsHistoryNavigation(request) else { return }
      var combined = (older + [anchor] + newer).filter(self.isVisibleRaw)
      var seen = Set<String>()
      combined = combined.filter { message in
        guard let id = Self.identifier(message) else { return false }
        return seen.insert(id).inserted
      }
      combined.sort { $0.createTime < $1.createTime }
      self.messages = Self.mergedWindow(existing: [], incoming: combined.map(self.mapWindowMessage),
                                        suppressedIds: self.suppressedMessageIds, recalled: self.recalledMessages, clearedThrough: self.clearedThroughTime)
      self.sendReadReceipts(combined)
      self.cacheRawMessages(combined)
      self.prefetchAudio(combined)
      self.refreshReplyPreviews()
      self.loadQuickComments()
      self.refreshReadReceipts(loaded: combined)
      self.hasMore = older.count >= 100
      self.hasMoreNewer = newer.count >= 100
      self.isLoading = false
      request.finish(true)
    }
  }

  public func loadMore() {
    guard hasMore, !isLoading, let anchor = messages.first else { return }
    let generation = windowGeneration
    isLoading = true
    let option = V2NIMMessageListOption()
    option.conversationId = conversationId
    option.limit = pageSize
    option.direction = V2NIMQueryDirection(rawValue: 0)!
    option.anchorMessage = rawMessages[anchor.id]
    if option.anchorMessage == nil { option.beginTime = anchor.createTime }
    messageListFetcher(option, { [weak self] result in
      let ordered = result.reversed()
      Task { @MainActor in
        guard let self, self.windowGeneration == generation else { return }
        let visible = ordered.filter(self.isVisibleRaw)
        self.cacheRawMessages(visible)
        self.prefetchAudio(visible)
        let mapped = visible.map(self.mapWindowMessage)
        self.messages = Self.mergedWindow(existing: mapped, incoming: self.messages,
                                          suppressedIds: self.suppressedMessageIds, recalled: self.recalledMessages, clearedThrough: self.clearedThroughTime)
        self.refreshReplyPreviews()
        self.loadQuickComments()
        self.sendReadReceipts(Array(ordered))
        self.refreshReadReceipts(loaded: Array(ordered))
        self.hasMore = result.count >= self.pageSize
        self.isLoading = false
      }
    }, { [weak self] _ in
      Task { @MainActor in
        guard let self, self.windowGeneration == generation else { return }
        self.isLoading = false
      }
    })
  }

  /// Loads newer messages below an anchored history window. Normal sessions
  /// never expose this path, so their existing latest-pinned behavior remains
  /// unchanged.
  public func loadMoreNewer() {
    guard isAnchoredHistory, hasMoreNewer, !isLoading, let anchor = messages.last else { return }
    let generation = windowGeneration
    isLoading = true
    let option = V2NIMMessageListOption()
    option.conversationId = conversationId
    option.limit = pageSize
    option.direction = V2NIMQueryDirection(rawValue: 1)!
    option.anchorMessage = rawMessages[anchor.id]
    if option.anchorMessage == nil { option.beginTime = anchor.createTime }
    messageListFetcher(option, { [weak self] result in
      let ordered = result.sorted { $0.createTime < $1.createTime }
      Task { @MainActor in
        guard let self, self.windowGeneration == generation else { return }
        let visible = ordered.filter(self.isVisibleRaw)
        self.cacheRawMessages(visible)
        self.prefetchAudio(visible)
        self.messages = Self.mergedWindow(existing: self.messages, incoming: visible.map(self.mapWindowMessage),
                                          suppressedIds: self.suppressedMessageIds,
                                          recalled: self.recalledMessages, clearedThrough: self.clearedThroughTime)
        self.refreshReplyPreviews()
        self.loadQuickComments()
        self.sendReadReceipts(visible)
        self.refreshReadReceipts(loaded: visible)
        self.hasMoreNewer = result.count >= self.pageSize
        self.isLoading = false
      }
    }, { [weak self] _ in
      Task { @MainActor in
        guard let self, self.windowGeneration == generation else { return }
        self.isLoading = false
      }
    })
  }

  func outgoingMentions(for text: String) -> [NEMentionToken] {
    text == mentionDocument.text ? mentionDocument.validTokens() : []
  }

  public static func replyThumbnail(_ item: NEChatMessageItem) -> URL? {
    guard item.kind == .image || item.kind == .video else { return nil }
    return item.kind == .image ? item.imageDisplayURL : item.thumbURL
  }

  public func sendText(_ text: String) {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    if let replyTo, rawMessages[replyTo.id] == nil {
      NEToast.show(NEL10n.text("chat_reply_unavailable")); return
    }
    // Preserve the sent body; trimming it would move every UTF-16 mention range.
    let tokens = outgoingMentions(for: text)
    sendTyping(isTyping: false)
    draft = ""
    let message = V2NIMMessageCreator.createTextMessage(text)
    let localId = "local-\(UUID().uuidString)"
    rawMessages[localId] = message
    let replyItem = replyTo
    message.serverExtension = NEMentionDocument.serverExtension(text: text, tokens: tokens)

    messages.append(
      NEChatMessageItem(
        id: localId,
        text: text,
        isSelf: true,
        senderId: "me",
        createTime: Date().timeIntervalSince1970,
        isFailed: false,
        isSending: true,
        replySenderId: replyItem?.senderId ?? "",
        replyMessageId: replyItem?.id ?? "",
        replyText: replyItem.map(Self.summary) ?? "",
        replyThumbnailURL: replyItem.flatMap(Self.replyThumbnail),
        replyKind: replyItem?.kind,
        mentions: tokens
      )
    )
    if let replyItem, let replyRaw = rawMessages[replyItem.id] {
      dispatchReply(message, replyTo: replyRaw, localId: localId)
    } else {
      dispatch(message, localId: localId)
    }
    replyTo = nil
    UserDefaults.standard.removeObject(forKey: "ne.draft.\(conversationId)")
  }

  public func resend(_ item: NEChatMessageItem) {
    // Re-check the current snapshot: a second tap can retain the failed item
    // after the first tap has already changed it to sending.
    guard let current = messages.first(where: { $0.id == item.id }), current.isSelf,
          current.sendState == .failed, let message = rawMessages[item.id] else { return }
    mark(item.id, sending: true, failed: false)
    dispatch(message, localId: item.id, allowReply: false)
  }

  private func dispatchReply(_ message: V2NIMMessage, replyTo: V2NIMMessage, localId: String) {
    rawMessages[localId] = message
    messageSubmitter(message, replyTo, conversationId, NEChatSender.sendParams(conversationId: conversationId), { [weak self] result in
      Task { @MainActor in self?.finishSend(result.message ?? message, localId: localId) }
    }, { [weak self] error in
      NSLog("[NEChatStore] reply failed: \(error.code) \(error.desc)")
      Task { @MainActor in
        self?.uploadProgress[localId] = nil
        self?.mark(localId, sending: false, failed: true)
      }
    }, { [weak self] progress in
      Task { @MainActor in self?.uploadProgress[localId] = Double(progress) / 100.0 }
    })
  }

  private func dispatch(_ message: V2NIMMessage, localId: String, allowReply: Bool = true) {
    if allowReply, let target = replyTo, let rawTarget = rawMessages[target.id] {
      replyTo = nil
      if let index = messages.firstIndex(where: { $0.id == localId }) {
        messages[index] = messages[index].withReply(senderId: target.senderId, messageId: target.id, text: Self.summary(target),
                                                    thumbnailURL: Self.replyThumbnail(target), kind: target.kind)
      }
      dispatchReply(message, replyTo: rawTarget, localId: localId)
      return
    }
    rawMessages[localId] = message
    messageSubmitter(message, nil, conversationId, NEChatSender.sendParams(conversationId: conversationId), { [weak self] result in
      Task { @MainActor in self?.finishSend(result.message ?? message, localId: localId) }
    }, { [weak self] error in
      NSLog("[NEChatStore] send failed: \(error.code) \(error.desc)")
      Task { @MainActor in
        self?.uploadProgress[localId] = nil
        self?.mark(localId, sending: false, failed: true)
      }
    }, { [weak self] progress in
      Task { @MainActor in self?.uploadProgress[localId] = Double(progress) / 100.0 }
    })
  }

  private func finishSend(_ message: V2NIMMessage, localId: String) {
    invalidateLatest()
    uploadProgress[localId] = nil
    var item = Self.map(message)
    if let previous = messages.first(where: { $0.id == localId }), !previous.replyMessageId.isEmpty {
      item = item.withReply(senderId: previous.replySenderId, messageId: previous.replyMessageId, text: previous.replyText,
                            thumbnailURL: previous.replyThumbnailURL, kind: previous.replyKind)
    }
    rawMessages[localId] = nil
    NEForwardFailureStore.shared.remove(id: localId, conversationId: conversationId)
    rawMessages[item.id] = message
    if let index = messages.firstIndex(where: { $0.id == localId }) {
      messages[index] = item
      messages = Self.uniqueMessages(messages)
    } else if !messages.contains(where: { $0.id == item.id }) {
      messages.append(item)
    }
  }

  private func mark(_ id: String, sending: Bool, failed: Bool) {
    guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
    let old = messages[index]
    messages[index] = NEChatMessageItem(
      id: old.id,
      text: old.text,
      isSelf: old.isSelf,
      senderId: old.senderId,
      createTime: old.createTime,
      isFailed: failed,
      isSending: sending,
      kind: old.kind,
      imageURL: old.imageURL,
      thumbURL: old.thumbURL,
      mediaSize: old.mediaSize,
      fileName: old.fileName,
      mediaFileExtension: old.mediaFileExtension,
      fileSize: old.fileSize,
      duration: old.duration,
      replySenderId: old.replySenderId,
      replyMessageId: old.replyMessageId,
      replyText: old.replyText,
      replyThumbnailURL: old.replyThumbnailURL,
      replyKind: old.replyKind,
      mergeURL: old.mergeURL,
      mergeMD5: old.mergeMD5,
      mergedTitle: old.mergedTitle,
      mergedSummaries: old.mergedSummaries,
      callIsVideo: old.callIsVideo,
      callStatusRaw: old.callStatusRaw,
      mentions: old.mentions, readReceiptEnabled: old.readReceiptEnabled,
      reeditDocument: old.reeditDocument, reeditExpiresAt: old.reeditExpiresAt,
      reeditOriginalMessage: old.reeditOriginalMessage,
      isGroupCreationNotice: old.isGroupCreationNotice,
      startsNewSenderGroup: old.startsNewSenderGroup,
      noticeNicknameRanges: old.noticeNicknameRanges
    )
  }

  public func canRevoke(_ item: NEChatMessageItem, now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
    item.isSelf && item.sendState == .sent && item.kind != .tip && item.kind != .notification
      && now - item.createTime < Double(NEChatConfiguration.shared.revokeTimeGap) * 60
  }

  static func recalledProjection(_ item: NEChatMessageItem, existing: NEChatMessageItem?,
                                 now: TimeInterval = Date().timeIntervalSince1970,
                                 serializedOriginal: String? = nil) -> NEChatMessageItem {
    if let existing { return existing }
    return NEChatMessageItem(id: item.id, text: NEL10n.text(item.isSelf ? "msg_revoked_self" : "msg_revoked_other"), isSelf: item.isSelf,
                             senderId: item.senderId, createTime: item.createTime, isFailed: false, isSending: false, kind: .tip,
                             replySenderId: item.replySenderId, replyMessageId: item.replyMessageId, replyText: item.replyText,
                             replyThumbnailURL: item.replyThumbnailURL,
                             replyKind: item.replyKind,
                             reeditDocument: item.isSelf && item.kind == .text ? NEMentionDocument(text: item.text, tokens: item.mentions) : nil,
                             reeditExpiresAt: item.isSelf && item.kind == .text ? now + Double(NEChatConfiguration.shared.revokeEditTimeGap) * 60 : nil,
                             reeditOriginalMessage: serializedOriginal,
                             startsNewSenderGroup: item.startsNewSenderGroup)
  }

  @discardableResult
  public func reedit(_ requestedItem: NEChatMessageItem, now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
    let item = recalledMessages[requestedItem.id] ?? requestedItem
    guard item.isSelf, let document = item.reeditDocument, let expires = item.reeditExpiresAt, now < expires else {
      NEToast.show(NEL10n.text("chat_reedit_expired")); return false
    }
    replyTo = nil
    if !item.replyMessageId.isEmpty {
      replyTo = messages.first { $0.id == item.replyMessageId }
        ?? NEChatMessageItem(id: item.replyMessageId, text: item.replyText, isSelf: false,
                             senderId: item.replySenderId, createTime: 0, isFailed: false, isSending: false)
      if let cached = rawMessages[item.replyMessageId] ?? searchRaw[item.replyMessageId] {
        rawMessages[item.replyMessageId] = cached
        replyTo = Self.map(cached)
      } else if let serialized = item.reeditOriginalMessage,
                let original = V2NIMMessageConverter.messageDeserialization(serialized),
                let reference = Self.replyReference(original) {
        let account = NEAccountContext.accountId
        NIMSDK.shared().v2MessageService.getMessageList(by: [reference]) { [weak self] values in
          Task { @MainActor in
            guard let self, account == NEAccountContext.accountId,
                  self.replyTo?.id == item.replyMessageId, let value = values.first else { return }
            self.rawMessages[item.replyMessageId] = value
            self.replyTo = Self.map(value)
          }
        } failure: { _ in }
      }
    }
    mentionDocument = document
    return true
  }

  public func revoke(_ item: NEChatMessageItem) {
    guard NENetworkMonitor.shared.isConnected else { NEToast.show(NEL10n.text("network_error")); return }
    guard canRevoke(item) else { NEToast.show(NEL10n.text("chat_revoke_expired")); return }
    guard let message = rawMessages[item.id], mutationIds.insert("revoke." + item.id).inserted else { return }
    let account = NEAccountContext.accountId
    NIMSDK.shared().v2MessageService.revokeMessage(message, revokeParams: V2NIMMessageRevokeParams()) { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        self.mutationIds.remove("revoke." + item.id)
        guard account == NEAccountContext.accountId else { return }
        self.removeMessage(message, recalled: true)
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        self?.mutationIds.remove("revoke." + item.id)
        if account == NEAccountContext.accountId { NEToast.show(NEL10n.text("common_failed")) }
      }
    }
  }

  public func delete(_ item: NEChatMessageItem, completion: ((Bool) -> Void)? = nil) {
    var completed = false
    let finish: (Bool) -> Void = { result in
      guard !completed else { return }
      completed = true
      completion?(result)
    }
    guard let message = rawMessages[item.id], mutationIds.insert("delete." + item.id).inserted else {
      finish(false)
      return
    }
    let account = NEAccountContext.accountId
    NIMSDK.shared().v2MessageService.delete(message, serverExtension: "", onlyDeleteLocal: false) { [weak self] in
      Task { @MainActor in
        guard let self else { finish(false); return }
        self.mutationIds.remove("delete." + item.id)
        guard account == NEAccountContext.accountId else { finish(false); return }
        self.removeMessage(message, recalled: false)
        finish(true)
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        self?.mutationIds.remove("delete." + item.id)
        if completion == nil, account == NEAccountContext.accountId { NEToast.show(NEL10n.text("common_failed")) }
        finish(false)
      }
    }
  }

  /// Only readable local downloads are valid cache hits. Temporary files may
  /// have been removed while their message remains in chat/history.
  public func availableDownloadedURL(for item: NEChatMessageItem) -> URL? {
    guard let url = downloadedURLs[item.id] else { return nil }
    guard Self.isReadableMediaFile(url) else {
      downloadedURLs[item.id] = nil
      return nil
    }
    return url
  }

  private static func isReadableMediaFile(_ url: URL) -> Bool {
    guard url.isFileURL else { return false }
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
      && !directory.boolValue && FileManager.default.isReadableFile(atPath: url.path)
  }

  public func mediaURL(for item: NEChatMessageItem) -> URL? {
    if let message = rawMessages[item.id] ?? searchRaw[item.id] {
      // Audio is a file attachment subclass, but resolve it explicitly so
      // playback keeps its own local-path/remote-URL contract even when an SDK
      // version exposes attachment subclasses differently through Swift.
      if let audio = message.attachment as? V2NIMMessageAudioAttachment {
        if let path = audio.path {
          let local = URL(fileURLWithPath: path)
          if Self.isReadableMediaFile(local) { return local }
        }
        guard let urlString = audio.url, let url = URL(string: urlString) else { return nil }
        return !url.isFileURL || Self.isReadableMediaFile(url) ? url : nil
      }
      if let file = message.attachment as? V2NIMMessageFileAttachment, let path = file.path {
        let local = URL(fileURLWithPath: path)
        if Self.isReadableMediaFile(local) { return local }
      }
      let urlString: String?
      if let file = message.attachment as? V2NIMMessageFileAttachment {
        urlString = file.url
      } else if let image = message.attachment as? V2NIMMessageImageAttachment {
        urlString = image.url
      } else if let video = message.attachment as? V2NIMMessageVideoAttachment {
        urlString = video.url
      } else {
        urlString = nil
      }
      guard let urlString, let url = URL(string: urlString) else { return nil }
      return !url.isFileURL || Self.isReadableMediaFile(url) ? url : nil
    }
    // Merged/history projections already contain the SDK attachment's path/URL;
    // their original message may not belong to this store's conversation cache.
    guard let url = item.imageURL else { return nil }
    return !url.isFileURL || Self.isReadableMediaFile(url) ? url : nil
  }

  func beginMergedForwardLoad() -> NEMergedForwardLoadRequest {
    let request = NEMergedForwardLoadRequest(id: UUID(), accountId: NEAccountContext.accountId)
    mergedLoadRequest = request
    mergedLoading = true
    mergedLoadFailed = false
    mergedMessages = []
    return request
  }

  /// The SDK completion and tests share the same commit boundary. A popped page,
  /// replaced load or changed account cannot publish content or failure feedback.
  @discardableResult
  func completeMergedForwardLoad(_ request: NEMergedForwardLoadRequest,
                                 messages: [NEChatMessageItem]?) -> Bool {
    guard isCurrentMergedForwardLoad(request) else { return false }
    mergedLoadRequest = nil
    mergedLoading = false
    mergedLoadFailed = messages == nil
    if let messages { mergedMessages = messages }
    return true
  }

  private func isCurrentMergedForwardLoad(_ request: NEMergedForwardLoadRequest) -> Bool {
    mergedLoadRequest == request && request.accountId == NEAccountContext.accountId
  }

  private func failMergedForwardLoad(_ request: NEMergedForwardLoadRequest) {
    if completeMergedForwardLoad(request, messages: nil) { NEToast.show(NEL10n.text("common_failed")) }
  }

  public func openMergedForward(_ item: NEChatMessageItem) {
    let request = beginMergedForwardLoad()
    guard let url = item.mergeURL else { failMergedForwardLoad(request); return }
    let attachment = (rawMessages[item.id] ?? searchRaw[item.id])?.attachment
    let expectedMD5 = item.mergeMD5
      ?? attachment.flatMap { Self.mergedAttachment($0.raw, subType: 101)?["md5"] as? String }
    // Separate destinations prevent concurrent detail pages from replacing
    // the file another SDK completion is about to verify and deserialize.
    let destination = FileManager.default.temporaryDirectory.appendingPathComponent("merge-\(request.id.uuidString).txt")
    NIMSDK.shared().v2StorageService.downloadFile(url.absoluteString, filePath: destination.path) { [weak self] path in
      let bytes = try? Data(contentsOf: URL(fileURLWithPath: path))
      try? FileManager.default.removeItem(at: destination)
      Task { @MainActor in
        guard let self, self.isCurrentMergedForwardLoad(request) else { return }
        guard let bytes, let messages = Self.decodeMergedForward(bytes, expectedMD5: expectedMD5) else {
          self.failMergedForwardLoad(request)
          return
        }
        self.completeMergedForwardLoad(request, messages: messages)
      }
    } failure: { [weak self] _ in
      try? FileManager.default.removeItem(at: destination)
      Task { @MainActor in
        self?.failMergedForwardLoad(request)
      }
    } progress: { _ in }
  }

  static func decodeMergedForward(_ bytes: Data, expectedMD5: String?) -> [NEChatMessageItem]? {
    if let expectedMD5, !expectedMD5.isEmpty {
      let digest = Insecure.MD5.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
      guard digest.caseInsensitiveCompare(expectedMD5) == .orderedSame else { return nil }
    }
    guard let content = String(data: bytes, encoding: .utf8) else { return nil }
    let messages = content.components(separatedBy: "\n").dropFirst().compactMap { line -> NEChatMessageItem? in
      guard !line.isEmpty, let raw = V2NIMMessageConverter.messageDeserialization(line) else { return nil }
      return Self.map(raw)
    }
    return messages.isEmpty ? nil : messages
  }

  public func download(_ item: NEChatMessageItem, showsFailureToast: Bool = true) {
    guard downloadRequests[item.id] == nil else { return }
    if availableDownloadedURL(for: item) != nil {
      downloadProgress[item.id] = nil
      return
    }
    guard let url = mediaURL(for: item) else {
      if showsFailureToast { NEToast.show(NEL10n.text("chat_download_failed")) }
      return
    }
    if url.isFileURL {
      downloadedURLs[item.id] = url
      downloadProgress[item.id] = nil
      return
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
    catch {
      if showsFailureToast { NEToast.show(NEL10n.text("chat_download_failed")) }
      return
    }
    let fileName = item.fileName.isEmpty ? item.id : URL(fileURLWithPath: item.fileName).lastPathComponent
    let destinationName: String
    if item.kind == .audio, URL(fileURLWithPath: fileName).pathExtension.isEmpty {
      let ext = item.mediaFileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
      destinationName = ext.isEmpty ? fileName : fileName + "." + ext
    } else {
      destinationName = fileName
    }
    let destination = directory.appendingPathComponent(destinationName)
    let request = UUID()
    let account = NEAccountContext.accountId
    downloadRequests[item.id] = request
    downloadProgress[item.id] = 0
    NIMSDK.shared().v2StorageService.downloadFile(url.absoluteString, filePath: destination.path) { [weak self] path in
      Task { @MainActor in
        guard let self, self.downloadRequests[item.id] == request else { return }
        self.downloadRequests[item.id] = nil
        self.downloadProgress[item.id] = nil
        guard account == NEAccountContext.accountId else { return }
        let returned = URL(fileURLWithPath: path)
        // Prefer the requested destination so an audio extension selected from
        // the attachment is retained for AVAudioPlayer format detection.
        let downloaded = Self.isReadableMediaFile(destination) ? destination : returned
        guard Self.isReadableMediaFile(downloaded) else {
          let wasExplicitlyRequested = self.audioPlayAfterDownload.removeValue(forKey: item.id) != nil
          if showsFailureToast || wasExplicitlyRequested { NEToast.show(NEL10n.text("chat_download_failed")) }
          return
        }
        self.downloadedURLs[item.id] = downloaded
        if let pending = self.audioPlayAfterDownload.removeValue(forKey: item.id) {
          self.playAudio(pending)
        }
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        guard let self, self.downloadRequests[item.id] == request else { return }
        self.downloadRequests[item.id] = nil
        self.downloadProgress[item.id] = nil
        guard account == NEAccountContext.accountId else { return }
        let wasExplicitlyRequested = self.audioPlayAfterDownload.removeValue(forKey: item.id) != nil
        if showsFailureToast || wasExplicitlyRequested { NEToast.show(NEL10n.text("chat_download_failed")) }
      }
    } progress: { [weak self] progress in
      Task { @MainActor in
        guard let self, self.downloadRequests[item.id] == request,
              account == NEAccountContext.accountId else { return }
        self.downloadProgress[item.id] = min(1, max(0, Double(progress) / 100.0))
      }
    }
  }

  /// Preloads voice attachments as they enter the visible history window.
  /// Failures stay silent until the user explicitly starts playback.
  private func prefetchAudio(_ rawMessages: [V2NIMMessage]) {
    for raw in rawMessages where raw.messageType == .MESSAGE_TYPE_AUDIO {
      let item = Self.map(raw)
      guard item.kind == .audio, !item.id.isEmpty else { continue }
      download(item, showsFailureToast: false)
    }
  }

  private var audioCache: [String: URL] = [:]
  private var audioCacheAccountId: String?

  private func synchronizeAudioCacheAccount() {
    let account = NEAccountContext.accountId
    if audioCacheAccountId != account {
      audioCache.removeAll()
      audioCacheAccountId = account
    }
  }

  /// Read-only local analysis. This never starts playback or downloads audio.
  /// A stopped player can still receive its completed static waveform; a page
  /// visit or account change cannot publish that result into a different page.
  public func audioWaveform(for item: NEChatMessageItem) async -> [CGFloat]? {
    guard item.kind == .audio, !Task.isCancelled else { return nil }
    synchronizeAudioCacheAccount()
    let visit = audioVisit
    let account = NEAccountContext.accountId
    let url: URL?
    if let cached = audioCache[item.id], Self.isReadableMediaFile(cached) { url = cached }
    else {
      audioCache[item.id] = nil
      let source = mediaURL(for: item)
      url = source?.isFileURL == true ? source : nil
    }
    guard let url, Self.isReadableMediaFile(url) else { return nil }
    let levels = await NEAudioWaveform.levels(for: url)
    guard !Task.isCancelled, audioVisit == visit, account == NEAccountContext.accountId else { return nil }
    return levels
  }

  public func playAudio(_ item: NEChatMessageItem) {
    guard item.kind == .audio else { return }
    if playingMessageId == item.id || pendingAudioRequest?.messageId == item.id {
      stopAudio()
      return
    }
    let request = beginAudioPlaybackRequest(messageId: item.id)
    synchronizeAudioCacheAccount()
    if let local = audioCache[item.id], Self.isReadableMediaFile(local) {
      completeAudioDownload(request, item: item, url: local)
      return
    }
    if let local = availableDownloadedURL(for: item) {
      audioCache[item.id] = local
      completeAudioDownload(request, item: item, url: local)
      return
    }
    audioCache[item.id] = nil
    if downloadRequests[item.id] != nil {
      audioPlayAfterDownload[item.id] = item
      pendingAudioRequest = nil
      return
    }
    guard let remote = mediaURL(for: item) else {
      failAudioRequest(request)
      return
    }
    if remote.isFileURL {
      completeAudioDownload(request, item: item, url: remote)
      return
    }
    // Each intent owns its destination; an obsolete completion cannot overwrite
    // or remove the local file being used by a newer play request.
    let destination = FileManager.default.temporaryDirectory
      .appendingPathComponent("audio-\(request.id.uuidString).\(audioDownloadExtension(for: item, remote: remote))")
    NIMSDK.shared().v2StorageService.downloadFile(remote.absoluteString, filePath: destination.path) { [weak self] path in
      Task { @MainActor in
        guard let self else {
          try? FileManager.default.removeItem(at: destination)
          return
        }
        let returnedURL = URL(fileURLWithPath: path)
        // Prefer the requested destination so the extension used by the player
        // remains the one derived from the audio attachment/remote URL.
        let downloadedURL = Self.isReadableMediaFile(destination) ? destination : returnedURL
        if !self.completeAudioDownload(request, item: item, url: downloadedURL) {
          try? FileManager.default.removeItem(at: destination)
        }
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        self?.failAudioRequest(request)
        try? FileManager.default.removeItem(at: destination)
      }
    } progress: { _ in }
  }

  private func audioDownloadExtension(for item: NEChatMessageItem, remote: URL) -> String {
    let declared = (rawMessages[item.id] ?? searchRaw[item.id])?.attachment
      .flatMap { $0 as? V2NIMMessageAudioAttachment }?.ext
    return Self.normalizedAudioDownloadExtension(declared: declared, remote: remote)
  }

  static func normalizedAudioDownloadExtension(declared: String?, remote: URL) -> String {
    let candidates = [declared, remote.pathExtension]
    for candidate in candidates {
      let normalized = candidate?.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        .lowercased() ?? ""
      if !normalized.isEmpty,
         normalized.count < 8,
         normalized.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) {
        return normalized
      }
    }
    return "m4a"
  }

  /// Production download callbacks and deterministic tests use the same intent gate.
  func beginAudioPlaybackRequest(messageId: String) -> NEAudioPlaybackRequest {
    stopAudio()
    let request = NEAudioPlaybackRequest(id: UUID(), messageId: messageId,
                                         accountId: NEAccountContext.accountId, visit: audioVisit)
    pendingAudioRequest = request
    return request
  }

  func isCurrentAudioRequest(_ request: NEAudioPlaybackRequest) -> Bool {
    pendingAudioRequest == request && request.visit == audioVisit && request.accountId == NEAccountContext.accountId
  }

  @discardableResult
  func completeAudioDownload(_ request: NEAudioPlaybackRequest, item: NEChatMessageItem, url: URL) -> Bool {
    guard item.id == request.messageId, isCurrentAudioRequest(request) else { return false }
    guard Self.isReadableMediaFile(url) else {
      failAudioRequest(request)
      return false
    }
    do {
      let player = try AVAudioPlayer(contentsOf: url)
      player.delegate = self
      player.isMeteringEnabled = true
      guard player.prepareToPlay(), player.play() else {
        player.stop()
        failAudioRequest(request)
        return false
      }
      pendingAudioRequest = nil
      activeAudioRequest = request
      audioPlayer = player
      audioCache[item.id] = url
      audioCacheAccountId = request.accountId
      playingMessageId = item.id
      audioPlayback.publish(NEAudioPlaybackSnapshot(messageId: item.id, generation: request.id))
      let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self, weak player] _ in
        Task { @MainActor [weak self, weak player] in
          guard let self, let player else { return }
          self.publishAudioMeter(player: player, request: request)
        }
      }
      audioMeterTimer = timer
      RunLoop.main.add(timer, forMode: .common)
      return true
    } catch {
      failAudioRequest(request)
      return false
    }
  }

  func failAudioRequest(_ request: NEAudioPlaybackRequest) {
    guard isCurrentAudioRequest(request) else { return }
    pendingAudioRequest = nil
    audioCache[request.messageId] = nil
    stopAudio(invalidatePending: false)
    NEToast.show(NEL10n.text("chat_audio_failed"))
  }

  /// A natural completion only stops its player. It must never invalidate a
  /// newer pending download; explicit stop/switch/exit invalidate that intent.
  func stopAudio(invalidatePending: Bool = true) {
    if invalidatePending { pendingAudioRequest = nil }
    audioMeterTimer?.invalidate()
    audioMeterTimer = nil
    audioPlayer?.delegate = nil
    audioPlayer?.stop()
    audioPlayer = nil
    activeAudioRequest = nil
    playingMessageId = nil
    audioPlayback.publish(NEAudioPlaybackSnapshot())
  }

  func publishAudioMeter(player: AVAudioPlayer, request: NEAudioPlaybackRequest) {
    guard player === audioPlayer, activeAudioRequest == request else { return }
    guard request.accountId == NEAccountContext.accountId, request.visit == audioVisit else {
      stopAudio()
      return
    }
    guard playingMessageId == request.messageId, player.isPlaying else {
      stopAudio(invalidatePending: false)
      return
    }
    player.updateMeters()
    let channels = player.numberOfChannels
    guard channels > 0 else { return }
    var energy = Double(0)
    for channel in 0..<channels {
      let power = player.averagePower(forChannel: channel)
      if power.isFinite { energy += pow(10, Double(min(0, power)) / 10) }
    }
    let decibels = energy > 0 ? Float(10 * log10(energy / Double(channels))) : Float(-80)
    var levels = audioPlayback.snapshot.generation == request.id ? audioPlayback.snapshot.levels : []
    levels.append(NEAudioWaveform.normalizedLevel(decibels: decibels))
    if levels.count > 48 { levels.removeFirst(levels.count - 48) }
    audioPlayback.publish(NEAudioPlaybackSnapshot(messageId: request.messageId, levels: levels, generation: request.id))
  }

  public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    guard player === audioPlayer else { return }
    let account = activeAudioRequest?.accountId
    stopAudio(invalidatePending: false)
    if !flag, account == NEAccountContext.accountId { NEToast.show(NEL10n.text("chat_audio_failed")) }
  }

  public func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    guard player === audioPlayer else { return }
    let account = activeAudioRequest?.accountId
    stopAudio(invalidatePending: false)
    if account == NEAccountContext.accountId { NEToast.show(NEL10n.text("chat_audio_failed")) }
  }

  private func installAudioNotifications() {
    for name in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification,
                 UIApplication.didEnterBackgroundNotification] {
      let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
        let shouldStop: Bool
        if notification.name == AVAudioSession.interruptionNotification {
          shouldStop = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
            == AVAudioSession.InterruptionType.began.rawValue
        } else if notification.name == AVAudioSession.routeChangeNotification {
          shouldStop = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
            == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        } else { shouldStop = true }
        guard shouldStop else { return }
        // NotificationCenter delivers this observer on OperationQueue.main.
        // Handle the event in that turn; an extra Task could stop a newer play
        // intent created after the notification has already been delivered.
        MainActor.assumeIsolated {
          self?.stopAudio()
          if notification.name != AVAudioSession.routeChangeNotification { self?.cancelRecording() }
        }
      }
      audioNotifications.append(token)
    }
  }

  /// The supported format allows at most three merged-forward levels. Read the authoritative source
  /// attachment rather than copying its depth into every UI projection of the message.
  public func canMergeForward(_ item: NEChatMessageItem) -> Bool {
    guard let depth = sourceMergedForwardDepth(for: item) else { return false }
    return depth < Self.maximumMergedForwardDepth
  }

  static let maximumMergedForwardDepth = 3

  static func mergedForwardDepth(_ raw: String, subType: Int) -> Int {
    guard let bytes = raw.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return 0 }
    // Check data.depth for any custom message. Preserve the early flat
    // type-101 attachment compatibility without coercing strings into integer depths.
    let data = (json["data"] as? [String: Any]) ?? mergedAttachment(raw, subType: subType)
    return max(0, data?["depth"] as? Int ?? 0)
  }

  static func nextMergedForwardDepth(_ depths: [Int]) -> Int? {
    guard !depths.isEmpty, depths.allSatisfy({ $0 < maximumMergedForwardDepth }) else { return nil }
    return max(0, depths.max() ?? 0) + 1
  }

  private func sourceMergedForwardDepth(for item: NEChatMessageItem) -> Int? {
    guard let message = rawMessages[item.id] ?? searchRaw[item.id] else { return nil }
    // The SDK creator returns the base attachment class for custom messages, while received
    // messages may have a CustomAttachment subclass. Both expose the same public raw payload.
    guard message.messageType == .MESSAGE_TYPE_CUSTOM, let raw = message.attachment?.raw else { return 0 }
    return Self.mergedForwardDepth(raw, subType: Int(message.subType))
  }

  public func mergeForward(_ items: [NEChatMessageItem], to conversationIds: [String], comment: String = "",
                           progress: NEForwardDeliveryProgress? = nil, completion: ((Bool) -> Void)? = nil) {
    let progress = progress ?? NEForwardDeliveryProgress()
    let account = NEAccountContext.accountId
    progress.run(to: conversationIds, comment: comment, bodySteps: ["merged"], sendBody: { target, _ in
      if progress.mergedAttachment == nil { progress.mergedAttachment = await self.mergedAttachment(for: items) }
      guard let json = progress.mergedAttachment, account == NEAccountContext.accountId else { return false }
      let message = V2NIMMessageCreator.createCustomMessage(NEL10n.text("chat_history"), rawAttachment: json)
      message.subType = 101
      return await NEChatSender.sendMessage(message, to: target)
    }, sendComment: { target, value in
      await NEChatSender.sendTextResult(value, to: target)
    }) { success in
      if account == NEAccountContext.accountId { NEToast.show(NEL10n.text(success ? "chat_forwarded" : "chat_forward_failed")) }
      completion?(success)
    }
  }

  private func mergedAttachment(for items: [NEChatMessageItem]) async -> String? {
    let ordered = items.sorted { $0.createTime < $1.createTime }
    let depths = ordered.compactMap { sourceMergedForwardDepth(for: $0) }
    guard depths.count == ordered.count, let depth = Self.nextMergedForwardDepth(depths) else { return nil }
    let serialized = ordered.compactMap { rawMessages[$0.id] ?? searchRaw[$0.id] }.compactMap { message -> String? in
      let originalExtension = message.serverExtension
      Self.clearForwardMetadata(message)
      defer { message.serverExtension = originalExtension }
      return V2NIMMessageConverter.messageSerialization(message)
    }
    guard !serialized.isEmpty, serialized.count == items.count else { return nil }
    let header: [String: Any] = ["version": 0, "terminal": 2, "message_count": serialized.count]
    guard let headerData = try? JSONSerialization.data(withJSONObject: header),
          let headerText = String(data: headerData, encoding: .utf8) else { return nil }
    let content = headerText + "\n" + serialized.joined(separator: "\n")
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("merge-\(UUID().uuidString).txt")
    guard let data = content.data(using: .utf8), (try? data.write(to: file)) != nil else { return nil }
    defer { try? FileManager.default.removeItem(at: file) }
    let md5 = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let params = V2NIMUploadFileParams()
    params.filePath = file.path
    params.sceneName = V2NIMStorageSceneConfig.default_IM().sceneName ?? ""
    let task = NIMSDK.shared().v2StorageService.createUploadFileTask(params)
    let remoteURL: String? = await withCheckedContinuation { continuation in
      NIMSDK.shared().v2StorageService.uploadFile(task) { continuation.resume(returning: $0) }
        failure: { _ in continuation.resume(returning: nil) } progress: { _ in }
    }
    guard let remoteURL else { return nil }
    let payload: [String: Any] = ["url": remoteURL, "md5": md5, "depth": depth,
                                  "sessionId": conversationId.split(separator: "|").last.map(String.init) ?? "", "sessionName": "",
                                  "abstracts": ordered.prefix(3).map { ["senderNick": NEProfileResolver.shared.displayName(accountId: $0.senderId),
                                                                        "content": Self.summary($0), "userAccId": $0.senderId] }]
    guard let bytes = try? JSONSerialization.data(withJSONObject: ["type": 101, "messageType": "custom", "data": payload]),
          let json = String(data: bytes, encoding: .utf8) else { return nil }
    return json
  }

  public func forward(_ items: [NEChatMessageItem], to conversationIds: [String], comment: String = "",
                      progress: NEForwardDeliveryProgress? = nil, completion: ((Bool) -> Void)? = nil) {
    let progress = progress ?? NEForwardDeliveryProgress()
    let account = NEAccountContext.accountId
    let steps = items.map { "message." + $0.id }
    progress.run(to: conversationIds, comment: comment, bodySteps: steps, sendBody: { target, step in
      let id = String(step.dropFirst("message.".count))
      guard let original = self.rawMessages[id] ?? self.searchRaw[id] else { return false }
      let forwarded = V2NIMMessageCreator.createForwardMessage(original)
      Self.clearForwardMetadata(forwarded)
      return await NEChatSender.sendMessage(forwarded, to: target)
    }, sendComment: { target, value in
      await NEChatSender.sendTextResult(value, to: target)
    }) { success in
      if account == NEAccountContext.accountId { NEToast.show(NEL10n.text(success ? "chat_forwarded" : "chat_forward_failed")) }
      completion?(success)
    }
  }

  public func forward(_ item: NEChatMessageItem, to conversationIds: [String]) {
    forward([item], to: conversationIds)
  }

  /// Previews can reuse media download logic without starting chat listeners or marking messages read.
  public func cachePreviewMessages(_ values: [V2NIMMessage]) {
    for value in values where value.conversationId == conversationId {
      cacheRawMessages([value])
    }
  }

  public func voiceToText(_ item: NEChatMessageItem) {
    guard let message = rawMessages[item.id],
          let audio = message.attachment as? V2NIMMessageAudioAttachment else {
      return
    }
    let params = V2NIMVoiceToTextParams()
    params.voicePath = audio.path ?? ""
    params.voiceUrl = audio.url ?? ""
    params.duration = TimeInterval(audio.duration)
    params.mimeType = "audio/aac"
    NIMSDK.shared().v2MessageService.voice(toText: params) { [weak self] text in
      Task { @MainActor in self?.translations[item.id] = text }
    } failure: { _ in
      NEToast.show(NEL10n.text("chat_voice_failed"))
    }
  }

  public func react(_ item: NEChatMessageItem, index: Int) {
    guard !isReceivedReactionReadOnly(messageId: item.id, index: index, accountId: NEAccountContext.accountId) else {
      NEToast.show(NEL10n.text("reaction_read_only"))
      return
    }
    guard let message = rawMessages[item.id], !reactingMessageIds.contains(item.id) else { return }
    reactingMessageIds.insert(item.id)
    let previous = quickComments[item.id] ?? []
    let previousOwn = ownQuickComments[item.id] ?? []
    let removing = previousOwn.contains(index)
    let account = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    let visit = quickCommentsVisit
    quickCommentsRequest = UUID()
    if removing {
      if let offset = quickComments[item.id]?.firstIndex(of: index) {
        quickComments[item.id]?.remove(at: offset)
      }
      ownQuickComments[item.id]?.remove(index)
    } else {
      quickComments[item.id, default: []].append(index)
      ownQuickComments[item.id, default: []].insert(index)
    }
    let success: () -> Void = { [weak self] in
      Task { @MainActor in
        guard let self, self.quickCommentsVisit == visit, NEAccountContext.accountId == account, NEAccountContext.generation == accountGeneration else { return }
        self.reactingMessageIds.remove(item.id)
        self.loadQuickComments()
      }
    }
    let failure: (V2NIMError) -> Void = { [weak self] _ in
      Task { @MainActor in
        guard let self, self.quickCommentsVisit == visit, NEAccountContext.accountId == account, NEAccountContext.generation == accountGeneration else { return }
        self.reactingMessageIds.remove(item.id)
        self.quickComments[item.id] = previous
        self.ownQuickComments[item.id] = previousOwn
        self.loadQuickComments()
        NEToast.show(NEL10n.text("common_failed"))
      }
    }
    if removing {
      NIMSDK.shared().v2MessageService.removeQuickComment(message, index: index, serverExtension: "", success: success, failure: failure)
    } else {
      let pushConfig = V2NIMMessageQuickCommentPushConfig()
      NIMSDK.shared().v2MessageService.addQuickComment(message, index: index, serverExtension: "", pushConfig: pushConfig, success: success, failure: failure)
    }
  }

  public func collect(_ item: NEChatMessageItem) {
    guard let original = rawMessages[item.id],
          let serialized = V2NIMMessageConverter.messageSerialization(original),
          let copy = V2NIMMessageConverter.messageDeserialization(serialized) else {
      NEToast.show(NEL10n.text("common_failed"))
      return
    }
    // Preserve the original collection payload and media attachment.
    if let bytes = copy.serverExtension?.data(using: .utf8),
       var extensionData = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] {
      extensionData.removeValue(forKey: "yxAitMsg")
      if let cleaned = try? JSONSerialization.data(withJSONObject: extensionData) {
        copy.serverExtension = String(data: cleaned, encoding: .utf8)
      }
    }
    guard let message = V2NIMMessageConverter.messageSerialization(copy) else { return }
    let params = V2NIMAddCollectionParams()
    params.collectionType = Int32(original.messageType.rawValue + 1000)
    params.uniqueId = original.messageServerId
    let payload: [String: Any] = [
      "message": message,
      "conversationName": conversationId.split(separator: "|").last.map(String.init) ?? "",
      "senderName": item.senderId,
      "text": Self.summary(item),
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: payload),
          let json = String(data: data, encoding: .utf8) else { return }
    params.collectionData = json
    params.serverExtension = ""
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    collectionAdder(params) { success in
      Task { @MainActor in
        guard accountId == NEAccountContext.accountId,
              accountGeneration == NEAccountContext.generation else { return }
        NEToast.show(NEL10n.text(success ? "chat_collected" : "common_failed"))
      }
    }
  }

  public func unpin(_ item: NEChatMessageItem) { setPin(item, pinned: false) }

  public func isPinned(_ item: NEChatMessageItem) -> Bool { pinned.contains { $0.id == item.id } }

  public func pin(_ item: NEChatMessageItem) { setPin(item, pinned: true) }

  private func setPin(_ item: NEChatMessageItem, pinned: Bool) {
    guard NENetworkMonitor.shared.isConnected else { NEToast.show(NEL10n.text("network_error")); return }
    guard let message = rawMessages[item.id], mutationIds.insert("pin." + item.id).inserted else { return }
    let account = NEAccountContext.accountId
    let success: () -> Void = { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        self.mutationIds.remove("pin." + item.id)
        guard account == NEAccountContext.accountId else { return }
        if pinned { NEToast.show(NEL10n.text("chat_pinned_toast")) }
        self.loadPinned()
      }
    }
    let failure: (V2NIMError) -> Void = { [weak self] _ in
      Task { @MainActor in
        self?.mutationIds.remove("pin." + item.id)
        if account == NEAccountContext.accountId { NEToast.show(NEL10n.text("common_failed")) }
      }
    }
    if pinned { NIMSDK.shared().v2MessageService.pinMessage(message, serverExtension: "", success: success, failure: failure) }
    else { NIMSDK.shared().v2MessageService.unpinMessage(message, serverExtension: "", success: success, failure: failure) }
  }

  public func translate(_ item: NEChatMessageItem, targetLanguage: String) {
    guard !item.text.isEmpty, mutationIds.insert("translate." + item.id).inserted else { return }
    let account = NEAccountContext.accountId
    let params = V2NIMTextTranslateParams()
    params.text = item.text
    params.targetLanguage = targetLanguage
    NIMSDK.shared().v2MessageService.translateText(params) { [weak self] result in
      Task { @MainActor in
        guard let self else { return }
        self.mutationIds.remove("translate." + item.id)
        guard account == NEAccountContext.accountId else { return }
        if let text = result.translatedText, !text.isEmpty { self.translations[item.id] = text }
        else { NEToast.show(NEL10n.text("common_failed")) }
      }
    } failure: { [weak self] _ in
      Task { @MainActor in
        self?.mutationIds.remove("translate." + item.id)
        if account == NEAccountContext.accountId { NEToast.show(NEL10n.text("common_failed")) }
      }
    }
  }

  public func loadPinned() {
    let request = UUID()
    pinnedRequest = request
    let account = NEAccountContext.accountId
    isLoadingPinned = true
    pinnedLoadFailed = false
    func fail() {
      Task { @MainActor [weak self] in
        guard let self, self.pinnedRequest == request, account == NEAccountContext.accountId else { return }
        self.isLoadingPinned = false
        self.pinnedLoadFailed = true
      }
    }
    NIMSDK.shared().v2MessageService.getPinnedMessageList(conversationId) { [weak self] pins in
      let refers = pins.compactMap { $0.messageRefer }
      guard !refers.isEmpty else {
        Task { @MainActor in
          guard let self, self.pinnedRequest == request, account == NEAccountContext.accountId else { return }
          self.pinned = []
          self.isLoadingPinned = false
        }
        return
      }
      NIMSDK.shared().v2MessageService.getMessageList(by: refers) { messages in
        Task { @MainActor in
          guard let self, self.pinnedRequest == request, account == NEAccountContext.accountId else { return }
          self.applyPinnedSnapshot(pins, messages: messages)
          self.isLoadingPinned = false
        }
      } failure: { _ in fail() }
    } failure: { _ in fail() }
  }

  func applyPinnedSnapshot(_ pins: [V2NIMMessagePin], messages: [V2NIMMessage]) {
    let visible = messages.filter { $0.conversationId == conversationId && isVisibleRaw($0) }
    cachePreviewMessages(visible)
    // Mark order is owned by the pin record, rather than by the original
    // message timestamp. A message can be marked long after it was sent.
    // Index both client and server references because SDK responses may use
    // either identity for the same message.
    var pinCreateTimes: [String: TimeInterval] = [:]
    for pin in pins {
      guard let reference = pin.messageRefer else { continue }
      for id in Self.identifiers(reference) {
        pinCreateTimes[id] = max(pinCreateTimes[id] ?? pin.createTime, pin.createTime)
      }
    }
    let matched = visible.compactMap { raw -> (item: NEChatMessageItem, pinCreateTime: TimeInterval)? in
      guard let pinTime = Self.identifiers(raw).compactMap({ pinCreateTimes[$0] }).max() else { return nil }
      return (Self.map(raw), pinTime)
    }
    pinned = matched.sorted {
      if $0.pinCreateTime != $1.pinCreateTime { return $0.pinCreateTime > $1.pinCreateTime }
      return $0.item.id < $1.item.id
    }.map(\.item)
    pinnedOperators = Self.pinOperatorMap(pins, messages: visible)
  }

  /// Received messages can have a client ID while an imported pin refers only to its server ID.
  static func pinOperatorMap(_ pins: [V2NIMMessagePin], messages: [V2NIMMessage]) -> [String: String] {
    var byReference: [String: String] = [:]
    for pin in pins.sorted(by: { $0.updateTime < $1.updateTime }) {
      guard let reference = pin.messageRefer else { continue }
      for id in Self.identifiers(reference) {
        byReference[id] = pin.operatorId
      }
    }
    var result: [String: String] = [:]
    for message in messages {
      guard let id = identifier(message), !id.isEmpty else { continue }
      if let actor = Self.identifiers(message).compactMap({ byReference[$0] }).first, !actor.isEmpty {
        result[id] = actor
      }
    }
    return result
  }

  public func loadReadDetail(_ item: NEChatMessageItem, memberAccountIds: Set<String>) {
    loadReadDetail(messageId: item.id, memberAccountIds: memberAccountIds)
  }

  func beginReadDetail(messageId: String, memberAccountIds: Set<String>) -> NEReadDetailRequest {
    let request = NEReadDetailRequest(id: UUID(), accountId: NEAccountContext.accountId, accountGeneration: NEAccountContext.generation,
                                      messageId: messageId, memberAccountIds: memberAccountIds)
    readDetailRequest = request
    readDetailRead = []
    readDetailUnread = []
    readDetailState = .loading
    return request
  }

  @discardableResult
  func completeReadDetail(_ request: NEReadDetailRequest, read: [String]?, unread: [String]?) -> Bool {
    guard readDetailRequest == request, readDetailState == .loading,
          request.accountId == NEAccountContext.accountId, request.accountGeneration == NEAccountContext.generation else { return false }
    if let read, let unread {
      readDetailRead = read
      readDetailUnread = unread
      readDetailState = .loaded
    } else {
      readDetailRead = []
      readDetailUnread = []
      readDetailState = .failed
    }
    return true
  }

  private func loadReadDetail(messageId: String, memberAccountIds: Set<String>) {
    let request = beginReadDetail(messageId: messageId, memberAccountIds: memberAccountIds)
    guard let message = rawMessages[messageId] else {
      completeReadDetail(request, read: nil, unread: nil)
      return
    }
    readDetailFetcher(message, memberAccountIds) { [weak self] read, unread in
      Task { @MainActor in self?.completeReadDetail(request, read: read, unread: unread) }
    }
  }

  public func retryReadDetail() {
    guard readDetailState == .failed, let request = readDetailRequest,
          request.accountId == NEAccountContext.accountId else { return }
    loadReadDetail(messageId: request.messageId, memberAccountIds: request.memberAccountIds)
  }

  public func cancelReadDetail() {
    readDetailRequest = nil
    readDetailRead = []
    readDetailUnread = []
    readDetailState = .idle
  }

  public func hideTranslation(_ item: NEChatMessageItem) {
    translations[item.id] = nil
  }

  public func isRead(_ item: NEChatMessageItem) -> Bool {
    readMap[item.id] ?? false
  }

  /// Import and validation finish before the first SDK call. Submission preserves
  /// local selection order; network completion is independent for each message.
  public func sendMedia(_ batch: NEChatMediaBatch) throws {
    guard let accountId = NEAccountContext.accountId,
          accountId == batch.accountId, conversationId == batch.conversationId else {
      throw NEChatMediaError.contextChanged
    }
    // Enforce the current composer mode before adoption, local placeholders or
    // SDK dispatch, including callers which prepared an ordinary batch earlier.
    try NEChatMediaSelectionPolicy.validateSelection(batch.items.map(\.kind), isReply: replyTo != nil)
    if let replyTo, rawMessages[replyTo.id] == nil { throw NEChatMediaError.invalidState }
    let media = try batch.adopt(accountId: accountId, conversationId: conversationId)
    for (index, item) in media.enumerated() {
      let message = Self.makeMediaMessage(item)
      let localId = "local-\(UUID().uuidString)"
      messages.append(NEChatMessageItem(
        id: localId,
        text: NEL10n.text(item.kind == .image ? "msg_image" : "msg_video"),
        isSelf: true,
        senderId: "me",
        createTime: Date().timeIntervalSince1970,
        isFailed: false,
        isSending: true,
        kind: item.kind == .image ? .image : .video,
        imageURL: item.url,
        thumbURL: item.kind == .image ? item.url : nil,
        mediaSize: item.pixelSize,
        fileName: item.fileName,
        mediaFileExtension: item.url.pathExtension,
        fileSize: item.fileSize,
        duration: Self.displayDuration(milliseconds: Int(item.durationMilliseconds))
      ))
      dispatch(message, localId: localId, allowReply: index == 0)
    }
  }

  /// SDK construction shared by production submission and offline field tests.
  static func makeMediaMessage(_ media: NEPreparedChatMedia) -> V2NIMMessage {
    switch media.kind {
    case .image:
      return V2NIMMessageCreator.createImageMessage(media.url.path, name: media.fileName,
                                                    sceneName: nil, width: Int32(media.pixelSize.width), height: Int32(media.pixelSize.height))
    case .video:
      return V2NIMMessageCreator.createVideoMessage(media.url.path, name: media.fileName,
                                                    sceneName: nil, duration: media.durationMilliseconds,
                                                    width: Int32(media.pixelSize.width), height: Int32(media.pixelSize.height))
    }
  }

  public func sendImage(_ image: UIImage) {
    guard let data = image.jpegData(compressionQuality: 0.8) else { return }
    let path = FileManager.default.temporaryDirectory
      .appendingPathComponent("img-\(UUID().uuidString).jpg")
    do {
      try data.write(to: path)
    } catch {
      return
    }
    let message = V2NIMMessageCreator.createImageMessage(
      path.path,
      name: path.lastPathComponent,
      sceneName: nil,
      width: Int32(image.size.width),
      height: Int32(image.size.height)
    )
    let localId = "local-\(UUID().uuidString)"
    messages.append(
      NEChatMessageItem(
        id: localId,
        text: NEL10n.text("msg_image"),
        isSelf: true,
        senderId: "me",
        createTime: Date().timeIntervalSince1970,
        isFailed: false,
        isSending: true,
        kind: .image,
        imageURL: path,
        thumbURL: path,
        mediaSize: image.size
      )
    )
    dispatch(message, localId: localId)
  }

  public func sendFile(from url: URL) {
    let target: URL
    let accessing = url.startAccessingSecurityScopedResource()
    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
    do {
      target = try Self.copyAttachment(url)
    } catch {
      NEToast.show(NEL10n.text("common_failed"))
      return
    }
    let message = V2NIMMessageCreator.createFileMessage(
      target.path,
      name: target.lastPathComponent,
      sceneName: nil
    )
    let localId = "local-\(UUID().uuidString)"
    let size = (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value ?? 0
    messages.append(
      NEChatMessageItem(
        id: localId,
        text: target.lastPathComponent,
        isSelf: true,
        senderId: "me",
        createTime: Date().timeIntervalSince1970,
        isFailed: false,
        isSending: true,
        kind: .file,
        fileName: target.lastPathComponent,
        fileSize: size
      )
    )
    dispatch(message, localId: localId)
  }

  public func sendVideo(from url: URL) {
    let target: URL
    let accessing = url.startAccessingSecurityScopedResource()
    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
    do {
      target = try Self.copyAttachment(url)
    } catch {
      NEToast.show(NEL10n.text("common_failed"))
      return
    }
    let asset = AVURLAsset(url: target)
    let duration = Self.sdkDuration(seconds: CMTimeGetSeconds(asset.duration))
    let track = asset.tracks(withMediaType: .video).first
    let transformed = track.map { $0.naturalSize.applying($0.preferredTransform) } ?? .zero
    let size = transformed.width.isFinite && transformed.height.isFinite
      ? CGSize(width: abs(transformed.width), height: abs(transformed.height)) : .zero
    let message = V2NIMMessageCreator.createVideoMessage(
      target.path,
      name: target.lastPathComponent,
      sceneName: nil,
      duration: duration,
      width: Int32(clamping: Int(size.width)),
      height: Int32(clamping: Int(size.height))
    )
    let localId = "local-\(UUID().uuidString)"
    messages.append(
      NEChatMessageItem(
        id: localId,
        text: NEL10n.text("msg_video"),
        isSelf: true,
        senderId: "me",
        createTime: Date().timeIntervalSince1970,
        isFailed: false,
        isSending: true,
        kind: .video,
        imageURL: target,
        mediaSize: size,
        fileName: target.lastPathComponent,
        duration: Self.displayDuration(milliseconds: Int(duration))
      )
    )
    dispatch(message, localId: localId)
  }

  public func startRecording(completion: ((Bool) -> Void)? = nil) {
    stopAudio()
    cancelRecording()
    let request = UUID()
    recordingRequest = request
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    recordingEnvironment.requestPermission { [weak self] granted in
      guard granted else {
        DispatchQueue.main.async {
          guard let self, self.recordingRequest == request else { return }
          guard accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else { self.cancelRecording(); return }
          self.cancelRecording()
          NEToast.show(NEL10n.text("common_no_permission"))
          completion?(false)
        }
        return
      }
      DispatchQueue.main.async {
        guard let self, self.recordingRequest == request else { return }
        guard accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else { self.cancelRecording(); return }
        do {
          try self.recordingEnvironment.activateSession()
        } catch {
          guard self.recordingRequest == request else { return }
          self.cancelRecording()
          if accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation {
            NEToast.show(NEL10n.text("common_failed"))
            completion?(false)
          }
          return
        }
        guard self.recordingRequest == request else { return }
        guard accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else { self.cancelRecording(); return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("audio-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 16000,
                                       AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue]
        let recorder: NEAudioRecording
        do { recorder = try self.recordingEnvironment.makeRecorder(url, settings) }
        catch {
          try? FileManager.default.removeItem(at: url)
          guard self.recordingRequest == request else { return }
          self.cancelRecording()
          if accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation {
            NEToast.show(NEL10n.text("common_failed"))
            completion?(false)
          }
          return
        }
        guard self.recordingRequest == request, accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else {
          recorder.stop()
          try? FileManager.default.removeItem(at: recorder.url)
          return
        }
        self.recorder = recorder
        recorder.isMeteringEnabled = true
        let started = recorder.record()
        guard self.recordingRequest == request else { return }
        guard accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else { self.cancelRecording(); return }
        guard started else {
          self.cancelRecording()
          NEToast.show(NEL10n.text("common_failed"))
          completion?(false)
          return
        }
        self.isRecording = true
        self.recordingLevels = []
        self.recordingTimer?.invalidate()
        self.recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
          guard let self, let recorder = self.recorder, self.recordingRequest == request else { return }
          guard accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else { self.cancelRecording(); return }
          self.recordingDuration = recorder.currentTime
          recorder.updateMeters()
          guard self.recordingRequest == request else { return }
          guard accountId == NEAccountContext.accountId, accountGeneration == NEAccountContext.generation else { self.cancelRecording(); return }
          self.recordingLevels.append(NEAudioWaveform.normalizedLevel(decibels: recorder.averagePower(forChannel: 0)))
          if self.recordingLevels.count > 64 { self.recordingLevels.removeFirst() }
          if recorder.currentTime >= 60 { self.stopRecordingAndSend() }
        }
        completion?(true)
      }
    }
  }

  public func cancelRecording() {
    recordingRequest = nil
    isRecording = false
    recordingDuration = 0
    recordingTimer?.invalidate()
    recordingTimer = nil
    recordingLevels = []
    recorder?.stop()
    if let url = recorder?.url {
      try? FileManager.default.removeItem(at: url)
    }
    recorder = nil
  }

  public func stopRecordingAndSend() {
    recordingRequest = nil
    isRecording = false
    recordingTimer?.invalidate()
    recordingTimer = nil
    recordingLevels = []
    guard let recorder else { return }
    let duration = Self.sdkDuration(seconds: recorder.currentTime)
    recorder.stop()
    let url = recorder.url
    self.recorder = nil
    guard FileManager.default.fileExists(atPath: url.path) else { return }
    guard duration >= 1000 else {
      try? FileManager.default.removeItem(at: url)
      NEToast.show(NEL10n.text("chat_record_too_short"))
      return
    }
    let message = V2NIMMessageCreator.createAudioMessage(
      url.path,
      name: url.lastPathComponent,
      sceneName: nil,
      duration: duration
    )
    let localId = "local-\(UUID().uuidString)"
    messages.append(
      NEChatMessageItem(
        id: localId,
        text: NEL10n.text("msg_voice"),
        isSelf: true,
        senderId: "me",
        createTime: Date().timeIntervalSince1970,
        isFailed: false,
        isSending: true,
        kind: .audio,
        fileName: url.lastPathComponent,
        duration: Self.displayDuration(milliseconds: Int(duration))
      )
    )
    dispatch(message, localId: localId)
  }

  public func addMention(accountId: String, name: String) {
    var document = mentionDocument
    document.insertMention(accountId: accountId, name: name)
    mentionDocument = document
  }

  public func beginReply(_ item: NEChatMessageItem) {
    replyTo = item
  }

  public func simulatePeerTyping() {
    peerTyping = true
  }

  public func sendTyping(isTyping: Bool = true) {
    guard conversationType == .p2p else { return }
    if isTyping {
      if let last = lastTypingSent, Date().timeIntervalSince(last) < 3 { return }
      lastTypingSent = Date()
    } else {
      guard lastTypingSent != nil else { return }
      lastTypingSent = nil
    }
    NIMSDK.shared().v2NotificationService.sendCustomNotification(
      conversationId,
      content: isTyping ? "{\"typing\":1}" : "{\"typing\":0}",
      params: V2NIMSendCustomNotificationParams()
    ) {
      NSLog("[NEChatStore] typing sent")
    } failure: { _ in }
  }

  public func markRead() {
    guard canMarkRead else { return }
    let accountId = NEAccountContext.accountId
    NIMSDK.shared().v2LocalConversationService.markConversationRead(conversationId) { [weak self] timestamp in
      Task { @MainActor in
        guard let self, accountId == NEAccountContext.accountId else { return }
        NEMentionTracker.shared.clear(conversationId: self.conversationId, through: timestamp)
      }
    } failure: { _ in }
  }

  private func invalidateLatest() {
    latestRequest = UUID()
    if latestInFlight { isLoading = false }
    latestInFlight = false
  }

  private func isVisibleRaw(_ message: V2NIMMessage) -> Bool {
    if message.createTime <= clearedThroughTime { return false }
    return ![message.messageClientId, message.messageServerId].compactMap { $0 }.contains { suppressedMessageIds.contains($0) }
  }

  private func upsertLive(_ incoming: [V2NIMMessage]) {
    let current = incoming.filter { $0.conversationId == conversationId && isVisibleRaw($0) }
    guard !current.isEmpty else { return }
    invalidateLatest()
    let mapped = current.map(mapWindowMessage)
    for (raw, item) in zip(current, mapped) {
      cacheRawMessages([raw])
      if NEMentionTracker.validatedKind(text: item.text, serverExtension: raw.serverExtension,
                                        accountId: NEAccountContext.accountId ?? "") == nil {
        let ids = Set([raw.messageClientId, raw.messageServerId].compactMap { $0 })
        pendingMentionNavigation.removeAll { ids.contains($0.messageId) || ids.contains($0.serverMessageId ?? "") }
      }
    }
    prefetchAudio(current)
    messages = Self.mergedWindow(existing: messages, incoming: mapped,
                                 suppressedIds: suppressedMessageIds, recalled: recalledMessages, clearedThrough: clearedThroughTime)
    refreshReplyPreviews()
  }

  private func removeMessage(_ raw: V2NIMMessage, recalled: Bool) {
    let reference = V2NIMMessageRefer()
    reference.messageClientId = raw.messageClientId
    reference.messageServerId = raw.messageServerId
    reference.conversationId = raw.conversationId
    removeReference(reference, recalled: recalled)
  }

  private func removeReference(_ reference: V2NIMMessageRefer, recalled: Bool) {
    guard reference.conversationId == conversationId else { return }
    invalidateLatest()
    var ids = Set(Self.identifiers(reference))
    for (key, raw) in rawMessages where ids.contains(key) || ids.contains(raw.messageClientId ?? "") || ids.contains(raw.messageServerId ?? "") {
      ids.insert(key)
      if let id = Self.identifier(raw) { ids.insert(id) }
    }
    suppressedMessageIds.formUnion(ids)
    pendingMentionNavigation.removeAll { ids.contains($0.messageId) || ids.contains($0.serverMessageId ?? "") }
    if recalled {
      for item in messages where ids.contains(item.id) {
        recalledMessages[item.id] = Self.recalledProjection(item, existing: recalledMessages[item.id],
                                                            serializedOriginal: rawMessages[item.id].flatMap(V2NIMMessageConverter.messageSerialization))
      }
    } else {
      for id in ids { recalledMessages[id] = nil }
    }
    persistReeditSnapshots()
    for id in ids { rawMessages[id] = nil; searchRaw[id] = nil }
    messages = Self.mergedWindow(existing: messages, incoming: [], suppressedIds: suppressedMessageIds,
                                 recalled: recalledMessages, clearedThrough: clearedThroughTime)
    pinned.removeAll { ids.contains($0.id) }
    refreshReplyPreviews(resolveMissing: false)
  }

  static func replyReference(_ message: V2NIMMessage) -> V2NIMMessageRefer? {
    if let reference = message.threadReply, Self.isRealReplyReference(reference) { return reference }
    for source in [message.serverExtension, message.localExtension] {
      guard let bytes = source?.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
            let reply = json["yxReplyMsg"] as? [String: Any] else { continue }
      let reference = V2NIMMessageRefer()
      reference.messageClientId = reply["idClient"] as? String
      reference.messageServerId = reply["idServer"] as? String
      guard reference.messageClientId != nil || reference.messageServerId != nil else { continue }
      reference.senderId = reply["from"] as? String
      reference.receiverId = reply["receiverId"] as? String
      reference.conversationId = reply["to"] as? String ?? message.conversationId
      reference.createTime = (reply["time"] as? Double ?? 0) / 1000
      reference.conversationType = V2NIMConversationType(rawValue: reply["scene"] as? Int ?? message.conversationType.rawValue) ?? message.conversationType
      if Self.isRealReplyReference(reference) { return reference }
    }
    return nil
  }

  private static func isRealReplyReference(_ reference: V2NIMMessageRefer) -> Bool {
    identifier(reference) != nil && reference.senderId?.isEmpty == false && reference.createTime > 0
  }

  private func refreshReplyPreviews(resolveMissing: Bool = true) {
    var missing: [String: V2NIMMessageRefer] = [:]
    messages = messages.map { item in
      guard !item.replyMessageId.isEmpty else { return item }
      if let target = rawMessages[item.replyMessageId] ?? searchRaw[item.replyMessageId] {
        let preview = Self.map(target)
        return item.withReply(senderId: item.replySenderId, messageId: item.replyMessageId, text: Self.summary(preview),
                              thumbnailURL: Self.replyThumbnail(preview), kind: preview.kind)
      }
      if let raw = rawMessages[item.id], let reference = Self.replyReference(raw) { missing[item.replyMessageId] = reference }
      return item
    }
    guard resolveMissing, !missing.isEmpty else { return }
    NIMSDK.shared().v2MessageService.getMessageList(by: Array(missing.values)) { [weak self] result in
      Task { @MainActor in
        guard let self else { return }
        for message in result where message.conversationId == self.conversationId && self.isVisibleRaw(message) {
          if let id = message.messageClientId { self.rawMessages[id] = message }
          if let id = message.messageServerId { self.rawMessages[id] = message }
        }
        self.refreshReplyPreviews(resolveMissing: false)
      }
    } failure: { _ in }
  }

  static func clearForwardMetadata(_ message: V2NIMMessage) {
    guard let data = message.serverExtension?.data(using: .utf8),
          var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
    json.removeValue(forKey: "yxAitMsg")
    json.removeValue(forKey: "yxReplyMsg")
    if let result = try? JSONSerialization.data(withJSONObject: json) {
      message.serverExtension = String(data: result, encoding: .utf8)
    }
  }

  /// Populate existing outgoing messages after every history-window load.
  /// The SDK header gives no documented getTeamMessageReceipts maximum;
  /// 50 is a conservative request size, not an asserted SDK limit.
  private func refreshReadReceipts(loaded: [V2NIMMessage]) {
    let outgoing = loaded.filter { $0.isSelf && isVisibleRaw($0) }
    guard !outgoing.isEmpty else { return }
    let generation = windowGeneration
    if conversationType == .p2p {
      for raw in outgoing {
        guard let id = Self.identifier(raw) else { continue }
        readMap[id] = readMap[id] == true || raw.createTime <= latestP2PReadTime
          || NIMSDK.shared().v2MessageService.isPeerRead(raw)
      }
      NIMSDK.shared().v2MessageService.getP2PMessageReceipt(conversationId) { [weak self] receipt in
        Task { @MainActor in
          guard let self, self.windowGeneration == generation else { return }
          self.onReceive([receipt])
        }
      } failure: { _ in }
      return
    }
    for batch in Self.receiptBatches(outgoing) {
      let token = UUID()
      let ids = Set(batch.flatMap { [$0.messageClientId, $0.messageServerId].compactMap { $0 }.filter { !$0.isEmpty } })
      let revisions = Dictionary(uniqueKeysWithValues: ids.map { ($0, receiptRevisions[$0] ?? 0) })
      for id in ids { receiptRequestTokens[id] = token }
      NIMSDK.shared().v2MessageService.getTeamMessageReceipts(batch) { [weak self] receipts in
        Task { @MainActor in
          guard let self, self.windowGeneration == generation else { return }
          let current = receipts.filter { receipt in
            guard let id = receipt.messageClientId ?? receipt.messageServerId else { return false }
            return Self.receiptSnapshotIsCurrent(requestToken: token, currentToken: self.receiptRequestTokens[id],
                                                 requestedRevision: revisions[id], currentRevision: self.receiptRevisions[id] ?? 0)
          }
          self.onReceive(current)
        }
      } failure: { _ in }
    }
  }

  private func sendReadReceipts(_ loaded: [V2NIMMessage]) {
    guard isConversationVisible, NESettingsStore.shared.readReceiptsEnabled else { return }
    let incoming = loaded.filter { raw in
      guard !raw.isSelf, Self.map(raw).kind != .call else { return false }
      return conversationType == .p2p || raw.messageConfig?.readReceiptEnabled == true
    }
    if conversationType == .p2p {
      guard let latest = incoming.max(by: { $0.createTime < $1.createTime }) else { return }
      NIMSDK.shared().v2MessageService.sendP2PMessageReceipt(latest, success: nil, failure: nil)
    } else {
      for start in stride(from: 0, to: incoming.count, by: 50) {
        let batch = Array(incoming[start..<min(start + 50, incoming.count)])
        NIMSDK.shared().v2MessageService.sendTeamMessageReceipts(batch, success: nil, failure: nil)
      }
    }
  }

  static func notificationContent(_ notification: V2NIMMessageNotificationAttachment, senderName: String,
                                  senderAccountId: String = "",
                                  nameForAccount: ((String) -> String)? = nil) -> NEChatNoticeText {
    let currentAccount = NEAccountContext.accountId
    func isCurrentAccount(_ accountId: String) -> Bool {
      !accountId.isEmpty && accountId == currentAccount
    }
    let actor = NEChatNoticeText.nickname(isCurrentAccount(senderAccountId) ? NEL10n.text("notice_you") : senderName)
    let targets = NEChatNoticeText.joined((notification.targetIds ?? []).map {
      .nickname(isCurrentAccount($0) ? NEL10n.text("notice_you") : (nameForAccount?($0) ?? $0))
    }, separator: ", ")
    switch Int(notification.type.rawValue) {
    case 0, 401: return .localized("sys_invite", arguments: [actor, targets])
    case 1, 402: return .localized("sys_kick", arguments: [actor, targets])
    case 2, 403: return .localized("sys_leave", arguments: [actor])
    case 3, 404: return .localized("sys_update")
    case 4, 405: return .localized("sys_dismiss", arguments: [actor])
    case 5, 410: return targets.text.isEmpty ? .localized("sys_join", arguments: [actor]) : .localized("sys_apply", arguments: [targets])
    case 6, 406: return .localized("sys_transfer", arguments: [actor, targets])
    case 7, 407: return .localized("sys_add_manager", arguments: [targets.text.isEmpty ? actor : targets])
    case 8, 408: return .localized("sys_remove_manager", arguments: [targets.text.isEmpty ? actor : targets])
    case 9, 411: return .localized("sys_invite_accept", arguments: [actor])
    case 10, 409:
      return .localized(notification.chatBanned ? "sys_mute" : "sys_unmute",
                        arguments: [targets.text.isEmpty ? actor : targets])
    default: return .localized("sys_unknown")
    }
  }

  static func identifiers(_ reference: V2NIMMessageRefer) -> [String] {
    [reference.messageClientId, reference.messageServerId].compactMap { $0 }
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && $0 != "0" }
  }

  static func identifier(_ reference: V2NIMMessageRefer) -> String? {
    identifiers(reference).first
  }

  static func map(_ message: V2NIMMessage) -> NEChatMessageItem {
    let id = identifier(message) ?? UUID().uuidString
    let file = message.attachment as? V2NIMMessageFileAttachment
    var kind: NEChatMessageKind = .other
    var duration = 0
    switch message.messageType.rawValue {
    case 0: kind = .text
    case 1: kind = .image
    case 2: kind = .audio
    case 3: kind = .video
    case 5: kind = .notification
    case 6: kind = .file
    case 7: kind = .call
    case 10: kind = .tip
    case 12: kind = .call
    case 100:
      let custom = message.attachment
      kind = mergedAttachment(custom?.raw ?? "", subType: Int(message.subType)) != nil ? .mergedForward : .custom
    default: kind = .other
    }
    if let audio = message.attachment as? V2NIMMessageAudioAttachment {
      duration = displayDuration(milliseconds: Int(audio.duration))
    } else if let video = message.attachment as? V2NIMMessageVideoAttachment {
      duration = displayDuration(milliseconds: Int(video.duration))
    }
    var thumbURL: URL?
    if message.messageType == .MESSAGE_TYPE_IMAGE,
       let image = message.attachment as? V2NIMMessageImageAttachment,
       let raw = image.url {
      let format = (image.ext ?? "").trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines)).lowercased()
      thumbURL = URL(string: ["jpg", "jpeg", "jpe"].contains(format)
        ? V2NIMStorageUtil.imageThumbUrl(raw, thumbSize: 300) : raw)
    } else if message.messageType == .MESSAGE_TYPE_VIDEO,
              let video = message.attachment as? V2NIMMessageVideoAttachment,
              let raw = video.url {
      thumbURL = URL(string: V2NIMStorageUtil.videoCoverUrl(raw, offset: 0))
    }
    var displayText = message.text ?? ""
    var noticeNicknameRanges: [NSRange] = []
    let call = message.attachment as? V2NIMMessageCallAttachment
    if kind == .call {
      if let call {
        duration = max(0, call.durations.first(where: { $0.accountId == message.senderId })?.duration ?? 0)
        displayText = Self.callText(status: call.status, duration: duration)
      } else if displayText.isEmpty {
        displayText = NEL10n.text("msg_call")
      }
    }
    if message.messageType.rawValue == 100,
       let custom = message.attachment,
       let richText = Self.richText(custom.raw) {
      kind = .text
      displayText = richText
    }
    if message.messageType == .MESSAGE_TYPE_NOTIFICATION,
       let notification = message.attachment as? V2NIMMessageNotificationAttachment {
      let profiles = NEProfileResolver.shared
      let content = notificationContent(notification, senderName: profiles.displayName(accountId: message.senderId ?? ""),
                                        senderAccountId: message.senderId ?? "",
                                        nameForAccount: { profiles.displayName(accountId: $0) })
      displayText = content.text
      noticeNicknameRanges = content.nicknameRanges
    } else if displayText.isEmpty, message.messageType == .MESSAGE_TYPE_TIP {
      displayText = NEL10n.text("sys_unknown")
    }
    let reply = Self.replyReference(message)
    let merge = message.attachment.flatMap { Self.mergedAttachment($0.raw, subType: Int(message.subType)) }
    return NEChatMessageItem(
      id: id,
      text: displayText,
      isSelf: message.isSelf,
      senderId: message.senderId ?? "",
      createTime: message.createTime,
      isFailed: message.sendingState == .MESSAGE_SENDING_STATE_FAILED,
      isSending: message.sendingState == .MESSAGE_SENDING_STATE_SENDING
        || (message.isSelf && message.sendingState == .MESSAGE_SENDING_STATE_UNKNOWN),
      kind: kind,
      imageURL: {
        if let path = file?.path, FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        return file?.url.flatMap(URL.init(string:))
      }(),
      thumbURL: thumbURL,
      mediaSize: {
        if let image = message.attachment as? V2NIMMessageImageAttachment {
          return CGSize(width: Int(image.width), height: Int(image.height))
        }
        if let video = message.attachment as? V2NIMMessageVideoAttachment {
          return CGSize(width: video.width, height: video.height)
        }
        return .zero
      }(),
      fileName: file?.name ?? "",
      mediaFileExtension: file?.ext ?? "",
      fileSize: Int64(file?.size ?? 0),
      duration: duration,
      replySenderId: reply?.senderId ?? "",
      replyMessageId: reply.flatMap(Self.identifier) ?? "",
      replyText: reply == nil ? "" : NEL10n.text("chat_reply_unavailable"),
      mergeURL: (merge?["url"] as? String).flatMap(URL.init(string:)),
      mergeMD5: merge?["md5"] as? String,
      mergedTitle: merge?["sessionName"] as? String ?? "",
      mergedSummaries: (merge?["abstracts"] as? [[String: Any]] ?? []).prefix(4).map { entry in
        let nickname = entry["senderNick"] as? String ?? ""
        let account = entry["userAccId"] as? String ?? ""
        let name = nickname.isEmpty ? NEProfileResolver.shared.displayName(accountId: account) : nickname
        let content = entry["content"] as? String ?? ""
        return [name, content].filter { !$0.isEmpty }.joined(separator: ": ")
      },
      callIsVideo: call?.type == 2,
      callStatusRaw: call?.status ?? 0,
      mentions: kind == .text ? NEMentionDocument.parseTokens(text: displayText, serverExtension: message.serverExtension) : [],
      readReceiptEnabled: message.messageConfig?.readReceiptEnabled,
      isGroupCreationNotice: kind == .tip && NEGroupCreationNotice.matches(message.localExtension),
      noticeNicknameRanges: noticeNicknameRanges,
      sendErrorCode: message.messageStatus.errorCode
    )
  }

  public static func summary(_ item: NEChatMessageItem) -> String {
    if !item.text.isEmpty { return item.text }
    switch item.kind {
    case .image: return NEL10n.text("msg_image")
    case .audio: return NEL10n.text("msg_voice")
    case .video: return NEL10n.text("msg_video")
    case .file: return item.fileName.isEmpty ? NEL10n.text("msg_file") : item.fileName
    case .call: return NEL10n.text("msg_call")
    case .mergedForward: return NEL10n.text("chat_history")
    case .notification: return NEL10n.text("msg_notification")
    case .tip: return NEL10n.text("msg_tip")
    default: return NEL10n.text("msg_custom")
    }
  }

  static func callText(status: Int, duration: Int) -> String {
    switch status {
    case 1:
      let seconds = max(0, duration)
      let formatted = String(format: "%02d:%02d", seconds / 60, seconds % 60)
      return NEL10n.text("chat_call_complete") + " " + formatted
    case 2: return NEL10n.text("chat_call_canceled")
    case 3: return NEL10n.text("chat_call_rejected")
    case 4: return NEL10n.text("chat_call_timeout")
    case 5: return NEL10n.text("chat_call_busy")
    default: return NEL10n.text("msg_call")
    }
  }

  static func copyAttachment(_ source: URL) throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let destination = directory.appendingPathComponent(source.lastPathComponent)
    try FileManager.default.copyItem(at: source, to: destination)
    return destination
  }

  static func typingValue(_ content: String?) -> Bool? {
    if content == "typing" { return true }
    guard let bytes = content?.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
          let value = json["typing"] else { return nil }
    if let number = value as? NSNumber { return number.boolValue }
    if let string = value as? String { return string == "1" || string.lowercased() == "true" }
    return nil
  }

  static func receiptBatches<T>(_ items: [T]) -> [[T]] {
    stride(from: 0, to: items.count, by: 50).map { start in Array(items[start..<min(start + 50, items.count)]) }
  }

  static func receiptSnapshotIsCurrent(requestToken: UUID, currentToken: UUID?, requestedRevision: UInt64?, currentRevision: UInt64) -> Bool {
    requestToken == currentToken && requestedRevision == currentRevision
  }

  static func sdkDuration(seconds: TimeInterval) -> Int32 {
    guard seconds.isFinite, seconds > 0 else { return 0 }
    return Int32(min((seconds * 1000).rounded(), Double(Int32.max)))
  }

  static func displayDuration(milliseconds: Int) -> Int {
    guard milliseconds > 0 else { return 0 }
    return max(1, Int((Double(milliseconds) / 1000).rounded()))
  }

  static func mergedWindow(existing: [NEChatMessageItem], incoming: [NEChatMessageItem],
                           suppressedIds: Set<String> = [], recalled: [String: NEChatMessageItem] = [:], clearedThrough: TimeInterval = -1) -> [NEChatMessageItem] {
    var ordered = uniqueMessages(existing + incoming)
    let newer = Dictionary(incoming.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
    ordered = ordered.compactMap { item in
      guard item.id.hasPrefix("local-") || item.createTime > clearedThrough else { return nil }
      if let replacement = recalled[item.id] { return replacement }
      guard !suppressedIds.contains(item.id) else { return nil }
      return newer[item.id] ?? item
    }
    return ordered.enumerated().sorted {
      $0.element.createTime == $1.element.createTime ? $0.offset < $1.offset : $0.element.createTime < $1.element.createTime
    }.map(\.element)
  }

  static func uniqueMessages(_ items: [NEChatMessageItem]) -> [NEChatMessageItem] {
    var seen = Set<String>()
    return items.filter { seen.insert($0.id).inserted }
  }

  /// Accept the supported wire format and the early flat attachment.
  static func richText(_ raw: String) -> String? {
    guard let bytes = raw.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
          (json["type"] as? Int) == 102,
          let data = json["data"] as? [String: Any],
          let title = data["title"] as? String else { return nil }
    let body = data["body"] as? String ?? ""
    return [title, body].filter { !$0.isEmpty }.joined(separator: "\n")
  }

  static func mergedAttachment(_ raw: String, subType: Int) -> [String: Any]? {
    guard let bytes = raw.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
          subType == 101 || (json["type"] as? Int) == 101 else { return nil }
    return (json["data"] as? [String: Any]) ?? json
  }

}

extension NEChatStore: V2NIMMessageListener {
  public func onSend(_ message: V2NIMMessage) {
    guard message.conversationId == conversationId else { return }
    if pendingLocalMessage(matching: message) != nil { return }
    upsertLive([message])
  }

  public func onReceive(_ messages: [V2NIMMessage]) {
    let incoming = messages.filter { $0.conversationId == conversationId }
    guard !incoming.isEmpty else { return }
    upsertLive(incoming)
    sendReadReceipts(incoming)
    markRead()
    loadQuickComments()
  }

  public func onReceiveMessagesModified(_ messages: [V2NIMMessage]) {
    let current = messages.filter { $0.conversationId == conversationId }
    guard !current.isEmpty else { return }
    upsertLive(current)
    loadQuickComments()
  }

  public func onMessageRevokeNotifications(_ notifications: [V2NIMMessageRevokeNotification]) {
    for notification in notifications {
      if let reference = notification.messageRefer { removeReference(reference, recalled: true) }
    }
  }

  public func onMessageDeletedNotifications(_ notifications: [V2NIMMessageDeletedNotification]) {
    for notification in notifications { removeReference(notification.messageRefer, recalled: false) }
  }

  public func onClearHistoryNotifications(_ notifications: [V2NIMClearHistoryNotification]) {
    for notification in notifications where notification.conversationId == conversationId {
      invalidateLatest()
      windowGeneration = UUID()
      clearedThroughTime = max(clearedThroughTime, notification.deleteTime)
      messages = Self.mergedWindow(existing: messages, incoming: [], suppressedIds: suppressedMessageIds,
                                   recalled: recalledMessages, clearedThrough: clearedThroughTime)
      rawMessages = rawMessages.filter { $0.value.createTime > clearedThroughTime }
      pinned.removeAll { $0.createTime <= clearedThroughTime }
      pendingMentionNavigation.removeAll { $0.createTime <= clearedThroughTime }
      hasMore = false
      isLoading = false
    }
  }

  public func onReceive(_ receipts: [V2NIMP2PMessageReadReceipt]) {
    guard let timestamp = receipts.filter({ $0.conversationId == conversationId }).map(\.timestamp).max() else { return }
    latestP2PReadTime = max(latestP2PReadTime, timestamp)
    for message in messages where message.isSelf && message.createTime <= latestP2PReadTime {
      readMap[message.id] = true
    }
  }

  public func onReceive(_ receipts: [V2NIMTeamMessageReadReceipt]) {
    for receipt in receipts where receipt.conversationId == conversationId {
      if let id = receipt.messageClientId ?? receipt.messageServerId {
        receiptRevision &+= 1
        for key in [receipt.messageClientId, receipt.messageServerId].compactMap({ $0 }) {
          receiptRevisions[key] = receiptRevision
        }
        readCounts[id] = max(0, receipt.readCount)
        readTotals[id] = max(0, receipt.readCount) + max(0, receipt.unreadCount)
      }
    }
  }

  public func onMessageQuickCommentNotification(_ notification: V2NIMMessageQuickCommentNotification) {
    guard notification.quickComment.messageRefer.conversationId == conversationId else { return }
    loadQuickComments()
  }

  public func onMessagePinNotification(_ pinNotification: V2NIMMessagePinNotification) {
    guard pinNotification.pin?.messageRefer?.conversationId == conversationId else { return }
    loadPinned()
  }
}


extension NEChatStore: V2NIMNotificationListener {
  public func onReceive(_ customNotifications: [V2NIMCustomNotification]) {
    guard conversationType == .p2p,
          let peerAccountId,
          let notification = customNotifications.last(where: { $0.senderId == peerAccountId && Self.typingValue($0.content) != nil }),
          let isTyping = Self.typingValue(notification.content) else {
      return
    }
    peerTyping = isTyping
    typingResetTask?.cancel()
    guard isTyping else { return }
    typingResetTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 4_000_000_000)
      guard !Task.isCancelled else { return }
      await MainActor.run { self?.peerTyping = false }
    }
  }

  public func onReceive(_ boradcastNotifications: [V2NIMBroadcastNotification]) {}
}

/// Prepares a video file for AVKit without making each preview page own SDK downloads.
/// SDK requests cannot be cancelled, so each visit owns a separate staging directory
/// and only its current account session may publish or commit the completed file.
@MainActor
final class NEVideoPreviewSource: ObservableObject {
  typealias Download = (URL, URL, @escaping (Result<URL, Error>) -> Void) -> Void

  @Published private(set) var resolvedURL: URL?
  @Published private(set) var isLoading = false
  @Published private(set) var failed = false

  private struct Request: Equatable, Sendable {
    let id: UUID
    let source: URL
    let accountId: String?
    let accountGeneration: UUID
    let directory: URL
    let stagingDirectory: URL
    let fileExtension: String
    let bypassCache: Bool
  }

  private let download: Download
  private let cacheRoot: URL
  private var request: Request?

  init(download: Download? = nil, cacheRoot: URL? = nil) {
    self.download = download ?? Self.downloadVideo
    self.cacheRoot = cacheRoot ?? (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory).appendingPathComponent("NEVideoPreview", isDirectory: true)
  }

  var isCurrentSession: Bool {
    guard let request else { return false }
    return request.accountId == NEAccountContext.accountId
      && request.accountGeneration == NEAccountContext.generation
  }

  func prepare(_ url: URL, bypassCache: Bool = false) {
    if !bypassCache, let request, request.source == url, isCurrentSession,
       isLoading || resolvedURL != nil { return }

    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    let directory = cacheRoot
      .appendingPathComponent(Self.digest(accountId.map { "account:" + $0 } ?? "anonymous"), isDirectory: true)
      .appendingPathComponent(Self.digest(url.absoluteString), isDirectory: true)
    let id = UUID()
    let value = Request(id: id, source: url, accountId: accountId, accountGeneration: accountGeneration,
                        directory: directory, stagingDirectory: directory.appendingPathComponent("staging-\(id.uuidString)", isDirectory: true),
                        fileExtension: Self.videoExtension(for: url), bypassCache: bypassCache)
    request = value
    resolvedURL = nil
    failed = false
    isLoading = true

    if url.isFileURL {
      guard Self.isReadableVideoFile(url) else { finishFailure(value); return }
      if Self.movieExtension(url.pathExtension) != nil {
        finishResolved(url, request: value)
        return
      }
    }

    if !bypassCache, let cached = Self.completedFile(in: directory) {
      finishResolved(cached, request: value)
      return
    }

    do {
      try FileManager.default.createDirectory(at: value.stagingDirectory, withIntermediateDirectories: true)
    } catch {
      finishFailure(value)
      return
    }

    if url.isFileURL {
      stageLocalFile(url, request: value)
    } else {
      let destination = value.stagingDirectory.appendingPathComponent("video").appendingPathExtension(value.fileExtension)
      download(url, destination) { [weak self] result in
        Task { @MainActor in
          guard let self else { Self.removeStaging(value); return }
          guard self.accepts(value) else { Self.removeStaging(value); return }
          switch result {
          case .success(let local):
            guard Self.isReadableVideoFile(local) else { self.finishFailure(value); return }
            if local.standardizedFileURL.deletingLastPathComponent() == value.stagingDirectory.standardizedFileURL {
              self.commit(local, request: value)
            } else {
              // Never move an SDK-owned path if a transport returns a different
              // location from the destination it was given.
              self.stageLocalFile(local, request: value)
            }
          case .failure:
            self.finishFailure(value)
          }
        }
      }
    }
  }

  /// Invalidates publication; the transport may still be writing its own staging file.
  func cancel() {
    request = nil
    isLoading = false
    resolvedURL = nil
    failed = false
  }

  func playbackFailed() {
    guard isCurrentSession else { return }
    isLoading = false
    resolvedURL = nil
    failed = true
  }

  private func accepts(_ value: Request) -> Bool {
    request == value && isLoading && isCurrentSession
  }

  private func stageLocalFile(_ local: URL, request value: Request) {
    Task { @MainActor [weak self] in
      let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
        do {
          let target = value.stagingDirectory.appendingPathComponent("video").appendingPathExtension(value.fileExtension)
          do { try FileManager.default.linkItem(at: local, to: target) }
          catch { try FileManager.default.copyItem(at: local, to: target) }
          return .success(target)
        } catch {
          return .failure(error)
        }
      }.value
      guard let self else { Self.removeStaging(value); return }
      guard self.accepts(value) else { Self.removeStaging(value); return }
      switch result {
      case .success(let staged): self.commit(staged, request: value)
      case .failure: self.finishFailure(value)
      }
    }
  }

  private func commit(_ staged: URL, request value: Request) {
    guard accepts(value) else { Self.removeStaging(value); return }
    guard Self.isReadableVideoFile(staged) else { finishFailure(value); return }
    if !value.bypassCache, let winner = Self.completedFile(in: value.directory) {
      Self.removeStaging(value)
      finishResolved(winner, request: value)
      return
    }
    do {
      let completed = value.directory.appendingPathComponent("completed-\(UUID().uuidString)")
        .appendingPathExtension(value.fileExtension)
      try FileManager.default.moveItem(at: staged, to: completed)
      try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: completed.path)
      Self.removeStaging(value)
      finishResolved(completed, request: value)
    } catch {
      finishFailure(value)
    }
  }

  private func finishResolved(_ url: URL, request value: Request) {
    guard accepts(value) else { Self.removeStaging(value); return }
    isLoading = false
    failed = false
    resolvedURL = url
  }

  private func finishFailure(_ value: Request) {
    Self.removeStaging(value)
    guard accepts(value) else { return }
    isLoading = false
    resolvedURL = nil
    failed = true
  }

  private nonisolated static func isReadableVideoFile(_ url: URL) -> Bool {
    guard url.isFileURL, FileManager.default.isReadableFile(atPath: url.path),
          let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
          values.isRegularFile == true, let size = values.fileSize else { return false }
    return size > 0
  }

  private nonisolated static func completedFile(in directory: URL) -> URL? {
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
    let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                              includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
    return files.filter {
      $0.lastPathComponent.hasPrefix("completed-") && movieExtension($0.pathExtension) != nil && isReadableVideoFile($0)
    }.max { lhs, rhs in
      let left = (try? lhs.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast
      let right = (try? rhs.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast
      if left == right { return lhs.lastPathComponent < rhs.lastPathComponent }
      return left < right
    }
  }

  private nonisolated static func videoExtension(for url: URL) -> String {
    if let value = movieExtension(url.pathExtension) { return value }
    let token = url.pathExtension.trimmingCharacters(in: CharacterSet(charactersIn: "."))
      .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if !token.isEmpty, let type = UTType(mimeType: "video/" + token), !type.isDynamic,
       type.conforms(to: .movie), let value = type.preferredFilenameExtension, !value.isEmpty {
      return value.lowercased()
    }
    return "mov"
  }

  private nonisolated static func movieExtension(_ value: String) -> String? {
    let value = value.lowercased()
    guard !value.isEmpty, let type = UTType(filenameExtension: value), !type.isDynamic,
          type.conforms(to: .movie) else { return nil }
    return type.preferredFilenameExtension?.lowercased() ?? value
  }

  private nonisolated static func digest(_ value: String) -> String {
    SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  private nonisolated static func removeStaging(_ value: Request) {
    try? FileManager.default.removeItem(at: value.stagingDirectory)
  }

  private static func downloadVideo(_ source: URL, _ destination: URL,
                                    completion: @escaping (Result<URL, Error>) -> Void) {
    NIMSDK.shared().v2StorageService.downloadFile(source.absoluteString, filePath: destination.path) { path in
      completion(.success(URL(fileURLWithPath: path)))
    } failure: { error in
      completion(.failure(error.nserror))
    } progress: { _ in }
  }
}
