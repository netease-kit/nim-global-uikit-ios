#!/usr/bin/env python3
"""Validate the repository-local integration and AI onboarding pack."""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[3]
REQUIRED = [
    ROOT / "docs/integration/README.md",
    ROOT / "docs/integration/customer-quick-start.md",
    ROOT / "docs/integration/integration-contract.md",
    ROOT / "docs/integration/capability-matrix.md",
    ROOT / "docs/integration/ai-onboarding.md",
    ROOT / "docs/integration/ai-context.json",
]


def main() -> int:
    missing = [str(path.relative_to(ROOT)) for path in REQUIRED if not path.is_file()]
    if missing:
        print("missing integration artifacts:")
        print("\n".join(missing))
        return 1

    context = json.loads((ROOT / "docs/integration/ai-context.json").read_text())
    if context["release"] != "1.0.0-beta":
        raise SystemExit("AI context release does not match 1.0.0-beta")
    if context["platform"]["minimumVersion"] != "15.0":
        raise SystemExit("AI context minimum iOS version does not match 15.0")

    config = (ROOT / "PodConfigs/config_podspec.rb").read_text()
    for method in ("uikit_version", "corekit_version"):
        if '"1.0.0-beta"' not in config:
            raise SystemExit(f"{method} does not declare 1.0.0-beta")

    podspecs = [
        ROOT / "NEChatCoreKitOS/NEChatCoreKitOS.podspec",
        ROOT / "NEChatUIKitOS/NEChatUIKitOS.podspec",
        ROOT / "NEContactUIKitOS/NEContactUIKitOS.podspec",
        ROOT / "NEConversationUIKitOS/NEConversationUIKitOS.podspec",
    ]
    for path in podspecs:
        text = path.read_text()
        if "YXOSConfig" not in text or "source_files" not in text:
            raise SystemExit(f"podspec missing source/version wiring: {path}")

    for doc in REQUIRED:
        text = doc.read_text()
        if "/Users/" in text or re.search(r"\b(?:token|password)\s*=\s*['\"]\w+", text, re.I):
            raise SystemExit(f"possible machine path or credential in {doc.relative_to(ROOT)}")

    print(f"PASS: {len(REQUIRED)} integration artifacts, JSON context, four Podspecs, and release metadata are consistent")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
