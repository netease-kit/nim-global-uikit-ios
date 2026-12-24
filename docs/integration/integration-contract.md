# Integration Contract

This document is the precise contract for an application or an AI assistant integrating CommsEase Overseas UIKit `1.0.0-beta`.

## Versions and dependencies

| Component | Version | Depends on |
| --- | --- | --- |
| NEChatCoreKitOS | 1.0.0-beta | NIMSDK_LITE/FCS 10.11.5 + NIMSDK_LITE/FTS 10.11.5, YXAlog 2.0.1, SDWebImage 5.21.7, UIKit, Combine, Security |
| NEConversationUIKitOS | 1.0.0-beta | NEChatCoreKitOS 1.0.0-beta |
| NEContactUIKitOS | 1.0.0-beta | NEChatCoreKitOS 1.0.0-beta |
| NEChatUIKitOS | 1.0.0-beta | NEChatCoreKitOS 1.0.0-beta |

The source of truth is [`PodConfigs/config_podspec.rb`](../../PodConfigs/config_podspec.rb). The current checkout uses local Pod paths in the Demo. The binary Pods are published in the Yunxin `netease-im-specs` repository; local source paths are available for debugging and source-level validation.

## Public entry points

| Need | Entry point | Required state |
| --- | --- | --- |
| Initialize NIMSDK | `NEChatSDK.setup(appKey:regionRaw:apnsCertificateName:)` | Call once before stores or pages |
| Shared state | `NEAppState()` | One instance per signed-in account session |
| Conversation list | `NEConversationUIModule.list(store:)` | `NEAppState.conversationStore` |
| Contact list | `NEContactUIModule.list(store:)` | `NEAppState.contactStore` |
| Contact selection | `NEContactUIModule.selectionView(configuration:appState:completion:)` | `NEAppState` and result callback |
| Chat and team pages | `NEChatUIModule.view(route:appState:)` | A supported `NERoute` and shared state |
| Contact and verification pages | `NEContactUIModule.view(route:appState:)` | A supported `NERoute` and shared state |
| Navigation | `NERouter` | One router owned by the shell |
| Logout | `NEAppState.resetForLogout()` | Discard session-scoped pages afterward |

## Initialization order

```text
host configuration
  -> NEChatSDK.setup
  -> NEAppState
  -> authStore.login(accountId:token:)
  -> root shell and module pages
```

The inverse order matters on logout:

```text
stop or discard session pages
  -> NEAppState.resetForLogout()
  -> clear host credentials
```

The SDK setup call configures attachment download behavior, unread synchronization, log retention, revoked-message unread handling, service region, and APNs certificate name. Customer code should not duplicate those settings by mutating NIMSDK globals after setup.

## Environment and security

- AppKey is configuration, not a user credential. Inject it from the host environment or a private build configuration.
- Account IDs and tokens must never be committed to the source repository.
- Use `dev_im` for the development APNs certificate and `dis_im` for the production certificate when those are the names registered in the NIM console.
- The host application supplies privacy, terms, support, and legal URLs.
- The production Info.plist does not enable `NSAllowsArbitraryLoads`; keep all service endpoints on TLS and review any future domain exception separately.

## Routing contract

The router is value-based and session-scoped. Use `NERoute` cases rather than presenting private page types directly. Important route families include:

- `.conversationList`, `.contactList`, `.my`
- `.chat(conversationId:conversationType:)`
- `.chatSearch` and `.chatSearchTab`
- `.teamProfile`, `.teamSetting`, `.teamMembers`, `.teamMemberPicker`, `.teamAdmins`, `.teamAdminPicker`
- `.verification`, `.addFriend`, `.blacklist`, `.friendSearch`, `.globalSearch`
- `.pinned`, `.collection`, `.collectionDetail`, `.readStatus`

`NEChatUIModule.supports(route:)` filters unsupported team types before constructing a page. Do not turn a filtered route into a fabricated ordinary-group conversation ID.

## State ownership

| State | Owner |
| --- | --- |
| Authentication and account generation | `NEAuthStore` / `NEAccountContext` |
| Conversations, unread, mute, pin | `NEConversationStore` |
| Friends, verification, blacklist, online scopes | `NEContactStore` |
| Teams, members, permissions, invalid-team state | `NETeamStore` |
| Mark/collection records | `NECollectionStore` and chat stores |
| Skin and language | `NESkinManager` / `NELocalizationManager` |
| Navigation and pending cross-page tasks | `NEAppState` / `NERouter` |

Pages should observe the owner rather than introduce a second cache. Account generation and route identity are required when an asynchronous callback can outlive the page.

## Validation contract

The following validation evidence levels are separate:

1. Podspec parsing and dependency resolution.
2. Simulator Debug/Release compilation.
3. Signed Archive and export.
4. Installation and process identity on physical devices.
5. Real account flows, push, RTC, media transfer, and cross-device behavior.
6. UI and accessibility acceptance in the required languages, skins, size classes, and devices.

Do not promote a lower level to a higher one in a release report.
