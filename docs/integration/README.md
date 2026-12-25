# CommsEase Overseas UIKit Integration

This directory is the customer integration entry point for the Overseas UIKit beta. It describes the four source components, the required NIMSDK setup, the public SwiftUI entry points, and the limits that must remain visible during integration.

Use the documents in this order:

1. [Customer quick start](customer-quick-start.md) for a first integration.
2. [Integration contract](integration-contract.md) for exact dependencies, initialization, routing, localization, APNs, and validation.
3. [Capability matrix](capability-matrix.md) for supported features, deferred features, and source ownership locations.
4. [AI onboarding context](ai-onboarding.md) or the machine-readable [AI context](ai-context.json) when another model is helping with integration or troubleshooting.

The `1.0.0-beta` binary Pods are published to the Yunxin `netease-im-specs` repository. The checkout still contains local source paths for source-level validation; customer installation should use the published binary Pods.

## Component graph

```text
NIMSDK_LITE/FCS 10.11.5 + NIMSDK_LITE/FTS 10.11.5
        |
        v
NEChatCoreKitOS 1.0.0-beta
        |
        +--> NEConversationUIKitOS 1.0.0-beta
        +--> NEContactUIKitOS 1.0.0-beta
        +--> NEChatUIKitOS 1.0.0-beta
```

`NEChatCoreKitOS` owns NIMSDK setup, authentication state, routing, stores, localization, skin tokens, message models, and shared media components. The three UI components consume CoreKit and do not import NIMSDK directly.

## Integration boundary

- Minimum deployment target: iOS 15.0.
- Language baseline: Swift 5.0.
- UI framework: SwiftUI with UIKit system services where required.
- Supported application languages in this beta: English, Simplified Chinese, French, Japanese, and Arabic.
- The application must provide an AppKey and an account login token. Do not ship account IDs or tokens in source.
- The application owns credential delivery, navigation host policy, push entitlements, signing, and production legal text.

The documents are written for both a human integrator and an AI assistant. Every claim is tied to a source path in the integration contract or AI context. If a requested behavior is outside the capability matrix, the integrator must report it as a scope decision instead of inventing an API.
