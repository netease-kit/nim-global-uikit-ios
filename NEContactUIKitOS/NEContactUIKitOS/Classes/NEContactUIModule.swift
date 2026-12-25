import SwiftUI
import NEChatCoreKitOS

/// A generic contact picker returns account IDs without creating groups or sending messages.
public struct NEContactSelectionConfiguration: Equatable {
  public enum Mode: Equatable { case single, multiple }
  public let mode: Mode
  public let limit: Int
  public let excludedAccountIds: Set<String>

  public init(mode: Mode = .multiple, limit: Int = 10, excludedAccountIds: Set<String> = []) {
    self.mode = mode
    self.limit = max(1, limit)
    self.excludedAccountIds = excludedAccountIds
  }

  public var effectiveLimit: Int { mode == .single ? 1 : limit }
}

/// Single public entry point for the contacts module.
public enum NEContactUIModule {
  @MainActor
  public static func list(store: NEContactStore) -> AnyView {
    AnyView(ContactListView(store: store))
  }

  /// Present this self-contained navigation view in a sheet.
  /// Single selection completes immediately; multiple selection completes on confirmation.
  @MainActor
  public static func selectionView(
    configuration: NEContactSelectionConfiguration = NEContactSelectionConfiguration(),
    appState: NEAppState,
    completion: @escaping ([String]) -> Void
  ) -> AnyView {
    AnyView(
      NavigationView {
        ContactPickerView(
          mode: configuration.mode == .single ? .single : .multiple,
          contacts: appState.contactStore,
          teams: appState.teamStore,
          excludedAccountIds: configuration.excludedAccountIds,
          selectionLimit: configuration.effectiveLimit,
          resultHandler: completion
        )
      }
      .environmentObject(appState)
      .neInjectTheme(appState.skinManager)
      .neInjectLocalization(appState.localizationManager)
    )
  }

  @MainActor
  public static func view(route: NERoute, appState: NEAppState) -> AnyView {
    switch route {
    case .contact(let accountId):
      return AnyView(ContactProfileView(store: appState.contactStore, conversationStore: appState.conversationStore, accountId: accountId, settingsStore: appState.settingsStore))
    case .verification:
      return AnyView(VerificationListView(store: appState.contactStore))
    case .addFriend:
      return AnyView(AddFriendView(store: appState.contactStore))
    case .blacklist:
      return AnyView(BlacklistView(store: appState.contactStore))
    case .picker(let mode):
      return AnyView(ContactPickerView(mode: mode, contacts: appState.contactStore, teams: appState.teamStore))
    case .friendSearch:
      return AnyView(GlobalSearchView(contacts: appState.contactStore, teams: appState.teamStore, scope: .friends))
    case .globalSearch:
      return AnyView(GlobalSearchView(contacts: appState.contactStore, teams: appState.teamStore))
    default:
      return AnyView(EmptyView())
    }
  }
}
