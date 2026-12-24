import Foundation
import NIMSDK

public struct NEConversationStats: Equatable {
  public var photos = 0
  public var videos = 0
  public var files = 0
  public var links = 0
  public init() {}
}

public enum NEConversationStatsService {
  public static func containsLink(_ text: String) -> Bool {
    let lower = text.lowercased()
    return lower.contains("http://") || lower.contains("https://") || lower.contains("www.")
  }

  public static func load(conversationId: String, limit: Int = 100, completion: @escaping (NEConversationStats) -> Void) {
    // Count every local page, using the same query as Shared Content.
    var stats = NEConversationStats()
    var visitedTokens = Set<String>()
    var seenMessages = Set<String>()
    func query(_ token: String) {
      let params = V2NIMMessageSearchExParams()
      params.conversationId = conversationId
      params.messageTypes = [0, 1, 3, 6].map { NSNumber(value: $0) }
      params.limit = min(max(limit, 1), 100)
      params.pageToken = token
      params.direction = V2NIMSearchDirection(rawValue: 0)!
      NIMSDK.shared().v2MessageService.searchLocalMessages(params) { result in
        for message in result.items.flatMap({ $0.messages ?? [] }) {
          if let id = message.messageClientId ?? message.messageServerId,
             !seenMessages.insert(id).inserted { continue }
          switch message.messageType.rawValue {
          case 1: stats.photos += 1
          case 3: stats.videos += 1
          case 6: stats.files += 1
          case 0:
            if containsLink(message.text ?? "") { stats.links += 1 }
          default: break
          }
        }
        let next = result.nextPageToken ?? ""
        if result.hasMore, !next.isEmpty, visitedTokens.insert(next).inserted {
          query(next)
        } else {
          DispatchQueue.main.async { completion(stats) }
        }
      } failure: { _ in
        DispatchQueue.main.async { completion(stats) }
      }
    }
    query("")
  }
}
