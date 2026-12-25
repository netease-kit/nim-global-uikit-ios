import Combine
import Foundation
import NIMSDK

struct NEHistoryConversationPage {
  let conversationIds: [String]
  let nextOffset: Int
  let finished: Bool
}

/// Shared Settings data source: switches persist locally and are applied to the SDK when supported.

/// Pages read and write this Store; switches must not remain as fake interactions in @State or @AppStorage.
@MainActor
public final class NESettingsStore: ObservableObject {
  public static let shared = NESettingsStore()

  private let defaults: NEUserDefaultsStore
  @Published public private(set) var isApplyingNotificationConfig = false
  private var notificationRequest = UUID()
  private var committedNotifications: NENotificationPreferences?
  @Published public private(set) var isClearingChatHistory = false
  private var historyRequest = UUID()
  // Production and tests share enumeration, cancellation and failure aggregation.
  var historyPageLoader: (@MainActor (Int) async -> NEHistoryConversationPage?)?
  var historyClearer: (@MainActor (String) async -> Bool)?

  @Published public var readReceiptsEnabled: Bool {
    didSet { defaults.set(readReceiptsEnabled, forKey: NEStorageKey.readReceipts) }
  }
  @Published public var onlineStatusVisible: Bool {
    didSet { defaults.set(onlineStatusVisible, forKey: NEStorageKey.onlineStatus) }
  }
  @Published public var autoTranslateEnabled: Bool {
    didSet { defaults.set(autoTranslateEnabled, forKey: NEStorageKey.autoTranslate) }
  }
  @Published public var translationTarget: String {
    didSet { defaults.set(translationTarget, forKey: NEStorageKey.translationTarget) }
  }
  @Published public var fontScale: Double {
    didSet { defaults.set(fontScale, forKey: NEStorageKey.fontScale) }
  }
  @Published public var autoDownloadAttachments: Bool {
    didSet {
      defaults.set(autoDownloadAttachments, forKey: NEStorageKey.autoDownload)
      NIMSDKConfig.shared().fetchAttachmentAutomaticallyAfterReceiving = autoDownloadAttachments
      NotificationCenter.default.post(name: .NEAttachmentDownloadPolicyChanged, object: self)
    }
  }
  @Published public var notificationsEnabled: Bool {
    didSet { defaults.set(notificationsEnabled, forKey: NEStorageKey.notificationsEnabled) }
  }
  @Published public var notificationSound: Bool {
    didSet { defaults.set(notificationSound, forKey: NEStorageKey.notificationSound) }
  }
  @Published public var notificationVibration: Bool {
    didSet { defaults.set(notificationVibration, forKey: NEStorageKey.notificationVibration) }
  }
  @Published public var notificationPreview: Bool {
    didSet { defaults.set(notificationPreview, forKey: NEStorageKey.notificationPreview) }
  }
  @Published public var dndEnabled: Bool {
    didSet { defaults.set(dndEnabled, forKey: NEStorageKey.dndEnabled) }
  }

  public init(defaults: NEUserDefaultsStore = .shared) {
    self.defaults = defaults
    readReceiptsEnabled = defaults.object(forKey: NEStorageKey.readReceipts) as? Bool ?? true
    onlineStatusVisible = defaults.object(forKey: NEStorageKey.onlineStatus) as? Bool ?? true
    autoTranslateEnabled = defaults.object(forKey: NEStorageKey.autoTranslate) as? Bool ?? false
    translationTarget = defaults.string(forKey: NEStorageKey.translationTarget) ?? ""
    fontScale = defaults.object(forKey: NEStorageKey.fontScale) as? Double ?? 1.0
    autoDownloadAttachments = defaults.object(forKey: NEStorageKey.autoDownload) as? Bool ?? true
    notificationsEnabled = defaults.object(forKey: NEStorageKey.notificationsEnabled) as? Bool ?? true
    notificationSound = defaults.object(forKey: NEStorageKey.notificationSound) as? Bool ?? true
    notificationVibration = defaults.object(forKey: NEStorageKey.notificationVibration) as? Bool ?? true
    notificationPreview = defaults.object(forKey: NEStorageKey.notificationPreview) as? Bool ?? false
    dndEnabled = defaults.object(forKey: NEStorageKey.dndEnabled) as? Bool ?? false
    committedNotifications = notificationPreferences
  }

  public var notificationPreferences: NENotificationPreferences {
    NENotificationPreferences(enabled: notificationsEnabled, sound: notificationSound,
                              vibration: notificationVibration, preview: notificationPreview, doNotDisturb: dndEnabled)
  }

  /// Translation target language; follows the current interface language when unspecified.
  public func effectiveTranslationTarget(language: NEAppLanguage) -> String {
    if !translationTarget.isEmpty { return translationTarget }
    switch language {
    case .zhHans: return "zh-CHS"
    case .en: return "en"
    case .fr: return "fr"
    case .ja: return "ja"
    case .ar: return "ar"
    }
  }

  /// Synchronize the single preferences snapshot; a failed request restores the last accepted values.
  public func applyNotificationConfig(completion: ((Bool) -> Void)? = nil) {
    guard !isApplyingNotificationConfig else { completion?(false); return }
    let desired = notificationPreferences
    let accountId = NEAccountContext.accountId
    guard let accountId, !accountId.isEmpty else { completion?(false); return }
    let request = UUID()
    notificationRequest = request
    isApplyingNotificationConfig = true
    // Do not mutate a potentially cached SDK object before the server accepts this request.
    let config = V2NIMDndConfig()
    config.dndOn = desired.suppressesNotifications
    config.showDetail = desired.preview
    if config.dndOn {
      config.fromH = 0
      config.fromM = 0
      config.toH = 23
      config.toM = 59
    }
    NIMSDK.shared().v2SettingService.setDndConfig(config) { [weak self] in
      Task { @MainActor in self?.finishNotificationRequest(request, accountId: accountId, desired: desired, success: true, completion: completion) }
    } failure: { [weak self] _ in
      Task { @MainActor in self?.finishNotificationRequest(request, accountId: accountId, desired: desired, success: false, completion: completion) }
    }
  }

  /// An old account's response cannot commit or roll back the newly logged-in account's settings.
  public func notificationAccountDidChange() {
    notificationRequest = UUID()
    isApplyingNotificationConfig = false
    committedNotifications = notificationPreferences
    historyRequest = UUID()
    isClearingChatHistory = false
  }

  private func finishNotificationRequest(_ request: UUID, accountId: String,
                                         desired: NENotificationPreferences, success: Bool,
                                         completion: ((Bool) -> Void)?) {
    guard notificationRequest == request, NEAccountContext.accountId == accountId else { return }
    isApplyingNotificationConfig = false
    if success { committedNotifications = desired }
    else if let previous = committedNotifications {
      notificationsEnabled = previous.enabled
      notificationSound = previous.sound
      notificationVibration = previous.vibration
      notificationPreview = previous.preview
      dndEnabled = previous.doNotDisturb
    }
    completion?(success)
  }

  // MARK: - Storage


  public func cacheSizeBytes() -> Int64 {
    let fm = FileManager.default
    let urls = [
      fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
      fm.temporaryDirectory,
    ].compactMap { $0 }
    var total: Int64 = 0
    for url in urls {
      guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { continue }
      for case let fileURL as URL in enumerator {
        guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true else { continue }
        total += Int64(values.fileSize ?? 0)
      }
    }
    return total
  }

  public func formattedCacheSize() -> String {
    ByteCountFormatter.string(fromByteCount: cacheSizeBytes(), countStyle: .file)
  }

  /// Clears temporary downloads, images, audio, and video without touching account or business databases.
  public func clearCache(completion: (() -> Void)? = nil) {
    let fm = FileManager.default
    let urls = [
      fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
      fm.temporaryDirectory,
    ].compactMap { $0 }
    for url in urls {
      guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else { continue }
      for child in children {
        try? fm.removeItem(at: child)
      }
    }
    completion?()
  }

  /// Enumerate a complete SDK snapshot before clearing; UI pagination is never the scope.
  /// Every local conversation type is included, even if its UI entry is hidden.
  public func clearAllChatHistory(completion: ((Bool) -> Void)? = nil) {
    runHistoryClear(conversationIds: nil, completion: completion)
  }

  /// Kept for clients that intentionally clear a specific set of conversations.
  /// Global settings use the argument-free overload above.
  public func clearAllChatHistory(conversationIds: [String], completion: ((Bool) -> Void)? = nil) {
    runHistoryClear(conversationIds: conversationIds, completion: completion)
  }

  private func runHistoryClear(conversationIds: [String]?, completion: ((Bool) -> Void)?) {
    guard !isClearingChatHistory else { completion?(false); return }
    guard let accountId = NEAccountContext.accountId, !accountId.isEmpty else { completion?(false); return }
    let request = UUID()
    let accountGeneration = NEAccountContext.generation
    historyRequest = request
    isClearingChatHistory = true
    Task { @MainActor [weak self] in
      guard let self else { return }
      @MainActor func isCurrent() -> Bool {
        self.historyRequest == request && NEAccountContext.accountId == accountId
          && NEAccountContext.generation == accountGeneration
      }
      @MainActor func finish(_ success: Bool) {
        guard self.historyRequest == request else { return }
        self.isClearingChatHistory = false
        guard NEAccountContext.accountId == accountId, NEAccountContext.generation == accountGeneration else { return }
        completion?(success)
      }
      var ids = conversationIds ?? []
      if conversationIds == nil {
        var offset = 0
        var offsets = Set<Int>()
        while true {
          guard isCurrent() else { finish(false); return }
          guard offsets.insert(offset).inserted else { finish(false); return }
          let page: NEHistoryConversationPage?
          if let loader = self.historyPageLoader { page = await loader(offset) }
          else { page = await Self.loadHistoryPage(offset: offset, accountId: accountId, generation: accountGeneration) }
          guard isCurrent() else { finish(false); return }
          guard let page else { finish(false); return }
          ids.append(contentsOf: page.conversationIds)
          if page.finished { break }
          // Do not silently report success after a stalled or cyclic cursor.
          guard page.nextOffset > offset else { finish(false); return }
          offset = page.nextOffset
        }
      }
      var seen = Set<String>()
      ids = ids.filter { !$0.isEmpty && seen.insert($0).inserted }
      var allOK = true
      for id in ids {
        guard isCurrent() else { finish(false); return }
        let success: Bool
        if let clearer = self.historyClearer { success = await clearer(id) }
        else { success = await Self.clearHistory(conversationId: id, accountId: accountId, generation: accountGeneration) }
        guard isCurrent() else { finish(false); return }
        if !success { allOK = false }
      }
      finish(allOK)
    }
  }

  private static func loadHistoryPage(offset: Int, accountId: String, generation: UUID) async -> NEHistoryConversationPage? {
    guard accountId == NEAccountContext.accountId, generation == NEAccountContext.generation else { return nil }
    return await withCheckedContinuation { continuation in
      NIMSDK.shared().v2LocalConversationService.getConversationList(offset, limit: 100) { result in
        Task { @MainActor in
          guard accountId == NEAccountContext.accountId, generation == NEAccountContext.generation else {
            continuation.resume(returning: nil)
            return
          }
          continuation.resume(returning: NEHistoryConversationPage(
            conversationIds: result.conversationList.map(\.conversationId), nextOffset: result.offset, finished: result.finished))
        }
      } failure: { _ in continuation.resume(returning: nil) }
    }
  }

  private static func clearHistory(conversationId: String, accountId: String, generation: UUID) async -> Bool {
    guard accountId == NEAccountContext.accountId, generation == NEAccountContext.generation else { return false }
    return await withCheckedContinuation { continuation in
      let option = localHistoryClearOption(conversationId: conversationId)
      NIMSDK.shared().v2MessageService.clearHistoryMessage(option) {
        Task { @MainActor in
          continuation.resume(returning: accountId == NEAccountContext.accountId && generation == NEAccountContext.generation)
        }
      } failure: { _ in continuation.resume(returning: false) }
    }
  }

  static func localHistoryClearOption(conversationId: String) -> V2NIMClearHistoryMessageOption {
    let option = V2NIMClearHistoryMessageOption()
    option.conversationId = conversationId
    option.clearMode = V2NIMClearHistoryMode(rawValue: 1)!
    option.deleteRoam = false
    option.onlineSync = false
    return option
  }

  public func clearAllHistory(conversationIds: [String], completion: ((Bool) -> Void)? = nil) {
    clearAllChatHistory(conversationIds: conversationIds, completion: completion)
  }

}

public struct NENotificationPreferences: Equatable {
  public let enabled: Bool
  public let sound: Bool
  public let vibration: Bool
  public let preview: Bool
  public let doNotDisturb: Bool

  public init(enabled: Bool, sound: Bool, vibration: Bool, preview: Bool, doNotDisturb: Bool) {
    self.enabled = enabled
    self.sound = sound
    self.vibration = vibration
    self.preview = preview
    self.doNotDisturb = doNotDisturb
  }

  public var suppressesNotifications: Bool { !enabled || doNotDisturb }
  public var playsForegroundSound: Bool { !suppressesNotifications && sound }
  public var vibratesInForeground: Bool { !suppressesNotifications && vibration }
}

public extension Notification.Name {
  static let NEAttachmentDownloadPolicyChanged = Notification.Name("NEAttachmentDownloadPolicyChanged")
}
