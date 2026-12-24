# AI Onboarding Context

This document lets a model that has never seen this repository help with an Overseas UIKit integration without inventing APIs or claiming unsupported release status.

## Read in this order

1. `docs/integration/README.md`
2. `docs/integration/integration-contract.md`
3. `docs/integration/capability-matrix.md`
4. `docs/integration/ai-context.json`
5. The current source files named by the relevant module entry

When a question concerns behavior, read the complete owner type and its callers in this repository before proposing a change. Do not use a class-name match as validation evidence of a public API.

## Facts the model may state directly

- Product: CommsEase Overseas UIKit.
- Release line: `1.0.0-beta`.
- Minimum iOS: 15.0.
- Four source components: `NEChatCoreKitOS`, `NEConversationUIKitOS`, `NEContactUIKitOS`, `NEChatUIKitOS`.
- CoreKit directly imports NIMSDK; UI components consume CoreKit and do not import NIMSDK.
- The shared application state is `NEAppState`; navigation is `NERouter` with `NERoute` values.
- Initialization is `NEChatSDK.setup` before `NEAppState` and `authStore.login`.
- The active app languages are English, Simplified Chinese, French, Japanese, and Arabic.

## Facts the model must not infer

- A successful simulator build is not a real-account or physical-device acceptance.
- A similarly named class in another implementation does not prove an Overseas public API exists.
- A Podspec that parses is not a published, resolvable Pod.
- The A09 Unicode quick-comment writer is not active.
- Translation, voice transcription, supergroup entry, Favourite, and Memoji are not missing implementation tasks in this beta unless the user changes the scope.
- Do not fabricate account IDs, tokens, AppKeys, APNs certificates, privacy URLs, or legal text.

## Integration response pattern

When asked to integrate the UIKit:

1. Identify whether the request is customer integration, source development, release validation, or troubleshooting.
2. Check the current distribution status before giving a Podfile. Use the Yunxin `netease-im-specs` published Podfile for customer integration. Use the local source Podfile only for source-level debugging.
3. State the dependency and initialization order exactly.
4. Give the smallest route and state example that satisfies the request.
5. List the required host-owned inputs: AppKey, login token, APNs entitlement/certificate, signing, privacy/legal URLs, and real service data.
6. Report unsupported or unverified capabilities using the beta limits instead of silently substituting a different behavior.
7. End with validation commands and the validation evidence level they establish.

## Troubleshooting routing

| Symptom | First source to inspect | Typical boundary |
| --- | --- | --- |
| Nothing appears after login | `NEChatSDK.swift`, `NEAuthStore.swift`, `NEAppState.swift` | setup must precede login; account generation must be current |
| A page opens with stale data | relevant Store and `NERouter` | page callbacks must match account generation and route identity |
| Group page is unavailable | `NEChatUIModule.supports` and `NETeamSupportPolicy` | unsupported team types are filtered intentionally |
| Push opens the wrong page | host AppDelegate, `NEAppState`, `NERouter` | notification routing belongs to the host and must create a valid route |
| Pod cannot resolve | four Podspecs and Specs repository | source repository/tag and dependency Specs must be public |
| UI differs from the documented contract | capability matrix and the complete current owner type | compare data, refresh, interaction, and UI layers separately |

## Safe output rules for any model

- Prefer source paths and exact symbols over generic advice.
- Mark unknowns as `needs verification`.
- Keep secrets out of generated files and examples.
- Do not change SDK calls or public APIs while performing a documentation-only integration.
- For code changes, preserve the current skin, localization, account-generation, and popup-positioning contracts.
