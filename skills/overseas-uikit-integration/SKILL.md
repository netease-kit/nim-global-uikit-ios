---
name: overseas-uikit-integration
description: Integrate or troubleshoot CommsEase Overseas UIKit on iOS using the repository's verified dependency, initialization, routing, capability, and release boundaries.
metadata:
  short-description: Integrate CommsEase Overseas UIKit with source-backed steps
---

# Overseas UIKit Integration

Use this skill when a customer, developer, or another AI model asks how to add, initialize, route, validate, or troubleshoot the CommsEase Overseas UIKit components.

## Read the repository contract first

From the Overseas repository root, read these files in order:

1. `docs/integration/README.md`
2. `docs/integration/integration-contract.md`
3. `docs/integration/capability-matrix.md`
4. `docs/integration/ai-onboarding.md`
5. `docs/integration/ai-context.json`

Then open the current source named by the relevant module entry. The source wins over stale documentation or a class-name guess.

## Integration workflow

1. Identify the mode: customer integration, source checkout validation, troubleshooting, or behavior parity.
2. Check the distribution status before giving a published Podfile. If public source or Specs are unavailable, use the local source Podfile and state that published installation is pending.
3. Keep the dependency order: `NEChatCoreKitOS` first, then the three UI components.
4. Call `NEChatSDK.setup` before constructing `NEAppState`; log in through `authStore.login` with host-owned credentials.
5. Mount pages through `NERouter`, `NEChatUIModule`, `NEContactUIModule`, and `NEConversationUIModule`. Do not create a second store or navigation authority for the same session.
6. Inject the shared skin, localization, locale, and layout direction environment values.
7. Separate host-owned configuration from UIKit-owned behavior: AppKey/token delivery, APNs entitlements, signing, legal URLs, and notification routing belong to the host.
8. Validate with the commands in `docs/integration/ai-context.json` and report the evidence level for each result.

## Boundaries

- Never put account tokens or customer secrets in generated files.
- Never claim a Pod is published because its Podspec parses.
- Never claim a physical-device or real-service flow from a simulator build.
- Never enable deferred features or the A09 Unicode quick-comment writer without an explicit scope decision and cross-platform contract.
- When checking behavior, read the full owning type and callers in this checkout. Use `docs/integration/capability-matrix.md` for the source-owner map.
- For code changes, preserve account-generation checks, current skin/localization, popup positioning contracts, and the single `NEAppState` ownership model.

## Output format

Give the user:

- exact Podfile or local-source steps,
- exact initialization and route symbols,
- host-owned values that must be supplied,
- beta limitations that affect the requested flow,
- validation commands and what each command proves,
- open release or service gates.

If the request cannot be completed from the current public surface, say which source-backed decision or API is missing and point to the exact file that needs review.
