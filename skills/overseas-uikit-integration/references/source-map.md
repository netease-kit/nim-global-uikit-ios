# Source Map

Use this reference after reading the integration contract. Paths are relative to the repository root unless stated otherwise.

## Initialization and state

- `NEChatCoreKitOS/NEChatCoreKitOS/Classes/Core/NEChatSDK.swift`
- `NEChatCoreKitOS/NEChatCoreKitOS/Classes/Router/NEAppState.swift`
- `NEChatCoreKitOS/NEChatCoreKitOS/Classes/Router/NERouter.swift`
- `NEChatCoreKitOS/NEChatCoreKitOS/Classes/Router/NERoute.swift`
- `IMUIKitOverseasExample/IMUIKitOverseasExample/App/AppConfig.swift`
- `IMUIKitOverseasExample/IMUIKitOverseasExample/App/IMUIKitOverseasExampleApp.swift`

## Public UI modules

- `NEConversationUIKitOS/NEConversationUIKitOS/Classes/NEConversationUIModule.swift`
- `NEContactUIKitOS/NEContactUIKitOS/Classes/NEContactUIModule.swift`
- `NEChatUIKitOS/NEChatUIKitOS/Classes/NEChatUIModule.swift`

## Current behavior source map

The behavior contract is organized by history search, chat view models, emoji resources, team settings, and contact selection. Read the complete owning type and its callers before proposing a behavior change; keep repository-internal paths out of customer-facing output.

## Release and dependency checks

- `PodConfigs/config_podspec.rb`
- `NEChatCoreKitOS/NEChatCoreKitOS.podspec`
- `NEChatUIKitOS/NEChatUIKitOS.podspec`
- `NEContactUIKitOS/NEContactUIKitOS.podspec`
- `NEConversationUIKitOS/NEConversationUIKitOS.podspec`
