import SwiftUI
import NEChatCoreKitOS
private struct NEContactHeaderFramesKey: PreferenceKey {
  static let defaultValue: [String: CGFloat] = [:]

  static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
    value.merge(nextValue(), uniquingKeysWith: { _, next in next })
  }
}

struct ContactListView: View {
  static let onlineIndicatorStyle: NEAvatarView.OnlineIndicatorStyle = .chatHeader
  @ObservedObject var store: NEContactStore
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin

  @State private var currentLetter: String?
  @State private var onlineScope = "contacts.\(UUID().uuidString)"
  @State private var isPageVisible = false

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(NEL10n.text("tab_contacts"))
          .font(Font(ne: skin.fonts.largeTitle))
          .foregroundColor(skin.colors.textTitle)
        Spacer()
        Button {
          openQuickEntry(.newContacts)
        } label: {
          NEIconView(skin.icons.contactsAdd, size: 24, color: skin.colors.textTitle)
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NEL10n.text("add_contact"))
        .accessibilityIdentifier("contacts.addFriend")
      }
      .padding(.horizontal, skin.spacing.xl)
      .padding(.top, skin.spacing.s)

      NESearchBar(text: .constant(""), placeholder: NEL10n.text("common_search"),
                  onActivate: { appState.router.push(.friendSearch) })
        .accessibilityIdentifier("contacts.search")
        .accessibilityAddTraits(.isButton)
        .padding(.horizontal, skin.spacing.m)
        .padding(.vertical, skin.spacing.s)

      content
    }
    .background(skin.colors.canvas)
    .onAppear {
      isPageVisible = true
      store.start()
      // Subscribe once for the loaded contact projection instead of changing the
      // parent view state from every LazyVStack row while it is decelerating.
      // Per-row onAppear/onDisappear callbacks are delivered in a different
      // order on older SwiftUI releases and can make the scroll anchor jump.
      syncOnlineSubscriptions()
    }
    .onDisappear {
      isPageVisible = false
      store.clearOnlineStatusSubscriptions(scope: onlineScope)
      // Keep the contact store active while the home tab or a child route is
      // covering this page. ConversationListView follows the same lifecycle:
      // stopping here reloads the sections on every return and makes SwiftUI's
      // ScrollView lose its native content offset.
    }
    .onChange(of: store.items.map(\.accountId)) { _ in
      // The initial reload completes after onAppear. Keep the page-scoped
      // subscription in sync with newly loaded friends without tying it to row
      // virtualization or online-status changes.
      syncOnlineSubscriptions()
    }
  }

  private func syncOnlineSubscriptions() {
    guard isPageVisible else { return }
    store.clearOnlineStatusSubscriptions(scope: onlineScope)
    store.subscribeOnlineStatus(accountIds: store.items.map(\.accountId), scope: onlineScope)
  }

  private var content: some View {
    ScrollViewReader { proxy in
      // `.trailing` is semantic: it is the physical right edge in LTR and
      // the physical left edge in RTL. Keeping one alignment avoids the
      // common double-mirroring error of choosing `.leading` for RTL.
      ZStack(alignment: .trailing) {
        ScrollView {
          LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
            quickEntries

            if store.sections.isEmpty {
              if store.isLoading && store.items.isEmpty {
                NELoadingView(style: .skeleton(rows: 3))
              } else {
                NEEmptyStateView(
                  assetIcon: skin.icons.tabContacts.assetName ?? "tab_contacts",
                  title: NEL10n.text("contacts_empty_title"),
                  message: NEL10n.text("contacts_empty_message"),
                  actionTitle: NEL10n.text("add_contact"),
                  action: { openQuickEntry(.newContacts) }
                )
                .accessibilityIdentifier("contacts.empty")
              }
            }

            ForEach(store.sections) { section in
              Section {
                ForEach(section.items) { item in
                  // Keep the row and its separator in one stable child. Older
                  // LazyVStack implementations otherwise estimate two sibling
                  // children while decelerating and can correct the content
                  // offset visibly after a cell is recycled.
                  VStack(spacing: 0) {
                    Button {
                      appState.router.push(.contact(accountId: item.accountId))
                    } label: {
                      contactRow(item)
                    }
                    .buttonStyle(.plain)
                    Divider()
                      .overlay(skin.colors.separator)
                      .padding(.leading, 52)
                  }
                }
              } header: {
                sectionHeader(section.letter)
                  .id(section.letter)
                  .background {
                    GeometryReader { geometry in
                      Color.clear.preference(
                        key: NEContactHeaderFramesKey.self,
                        value: [section.letter: geometry.frame(in: .named("contacts.scroll")).minY]
                      )
                    }
                  }
              }
            }

          }
          .padding(.trailing, NEIndexBar.laneWidth)
        }
        .coordinateSpace(name: "contacts.scroll")
        .onPreferenceChange(NEContactHeaderFramesKey.self) { frames in
          updateCurrentLetter(using: frames)
        }
        .neDismissKeyboardOnScroll()

        if !store.sections.isEmpty {
          NEIndexBar(
            letters: store.sections.map(\.letter),
            current: $currentLetter,
            onSelect: { letter in
              withAnimation { proxy.scrollTo(letter, anchor: .top) }
            }
          )
          .padding(.trailing, 2)
        }
      }
    }
  }

  private func updateCurrentLetter(using frames: [String: CGFloat]) {
    guard !frames.isEmpty else { return }
    // A section is active once its header has reached the top of the scroll
    // viewport. Pinned headers report the same top coordinate; choosing the
    // largest coordinate keeps the currently pinned section. During the top
    // rubber-band there may be no header at the top, so retain the last value
    // instead of feeding an A/B/A lifecycle oscillation back into the list.
    let candidates = frames.filter { $0.value <= 0.5 }
    let active = candidates.max { lhs, rhs in lhs.value < rhs.value }?.key
      ?? (currentLetter == nil ? frames.min { lhs, rhs in lhs.value < rhs.value }?.key : nil)
    guard let active, active != currentLetter else { return }
    currentLetter = active
  }

  private var quickEntries: some View {
    VStack(spacing: 0) {
      ForEach(NEContactQuickEntry.allCases, id: \.self) { entry in
        NEContactQuickEntryRow(entry: entry,
          badge: entry == .verification ? store.verificationUnreadCount : 0,
          action: { openQuickEntry(entry) })
      }
    }
    .padding(.bottom, 8)
  }

  private func openQuickEntry(_ entry: NEContactQuickEntry) {
    appState.router.push(entry.route)
  }

  private func sectionHeader(_ letter: String) -> some View {
    HStack {
      Text(letter)
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(skin.colors.textTitle)
      Spacer()
    }
    .padding(.horizontal, 12)
    .frame(height: 32)
    .background(skin.colors.canvas)
    .overlay(alignment: .bottom) {
      Rectangle().fill(skin.colors.separator).frame(height: 0.5)
    }
  }

  private func contactRow(_ item: NEContactItem) -> some View {
    let showsOnline = appState.settingsStore.onlineStatusVisible && item.isOnline
    return HStack(spacing: 12) {
      NEAvatarView(
        url: item.avatarURL,
        name: item.name,
        accountId: item.accountId,
        size: skin.size.avatar,
        isOnline: showsOnline,
        showOnlineDot: showsOnline,
        onlineIndicatorStyle: Self.onlineIndicatorStyle
      )
      Text(item.name)
        .font(.system(size: 16))
        .foregroundColor(skin.colors.textPrimary)
        .lineLimit(1)
      Spacer()
    }
    .padding(.horizontal, 12)
    .frame(height: 64)
    .contentShape(Rectangle())
  }
}


/// One ordered presentation for the address book's existing routes.
enum NEContactQuickEntry: String, CaseIterable {
  case newContacts
  case group
  case verification
  case blocked

  var titleKey: String {
    switch self {
    case .newContacts: return "contacts_new_contacts"
    case .group: return "contacts_groups"
    case .blocked: return "contacts_blacklist"
    case .verification: return "contacts_verification"
    }
  }

  var route: NERoute {
    switch self {
    case .newContacts: return .addFriend
    case .group: return .teamList
    case .blocked: return .blacklist
    case .verification: return .verification
    }
  }

  func icon(in skin: NESkinToken) -> NESkinToken.NEIcon {
    switch self {
    case .newContacts: return skin.icons.contactsAdd
    case .group: return skin.icons.contactsGroup
    case .blocked: return skin.icons.contactsBlocked
    case .verification: return skin.icons.contactsVerification
    }
  }

  func background(in skin: NESkinToken) -> Color {
    switch self {
    case .newContacts: return skin.contactsNewBackground
    case .group: return skin.contactsGroupBackground
    case .blocked: return skin.contactsBlockedBackground
    case .verification: return skin.contactsVerificationBackground
    }
  }
}

struct NEContactQuickEntryRow: View {
  let entry: NEContactQuickEntry
  var badge: Int = 0
  let action: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Circle().fill(entry.background(in: skin))
          .overlay { NEIconView(entry.icon(in: skin), size: 24, color: .white) }
          .frame(width: 40, height: 40)
        Text(NEL10n.text(entry.titleKey))
          .font(Font(ne: skin.personListFont).weight(.medium))
          .foregroundColor(skin.colors.textPrimary)
        Spacer(minLength: skin.spacing.s)
        if badge > 0 {
          NEBadgeView(count: badge)
            .accessibilityIdentifier("contacts.entry.\(entry.rawValue).badge")
        }
      }
      .padding(.horizontal, 12)
      .frame(height: 64)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("contacts.entry.\(entry.rawValue)")
  }
}
