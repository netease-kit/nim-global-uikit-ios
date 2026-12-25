# Customer Quick Start

This guide gets an iOS application from the published `1.0.0-beta` binary Pods to a visible conversation list. The Pods are published to the Yunxin `netease-im-specs` repository; local source paths remain available for source-level validation.

## Requirements

- Xcode with Swift 5 support
- iOS 15.0 or newer
- CocoaPods
- A NIMSDK AppKey
- An account ID and login token issued by the application service
- APNs entitlements and a certificate name when push is enabled

## Add the components

The published customer Podfile contains the four components and the SDK version used by the release:

```ruby
platform :ios, '15.0'
use_frameworks!

target 'YourApp' do
  pod 'NEChatCoreKitOS', '1.0.0-beta'
  pod 'NEConversationUIKitOS', '1.0.0-beta'
  pod 'NEContactUIKitOS', '1.0.0-beta'
  pod 'NEChatUIKitOS', '1.0.0-beta'
  pod 'NIMSDK_LITE/FCS', '10.11.5'
  pod 'NIMSDK_LITE/FTS', '10.11.5'
end
```

The CoreKit uses the FCS storage backend by default and always includes the FTS search component. `FCS_Special` leaves third-party versions to the host application. Do not mix `FCS_Special` with a separately pinned SDK without checking the host dependency graph.

For source validation in this checkout, use the local paths in place of the four published declarations:

```ruby
pod 'NEChatCoreKitOS', :path => '../NEChatCoreKitOS'
pod 'NEConversationUIKitOS', :path => '../NEConversationUIKitOS'
pod 'NEContactUIKitOS', :path => '../NEContactUIKitOS'
pod 'NEChatUIKitOS', :path => '../NEChatUIKitOS'
pod 'NIMSDK_LITE/FCS', '10.11.5'
pod 'NIMSDK_LITE/FTS', '10.11.5'
```

Run `pod install` and always open the generated `.xcworkspace`.

## Configure the SDK once

Call `NEChatSDK.setup` before creating the root `NEAppState`. The app key and APNs certificate name come from the host application's configuration service or build environment:

```swift
import NEChatCoreKitOS

@MainActor
func configureIM(appKey: String, apnsCertificateName: String?) {
  NEChatSDK.setup(
    appKey: appKey,
    regionRaw: 2,
    apnsCertificateName: apnsCertificateName
  )
}
```

Use the certificate name that belongs to the signed provisioning environment. The Demo convention is `dev_im` for development and `dis_im` for production. The UIKit does not create the APNs certificate; it passes the name through to NIMSDK.

## Create application state and log in

`NEAppState` is the shared state owner for the four UI modules. Create one instance for the signed-in session and keep it alive for the application shell. The account token must be delivered by the host login service:

```swift
import NEChatCoreKitOS

@MainActor
final class IMSession {
  let state = NEAppState()

  func login(accountId: String, token: String) async throws {
    try await withCheckedThrowingContinuation { continuation in
      state.authStore.login(accountId: accountId, token: token) { error in
        if let error { continuation.resume(throwing: error) }
        else { continuation.resume() }
      }
    }
  }
}
```

Do not call login before `NEChatSDK.setup`. On logout call `state.resetForLogout()` and discard any session-scoped page that still holds stores from the previous account.

## Mount the pages

Inject the state and the two shared environment managers at the application shell:

```swift
import SwiftUI
import NEChatCoreKitOS
import NEConversationUIKitOS

struct ConversationRoot: View {
  @ObservedObject var state: NEAppState

  var body: some View {
    NEConversationUIModule.list(store: state.conversationStore)
      .environmentObject(state)
      .neInjectTheme(state.skinManager)
      .neInjectLocalization(state.localizationManager)
      .environment(\.locale, state.localizationManager.language.locale)
      .environment(\.layoutDirection, state.localizationManager.language.layoutDirection)
  }
}
```

Use `NEChatUIModule.view(route:appState:)` and `NEContactUIModule.view(route:appState:)` for chat, group, contact, verification, search, Mark, collection, and read-status routes. `NERouter` owns push/pop/present state; do not create a second page-local navigation source for the same session.

## Add contact selection

The contact picker returns account IDs. It does not create a group or send a message by itself:

```swift
NEContactUIModule.selectionView(
  configuration: NEContactSelectionConfiguration(mode: .multiple, limit: 9),
  appState: state
) { accountIds in
  // The host chooses the next business action.
}
```

The selection limit is a host decision. Chat media selection has a separate product rule: up to nine mixed image/video items; reply media selection is limited to one.

## Permissions and resources

The host application must provide the normal iOS permission strings for camera, microphone, photo library, and saving media. It also owns the APNs entitlement and privacy/legal pages. The UIKit supplies localized UI resources for the five supported languages but does not supply customer-specific privacy text or credentials.

## Validate before shipping

Run these checks from `iOS/Overseas`:

```bash
pod install --project-directory=IMUIKitOverseasExample
xcodebuild build \
  -workspace IMUIKitOverseasExample/IMUIKitOverseasExample.xcworkspace \
  -scheme IMUIKitOverseasExample \
  -configuration Release \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' \
  CODE_SIGNING_ALLOWED=NO
```

A simulator build passing does not prove APNs, real accounts, RTC media, or visual parity on a physical device. Run a signed Archive and install the ordinary app on every target device before release.

## Beta scope that must remain visible

- Voice transcription and message translation are intentionally deferred in this beta.
- Supergroup entry points are intentionally filtered; the beta supports the approved team types only.
- The new cross-platform Unicode quick-comment writer is not enabled. The existing numeric quick-comment compatibility path remains the active writer.
- Favourite/Memoji and other non-Emoji libraries are next-phase scope.
- Full service-account, cross-device, APNs, RTC, iOS 15, RTL, and pixel-level UI acceptance remain separate host release gates; a source build does not imply those results.
