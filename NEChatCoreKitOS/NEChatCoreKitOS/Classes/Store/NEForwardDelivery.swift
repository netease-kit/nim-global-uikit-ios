import Combine
import Foundation

/// One confirmation attempt owns its delivery ledger, including partial-success retries.
@MainActor
public final class NEForwardDeliveryProgress: ObservableObject {
  @Published public private(set) var hasStarted = false
  @Published public private(set) var isRunning = false
  private var ownerAccountId: String?
  private var submittedComment = ""
  private var completed: [String: Set<String>] = [:]
  var mergedAttachment: String?

  public init() {}

  public func run(
    to targets: [String], comment: String, bodySteps: [String],
    sendBody: @escaping (String, String) async -> Bool,
    sendComment: @escaping (String, String) async -> Bool,
    completion: @escaping (Bool) -> Void
  ) {
    var seen = Set<String>()
    let targets = targets.filter { !$0.isEmpty && seen.insert($0).inserted }
    let comment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !isRunning, !targets.isEmpty, !bodySteps.isEmpty,
          let account = NEAccountContext.accountId, !account.isEmpty,
          !hasStarted || (ownerAccountId == account && submittedComment == comment) else {
      completion(false)
      return
    }
    ownerAccountId = account
    submittedComment = comment
    hasStarted = true
    isRunning = true
    Task { @MainActor in
      var succeeded = true
      for target in targets {
        guard self.ownerAccountId == NEAccountContext.accountId else { succeeded = false; break }
        var bodySucceeded = true
        for step in bodySteps where !(self.completed[target]?.contains(step) ?? false) {
          guard self.ownerAccountId == NEAccountContext.accountId,
                await sendBody(target, step), self.ownerAccountId == NEAccountContext.accountId else {
            bodySucceeded = false
            break
          }
          self.completed[target, default: []].insert(step)
        }
        if !bodySucceeded { succeeded = false; continue }
        if !comment.isEmpty, !(self.completed[target]?.contains("comment") ?? false) {
          guard self.ownerAccountId == NEAccountContext.accountId,
                await sendComment(target, comment), self.ownerAccountId == NEAccountContext.accountId else {
            succeeded = false
            continue
          }
          self.completed[target, default: []].insert("comment")
        }
      }
      self.isRunning = false
      completion(succeeded && self.ownerAccountId == NEAccountContext.accountId)
    }
  }
}
