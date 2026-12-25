import SwiftUI
import UIKit
import NEChatCoreKitOS
import NEConversationUIKitOS
import NEContactUIKitOS
enum HomeTabMetrics {
  /// UIKit centers the composite image in the icon slot above the hidden title
  /// area; this top inset moves the visible icon + title group to the capsule center.
  static let compositeTopInset: CGFloat = 15
}

struct HomeTabView: View {
  @EnvironmentObject private var appState: NEAppState
  @State private var selection: Int = {
    if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-NETab=") })?.split(separator: "=").last,
       let value = Int(arg) {
      return min(max(value, 0), 2)
    }
    return 0
  }()

  var body: some View {
    HomeNativeTabs(
      selection: $selection,
      conversationStore: appState.conversationStore,
      contactStore: appState.contactStore
    )
      .onReceive(NotificationCenter.default.publisher(for: .NEConversationOpen)) { _ in
        selection = 0
      }
      .navigationBarHidden(true)
  }
}

/// Keep the system tab container in charge of safe areas, keyboard behavior and glass.
/// Observe badge sources directly because NEAppState does not republish nested stores.
private struct HomeNativeTabs: View {
  @Binding var selection: Int
  @ObservedObject var conversationStore: NEConversationStore
  @ObservedObject var contactStore: NEContactStore
  @EnvironmentObject private var localization: NELocalizationManager
  @Environment(\.neSkin) private var skin
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.displayScale) private var displayScale
  @Environment(\.layoutDirection) private var layoutDirection
  @State private var unreadScope = "home.unread.\(UUID().uuidString)"
  @State private var isVisible = false

  var body: some View {
    tabs
      .background(skin.colors.canvas)
      .onAppear {
        isVisible = true
        contactStore.beginUnreadScope(unreadScope)
      }
      .onDisappear {
        isVisible = false
        contactStore.endUnreadScope(unreadScope)
      }
      .onChange(of: scenePhase) { phase in
        if phase == .active, isVisible { contactStore.beginUnreadScope(unreadScope) }
      }
  }

  @ViewBuilder
  private var tabs: some View {
    if #available(iOS 18.0, *) {
      TabView(selection: $selection) {
        Tab(value: 0) {
          conversationPage
        } label: {
          compositeTabLabel("tab_chat", icon: skin.icons.tabChat,
                            hasUnread: conversationStore.totalUnread > 0, isSelected: selection == 0)
        }

        Tab(value: 1) {
          contactPage
        } label: {
          compositeTabLabel("tab_contacts", icon: skin.icons.tabContacts,
                            hasUnread: contactStore.verificationUnreadCount > 0, isSelected: selection == 1)
        }

        Tab(value: 2) {
          settingsPage
        } label: {
          compositeTabLabel("tab_settings", icon: skin.icons.tabSettings, isSelected: selection == 2)
        }
      }
      .tint(skin.colors.textPrimary)
      .background {
        HomeTabBarAccessibilitySync(
          titles: [
            localization.string("tab_chat"),
            localization.string("tab_contacts"),
            localization.string("tab_settings")
          ],
          unreadValues: [
            conversationStore.totalUnread > 0 ? localization.string("chat_unread") : nil,
            contactStore.verificationUnreadCount > 0 ? localization.string("chat_unread") : nil,
            nil
          ],
          isRightToLeft: layoutDirection == .rightToLeft,
          selection: selection
        )
        .allowsHitTesting(false)
      }
    } else {
      TabView(selection: $selection) {
        conversationPage
          .tabItem {
            tabLabel("tab_chat", icon: skin.icons.tabChat,
                     hasUnread: conversationStore.totalUnread > 0, isSelected: selection == 0)
          }
          .tag(0)
        contactPage
          .tabItem {
            tabLabel("tab_contacts", icon: skin.icons.tabContacts,
                     hasUnread: contactStore.verificationUnreadCount > 0, isSelected: selection == 1)
          }
          .tag(1)
        settingsPage
          .tabItem {
            tabLabel("tab_settings", icon: skin.icons.tabSettings, isSelected: selection == 2)
          }
          .tag(2)
      }
      .tint(skin.colors.textPrimary)
      .background {
        // iOS 15–17 cache a SwiftUI `tabItem` label and do not always rebuild
        // its custom image when the selection binding changes. Keep the native
        // tab bar in charge, but explicitly provide both image states so the
        // selected icon switches on those OS versions as well.
        HomeLegacyTabImageSync(
          titles: tabTitles,
          images: tabImages(selected: false),
          selectedImages: tabImages(selected: true),
          unreadValues: tabUnreadValues
        )
        .allowsHitTesting(false)
      }
    }
  }

  private var tabTitles: [String] {
    [localization.string("tab_chat"), localization.string("tab_contacts"), localization.string("tab_settings")]
  }

  private var tabUnreadValues: [String?] {
    [
      conversationStore.totalUnread > 0 ? localization.string("chat_unread") : nil,
      contactStore.verificationUnreadCount > 0 ? localization.string("chat_unread") : nil,
      nil
    ]
  }

  private func tabImages(selected: Bool) -> [UIImage?] {
    let selectedColor = selected ? UIColor(skin.colors.textPrimary) : UIColor(skin.colors.textSecondary)
    return [
      tabIconImage(icon: skin.icons.tabChat, hasUnread: conversationStore.totalUnread > 0, color: selectedColor),
      tabIconImage(icon: skin.icons.tabContacts, hasUnread: contactStore.verificationUnreadCount > 0, color: selectedColor),
      tabIconImage(icon: skin.icons.tabSettings, hasUnread: false, color: selectedColor)
    ]
  }

  private var conversationPage: some View {
    NEConversationUIModule.list(store: conversationStore)
      .tint(skin.colors.accent)
      .accentColor(skin.colors.accent)
  }

  private var contactPage: some View {
    NEContactUIModule.list(store: contactStore)
      .tint(skin.colors.accent)
      .accentColor(skin.colors.accent)
  }

  private var settingsPage: some View {
    SettingsView()
      .tint(skin.colors.accent)
      .accentColor(skin.colors.accent)
  }

  @ViewBuilder
  private func compositeTabLabel(_ title: String, icon: NESkinToken.NEIcon,
                                 hasUnread: Bool = false, isSelected: Bool) -> some View {
    if let image = compositeTabImage(title, icon: icon, hasUnread: hasUnread, isSelected: isSelected) {
      Label { Text("") } icon: {
        Image(uiImage: image).renderingMode(.original)
      }
    } else {
      tabLabel(title, icon: icon, hasUnread: hasUnread, isSelected: isSelected)
    }
  }

  /// The current system floating tab bar resets the title text color of template
  /// images. Render the selected/unselected icon and title colors together so
  /// the system container can keep the glass, interaction and safe-area behavior.
  private func compositeTabImage(_ title: String, icon: NESkinToken.NEIcon,
                                 hasUnread: Bool, isSelected: Bool) -> UIImage? {
    let color = isSelected ? UIColor(skin.colors.textPrimary) : UIColor(skin.colors.textSecondary)
    let iconSize = skin.tabIconSize
    let iconImage = tabIconImage(icon: icon, hasUnread: hasUnread, color: color)
    guard let iconImage else { return nil }

    let text = localization.string(title)
    let font = UIFont.systemFont(ofSize: 10, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let textSize = (text as NSString).size(withAttributes: attributes)
    let width = max(iconSize, ceil(textSize.width))
    let gap: CGFloat = 1
    let topPadding = HomeTabMetrics.compositeTopInset
    let contentHeight = iconSize + gap + ceil(textSize.height)
    let height = topPadding + contentHeight
    let format = UIGraphicsImageRendererFormat()
    format.scale = displayScale
    format.opaque = false
    return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
      let iconRect = CGRect(x: (width - iconSize) / 2, y: topPadding, width: iconSize, height: iconSize)
      iconImage.draw(in: iconRect)
      let textRect = CGRect(x: (width - textSize.width) / 2, y: topPadding + iconSize + gap,
                            width: textSize.width, height: textSize.height)
      (text as NSString).draw(in: textRect, withAttributes: attributes)
    }.withRenderingMode(.alwaysOriginal)
  }

  private func tabIconImage(icon: NESkinToken.NEIcon, hasUnread: Bool, color: UIColor) -> UIImage? {
    if let asset = icon.assetName {
      return NETabIcon.renderedImage(
        asset: asset, size: skin.tabIconSize, showsUnreadDot: hasUnread, color: color,
        unreadColor: UIColor(skin.colors.unread), unreadDotSize: skin.unreadDotSize,
        displayScale: displayScale, isRightToLeft: layoutDirection == .rightToLeft
      )
    }
    if let systemName = icon.systemName {
      let configuration = UIImage.SymbolConfiguration(pointSize: skin.tabIconSize, weight: .regular)
      return UIImage(systemName: systemName, withConfiguration: configuration)?
        .withTintColor(color, renderingMode: .alwaysOriginal)
    }
    return nil
  }

  private func tabLabel(_ title: String, icon: NESkinToken.NEIcon, hasUnread: Bool = false,
                        isSelected: Bool) -> some View {
    let color = isSelected ? skin.colors.textPrimary : skin.colors.textSecondary
    return Label {
      Text(localization.string(title))
        .foregroundColor(color)
    } icon: {
      if let asset = icon.assetName {
        NETabIcon(asset: asset, size: skin.tabIconSize, showsUnreadDot: hasUnread, color: color)
      } else if let systemName = icon.systemName {
        Image(systemName: systemName)
          .foregroundColor(color)
      }
    }
    .accessibilityValue(hasUnread ? localization.string("chat_unread") : "")
  }
}

/// The visible tab title is rendered into the item image, so restore the matching
/// accessibility label and unread value on the native tab bar items.
private struct HomeTabBarAccessibilitySync: UIViewControllerRepresentable {
  let titles: [String]
  let unreadValues: [String?]
  let isRightToLeft: Bool
  let selection: Int

  func makeUIViewController(context: Context) -> Controller {
    let controller = Controller()
    controller.titles = titles
    controller.unreadValues = unreadValues
    controller.isRightToLeft = isRightToLeft
    controller.selection = selection
    return controller
  }

  func updateUIViewController(_ controller: Controller, context: Context) {
    controller.titles = titles
    controller.unreadValues = unreadValues
    controller.isRightToLeft = isRightToLeft
    controller.selection = selection
    controller.apply()
    DispatchQueue.main.async { [weak controller] in
      controller?.apply()
    }
  }

  final class Controller: UIViewController {
    var titles: [String] = []
    var unreadValues: [String?] = []
    var isRightToLeft = false
    var selection = 0

    override func loadView() {
      let view = UIView()
      view.isUserInteractionEnabled = false
      view.isAccessibilityElement = false
      view.accessibilityElementsHidden = true
      self.view = view
    }

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      apply()
      DispatchQueue.main.async { [weak self] in
        self?.apply()
      }
    }

    override func viewDidLayoutSubviews() {
      super.viewDidLayoutSubviews()
      apply()
    }

    func apply() {
      guard let tabBarController = findTabBarController(),
            let items = tabBarController.tabBar.items,
            items.count == titles.count else { return }
      for (index, item) in items.enumerated() {
        if item.title != titles[index] {
          item.title = titles[index]
        }
        if item.accessibilityLabel != titles[index] {
          item.accessibilityLabel = titles[index]
        }
        let value = unreadValues[index]
        if item.accessibilityValue != value {
          item.accessibilityValue = value
        }
      }
      syncVisibleTabButtons(in: tabBarController.view)
    }

    /// The title is already drawn into the original-color item image. Keep the
    /// native title for the accessibility buttons, then hide the duplicate
    /// UIKit title label so only the colored title is visible.
    private func syncVisibleTabButtons(in rootView: UIView) {
      let buttons = descendants(of: rootView).compactMap { $0 as? UIControl }.filter { view in
        let name = NSStringFromClass(type(of: view))
        return view.window != nil && !view.isHidden && view.alpha > 0.01 &&
          (name.contains("UITabButton") || name.contains("TabBarButton"))
      }
      guard buttons.count >= titles.count else { return }
      let keyed = buttons.map { button -> (button: UIControl, frame: CGRect) in
        (button, button.convert(button.bounds, to: rootView))
      }
      let minX = keyed.map(\.frame.midX).min() ?? 0
      let maxX = keyed.map(\.frame.midX).max() ?? 0
      let minY = keyed.map(\.frame.midY).min() ?? 0
      let maxY = keyed.map(\.frame.midY).max() ?? 0
      let horizontal = (maxX - minX) >= (maxY - minY)
      let groups = Dictionary(grouping: keyed, by: { item in
        Int((horizontal ? item.frame.midX : item.frame.midY).rounded())
      })
      let positions = groups.keys.sorted()
      guard positions.count == titles.count else { return }
      let ordered = horizontal && isRightToLeft ? Array(positions.reversed()) : positions
      for (index, position) in ordered.enumerated() {
        for item in groups[position] ?? [] {
          if item.button.accessibilityLabel != titles[index] {
            item.button.accessibilityLabel = titles[index]
          }
          let value = unreadValues[index]
          if item.button.accessibilityValue != value {
            item.button.accessibilityValue = value
          }
          for label in descendants(of: item.button).compactMap({ $0 as? UILabel }) where !label.isHidden {
            label.isHidden = true
          }
        }
      }
    }

    private func descendants(of view: UIView) -> [UIView] {
      [view] + view.subviews.flatMap(descendants)
    }

    private func findTabBarController() -> UITabBarController? {
      var current: UIViewController? = self
      while let controller = current {
        if let tabBarController = controller as? UITabBarController {
          return tabBarController
        }
        current = controller.parent
      }
      guard let root = view.window?.rootViewController ?? topMostParent() else { return nil }
      return findTabBarController(in: root)
    }

    private func topMostParent() -> UIViewController? {
      var current: UIViewController? = self
      while let parent = current?.parent {
        current = parent
      }
      return current
    }

    private func findTabBarController(in controller: UIViewController) -> UITabBarController? {
      if let tabBarController = controller as? UITabBarController {
        return tabBarController
      }
      for child in controller.children {
        if let found = findTabBarController(in: child) {
          return found
        }
      }
      return nil
    }
  }
}

/// Applies both native image states for the existing tab container. The
/// iOS 18 `Tab` API updates its label image with selection, while the older
/// `tabItem` API can retain the first rendered image until the view is rebuilt.
private struct HomeLegacyTabImageSync: UIViewControllerRepresentable {
  let titles: [String]
  let images: [UIImage?]
  let selectedImages: [UIImage?]
  let unreadValues: [String?]

  func makeUIViewController(context: Context) -> Controller {
    let controller = Controller()
    controller.titles = titles
    controller.images = images
    controller.selectedImages = selectedImages
    controller.unreadValues = unreadValues
    return controller
  }

  func updateUIViewController(_ controller: Controller, context: Context) {
    controller.titles = titles
    controller.images = images
    controller.selectedImages = selectedImages
    controller.unreadValues = unreadValues
    controller.apply()
    DispatchQueue.main.async { [weak controller] in
      controller?.apply()
    }
  }

  final class Controller: UIViewController {
    var titles: [String] = []
    var images: [UIImage?] = []
    var selectedImages: [UIImage?] = []
    var unreadValues: [String?] = []
    private var appliedImages: [UIImage?] = []
    private var appliedSelectedImages: [UIImage?] = []

    override func loadView() {
      let view = UIView()
      view.isUserInteractionEnabled = false
      view.isAccessibilityElement = false
      view.accessibilityElementsHidden = true
      self.view = view
    }

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      apply()
      DispatchQueue.main.async { [weak self] in
        self?.apply()
      }
    }

    override func viewDidLayoutSubviews() {
      super.viewDidLayoutSubviews()
      apply()
    }

    func apply() {
      guard let tabBarController = findTabBarController(),
            let items = tabBarController.tabBar.items,
            items.count == titles.count,
            images.count == items.count,
            selectedImages.count == items.count else { return }
      let imagesChanged = appliedImages.count != images.count || zip(appliedImages, images).contains { !sameImage($0, $1) }
      let selectedImagesChanged = appliedSelectedImages.count != selectedImages.count ||
        zip(appliedSelectedImages, selectedImages).contains { !sameImage($0, $1) }
      for index in items.indices {
        let item = items[index]
        // SwiftUI may recreate a UITabBarItem after selection. Restore the
        // desired state even when our cached variant itself did not change.
        if imagesChanged || !sameImage(item.image, images[index]) { item.image = images[index] }
        if selectedImagesChanged || !sameImage(item.selectedImage, selectedImages[index]) {
          item.selectedImage = selectedImages[index]
        }
        if item.title != titles[index] { item.title = titles[index] }
        if item.accessibilityLabel != titles[index] { item.accessibilityLabel = titles[index] }
        let value = unreadValues.indices.contains(index) ? unreadValues[index] : nil
        if item.accessibilityValue != value { item.accessibilityValue = value }
      }
      if imagesChanged { appliedImages = images }
      if selectedImagesChanged { appliedSelectedImages = selectedImages }
    }

    private func sameImage(_ lhs: UIImage?, _ rhs: UIImage?) -> Bool {
      switch (lhs, rhs) {
      case (nil, nil): return true
      case let (lhs?, rhs?): return lhs.pngData() == rhs.pngData()
      default: return false
      }
    }

    private func findTabBarController() -> UITabBarController? {
      var current: UIViewController? = self
      while let controller = current {
        if let tabBarController = controller as? UITabBarController { return tabBarController }
        current = controller.parent
      }
      guard let root = view.window?.rootViewController else { return nil }
      return findTabBarController(in: root)
    }

    private func findTabBarController(in controller: UIViewController) -> UITabBarController? {
      if let tabBarController = controller as? UITabBarController { return tabBarController }
      for child in controller.children {
        if let found = findTabBarController(in: child) { return found }
      }
      return nil
    }
  }
}
