import Foundation

/// Lightweight debounce that keeps only the latest repeated call.
@MainActor
public final class NEDebounce {
  private var task: Task<Void, Never>?

  public init() {}

  public func schedule(delay: TimeInterval = 0.5, _ action: @escaping @MainActor () -> Void) {
    task?.cancel()
    task = Task { [weak self] in
      try? await Task.sleep(nanoseconds: UInt64(max(delay, 0) * 1_000_000_000))
      guard !Task.isCancelled else { return }
      action()
      self?.task = nil
    }
  }

  public func cancel() {
    task?.cancel()
    task = nil
  }
}
