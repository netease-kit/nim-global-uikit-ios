import Combine
import Foundation
import SwiftUI

/// `path` is the sole source of truth for the page stack; language and skin changes do not alter it.
@MainActor
public final class NERouter: ObservableObject {
  struct RootResetRequest: Equatable, Identifiable {
    let id = UUID()
    let root: NERoute
  }

  @Published public private(set) var path: [NERoute]
  @Published public private(set) var presented: NERoute?
  @Published private(set) var rootResetRequest: RootResetRequest?
  private var rootResetCompletion: ((Bool) -> Void)?
  private var rootResetOwner: UUID?
  private var nativeHostOwner: UUID?

  public init(root: NERoute = .conversationList) {
    path = [root]
  }

  public var root: NERoute? { path.first }

  public func push(_ route: NERoute) {
    cancelRootReset()
    guard path.last != route else { return }
    // Chat and its contact card are reciprocal destinations. Reopening either
    // returns to its existing page instead of growing chat/card/chat/card stacks.
    switch route {
    case .chat, .contact:
      if let index = path.firstIndex(of: route) {
        path = Array(path.prefix(through: index))
        return
      }
    default:
      break
    }
    path.append(route)
  }

  public func pop() {
    cancelRootReset()
    guard path.count > 1 else { return }
    path.removeLast()
  }

  /// Exit only the currently visible group chain; late alert actions cannot
  /// truncate a newer conversation or an unrelated destination.
  func exitTeam(_ context: NETeamRouteContext) {
    guard NETeamRouteContext.current(in: path) == context else { return }
    cancelRootReset()
    presented = nil
    path = context.exitIndex > 0 ? Array(path.prefix(context.exitIndex)) : [.conversationList]
  }

  public func popToRoot() {
    cancelRootReset()
    guard let root else { return }
    path = [root]
  }

  public func popTo(_ route: NERoute) {
    cancelRootReset()
    guard let index = path.lastIndex(of: route) else { return }
    path = Array(path.prefix(through: index))
  }

  public func replaceTop(_ route: NERoute) {
    cancelRootReset()
    if path.isEmpty {
      path = [route]
    } else {
      path[path.count - 1] = route
    }
  }

  public func present(_ route: NERoute) {
    cancelRootReset()
    presented = route
  }

  public func dismiss() {
    guard presented != nil else { return }
    cancelRootReset()
    presented = nil
  }

  /// Requests that the native navigation host return to `root`. The completion
  /// fires only after the host has acknowledged the real UINavigationController
  /// stack, rather than when SwiftUI's path changes.
  public func resetToRoot(_ root: NERoute, completion: @escaping (Bool) -> Void) {
    let previousCompletion = rootResetCompletion
    let request = RootResetRequest(root: root)
    rootResetRequest = request
    rootResetCompletion = completion
    rootResetOwner = nativeHostOwner
    presented = nil
    path = [root]
    // A reentrant navigation from the canceled completion is a newer intent.
    // Do not mutate this transaction again after calling user code.
    previousCompletion?(false)
  }

  /// Called by the navigation host only after its native root identity matches
  /// the requested route. Completion state is cleared before user code runs.
  func acknowledgeRootReset(_ id: UUID, owner: UUID, success: Bool) {
    guard let request = rootResetRequest, request.id == id, rootResetOwner == owner else { return }
    let completion = rootResetCompletion
    rootResetCompletion = nil
    rootResetOwner = nil
    rootResetRequest = nil
    completion?(success && path == [request.root])
  }

  func nativeHostDidAttach(_ owner: UUID) {
    nativeHostOwner = owner
    if rootResetRequest != nil { rootResetOwner = owner }
  }

  func nativeHostDidDetach(_ owner: UUID) {
    if nativeHostOwner == owner { nativeHostOwner = nil }
    if let request = rootResetRequest { acknowledgeRootReset(request.id, owner: owner, success: false) }
  }

  /// A native host that observes a route unrelated to the requested root must
  /// invalidate the old request; late UIKit callbacks cannot finish it later.
  private func cancelRootReset() {
    guard rootResetRequest != nil else { return }
    let completion = rootResetCompletion
    rootResetCompletion = nil
    rootResetOwner = nil
    rootResetRequest = nil
    completion?(false)
  }

  /// Called by NavigationHost for interactive back gestures to keep `path` aligned with the native stack.
  public func syncFromStack(count: Int) {
    guard count > 0, count < path.count else { return }
    cancelRootReset()
    path = Array(path.prefix(count))
  }
}


/// The active group chain is derived from the authoritative route stack. A new
/// conversation or global destination is a boundary, even when an older group
/// chat remains farther down the stack. The unjoined team-card preview is never
/// a membership-protected destination.
struct NETeamRouteContext: Equatable {
  let teamId: String
  let typeRaw: Int
  var conversationId: String?
  var exitIndex: Int

  static func current(in path: [NERoute]) -> Self? {
    var context: Self?
    for index in path.indices.reversed() {
      let route = path[index]
      if case .contact = route { continue }
      guard let identity = identity(of: route) else { return context }
      if let existing = context {
        guard existing.teamId == identity.teamId, existing.typeRaw == identity.typeRaw else { return existing }
        context?.exitIndex = index
        if case .chat = route { context?.conversationId = identity.conversationId }
      } else {
        context = Self(teamId: identity.teamId, typeRaw: identity.typeRaw,
          conversationId: identity.conversationId, exitIndex: index)
      }
    }
    return context
  }

  private static func identity(of route: NERoute) -> (teamId: String, typeRaw: Int, conversationId: String?)? {
    switch route {
    case .chat(let id, .team), .chatSearch(let id, .team), .chatSearchTab(let id, .team, _), .mergedForward(let id, .team, _):
      return conversationIdentity(id)
    case .readStatus(let context) where context.conversationType == .team:
      return conversationIdentity(context.conversationId)
    case .pinned(let id, let raw) where raw == 2 || raw == 3:
      return conversationIdentity(id)
    case .teamProfile(let id, let raw), .teamSetting(let id, let raw),
         .teamMembers(let id, let raw), .teamAdmins(let id, let raw), .teamAdminPicker(let id, let raw),
         .teamMemberPicker(let id, let raw), .teamManagement(let id, let raw):
      return (id, raw, nil)
    default:
      return nil
    }
  }

  private static func conversationIdentity(_ id: String) -> (teamId: String, typeRaw: Int, conversationId: String?) {
    let parts = id.split(separator: "|", omittingEmptySubsequences: false)
    let teamId = parts.last.map(String.init) ?? id
    let raw = parts.count >= 3 && parts[parts.count - 2] == "3" ? 2 : 1
    return (teamId, raw, id)
  }
}
