import Combine
import Foundation
import Network

/// Network reachability monitor using NWPathMonitor with main-thread state publication.
@MainActor
public final class NENetworkMonitor: ObservableObject {
  public static let shared = NENetworkMonitor()

  @Published public private(set) var isConnected = true

  private let monitor = NWPathMonitor()
  private let queue = DispatchQueue(label: "com.netease.yunxin.uikit.network")

  public init() {
    monitor.pathUpdateHandler = { [weak self] path in
      let connected = path.status == .satisfied
      Task { @MainActor in
        self?.isConnected = connected
      }
    }
    monitor.start(queue: queue)
  }

  deinit {
    monitor.cancel()
  }
}
