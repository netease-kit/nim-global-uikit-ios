import AVFoundation
import Combine
import CoreGraphics
import Foundation

/// A read-only rendering projection of the store's one active audio player.
public struct NEAudioPlaybackSnapshot: Equatable {
  public let messageId: String?
  public let levels: [CGFloat]
  public let generation: UUID

  public init(messageId: String? = nil, levels: [CGFloat] = [], generation: UUID = UUID()) {
    self.messageId = messageId
    self.levels = levels
    self.generation = generation
  }
}

/// Meter ticks deliberately do not publish NEChatStore.objectWillChange.
/// UIKit can subscribe once and update only the visible waveform, not the list.
@MainActor
public final class NEAudioPlaybackMeter {
  private let subject: CurrentValueSubject<NEAudioPlaybackSnapshot, Never>
  public let publisher: AnyPublisher<NEAudioPlaybackSnapshot, Never>
  public var snapshot: NEAudioPlaybackSnapshot { subject.value }

  public init() {
    let subject = CurrentValueSubject<NEAudioPlaybackSnapshot, Never>(NEAudioPlaybackSnapshot())
    self.subject = subject
    publisher = subject.eraseToAnyPublisher()
  }

  func publish(_ snapshot: NEAudioPlaybackSnapshot) {
    subject.send(snapshot)
  }
}

/// Signal processing shared by recorded and played audio. File analysis never
/// downloads a remote resource, changes the audio session, or creates a player.
public enum NEAudioWaveform {
  public static func normalizedLevel(decibels: Float) -> CGFloat {
    guard decibels.isFinite else { return 0.08 }
    let decibels = min(Float(0), max(Float(-80), decibels))
    return CGFloat(max(Float(0.08), min(Float(1), pow(10, decibels / 40))))
  }

  /// Returns the complete local file's 48-bin RMS envelope, or nil for the
  /// existing fixed waveform fallback. Oversized files are never truncated and
  /// presented as if they represented the complete recording.
  public static func levels(for url: URL) async -> [CGFloat]? {
    guard url.isFileURL, !Task.isCancelled else { return nil }
    let levels = await NEAudioWaveformRepository.shared.levels(for: url)
    return Task.isCancelled ? nil : levels
  }
}

private struct NEAudioFileSignature: Hashable, Sendable {
  let url: URL
  let size: Int
  let modified: Date

  var cacheKey: NSString {
    "\(url.absoluteString)|\(size)|\(modified.timeIntervalSince1970.bitPattern)" as NSString
  }

  static func read(_ url: URL) -> Self? {
    guard url.isFileURL else { return nil }
    let url = url.standardizedFileURL
    // File attributes perform a fresh stat; URL resource-value caching could
    // otherwise retain an obsolete signature after a same-path replacement.
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
          attributes[.type] as? FileAttributeType == .typeRegular,
          let size = (attributes[.size] as? NSNumber)?.intValue, size > 0,
          let modified = attributes[.modificationDate] as? Date else { return nil }
    return Self(url: url, size: size, modified: modified)
  }
}

private final class NEAudioWaveformCacheEntry: NSObject {
  let levels: [CGFloat]
  init(_ levels: [CGFloat]) { self.levels = levels }
}

private actor NEAudioWaveformRepository {
  static let shared = NEAudioWaveformRepository()

  /// Decode on a separate serial executor: the repository remains available to
  /// cancel/release waiters, while unique local files cannot create parallel PCM
  /// scans. Cancellation is checked again after a queued job reaches this actor.
  private actor Decoder {
    func levels(for signature: NEAudioFileSignature) -> [CGFloat]? {
      guard !Task.isCancelled else { return nil }
      return NEAudioWaveformRepository.decode(signature)
    }
  }

  private struct Flight {
    let id: UUID
    let task: Task<[CGFloat]?, Never>
    var waiters: Set<UUID>
  }
  private let cache = NSCache<NSString, NEAudioWaveformCacheEntry>()
  private let decoder = Decoder()
  private var flights: [NEAudioFileSignature: Flight] = [:]

  init() { cache.countLimit = 64 }

  func levels(for url: URL) async -> [CGFloat]? {
    guard !Task.isCancelled, let signature = NEAudioFileSignature.read(url) else { return nil }
    if let cached = cache.object(forKey: signature.cacheKey) { return cached.levels }
    let waiter = UUID()
    let flight: Flight
    if var existing = flights[signature] {
      existing.waiters.insert(waiter)
      flights[signature] = existing
      flight = existing
    } else {
      let decoder = decoder
      let task = Task.detached(priority: .utility) { await decoder.levels(for: signature) }
      flight = Flight(id: UUID(), task: task, waiters: [waiter])
      flights[signature] = flight
    }
    let result = await withTaskCancellationHandler {
      await flight.task.value
    } onCancel: {
      Task { await self.release(waiter, signature: signature, flightId: flight.id) }
    }
    release(waiter, signature: signature, flightId: flight.id)
    guard !Task.isCancelled, NEAudioFileSignature.read(url) == signature, let result else { return nil }
    cache.setObject(NEAudioWaveformCacheEntry(result), forKey: signature.cacheKey)
    return result
  }

  private func release(_ waiter: UUID, signature: NEAudioFileSignature, flightId: UUID) {
    guard var flight = flights[signature], flight.id == flightId else { return }
    flight.waiters.remove(waiter)
    if flight.waiters.isEmpty {
      flight.task.cancel()
      flights[signature] = nil
    } else {
      flights[signature] = flight
    }
  }

  private nonisolated static func decode(_ signature: NEAudioFileSignature) -> [CGFloat]? {
    guard !Task.isCancelled,
          let file = try? AVAudioFile(forReading: signature.url, commonFormat: .pcmFormatFloat32, interleaved: false) else { return nil }
    let format = file.processingFormat
    let channels = Int(format.channelCount)
    let frameCount = file.length
    guard channels > 0, channels <= 8, format.sampleRate.isFinite, format.sampleRate > 0,
          frameCount > 0, frameCount <= 30_000_000,
          Double(frameCount) / format.sampleRate <= 600,
          frameCount * Int64(channels) <= 60_000_000,
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else { return nil }
    let count = 48
    var energy = [Double](repeating: 0, count: count)
    var frames = [Int](repeating: 0, count: count)
    var read: Int64 = 0
    do {
      while read < frameCount {
        guard !Task.isCancelled else { return nil }
        try file.read(into: buffer, frameCount: AVAudioFrameCount(min(Int64(buffer.frameCapacity), frameCount - read)))
        let length = Int(buffer.frameLength)
        guard length > 0, let data = buffer.floatChannelData else { return nil }
        for index in 0..<length {
          let bin = min(count - 1, Int((read + Int64(index)) * Int64(count) / frameCount))
          var value: Double = 0
          for channel in 0..<channels {
            let sample = data[channel][index]
            guard sample.isFinite else { continue }
            let clamped = min(1, max(-1, Double(sample)))
            value += clamped * clamped
          }
          energy[bin] += value / Double(channels)
          frames[bin] += 1
        }
        read += Int64(length)
      }
    } catch { return nil }
    guard !Task.isCancelled, read == frameCount,
          NEAudioFileSignature.read(signature.url) == signature else { return nil }
    return (0..<count).map { index in
      guard frames[index] > 0, energy[index] > 0 else { return CGFloat(0.08) }
      let decibels = Float(10 * log10(energy[index] / Double(frames[index])))
      return NEAudioWaveform.normalizedLevel(decibels: decibels)
    }
  }
}
