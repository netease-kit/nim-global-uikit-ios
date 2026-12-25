# Repository Skills

The repository-local skills are reusable instructions for AI-assisted development and integration. They are intentionally kept beside the source so the instructions can be reviewed with the same commit as the APIs they describe.

## Overseas UIKit Integration

`overseas-uikit-integration/` helps a human or AI model integrate the four CommsEase Overseas UIKit components. It reads the source-backed integration documents under `docs/integration/`, reports the current distribution status, and keeps deferred beta capabilities visible.

To make the skill available to Codex in a local environment, copy the folder into the active skills directory:

```bash
cp -R skills/overseas-uikit-integration "$CODEX_HOME/skills/"
```

If `CODEX_HOME` is not set, use `~/.codex/skills/` instead. The skill does not grant repository, network, signing, or publishing permissions; it only supplies integration guidance and validation commands.
