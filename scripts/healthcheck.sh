#!/usr/bin/env bash
# Verify Claude Code is using subscription OAuth, NOT an API key.
# Exits non-zero if the run would bill against API quota.

set -euo pipefail

FAIL=0

# 1. ANTHROPIC_API_KEY must NOT be set. If it is, claude will use it instead of OAuth.
if [[ -n "${ANTHROPIC_API_KEY:-}" ]]; then
  echo "FAIL: ANTHROPIC_API_KEY is set. Claude Code prefers API keys over OAuth, so this run would bill against API quota." >&2
  echo "      Unset it in the workflow env, and ensure no GitHub variable/secret is leaking it in." >&2
  FAIL=1
fi

# Same for ANTHROPIC_AUTH_TOKEN, which also overrides OAuth.
if [[ -n "${ANTHROPIC_AUTH_TOKEN:-}" ]]; then
  echo "FAIL: ANTHROPIC_AUTH_TOKEN is set. This overrides subscription OAuth." >&2
  FAIL=1
fi

# 2. Subscription credentials must be present.
CRED_FILE="$HOME/.claude/.credentials.json"
if [[ ! -f "$CRED_FILE" ]]; then
  echo "FAIL: $CRED_FILE not found. restore-credentials.sh did not run, or the secret is missing." >&2
  FAIL=1
elif ! jq -e . "$CRED_FILE" >/dev/null 2>&1; then
  echo "FAIL: $CRED_FILE is not valid JSON." >&2
  FAIL=1
elif ! grep -qE '"access_token"|"refresh_token"|"oauth"|"claudeAi"' "$CRED_FILE"; then
  echo "WARN: $CRED_FILE present but does not contain expected OAuth keys. Proceeding, but watch for auth failures." >&2
fi

# 3. claude binary present
if ! command -v claude >/dev/null 2>&1; then
  echo "FAIL: 'claude' CLI not found in PATH." >&2
  FAIL=1
fi

if [[ $FAIL -ne 0 ]]; then
  echo "" >&2
  echo "Healthcheck failed. Refusing to run the briefing." >&2
  exit 1
fi

echo "OK: subscription OAuth credentials present at $CRED_FILE"
echo "OK: ANTHROPIC_API_KEY / ANTHROPIC_AUTH_TOKEN not set"
echo "OK: claude CLI present ($(command -v claude))"
echo ""
echo "After the run, you can also verify billing source manually:"
echo "  claude /status   (interactive only — should show subscription, not API key)"
