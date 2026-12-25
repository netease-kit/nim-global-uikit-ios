import AVKit
import Photos
import QuickLook
import SwiftUI
import UIKit

/// Image content shared by chat, history and profile attachment previews.
public struct NEPreviewImage: View {
  public let url: URL
  public var tint: Color
  @State private var image: UIImage?
  @State private var loadedURL: URL?
  @State private var loadedAccountId: String?
  @State private var failed = false
  @State private var retryRevision = 0
  @State private var visible = false

  private struct LoadIdentity: Equatable {
    let url: URL
    let retryRevision: Int
    let accountId: String?
  }

  public init(url: URL, tint: Color = .white) {
    self.url = url
    self.tint = tint
  }

  public var body: some View {
    Group {
      if let image, loadedURL == url, loadedAccountId == NEAccountContext.accountId {
        NEAnimatedImage(image: image, playbackEnabled: visible)
      } else if failed {
        VStack(spacing: 12) {
          Text(NEL10n.text("common_failed")).foregroundColor(tint)
          Button(NEL10n.text("common_retry")) { retryRevision &+= 1 }.foregroundColor(tint)
        }
      } else { ProgressView().tint(tint) }
    }
    .onAppear { visible = true }
    .onDisappear { visible = false }
    .task(id: LoadIdentity(url: url, retryRevision: retryRevision, accountId: NEAccountContext.accountId)) { await load() }
  }

  @MainActor private func load() async {
    if loadedURL == url, loadedAccountId == NEAccountContext.accountId, image != nil { return }
    failed = false
    image = nil
    let requested = url
    let account = NEAccountContext.accountId
    let loaded = await NEImageLoader.shared.load(requested)
    guard !Task.isCancelled, requested == url, NEAccountContext.accountId == account else { return }
    image = loaded
    loadedURL = loaded == nil ? nil : requested
    loadedAccountId = account
    failed = loaded == nil
  }
}

public struct NEImagePagerView: View {
  public let urls: [URL]
  public let onClose: () -> Void
  public let onForward: ((Int) -> Void)?
  @Environment(\.neSkin) private var skin
  @State private var index: Int
  @StateObject private var actions = NEMediaPreviewActions()

  public init(urls: [URL], start: Int, onForward: ((Int) -> Void)? = nil, onClose: @escaping () -> Void) {
    self.urls = urls
    self.onForward = onForward
    self.onClose = onClose
    _index = State(initialValue: min(max(0, start), max(0, urls.count - 1)))
  }

  public var body: some View {
    NavigationView {
      ZStack {
        skin.colors.surface.ignoresSafeArea()
        NENativeImagePager(urls: urls, index: $index, tint: UIColor(skin.colors.textPrimary))
        .accessibilityIdentifier("media.imagePager")
      }
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        NEMediaPreviewToolbar(saving: actions.isSaving, enabled: urls.indices.contains(index), onClose: onClose,
                              onForward: {
                                guard urls.indices.contains(index) else { return }
                                if let onForward { onForward(index) }
                                else { actions.share = NEMediaPreviewShare(url: urls[index]) }
                              }, onSave: {
                                guard urls.indices.contains(index) else { return }
                                actions.save(url: urls[index], video: false)
                              })
      }
    }
    .navigationViewStyle(.stack)
    .tint(skin.colors.textPrimary)
    .sheet(item: $actions.share) { NEActivityView(items: [$0.url]) }
    .onDisappear { actions.cancel() }
  }
}

/// A single UIKit paging owner. SwiftUI updates never restart an interactive
/// transition; the binding changes only when UIKit completes a page transition.
struct NENativeImagePager: UIViewControllerRepresentable {
  let urls: [URL]
  @Binding var index: Int
  let tint: UIColor

  func makeUIViewController(context: Context) -> NEImagePagesController {
    let controller = NEImagePagesController()
    controller.onIndex = { value in index = value }
    controller.configure(urls: urls, index: index, tint: tint)
    return controller
  }

  func updateUIViewController(_ controller: NEImagePagesController, context: Context) {
    controller.onIndex = { value in index = value }
    controller.configure(urls: urls, index: index, tint: tint)
  }
}

final class NEImagePagesController: UIPageViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
  private var urls: [URL] = []
  private var pages: [Int: NEImagePageController] = [:]
  private var tint: UIColor = .label
  private var requiresReload = false
  private var pendingConfiguration: (urls: [URL], index: Int, tint: UIColor)?
  private(set) var isTransitioning = false
  var onIndex: ((Int) -> Void)?
  private var pageVisible = false
  private var accountId: String?

  init() { super.init(transitionStyle: .scroll, navigationOrientation: .horizontal) }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidLoad() {
    super.viewDidLoad()
    dataSource = self
    delegate = self
    view.backgroundColor = .clear
    view.accessibilityIdentifier = "media.nativeImagePager"
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    pageVisible = true
    updatePagePlayback()
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    pageVisible = false
    updatePagePlayback()
  }

  private func updatePagePlayback() {
    let visible = (viewControllers?.first as? NEImagePageController)?.index
    for (index, page) in pages { page.setPlaybackEnabled(pageVisible && index == visible) }
  }

  func configure(urls: [URL], index: Int, tint: UIColor) {
    loadViewIfNeeded()
    guard !isTransitioning else {
      pendingConfiguration = (urls, index, tint)
      return
    }
    self.tint = tint
    let changed = self.urls != urls || accountId != NEAccountContext.accountId
    accountId = NEAccountContext.accountId
    if changed {
      for page in pages.values { page.setPlaybackEnabled(false) }
      self.urls = urls
      pages.removeAll()
      requiresReload = true
    }
    for page in pages.values { page.setTint(tint) }
    guard !isTransitioning else { return }
    guard !urls.isEmpty else {
      setViewControllers(nil, direction: .forward, animated: false)
      updatePagePlayback()
      return
    }
    let target = min(max(index, 0), urls.count - 1)
    let current = (viewControllers?.first as? NEImagePageController)?.index
    guard requiresReload || current != target else { return }
    requiresReload = false
    if let page = page(at: target) {
      setViewControllers([page], direction: target >= (current ?? 0) ? .forward : .reverse, animated: false)
    }
    updatePagePlayback()
  }

  private func page(at index: Int) -> NEImagePageController? {
    guard urls.indices.contains(index) else { return nil }
    if let page = pages[index] { return page }
    let page = NEImagePageController(index: index, url: urls[index], tint: tint)
    pages[index] = page
    return page
  }

  func pageViewController(_ pageViewController: UIPageViewController,
                          viewControllerBefore viewController: UIViewController) -> UIViewController? {
    guard let current = viewController as? NEImagePageController else { return nil }
    return page(at: current.index - 1)
  }

  func pageViewController(_ pageViewController: UIPageViewController,
                          viewControllerAfter viewController: UIViewController) -> UIViewController? {
    guard let current = viewController as? NEImagePageController else { return nil }
    return page(at: current.index + 1)
  }

  func pageViewController(_ pageViewController: UIPageViewController,
                          willTransitionTo pendingViewControllers: [UIViewController]) {
    isTransitioning = true
  }

  func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                          previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
    isTransitioning = false
    guard let current = viewControllers?.first as? NEImagePageController else { return }
    if let pending = pendingConfiguration {
      pendingConfiguration = nil
      configure(urls: pending.urls, index: pending.urls == urls && completed ? current.index : pending.index, tint: pending.tint)
    }
    // Keep a cancelled drag on its existing page; publish no speculative selection.
    let visible = (viewControllers?.first as? NEImagePageController)?.index ?? 0
    if completed { onIndex?(visible) }
    updatePagePlayback()
    pages = pages.filter { abs($0.key - visible) <= 1 }
  }
}

private final class NEImagePageController: UIViewController, UIScrollViewDelegate {
  let index: Int
  private let url: URL
  private let imageView = NEAnimatedImageView(frame: .zero)
  private let scroll = UIScrollView()
  private let spinner = UIActivityIndicatorView(style: .medium)
  private let retry = UIButton(type: .system)
  private var loadTask: Task<Void, Never>?
  private var tint: UIColor

  init(index: Int, url: URL, tint: UIColor) {
    self.index = index
    self.url = url
    self.tint = tint
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  deinit { loadTask?.cancel() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .clear
    scroll.frame = view.bounds
    scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    scroll.minimumZoomScale = 1
    scroll.maximumZoomScale = 3
    scroll.delegate = self
    scroll.isScrollEnabled = false
    scroll.bounces = false
    scroll.contentInsetAdjustmentBehavior = .never
    view.addSubview(scroll)
    imageView.playbackEnabled = false
    imageView.contentMode = .scaleAspectFit
    imageView.translatesAutoresizingMaskIntoConstraints = false
    imageView.accessibilityIdentifier = "media.imagePage.\(index)"
    imageView.isAccessibilityElement = true
    imageView.accessibilityTraits = .image
    scroll.addSubview(imageView)
    NSLayoutConstraint.activate([
      imageView.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
      imageView.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
      imageView.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
      imageView.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
      imageView.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
      imageView.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
    ])
    let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
    doubleTap.numberOfTapsRequired = 2
    view.addGestureRecognizer(doubleTap)
    spinner.translatesAutoresizingMaskIntoConstraints = false
    retry.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(spinner)
    view.addSubview(retry)
    NSLayoutConstraint.activate([
      spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      retry.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      retry.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
    retry.setTitle(NEL10n.text("common_retry"), for: .normal)
    retry.addTarget(self, action: #selector(startLoading), for: .touchUpInside)
    setTint(tint)
    startLoading()
  }

  func setPlaybackEnabled(_ enabled: Bool) {
    imageView.playbackEnabled = enabled
  }

  func setTint(_ color: UIColor) {
    tint = color
    spinner.color = color
    retry.tintColor = color
  }

  @objc private func startLoading() {
    guard imageView.image == nil else { return }
    loadTask?.cancel()
    retry.isHidden = true
    spinner.startAnimating()
    let requested = url
    loadTask = Task { [weak self] in
      let account = NEAccountContext.accountId
      let image = await NEImageLoader.shared.load(requested)
      guard !Task.isCancelled, let self, NEAccountContext.accountId == account else { return }
      self.spinner.stopAnimating()
      self.imageView.image = image
      self.retry.isHidden = image != nil
    }
  }

  func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
  func scrollViewDidZoom(_ scrollView: UIScrollView) { scrollView.isScrollEnabled = scrollView.zoomScale > 1.01 }
  @objc private func toggleZoom(_ recognizer: UITapGestureRecognizer) {
    if scroll.zoomScale > 1.01 { scroll.setZoomScale(1, animated: true) }
    else {
      let point = recognizer.location(in: imageView)
      let size = CGSize(width: scroll.bounds.width / 2, height: scroll.bounds.height / 2)
      scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                            width: size.width, height: size.height), animated: true)
    }
  }
}

public struct NEVideoPreviewView: View {
  public let url: URL
  public let onClose: () -> Void
  public let onForward: (() -> Void)?
  @Environment(\.neSkin) private var skin
  @Environment(\.scenePhase) private var scenePhase
  @State private var player: AVPlayer
  @State private var presentationSize: CGSize = .zero
  @StateObject private var source: NEVideoPreviewSource
  @State private var installedURL: URL?
  @State private var visible = false
  @State private var autoplayPending = false
  @StateObject private var actions = NEMediaPreviewActions()

  public init(url: URL, onForward: (() -> Void)? = nil, onClose: @escaping () -> Void) {
    self.init(url: url, source: NEVideoPreviewSource(), onForward: onForward, onClose: onClose)
  }

  init(url: URL, source: NEVideoPreviewSource, onForward: (() -> Void)? = nil,
       onClose: @escaping () -> Void) {
    self.url = url
    self.onForward = onForward
    self.onClose = onClose
    _player = State(initialValue: AVPlayer())
    _source = StateObject(wrappedValue: source)
  }

  public var body: some View {
    NavigationView {
      GeometryReader { geometry in
        let ratio = presentationSize.width > 0 && presentationSize.height > 0
          ? presentationSize.width / presentationSize.height : 4 / 3
        let width = min(geometry.size.width, geometry.size.height * ratio)
        ZStack {
          skin.colors.surface.ignoresSafeArea()
          NEVideoPlayerSurface(player: player, presentationSize: $presentationSize, onFailure: playbackFailed)
            .frame(width: width, height: width / ratio)
            .accessibilityIdentifier("media.videoPlayer")
          if source.isLoading {
            ProgressView().tint(skin.colors.accent)
              .accessibilityIdentifier("media.videoLoading")
          } else if source.failed {
            NEEmptyStateView(icon: "video.slash", title: NEL10n.text("common_failed"),
              message: NEL10n.text("chat_download_failed"), actionTitle: NEL10n.text("common_retry"),
              action: { prepareSource(bypassCache: true) })
              .background(skin.colors.surface)
              .accessibilityIdentifier("media.videoError")
          }
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
      }
      .background(skin.colors.surface.ignoresSafeArea())
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        NEMediaPreviewToolbar(saving: actions.isSaving, enabled: installedURL != nil && !source.failed,
                              onClose: onClose,
                              onForward: {
                                pausePlayback()
                                if let onForward { onForward() }
                                else if let local = installedURL { actions.share = NEMediaPreviewShare(url: local) }
                              }, onSave: {
                                if let local = installedURL { actions.save(url: local, video: true) }
                              })
      }
    }
    .navigationViewStyle(.stack)
    .tint(skin.colors.textPrimary)
    .sheet(item: $actions.share) { NEActivityView(items: [$0.url]) }
    .onAppear {
      visible = true
      if installedURL == nil { prepareSource() }
    }
    .onChange(of: url) { _ in if visible { prepareSource() } }
    // Observe committed state: a synchronous prepare can publish nil then a
    // local URL before SwiftUI subscribes. Replaying those older values must
    // never clear the already-installed item or consume its autoplay intent.
    .onChange(of: source.resolvedURL) { installSource($0) }
    .onChange(of: scenePhase) { phase in
      if phase != .active { pausePlayback() }
    }
    .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
      if (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
        == AVAudioSession.InterruptionType.began.rawValue {
        pausePlayback()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { notification in
      if (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
        == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
        pausePlayback()
      }
    }
    .onDisappear {
      visible = false
      pausePlayback()
      source.cancel()
      player.replaceCurrentItem(with: nil)
      installedURL = nil
      actions.cancel()
    }
  }

  private func prepareSource(bypassCache: Bool = false) {
    guard visible else { return }
    player.pause()
    player.replaceCurrentItem(with: nil)
    installedURL = nil
    presentationSize = .zero
    // Configure audio on the explicit entry/retry, before an asynchronous
    // download can be paused. Native Play after returning must still use the
    // movie category without reactivating audio from a background completion.
    autoplayPending = configurePlaybackAudio()
    source.prepare(url, bypassCache: bypassCache)
    // An injected/reused source may already be ready and correctly choose not
    // to publish the same URL again.
    if let local = source.resolvedURL { installSource(local) }
  }

  private func installSource(_ local: URL?) {
    guard visible else { return }
    guard let local, source.isCurrentSession else {
      player.pause()
      player.replaceCurrentItem(with: nil)
      installedURL = nil
      return
    }
    guard installedURL != local || player.currentItem == nil else { return }
    installedURL = local
    presentationSize = .zero
    player.replaceCurrentItem(with: AVPlayerItem(url: local))
    // Source completion can follow an interruption/background event. Install
    // the item for native Play, while preserving that explicit pause intent.
    if autoplayPending, UIApplication.shared.applicationState == .active { startPlayback() }
    autoplayPending = false
  }

  private func pausePlayback() {
    autoplayPending = false
    player.pause()
  }

  private func playbackFailed(_ item: AVPlayerItem) {
    guard visible, player.currentItem === item, source.isCurrentSession else { return }
    pausePlayback()
    source.playbackFailed()
  }

  private func startPlayback() {
    player.play()
  }

  private func configurePlaybackAudio() -> Bool {
    do {
      // Video must be audible with the silent switch on, including after a
      // recorder left the shared session configured for receiver input/output.
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .moviePlayback)
      try session.setActive(true)
      player.isMuted = false
      player.volume = 1
      return true
    } catch {
      NEToast.show(NEL10n.text("common_failed"), style: .error)
      return false
    }
  }
}

/// Let AVKit retain its real playback controls while sizing the video itself to its
/// source aspect. Letterboxing belongs to the themed page, not a black full-screen player.
private struct NEVideoPlayerSurface: UIViewControllerRepresentable {
  let player: AVPlayer
  @Binding var presentationSize: CGSize
  let onFailure: (AVPlayerItem) -> Void

  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let controller = AVPlayerViewController()
    controller.player = player
    controller.videoGravity = .resizeAspect
    controller.view.backgroundColor = .clear
    context.coordinator.observe(player.currentItem, onFailure: onFailure)
    return controller
  }

  func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
    controller.player = player
    context.coordinator.observe(player.currentItem, onFailure: onFailure)
  }

  func makeCoordinator() -> Coordinator { Coordinator(size: $presentationSize) }

  final class Coordinator {
    var size: Binding<CGSize>
    private var observation: NSKeyValueObservation?
    private var statusObservation: NSKeyValueObservation?
    private weak var observedItem: AVPlayerItem?
    private var generation = UUID()
    init(size: Binding<CGSize>) { self.size = size }
    func observe(_ item: AVPlayerItem?, onFailure: @escaping (AVPlayerItem) -> Void) {
      guard observedItem !== item else { return }
      observation = nil
      statusObservation = nil
      observedItem = item
      generation = UUID()
      let request = generation
      observation = item?.observe(\.presentationSize, options: [.initial, .new]) { [weak self] item, _ in
        let value = item.presentationSize
        guard value.width > 0, value.height > 0 else { return }
        DispatchQueue.main.async {
          guard let self, self.generation == request, self.observedItem === item else { return }
          self.size.wrappedValue = value
        }
      }
      statusObservation = item?.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
        guard item.status == .failed else { return }
        DispatchQueue.main.async {
          guard let self, self.generation == request, self.observedItem === item else { return }
          onFailure(item)
        }
      }
    }
  }
}

private struct NEMediaPreviewToolbar: ToolbarContent {
  let saving: Bool
  let enabled: Bool
  let onClose: () -> Void
  let onForward: () -> Void
  let onSave: () -> Void

  var body: some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
      Button(action: onClose) { Image(systemName: "xmark") }
        .accessibilityLabel(NEL10n.text("common_close"))
        .accessibilityIdentifier("media.close")
    }
    ToolbarItemGroup(placement: .navigationBarTrailing) {
      Button(action: onForward) { Image(systemName: "arrowshape.turn.up.right") }
        .disabled(!enabled)
        .accessibilityLabel(NEL10n.text("action_forward"))
        .accessibilityIdentifier("media.forward")
      Button(action: onSave) {
        if saving { ProgressView() } else { Image(systemName: "arrow.down.to.line") }
      }
      .disabled(!enabled || saving)
      .accessibilityLabel(NEL10n.text("common_save"))
      .accessibilityIdentifier("media.save")
    }
  }
}

private struct NEMediaPreviewShare: Identifiable {
  let id = UUID()
  let url: URL
}

@MainActor
private final class NEMediaPreviewActions: ObservableObject {
  @Published private(set) var isSaving = false
  @Published var share: NEMediaPreviewShare?
  private var task: Task<Void, Never>?

  func cancel() { task?.cancel() }

  func save(url: URL, video: Bool) {
    guard !isSaving else { return }
    // UIKit consumers must supply the host's privacy copy. Avoid invoking a protected
    // system API at all if the host has not declared photo-library addition access.
    guard let copy = Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") as? String,
          !copy.isEmpty else {
      NEToast.show(NEL10n.text("common_no_permission"), style: .error)
      return
    }
    isSaving = true
    task = Task {
      defer { isSaving = false; task = nil }
      do {
        let authorization = await withCheckedContinuation { continuation in
          PHPhotoLibrary.requestAuthorization(for: .addOnly) { continuation.resume(returning: $0) }
        }
        try Task.checkCancellation()
        guard authorization == .authorized || authorization == .limited else {
          NEToast.show(NEL10n.text("common_no_permission"), style: .error)
          return
        }
        var temporary: URL?
        defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }
        let local: URL
        if url.isFileURL { local = url }
        else {
          let (downloaded, response) = try await URLSession.shared.download(from: url)
          defer { try? FileManager.default.removeItem(at: downloaded) }
          guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
          }
          let suffix = url.pathExtension.isEmpty ? (video ? "mov" : "jpg") : url.pathExtension
          let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("media-save-" + UUID().uuidString).appendingPathExtension(suffix)
          try FileManager.default.moveItem(at: downloaded, to: destination)
          temporary = destination
          local = destination
        }
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
          PHPhotoLibrary.shared().performChanges {
            if video { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: local) }
            else { PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: local) }
          } completionHandler: { success, error in
            if success { continuation.resume() }
            else { continuation.resume(throwing: error ?? URLError(.cannotCreateFile)) }
          }
        }
        if !Task.isCancelled { NEToast.show(NEL10n.text("common_done"), style: .success) }
      } catch {
        if !Task.isCancelled { NEToast.show(NEL10n.text("chat_download_failed"), style: .error) }
      }
    }
  }
}

/// A document reader, distinct from the attachment thumbnail in the share sheet.
public struct NEFilePreviewView: View {
  public let url: URL
  public let fileName: String
  public let onClose: () -> Void
  @Environment(\.neSkin) private var skin
  @State private var document: NEFilePreviewDocument?
  @State private var failed = false

  public init(url: URL, fileName: String = "", onClose: @escaping () -> Void) {
    self.url = url
    self.fileName = fileName
    self.onClose = onClose
  }

  public var body: some View {
    Group {
      if let document {
        NEFileQuickLookController(document: document, tint: UIColor(skin.colors.textPrimary), onClose: onClose)
          .ignoresSafeArea()
      } else {
        NavigationView {
          Group {
            if failed {
              NEEmptyStateView(icon: "doc", title: NEL10n.text("file_preview_failed"),
                message: NEL10n.text("file_preview_failed_hint"))
                .accessibilityIdentifier("file.preview.error")
            } else {
              ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
          }
          .background(skin.colors.surface.ignoresSafeArea())
          .navigationTitle(fileName.isEmpty ? url.lastPathComponent : URL(fileURLWithPath: fileName).lastPathComponent)
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button(NEL10n.text("common_close"), action: onClose)
                .accessibilityIdentifier("file.preview.close")
            }
          }
        }
        .navigationViewStyle(.stack)
        .tint(skin.colors.textPrimary)
      }
    }
    .task(id: PreparationIdentity(url: url, fileName: fileName)) {
      document = nil
      failed = false
      do {
        let source = url
        let name = fileName
        let prepared = try await Task.detached(priority: .userInitiated) {
          try NEFilePreviewDocument.prepare(url: source, fileName: name)
        }.value
        guard !Task.isCancelled else { return }
        document = prepared
      } catch {
        guard !Task.isCancelled else { return }
        failed = true
      }
    }
  }

  private struct PreparationIdentity: Equatable {
    let url: URL
    let fileName: String
  }
}

/// Immutable URLs can cross the preparation task boundary. Only this object's
/// own temporary directory is removed on release; the SDK cache is never moved.
final class NEFilePreviewDocument: NSObject, QLPreviewItem, @unchecked Sendable {
  let previewItemURL: URL?
  let previewItemTitle: String?
  private let temporaryDirectory: URL?

  private init(url: URL, title: String, temporaryDirectory: URL? = nil) {
    previewItemURL = url
    previewItemTitle = title
    self.temporaryDirectory = temporaryDirectory
  }

  static func prepare(url: URL, fileName: String) throws -> NEFilePreviewDocument {
    let manager = FileManager.default
    guard url.isFileURL, manager.isReadableFile(atPath: url.path),
          (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
      throw CocoaError(.fileReadNoSuchFile)
    }
    let basename = fileName.isEmpty ? url.lastPathComponent : URL(fileURLWithPath: fileName).lastPathComponent
    let title = basename.isEmpty ? url.lastPathComponent : basename
    let expectedExtension = URL(fileURLWithPath: title).pathExtension
    guard !expectedExtension.isEmpty,
          url.pathExtension.caseInsensitiveCompare(expectedExtension) != .orderedSame else {
      return NEFilePreviewDocument(url: url, title: title)
    }
    let directory = manager.temporaryDirectory.appendingPathComponent("ne-file-preview-\(UUID().uuidString)", isDirectory: true)
    do {
      try manager.createDirectory(at: directory, withIntermediateDirectories: true)
      let target = directory.appendingPathComponent(title)
      try manager.copyItem(at: url, to: target)
      return NEFilePreviewDocument(url: target, title: title, temporaryDirectory: directory)
    } catch {
      try? manager.removeItem(at: directory)
      throw error
    }
  }

  deinit {
    if let temporaryDirectory { try? FileManager.default.removeItem(at: temporaryDirectory) }
  }
}

private struct NEFileQuickLookController: UIViewControllerRepresentable {
  let document: NEFilePreviewDocument
  let tint: UIColor
  let onClose: () -> Void

  func makeCoordinator() -> Coordinator { Coordinator(document: document, onClose: onClose) }

  func makeUIViewController(context: Context) -> UINavigationController {
    let preview = QLPreviewController()
    preview.dataSource = context.coordinator
    preview.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close,
      target: context.coordinator, action: #selector(Coordinator.close))
    preview.navigationItem.leftBarButtonItem?.accessibilityIdentifier = "file.preview.close"
    let navigation = UINavigationController(rootViewController: preview)
    preview.view.accessibilityIdentifier = "file.preview.content"
    navigation.navigationBar.tintColor = tint
    return navigation
  }

  func updateUIViewController(_ controller: UINavigationController, context: Context) {
    controller.navigationBar.tintColor = tint
    context.coordinator.onClose = onClose
    if context.coordinator.document !== document {
      context.coordinator.document = document
      (controller.viewControllers.first as? QLPreviewController)?.reloadData()
    }
  }

  @MainActor final class Coordinator: NSObject, QLPreviewControllerDataSource {
    var document: NEFilePreviewDocument
    var onClose: () -> Void
    init(document: NEFilePreviewDocument, onClose: @escaping () -> Void) {
      self.document = document
      self.onClose = onClose
    }
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { document }
    @objc func close() { onClose() }
  }
}

public struct NEActivityView: UIViewControllerRepresentable {
  public let items: [Any]
  public init(items: [Any]) { self.items = items }
  public func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: items, applicationActivities: nil)
  }
  public func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
