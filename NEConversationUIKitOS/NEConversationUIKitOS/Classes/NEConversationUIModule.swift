import SwiftUI
import NEChatCoreKitOS

/// Single public entry point for the conversation-list module; page implementation remains internal.
public enum NEConversationUIModule {
  @MainActor
  public static func list(store: NEConversationStore) -> AnyView {
    AnyView(ConversationListView(store: store))
  }
}
