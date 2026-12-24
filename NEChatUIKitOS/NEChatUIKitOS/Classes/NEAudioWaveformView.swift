import NEChatCoreKitOS
import SwiftUI
import UIKit

/// Recording and playback use the same fixed bar geometry. Only samples vary.
/// The signal timeline stays left-to-right; surrounding chat controls retain RTL.
enum NEAudioWaveformMetrics {
  static let barWidth: CGFloat = 2
  static let spacing: CGFloat = 4
  static let minimumHeight: CGFloat = 4
  static let maximumHeight: CGFloat = 22
  static let animationDuration: TimeInterval = 0.08
}

final class NEAudioWaveformView: UIView {
  enum Mode: Equatable { case live, full }
  private let fixedImage = UIImageView()
  private var bars: [CALayer] = []
  private var samples: [CGFloat] = []
  private var mode: Mode = .live
  private var showsFixedImage = true
  private var lastRenderedBounds = CGRect.null
  private(set) var renderedLevels: [CGFloat] = []

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    clipsToBounds = true
    fixedImage.image = UIImage(named: "audio_waveform", in: NEAssets.bundle,
                               compatibleWith: nil)?.withRenderingMode(.alwaysTemplate)
    fixedImage.contentMode = .scaleToFill
    addSubview(fixedImage)
  }

  required init?(coder: NSCoder) { fatalError() }

  func showFixedWaveform() {
    samples = []
    renderedLevels = []
    showsFixedImage = true
    fixedImage.isHidden = false
    bars.forEach { $0.removeAllAnimations(); $0.isHidden = true }
  }

  func setLevels(_ levels: [CGFloat], mode: Mode, animated: Bool) {
    let resolved = levels.map { $0.isFinite ? min(1, max(0, $0)) : 0 }
    guard showsFixedImage || samples != resolved || self.mode != mode || lastRenderedBounds != bounds else { return }
    samples = resolved
    self.mode = mode
    showsFixedImage = false
    fixedImage.isHidden = true
    render(animated: animated && !UIAccessibility.isReduceMotionEnabled)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    fixedImage.frame = bounds
    if !showsFixedImage, lastRenderedBounds != bounds { render(animated: false) }
  }

  override func tintColorDidChange() {
    super.tintColorDidChange()
    fixedImage.tintColor = tintColor
    bars.forEach { $0.backgroundColor = tintColor.cgColor }
  }

  private func render(animated: Bool) {
    guard bounds.width > 0, bounds.height > 0 else { return }
    lastRenderedBounds = bounds
    let metrics = NEAudioWaveformMetrics.self
    let count = max(1, Int((bounds.width + metrics.spacing) / (metrics.barWidth + metrics.spacing)))
    if mode == .live {
      let recent = Array(samples.suffix(count))
      renderedLevels = Array(repeating: 0, count: count - recent.count) + recent
    } else {
      // A full-file envelope represents the whole duration even in a narrow reply.
      renderedLevels = (0..<count).map { index in
        guard !samples.isEmpty else { return 0 }
        let start = min(samples.count - 1, index * samples.count / count)
        let end = min(samples.count, max(start + 1, (index + 1) * samples.count / count))
        return samples[start..<end].max() ?? 0
      }
    }
    while bars.count < count {
      let bar = CALayer()
      bar.cornerRadius = metrics.barWidth / 2
      bar.backgroundColor = tintColor.cgColor
      layer.addSublayer(bar)
      bars.append(bar)
    }
    let totalWidth = CGFloat(count) * metrics.barWidth + CGFloat(count - 1) * metrics.spacing
    let originX = max(0, bounds.width - totalWidth) / 2
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (index, bar) in bars.enumerated() {
      bar.isHidden = index >= count
      guard index < count else { bar.removeAllAnimations(); continue }
      let height = min(bounds.height, max(metrics.minimumHeight,
        renderedLevels[index] * metrics.maximumHeight))
      let previousHeight = bar.presentation()?.bounds.height ?? bar.bounds.height
      bar.bounds = CGRect(x: 0, y: 0, width: metrics.barWidth, height: height)
      bar.position = CGPoint(x: originX + CGFloat(index) * (metrics.barWidth + metrics.spacing)
        + metrics.barWidth / 2, y: bounds.midY)
      bar.backgroundColor = tintColor.cgColor
      if animated, previousHeight > 0 {
        let animation = CABasicAnimation(keyPath: "bounds.size.height")
        animation.fromValue = previousHeight
        animation.toValue = height
        animation.duration = metrics.animationDuration
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        bar.add(animation, forKey: "audioLevel")
      } else {
        bar.removeAllAnimations()
      }
    }
    CATransaction.commit()
  }
}

struct ChatAudioWaveform: UIViewRepresentable {
  let levels: [CGFloat]
  let color: Color
  let animated: Bool

  func makeUIView(context: Context) -> NEAudioWaveformView { NEAudioWaveformView() }

  func updateUIView(_ view: NEAudioWaveformView, context: Context) {
    view.tintColor = UIColor(color)
    view.setLevels(levels, mode: .live, animated: animated)
  }
}
