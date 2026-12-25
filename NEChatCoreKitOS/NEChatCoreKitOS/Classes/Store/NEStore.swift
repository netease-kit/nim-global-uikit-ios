import Combine
import Foundation

/// Store contract: pages subscribe to state and never import NIMSDK directly.
@MainActor
public protocol NEStore: ObservableObject {}

/// Single event source: Stores publish incremental events and pages subscribe as needed, cancelling on disappearance.
public final class NEAsyncStream<Element>: @unchecked Sendable {
  private let lock = NSLock()
  private var continuations: [UUID: AsyncStream<Element>.Continuation] = [:]

  public init() {}

  public func stream(bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy = .bufferingNewest(1)) -> AsyncStream<Element> {
    AsyncStream(bufferingPolicy: bufferingPolicy) { continuation in
      let id = UUID()
      lock.lock()
      continuations[id] = continuation
      lock.unlock()
      continuation.onTermination = { [weak self] _ in
        self?.remove(id)
      }
    }
  }

  public func yield(_ value: Element) {
    lock.lock()
    let values = Array(continuations.values)
    lock.unlock()
    values.forEach { $0.yield(value) }
  }

  public func finish() {
    lock.lock()
    let values = Array(continuations.values)
    continuations.removeAll()
    lock.unlock()
    values.forEach { $0.finish() }
  }

  private func remove(_ id: UUID) {
    lock.lock()
    continuations[id] = nil
    lock.unlock()
  }
}
