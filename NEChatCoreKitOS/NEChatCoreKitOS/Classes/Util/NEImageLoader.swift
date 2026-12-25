import Foundation
import SDWebImage
import UIKit

/// Bounded image caches for message media and avatar presentation. Animated
/// images retain compressed bytes and decode frames on demand in the renderer.
public final class NEImageLoader: @unchecked Sendable {
  public static let shared = NEImageLoader()

  /// Keeps avatar presentation independent from the attachment cache. A
  /// contact row can be destroyed and recreated by a lazy list after message
  /// media has filled the shared cache; retaining the last bounded avatar
  /// image prevents a row from flashing back to initials in that case.
  public enum CacheScope: Equatable, Sendable {
    case shared
    case avatar
  }

  private let cache = NSCache<NSURL, UIImage>()
  private let avatarCache = NSCache<NSURL, UIImage>()
  private let avatarPosters: SDImageCache
  private let avatarOriginals: SDImageCache
  private let lock = NSLock()
  private var generation = UUID()
  private var accountId: String?

  public init(countLimit: Int = 100) {
    cache.countLimit = countLimit
    cache.totalCostLimit = 64 * 1024 * 1024
    // Contact lists commonly contain more entries than the media cache's
    // limit. Keep a separate, still bounded, presentation cache so that
    // scrolling does not evict already-rendered avatars. The cost limit keeps
    // unexpectedly large source images from becoming unbounded retention.
    avatarCache.countLimit = 256
    avatarCache.totalCostLimit = 32 * 1024 * 1024
    let posterConfig = SDImageCacheConfig()
    posterConfig.maxMemoryCost = 8 * 1024 * 1024
    posterConfig.maxMemoryCount = 256
    posterConfig.maxDiskSize = 32 * 1024 * 1024
    posterConfig.maxDiskAge = 7 * 24 * 60 * 60
    avatarPosters = SDImageCache(namespace: "com.netease.uikit.overseas.avatar-posters", diskCacheDirectory: nil,
                                config: posterConfig)
    let originalConfig = SDImageCacheConfig()
    originalConfig.shouldCacheImagesInMemory = false
    originalConfig.maxDiskSize = 128 * 1024 * 1024
    originalConfig.maxDiskAge = 7 * 24 * 60 * 60
    avatarOriginals = SDImageCache(namespace: "com.netease.uikit.overseas.avatar-originals", diskCacheDirectory: nil,
                                  config: originalConfig)
  }

  /// Only avatar-sized static posters may be read synchronously from disk.
  /// Full-resolution data and animated decoders stay off the main thread.
  @MainActor public func cachedImage(for url: URL, scope: CacheScope = .shared,
                                    allowPoster: Bool = true) -> UIImage? {
    lock.lock()
    defer { lock.unlock() }
    updateAccount(NEAccountContext.accountId)
    if let image = imageCache(for: scope).object(forKey: url as NSURL) { return image }
    guard scope == .avatar, allowPoster else { return nil }
    let key = avatarDiskKey(url: url, generation: generation)
    return avatarPosters.imageFromMemoryCache(forKey: key) ?? avatarPosters.imageFromDiskCache(forKey: key)
  }

  public func load(_ url: URL, scope: CacheScope = .shared) async -> UIImage? {
    guard !Task.isCancelled else { return nil }
    let (account, request) = await MainActor.run {
      let account = NEAccountContext.accountId
      return (account, begin(url: url, account: account, scope: scope))
    }
    guard let request else { return nil }
    if let cached = request.image {
      return await MainActor.run {
        guard !Task.isCancelled, NEAccountContext.accountId == account,
              isCurrent(account: account, token: request.generation) else { return nil }
        return cached
      }
    }
    do {
      let data: Data
      if scope == .avatar,
         let existing = await Task.detached(priority: .userInitiated, operation: { [self] in
           avatarOriginals.diskImageData(forKey: avatarDiskKey(url: url, generation: request.generation))
         }).value {
        data = existing
      } else if url.isFileURL {
        let reader = Task.detached(priority: .userInitiated) {
          try Task.checkCancellation()
          let data = try Data(contentsOf: url, options: .mappedIfSafe)
          try Task.checkCancellation()
          return data
        }
        data = try await withTaskCancellationHandler(operation: { try await reader.value }, onCancel: { reader.cancel() })
      } else {
        (data, _) = try await URLSession.shared.data(from: url)
      }
      try Task.checkCancellation()
      let decoder = Task.detached(priority: .userInitiated) { [self] () -> UIImage? in
        guard !Task.isCancelled else { return nil }
        let image: SDAnimatedImage?
        if scope == .avatar {
          // Limit decoded frames, while preserving the original compressed
          // GIF/APNG bytes and animation coder instead of flattening it.
          image = SDAnimatedImage(data: data, scale: 1,
                                  options: [.decodeThumbnailPixelSize: CGSize(width: 256, height: 256)])
          guard !Task.isCancelled, let image, let firstFrame = image.cgImage else { return nil }
          let poster = UIImage(cgImage: firstFrame, scale: 1, orientation: image.imageOrientation)
          let key = avatarDiskKey(url: url, generation: request.generation)
          // Complete both writes before returning the first successful load:
          // immediate lazy-row destruction cannot race the poster being saved.
          // Keep the small first frame in memory for synchronous row
          // recreation; the disk copy is only the bounded fallback after a
          // memory warning or process restart.
          avatarPosters.storeImage(toMemory: poster, forKey: key)
          avatarPosters.storeImageData(toDisk: poster.pngData(), forKey: key)
          avatarOriginals.storeImageData(toDisk: data, forKey: key)
        } else {
          image = SDAnimatedImage(data: data)
        }
        return Task.isCancelled ? nil : image
      }
      let decoded = await withTaskCancellationHandler(operation: { await decoder.value }, onCancel: { decoder.cancel() })
      guard !Task.isCancelled, let decoded else { return nil }
      return await MainActor.run {
        guard NEAccountContext.accountId == account else { return nil }
        return finish(decoded, dataSize: data.count, url: url, account: account,
                      token: request.generation, scope: scope)
      }
    } catch {
      return nil
    }
  }

  public func clearCache() {
    lock.lock()
    defer { lock.unlock() }
    generation = UUID()
    cache.removeAllObjects()
    avatarCache.removeAllObjects()
    avatarPosters.clearMemory()
  }

  @MainActor private func begin(url: URL, account: String?, scope: CacheScope)
    -> (generation: UUID, image: UIImage?)? {
    lock.lock()
    defer { lock.unlock() }
    guard NEAccountContext.accountId == account else { return nil }
    updateAccount(account)
    return (generation, imageCache(for: scope).object(forKey: url as NSURL))
  }

  private func isCurrent(account: String?, token: UUID) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return generation == token && accountId == account
  }

  /// Called only while locked. Account changes and explicit clears invalidate
  /// both cached pixels and all reads/decodes which started in the old scope.
  private func updateAccount(_ account: String?) {
    guard accountId != account else { return }
    accountId = account
    generation = UUID()
    cache.removeAllObjects()
    avatarCache.removeAllObjects()
    avatarPosters.clearMemory()
  }

  private func finish(_ image: UIImage, dataSize: Int, url: URL, account: String?, token: UUID,
                      scope: CacheScope) -> UIImage? {
    lock.lock()
    defer { lock.unlock() }
    guard !Task.isCancelled, generation == token, accountId == account else { return nil }
    // Concurrent requests converge on the same object rather than replacing an
    // image which a visible cell is already animating.
    let targetCache = imageCache(for: scope)
    if let cached = targetCache.object(forKey: url as NSURL) { return cached }
    let width = image.cgImage?.width ?? 0
    let height = image.cgImage?.height ?? 0
    let (pixels, pixelOverflow) = width.multipliedReportingOverflow(by: height)
    let (bytes, byteOverflow) = pixels.multipliedReportingOverflow(by: 4)
    let (cost, costOverflow) = bytes.addingReportingOverflow(dataSize)
    targetCache.setObject(image, forKey: url as NSURL,
      cost: pixelOverflow || byteOverflow || costOverflow ? Int.max : cost)
    return image
  }

  /// Called only while locked. Scope separation is intentional: message
  /// attachments may be high-resolution and must not evict contact avatars.
  private func imageCache(for scope: CacheScope) -> NSCache<NSURL, UIImage> {
    switch scope {
    case .shared: return cache
    case .avatar: return avatarCache
    }
  }

  /// The generation also changes on logout and explicit cache clear. Pending
  /// disk writes from the old scope therefore cannot reappear in a new login.
  private func avatarDiskKey(url: URL, generation: UUID) -> String {
    generation.uuidString + "|" + url.absoluteString
  }
}
