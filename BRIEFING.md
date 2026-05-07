# Daily Briefing Automation

Cloud-scheduled daily morning briefing for **Teddie Reyes** (Founder, TFR Solutions). Runs entirely on GitHub-hosted runners via a scheduled workflow, billed against your **Claude subscription (Max plan)** via OAuth — **not** against an Anthropic API key.

> **This uses subscription quota, not API billing.** The `claude` CLI authenticates with the OAuth refresh token restored to `~/.claude/.credentials.json` on the runner. The `scripts/healthcheck.sh` step refuses to run if `ANTHROPIC_API_KEY` is set or if the OAuth file is missing, so you cannot accidentally bill against API quota.

## How it works

```
GitHub Actions cron (0 14 * * 1-5)
   │
   ▼
ubuntu-latest runner (hosted, ephemeral)
   │
   ├── npm install -g @anthropic-ai/claude-code
   ├── scripts/restore-credentials.sh    ← writes secret → ~/.claude/.credentials.json
   ├── scripts/healthcheck.sh            ← asserts subscription auth, no API key
   └── scripts/run-briefing.sh
          └── claude -p "<prompt>" --mcp-config .mcp.json --output-format json
                 ├── reads Calendar, Gmail, Slack, HubSpot via MCP
                 ├── sends Slack DM to U02J8N53HTJ via slack_send_message
                 └── writes briefings/YYYY-MM-DD.md via the Write tool
   │
   ▼
git add briefings/ && git commit && git push
```

## Why this auth path

You asked specifically for subscription billing on a fully-cloud schedule. Two options exist:

1. **Self-hosted runner on a machine you own.** Best security (OAuth never leaves the device), but requires keeping a machine awake at 7am PT.
2. **Hosted runner with exported OAuth credentials.** ← Chosen here. Zero infrastructure to maintain. You re-export the secret when the OAuth refresh token rotates.

The hosted-runner approach trades a small amount of token-rotation toil for full cloud independence. The runbook for refreshing the secret is at the bottom of this doc.

## File map

```
.github/workflows/daily-briefing.yml   # cron + workflow_dispatch trigger
.mcp.json                              # MCP server configs (gcal, gmail, slack, hubspot)
briefing-prompt.md                     # the prompt fed to `claude -p`
context.md                             # TFR team, clients, partners reference
scripts/restore-credentials.sh         # secret → ~/.claude/.credentials.json
scripts/healthcheck.sh                 # asserts subscription auth (no API key)
scripts/run-briefing.sh                # builds prompt, runs claude, parses JSON
briefings/YYYY-MM-DD.md                # committed daily output
```

---

## Initial setup

### 1. Authenticate Claude Code locally (one-time)

On a machine where you can use a browser:

```bash
npm install -g @anthropic-ai/claude-code
claude login
```

Sign in with the email tied to your **Max subscription**. After login, verify:

```bash
claude /status
```

You should see auth source as your subscription. If it shows "API key", unset `ANTHROPIC_API_KEY` and re-run `claude login`.

### 2. Locate the OAuth credentials file

| OS | Path |
|---|---|
| Linux / WSL | `~/.claude/.credentials.json` |
| Windows | `%USERPROFILE%\.claude\.credentials.json` |
| macOS | Keychain entry `Claude Code-credentials` (extract with `security find-generic-password -s "Claude Code-credentials" -w`) |

### 3. Create GitHub repository secrets

Go to **Settings → Secrets and variables → Actions → New repository secret** and add:

| Secret | Value | Required |
|---|---|---|
| `CLAUDE_OAUTH_CREDENTIALS` | Full JSON contents of `.credentials.json` (no quoting, no escaping) | Yes |
| `SLACK_BOT_TOKEN` | Slack bot token (`xoxb-...`) with `chat:write`, `users:read`, `search:read` | Yes |
| `SLACK_TEAM_ID` | Your Slack workspace ID (`T...`) | Yes |
| `HUBSPOT_ACCESS_TOKEN` | HubSpot private app token with deal read scopes | Yes |
| `GOOGLE_OAUTH_CREDENTIALS` | Google OAuth credentials JSON for the Calendar MCP | Yes |
| `GMAIL_OAUTH_CREDENTIALS` | Google OAuth credentials JSON for the Gmail MCP | Yes |

**For `CLAUDE_OAUTH_CREDENTIALS` specifically:** copy the file contents verbatim — no surrounding quotes, no escaping. The secret value should start with `{` and end with `}`.

### 4. MCP server setup

The `.mcp.json` references four community MCP packages, all installed via `npx -y` at runtime:

- `@cocal/google-calendar-mcp` — Google Calendar
- `@gongrzhe/server-gmail-autoauth-mcp` — Gmail
- `@modelcontextprotocol/server-slack` — Slack (official)
- `@shinzo-labs/hubspot-mcp` — HubSpot

If you prefer different packages, edit `.mcp.json`. Make sure the server **names** stay as `gcal`, `gmail`, `slack`, `hubspot` so the workflow's `--allowedTools "mcp__gcal__*,mcp__gmail__*,mcp__slack__*,mcp__hubspot__*"` pattern still matches.

For each MCP server, populate the corresponding GitHub secret per the table above. Each server has its own auth model:

- **Slack**: Bot token from `https://api.slack.com/apps` → your app → OAuth & Permissions.
- **HubSpot**: Private app token from Settings → Integrations → Private apps.
- **Google Calendar / Gmail**: One-time OAuth flow on a local machine. Each community package documents how to obtain its credentials JSON. Paste the resulting JSON into the GitHub secrets.

### 5. First run

Trigger a manual run to verify everything works:

1. Push the workflow to your default branch (or merge from `claude/daily-briefing-automation-VshLK`).
2. **Actions** tab → **Daily Briefing** → **Run workflow** → check **Dry run** → **Run workflow**.
3. Watch the run. The `Verify subscription auth` step should pass. The `Run briefing` step should print the briefing to the log.
4. If the dry run succeeds, trigger again with **Dry run unchecked** for a real run that sends Slack and commits the markdown file.

---

## Local dry-run (before scheduling, optional)

On a machine where you've run `claude login`:

```bash
DRY_RUN=1 bash scripts/run-briefing.sh
```

Or directly:

```bash
claude -p "$(cat briefing-prompt.md)
$(cat context.md)

DRY RUN: do not send Slack, do not write the markdown file. Print the briefing." \
  --mcp-config .mcp.json \
  --output-format json \
  --allowedTools "mcp__gcal__*,mcp__gmail__*,mcp__slack__*,mcp__hubspot__*,Write" \
  --max-turns 30 | jq -r '.result'
```

---

## Verifying subscription billing is in use

**During the workflow run:**
- The `Verify subscription auth (no API key)` step asserts `ANTHROPIC_API_KEY` is unset and `~/.claude/.credentials.json` is present and valid.

**On the runner via interactive shell** (if you SSH in or run locally):
- `claude /status` should show your subscription email, not "API key".

**On your Anthropic dashboard:**
- Console at <https://console.anthropic.com> should show **no new API usage** after a briefing run.
- Your subscription dashboard should show usage incrementing as expected.

---

## Schedule and DST behavior

The cron is `0 14 * * 1-5` (14:00 UTC, Mon–Fri).

| Period | UTC offset | Local fire time |
|---|---|---|
| Mar – Nov (PDT) | UTC−7 | 7:00 AM PT ✓ |
| Nov – Mar (PST) | UTC−8 | 6:00 AM PT |

GitHub Actions cron does not observe DST. If you want exactly 7am year-round, switch the cron in `.github/workflows/daily-briefing.yml` between `0 14 * * 1-5` (PDT) and `0 15 * * 1-5` (PST) at each DST transition, or add a second cron entry and a guard step that exits early if the local PT hour isn't 7.

---

## Token rotation runbook

The Claude OAuth refresh token in `CLAUDE_OAUTH_CREDENTIALS` will eventually rotate or expire. When it does, the `Verify subscription auth` step or the `Run briefing` step will fail with an auth error and the workflow run will go red.

**Symptoms:**
- `claude` exits non-zero with "401" / "unauthorized" / "token expired" / "Please run `claude login`".
- Healthcheck passes (file is present) but the briefing step fails.

**Refresh procedure:**

1. On a local machine where you can open a browser:
   ```bash
   claude login
   ```
   Re-authenticate with your subscription account.
2. Read the new credentials:
   ```bash
   # Linux / WSL
   cat ~/.claude/.credentials.json

   # macOS
   security find-generic-password -s "Claude Code-credentials" -w
   ```
3. In GitHub: **Settings → Secrets and variables → Actions** → click `CLAUDE_OAUTH_CREDENTIALS` → **Update secret** → paste the new JSON verbatim.
4. Re-trigger the workflow via **Run workflow** to confirm it works again.

**How often does this happen?** Anthropic doesn't publish a token lifetime. In practice, expect occasional rotations every few weeks to months. The cron going red is your signal.

**Mitigation:** Subscribe to workflow failure notifications (GitHub: profile → Settings → Notifications → Actions) so you find out the morning it breaks, not days later.

---

## Risks and limits

### Subscription rate limits

Max plan has a 5-hour rolling token window plus a weekly cap. A daily briefing typically uses 50–150k tokens (4 MCPs in parallel + Slack send + markdown write). Five runs/week is well within any cap.

**Real risks:**

- **Retry storms.** The workflow has `concurrency: cancel-in-progress: false` and no automatic step retries. A failed run will not silently re-execute and consume more quota.
- **Heavy interactive use competing for the same cap.** If you also use `claude` interactively a lot, the briefing competes with you. Monitor `/status` for a week after rollout.
- **Long context.** If your inboxes are unusually busy, the prompt + tool results can grow. The `--max-turns 30` cap prevents runaway loops.

### Terms of service

Subscription OAuth is intended for personal device use. Exporting the refresh token to a CI secret is a grey area. If Anthropic's terms harden against this pattern, switch to either:

- a self-hosted GitHub runner on a machine you own (move OAuth tokens off CI secrets), or
- a paid API key (bills as API usage, not subscription).

### MCP server reliability

The four MCP packages are community-maintained (except Slack, which is official). If a package breaks or moves, the briefing step fails for that source only — the prompt instructs the agent to note unavailable tools and continue.

---

## Switching to a self-hosted runner later

If you decide to move to a machine you own (no token export, more durable):

1. Set up a self-hosted GitHub Actions runner: **Settings → Actions → Runners → New self-hosted runner**.
2. Install Claude Code and run `claude login` on that machine.
3. Change the workflow:
   ```yaml
   runs-on: self-hosted
   ```
4. Remove the `Restore Claude OAuth credentials` step.
5. The OAuth token now refreshes in place on the runner. No more secret rotation.

---

## Customization

- **Change the briefing structure:** edit `briefing-prompt.md`.
- **Update team / clients / partners:** edit `context.md`.
- **Change recipient:** the Slack user ID `U02J8N53HTJ` is in `briefing-prompt.md`. Replace it for a different recipient.
- **Change schedule:** edit the cron in `.github/workflows/daily-briefing.yml`.
- **Skip a day:** disable the workflow under **Actions → Daily Briefing → ⋯ → Disable workflow**.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `Healthcheck failed` step fails | `ANTHROPIC_API_KEY` is set, or `CLAUDE_OAUTH_CREDENTIALS` secret missing/empty | Remove API key var; populate the secret |
| `Restored credentials file is not valid JSON` | Secret was pasted with surrounding quotes or escapes | Re-paste raw JSON, no quoting |
| `claude exited with code N` after auth error | OAuth token rotated | Run the **Token rotation runbook** above |
| MCP step inside the agent reports unavailable | Per-service token expired or scope insufficient | Refresh that service's secret; check scopes |
| Slack DM not received | Bot lacks `chat:write` to that DM, or wrong user ID | Confirm bot is installed; verify `U02J8N53HTJ` is correct |
| Briefing markdown not committed | `permissions: contents: write` missing, or push rejected | Check workflow `permissions` block; check branch protection |
