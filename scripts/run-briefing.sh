#!/usr/bin/env bash
# Build the briefing prompt, invoke `claude -p` headlessly, parse JSON output.
# The agent itself sends the Slack DM and writes briefings/YYYY-MM-DD.md per the prompt.
#
# Usage:
#   bash scripts/run-briefing.sh                  # production run
#   DRY_RUN=1 bash scripts/run-briefing.sh        # build briefing, don't send/commit
#
# Env vars expected (workflow injects from secrets):
#   SLACK_BOT_TOKEN, SLACK_TEAM_ID
#   HUBSPOT_ACCESS_TOKEN
#   GOOGLE_OAUTH_CREDENTIALS, GMAIL_OAUTH_CREDENTIALS

set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"

DATE_PT=$(TZ=America/Los_Angeles date +%Y-%m-%d)
DAY_PT=$(TZ=America/Los_Angeles date '+%A, %B %-d, %Y')

DRY_NOTE=""
if [[ "${DRY_RUN:-}" == "1" ]]; then
  DRY_NOTE=$'\n\n## DRY RUN MODE\nDRY_RUN is set. Do NOT send the Slack DM. Do NOT write the markdown file. Print the briefing to stdout and stop.\n'
fi

PROMPT="$(cat briefing-prompt.md)

## Today
- Date (America/Los_Angeles): ${DAY_PT}
- Markdown filename: briefings/${DATE_PT}.md

## Reference data (TFR team, clients, partners)

$(cat context.md)
${DRY_NOTE}"

mkdir -p briefings

ALLOWED_TOOLS="mcp__gcal__*,mcp__gmail__*,mcp__slack__*,mcp__hubspot__*,Write"

echo "::group::Briefing run ($DATE_PT)"
echo "Dry run: ${DRY_RUN:-0}"
echo "Allowed tools: $ALLOWED_TOOLS"
echo "::endgroup::"

set +e
RESPONSE=$(claude -p "$PROMPT" \
  --mcp-config .mcp.json \
  --output-format json \
  --allowedTools "$ALLOWED_TOOLS" \
  --max-turns 30)
EXIT=$?
set -e

if [[ $EXIT -ne 0 ]]; then
  echo "claude exited with code $EXIT" >&2
  echo "$RESPONSE" >&2
  exit $EXIT
fi

# Extract result text (the assistant's final message)
echo "::group::Briefing output"
if command -v jq >/dev/null 2>&1; then
  RESULT=$(echo "$RESPONSE" | jq -r '.result // .response // empty')
  if [[ -z "$RESULT" ]]; then
    echo "WARNING: claude JSON did not contain .result or .response field. Raw output:"
    echo "$RESPONSE"
  else
    echo "$RESULT"
  fi
  # Surface cost / token info for monitoring
  echo "---"
  echo "$RESPONSE" | jq -r '"turns=\(.num_turns // "?")  duration_ms=\(.duration_ms // "?")  is_error=\(.is_error // false)"'
else
  echo "$RESPONSE"
fi
echo "::endgroup::"

# Sanity: confirm the markdown file got written (unless dry run)
if [[ "${DRY_RUN:-}" != "1" ]]; then
  if [[ ! -f "briefings/${DATE_PT}.md" ]]; then
    echo "WARNING: briefings/${DATE_PT}.md was not written by the agent." >&2
    echo "The Slack DM may still have succeeded. Check the agent output above." >&2
  else
    echo "Briefing markdown saved: briefings/${DATE_PT}.md ($(wc -c < briefings/${DATE_PT}.md) bytes)"
  fi
fi
