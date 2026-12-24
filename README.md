# CommsEase Overseas UIKit

CommsEase Overseas UIKit is a source distribution of the NetEase Yunxin IM
UIKit for iOS. It provides conversation, chat, contacts, search, message
actions, group management, Mark, collection, and read-status pages with a
shared SwiftUI and UIKit foundation.

## Release

- Version: 1.0.0-beta
- Minimum deployment target: iOS 15.0
- Swift language baseline: 5.0
- Supported UI languages: English, Simplified Chinese, French, Japanese, and
  Arabic (including right-to-left layout)
- Product name in the sample application: CommsEase

The `1.0.0-beta` binary Pods are published to the Yunxin
`netease-im-specs` repository. This checkout remains the source package for
source-level debugging and custom builds; customer applications should use the
published binary declarations shown in the integration guide.

## Components

| Component | Responsibility | Dependency |
| --- | --- | --- |
| NEChatCoreKitOS | NIMSDK setup, authentication state, stores, routing, localization, themes, models, and shared media/UI primitives | NIMSDK_LITE/FCS 10.11.5 + NIMSDK_LITE/FTS 10.11.5, YXAlog 2.0.1, SDWebImage 5.21.7 |
| NEConversationUIKitOS | Conversation list, search, unread state, pin/mute actions, and new-conversation entry points | NEChatCoreKitOS |
| NEContactUIKitOS | Contacts, friend search, verification, blocked contacts, group search, and contact selection | NEChatCoreKitOS |
| NEChatUIKitOS | Chat messages, composer, media/files, message actions, Mark, collection, history search, and group pages | NEChatCoreKitOS |

NEChatCoreKitOS is the only component that imports NIMSDK. The three UI
components consume the public CoreKit API and do not require direct SDK imports.

## Customer integration

The complete customer-facing integration pack is in [docs/integration](docs/integration/README.md):

1. [Customer quick start](docs/integration/customer-quick-start.md) — install,
   initialize, log in, and mount the first page.
2. [Integration contract](docs/integration/integration-contract.md) — public
   symbols, dependency order, routing, APNs ownership, and validation levels.
3. [Capability matrix](docs/integration/capability-matrix.md) — supported
   pages, source owners, and beta scope decisions.
4. [AI onboarding context](docs/integration/ai-onboarding.md) and the
   [machine-readable context](docs/integration/ai-context.json) — source-backed
   instructions for an AI assistant or integration tool.

### Podfile modes

The sample Podfile uses the published `1.0.0-beta` Pods by default. It keeps
the UI component declarations and the overseas FCS/RTC versions in
`PodConfigs/config_podspec.rb`.

    cd IMUIKitOverseasExample
    pod install

To build the four UI components from this checkout, set `USE_SOURCE_FILES`:

    USE_SOURCE_FILES=true pod install

Both modes use the same generated `IMUIKitOverseasExample.xcworkspace`. Open
that workspace after each dependency change.

### Initialization

Call NEChatSDK.setup once before creating NEAppState or any page. The host
application supplies the AppKey and account credentials.

    import NEChatCoreKitOS

    @MainActor
    func configureIM(appKey: String, apnsCertificateName: String?) {
      NEChatSDK.setup(
        appKey: appKey,
        regionRaw: 2,
        apnsCertificateName: apnsCertificateName
      )
    }

    let state = NEAppState()
    state.authStore.login(accountId: accountId, token: token) { error in
      // Mount the module pages after a successful login.
    }

Keep one NEAppState and one session-scoped router for the signed-in account.
On logout, discard session pages and call state.resetForLogout() before
clearing host credentials. Account IDs and tokens must come from the host login
service and must not be committed to source control.

The Demo uses dev_im for development push registration and dis_im for the
production environment. The host application owns the APNs entitlement,
certificate registration, signing, and notification click routing.

## Demo application

IMUIKitOverseasExample is a host-app sample. It demonstrates account ID plus
IM token login, the three-tab shell, language and appearance settings, push
registration, and optional RTC wiring. It is not a credential service or a
production signing profile. The sample does not contain an AppKey; pass
`-NEAppKey=<your-app-key>` for a local Debug run or inject it from the host application configuration.

    cd IMUIKitOverseasExample
    pod install
    xcodebuild -workspace IMUIKitOverseasExample.xcworkspace \
      -scheme IMUIKitOverseasExample \
      -configuration Release \
      -destination 'generic/platform=iOS' build

For a signed archive, provide the production team, provisioning profile, and
export method through the release environment. The sample keeps the existing
application Bundle ID; changing the product name does not require a new ID.

## Privacy, licensing, and third-party terms

- This project is released under the [MIT License](LICENSE).
- Third-party dependencies retain their own license terms when distributed by
  a host application.
- The sample app includes
  [PrivacyInfo.xcprivacy](IMUIKitOverseasExample/IMUIKitOverseasExample/Resources/PrivacyInfo.xcprivacy).
  The host app must add its own privacy declarations for data and SDKs it
  introduces.
- The sample does not enable NSAllowsArbitraryLoads; keep service traffic on
  TLS and review any narrowly scoped future exception separately.

## Beta scope

The following items are deliberate beta boundaries:

- Translation and voice-to-text UI are deferred.
- Supergroup product entry points are not exposed.
- Favourite, Memoji, and additional non-Emoji libraries are next-phase scope.
- The new Unicode quick-comment writer is documented but remains disabled until
  all participating clients agree on the protocol range.
- Real-account service flows, APNs delivery, RTC media, cross-client reaction
  interoperability, iOS 15 device acceptance, and App Store metadata require
  host-environment validation.

These boundaries describe the current package and should not be replaced with
fallback or fabricated APIs by an integration tool.

## License

Copyright (c) 2026 NetEase Yunxin Kit. See [LICENSE](LICENSE).
