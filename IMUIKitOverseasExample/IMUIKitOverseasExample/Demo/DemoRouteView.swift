import SwiftUI
import NEChatCoreKitOS
import NEConversationUIKitOS
import NEContactUIKitOS
import NEChatUIKitOS
struct DemoRouteView: View {
  let route: NERoute

  @EnvironmentObject private var appState: NEAppState

  var body: some View {
    switch route {
    case .conversationList:
      HomeTabView()
    case .appearance:
      AppearanceDemoView()
    case .language:
      LanguageDemoView()
    case .notifications:
      NotificationsSettingsView(settingsStore: appState.settingsStore)
    case .storage:
      StorageSettingsView()
    case .about:
      AboutView()
    case .accountSecurity:
      AccountSecurityView()
    case .personalProfile:
      PersonalProfileView()
    case .privacy:
      PrivacySettingsView(settingsStore: appState.settingsStore)
    case .chatSettings:
      ChatSettingsView(settingsStore: appState.settingsStore)
    case .help:
      HelpSupportView()
    case .contact, .verification, .addFriend, .blacklist, .picker, .globalSearch, .friendSearch:
      NEContactUIModule.view(route: route, appState: appState)
    case .collection, .collectionDetail, .teamList, .teamSearch:
      NEChatUIModule.view(route: route, appState: appState)
    case .teamManagement, .teamMemberPicker, .teamAdminPicker, .teamAdmins, .teamMembers, .teamSetting, .teamProfile, .teamCard, .pinned, .chat, .chatSearch, .chatSearchTab, .mergedForward, .readStatus:
      NEChatUIModule.view(route: route, appState: appState)
    }
  }
}
