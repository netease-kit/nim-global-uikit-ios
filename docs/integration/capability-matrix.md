# Capability Matrix

This matrix separates implemented entry points from release validation evidence and deliberate scope decisions. It is intended for both customer planning and AI-assisted integration.

| Capability | Overseas entry | Source owner | Current beta status |
| --- | --- | --- | --- |
| Conversation list | `NEConversationUIModule.list` | `NEConversationUIKitOS/NEConversationUIKitOS/Classes/Conversation/ConversationListView.swift` | Implemented; requires real account validation |
| Chat messages | `NEChatUIModule.view(.chat)` | `NEChatUIKitOS/NEChatUIKitOS/Classes/ChatView.swift` and `NEUIKitMessageList.swift` | Implemented; message-type and device acceptance remain separate |
| History search | `ChatHistorySearchPage` | `NEChatUIKitOS/NEChatUIKitOS/Classes/ChatHistorySearchPage.swift` | Implemented; uses the current history-search data and media/month projection |
| Mark and collection | `PinnedMessagesView`, `CollectionListView` | `PinnedMessagesView.swift`, `CollectionListView.swift` | Implemented; real message data still required for acceptance |
| Read status | `ChatReadStatusPage` | `ChatMessageReceiptView.swift` | Implemented; group receipt service errors need real-account validation |
| Forward and merged forward | `MergedForwardView`, `NEForwardTask` | `MergedForwardView.swift` | Implemented; merged detail is read-only by current decision |
| Contacts and friend search | `NEContactUIModule.list/view` | `NEContactUIKitOS/NEContactUIKitOS/Classes/ContactPages.swift` | Implemented; verification and blacklist need service-account validation |
| Contact picker | `NEContactUIModule.selectionView` | `NEContactUIKitOS/NEContactUIKitOS/Classes/ContactPickerAndSearch.swift` | Implemented; caller owns the next business action |
| Group avatar | `TeamAvatarEditorView`, `TeamAvatarPreviewView` | `TeamAvatarEditorView.swift`, `TeamAvatarPreviewView.swift` | Implemented in source; real upload and permission acceptance remain |
| Group settings | `NEChatUIModule.view(.teamSetting)` | `NEChatUIKitOS/NEChatUIKitOS/Classes/TeamPages.swift` | Implemented; unsupported team types are filtered |
| APNs routing | Host AppDelegate plus `NEChatSDK.setup` | `IMUIKitOverseasExample/App/PushSupport.swift` | SDK hook exists; certificate, entitlement, and click routing need signed-device validation |
| RTC calls | Host `NECallService` bridge | `IMUIKitOverseasExample/App/CallService.swift` and `NEChatCoreKitOS/NEChatCoreKitOS/Classes/Core/NECallBridge.swift` | Bridge exists; media and permission acceptance remain |
| Emoji panel | `ChatEmojiPanel`, `NEEmojiCatalog` | `NEChatCoreKitOS/NEChatCoreKitOS/Classes/Model/NEEmojiCatalog.swift` and `NEChatUIKitOS/NEChatUIKitOS/Classes/ChatEmojiPanel.swift` | Unicode resources are active; new cross-platform writer is intentionally disabled |

## Deliberate beta limits

- Voice-to-text and translation UI are deferred.
- Supergroup product entry points are filtered for this beta.
- Favourite/Memoji and additional non-Emoji libraries are next-phase scope.
- A09's new Unicode quick-comment writer remains `PROPOSED_NOT_ACTIVE`; do not enable it from an AI-generated patch.

## Source ownership map

Use the current source owners below as the behavior contract. Read the complete owning type and its callers before proposing a change:

- History search: `NEChatUIKitOS/NEChatUIKitOS/Classes/ChatHistorySearchPage.swift` and `ChatHistorySearchView.swift`.
- Pin, collection, read status, forwarding: `PinnedMessagesView.swift`, `CollectionListView.swift`, `ChatMessageReceiptView.swift`, and `MergedForwardView.swift`.
- Emoji resources and layout: `NEChatCoreKitOS/NEChatCoreKitOS/Classes/Model/NEEmojiCatalog.swift` and `ChatEmojiPanel.swift`.
- Group avatar: `TeamAvatarEditorView.swift` and `TeamAvatarPreviewView.swift`.
- Validation, blacklist, and selection: `NEContactUIKitOS/NEContactUIKitOS/Classes/ContactPages.swift` and `ContactPickerAndSearch.swift`.
