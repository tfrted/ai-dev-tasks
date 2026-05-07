#!/usr/bin/env bash
# Restore Claude Code OAuth credentials from a GitHub Actions secret to ~/.claude/.credentials.json.
# Source: GitHub secret CLAUDE_OAUTH_CREDENTIALS, populated from the contents of
# ~/.claude/.credentials.json on a machine where you ran `claude login` interactively.
#
# See BRIEFING.md "Token rotation runbook" for refresh instructions.

set -euo pipefail

if [[ -z "${CLAUDE_OAUTH_CREDENTIALS:-}" ]]; then
  echo "ERROR: CLAUDE_OAUTH_CREDENTIALS secret is empty or unset." >&2
  echo "" >&2
  echo "To populate it:" >&2
  echo "  1. On a machine where you've run 'claude login' as your subscription account," >&2
  echo "     copy the contents of ~/.claude/.credentials.json (Linux/WSL) or extract" >&2
  echo "     from the macOS Keychain entry 'Claude Code-credentials'." >&2
  echo "  2. Paste the full JSON into the GitHub repo secret 'CLAUDE_OAUTH_CREDENTIALS'." >&2
  echo "" >&2
  exit 1
fi

mkdir -p "$HOME/.claude"
printf '%s' "$CLAUDE_OAUTH_CREDENTIALS" > "$HOME/.claude/.credentials.json"
chmod 600 "$HOME/.claude/.credentials.json"

if ! jq -e . "$HOME/.claude/.credentials.json" >/dev/null 2>&1; then
  echo "ERROR: Restored credentials file is not valid JSON." >&2
  echo "       The secret value was likely corrupted or wrapped (e.g., extra quotes)." >&2
  echo "       Re-paste the raw JSON, no surrounding quotes, no escaping." >&2
  exit 1
fi

echo "Claude OAuth credentials restored to $HOME/.claude/.credentials.json"
echo "  size: $(wc -c < "$HOME/.claude/.credentials.json") bytes"
echo "  perms: $(stat -c '%a' "$HOME/.claude/.credentials.json" 2>/dev/null || stat -f '%Lp' "$HOME/.claude/.credentials.json")"
