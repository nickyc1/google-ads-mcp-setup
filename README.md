# google-ads-mcp-setup

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](https://makeapullrequest.com)

A [Claude Code](https://claude.com/claude-code) skill that walks you through setting up a local Google Ads MCP server connected to a **Google Ads Manager (MCC) account** — so Claude can query and manage every sub-account from natural language.

Run it once. From then on, Claude has the keys to every ad account under your MCC.

## Why this exists, for agencies and freelancers

If you run Google Ads for clients, you've probably wired up the same flow ten times: pull spend, summarize performance, mine search terms, write a recap. Once per client. Manually.

This skill solves the boring half — the MCP plumbing — so Claude can do the work across all your accounts from a single MCC connection. After setup, you can say things like:

- "What's the profit-to-spend for [client] last week?"
- "Pull all search terms in [client]'s account that spent more than $50 with no conversions."
- "Compare [client A] and [client B] for the past 30 days. What's different?"
- "Find any campaign in any account where the CPC has more than doubled in the last 7 days."

All from natural language. All from one MCC connection. No more juggling credentials per client.

## What you get after setup

- `~/.google-ads.yaml` — your OAuth + developer token + MCC routing config
- A persistent local MCP server running as a daemon (auto-start on login, auto-restart on crash)
- Two MCP tools available in Claude Code and Claude Desktop:
  - `execute_gaql` — run any GAQL query
  - `list_accessible_accounts` — list every customer ID accessible from your MCC

The skill pairs naturally with [`google-ads-manager`](https://github.com/nickyc1/google-ads-manager) (weekly review, search-term mining, budget reallocation) and the rest of the [paid ads agent stack](https://github.com/nickyc1).

## Time + difficulty

- **Total time:** 30 to 45 minutes the first time
- **Difficulty:** Medium. The OAuth client setup in Google Cloud Console is the fiddly part
- **Hardest part:** generating the refresh token (step 4 below) — the consent screen quirks bite first-timers

## Prerequisites

You need all five. The skill will pause and ask if any are missing.

1. **A Google Cloud Platform account.** Any tier, personal Google account works. Used to create the OAuth client in step 2.
2. **A Google Ads developer token with Basic access.** Request it from inside your MCC at Tools & Settings → API Center. Test access works immediately; Basic access approves in 1 to 2 business days. The application asks what you're building and how it doesn't violate Google's terms — honest answers are fine.
3. **A Google Ads Manager (MCC) account** with at least one linked sub-account. Free to create at [ads.google.com/aw/managers/new](https://ads.google.com/aw/managers/new). Linking existing accounts takes about 5 minutes per account.
4. **`pipx`** (`brew install pipx` on Mac, `apt install pipx` on Linux). Confirm with `pipx --version`.
5. **Python 3.10 or higher.** Confirm with `python3 --version`.

Plus macOS (the daemon uses launchd; Linux works with the documented systemd unit replacement) and either [Claude Code](https://claude.com/claude-code) or [Claude Desktop](https://claude.ai/download).

If any of these are missing, set them up first. Step 2 (Basic access) is the long-pole — apply for it today even if you're not setting up the MCP for another week.

## Setup, step by step

Each step is independently verifiable. If a verification fails, fix that step before moving on.

### Step 1 — Install the MCP package

```bash
brew install pipx 2>/dev/null; pipx ensurepath
pipx install google-ads-mcp
```

Verify the entry point landed:

```bash
which run-mcp-server
```

Should print a path under `~/.local/pipx/`. If not, run `pipx ensurepath` and reload your shell.

### Step 2 — Create a GCP OAuth 2.0 Desktop Client

The fiddly step. About 5 to 10 minutes in the GCP Console.

1. Go to [console.cloud.google.com](https://console.cloud.google.com), create a new project (or use existing). Name it whatever — `nickbuilds-google-ads` works.
2. Enable the **Google Ads API** via the search bar.
3. Configure the **OAuth consent screen**: External user type, fill out app name + support email, add the `https://www.googleapis.com/auth/adwords` scope, add yourself as a test user.
4. Create an **OAuth 2.0 Client ID** of type **Desktop app**.
5. Download the JSON. Note the `client_id` and `client_secret`.

Full walk-through with screenshots: [`references/gcp-oauth-client.md`](references/gcp-oauth-client.md).

### Step 3 — Apply for Basic Access on your developer token

Inside your MCC: **Tools & Settings → API Center → Apply for Basic Access**.

The application asks what you're building. Honest answer: "An internal AI assistant connected to Claude Code to help me manage Google Ads accounts via the API. Read-only initially, write operations gated by human approval."

Approval comes back in 1 to 2 business days via email. While you wait, **Test access** works for any account inside your own MCC — enough to test the rest of the setup. You'll swap in the Basic-access token once approved.

### Step 4 — Generate an OAuth refresh token

The MCP authenticates with a long-lived refresh token. Generate it once.

```bash
# Find google-oauthlib-tool installed by pipx
OAUTH_TOOL=$(find ~/.local/pipx/.cache -name google-oauthlib-tool -type f | head -1)

# Build a one-off client_secrets.json from your client_id/client_secret
cat > /tmp/google-ads-client-secrets.json <<EOF
{
  "installed": {
    "client_id": "YOUR_CLIENT_ID",
    "client_secret": "YOUR_CLIENT_SECRET",
    "auth_uri": "https://accounts.google.com/o/oauth2/auth",
    "token_uri": "https://oauth2.googleapis.com/token",
    "redirect_uris": ["http://localhost"]
  }
}
EOF

# Run the OAuth flow
"$OAUTH_TOOL" \
  --client-secrets /tmp/google-ads-client-secrets.json \
  --scope https://www.googleapis.com/auth/adwords
```

A browser opens. Sign in with the Google account that owns or is linked to your MCC. Approve the Google Ads scope. The tool captures the redirect, prints a JSON blob containing `refresh_token`. Copy that value — it's your credential.

Clean up: `rm /tmp/google-ads-client-secrets.json` (it contains your client secret in plaintext).

### Step 5 — Find your MCC customer ID

A 10-digit number, no dashes. Three ways to find it:

- **Top right of [ads.google.com](https://ads.google.com)** when logged into the MCC, shown under the MCC name
- **Programmatically via the Google Ads API** (curl example in [`SKILL.md`](SKILL.md#step-3--find-your-mcc-customer-id))
- **In the URL** when you're inside the MCC dashboard

The MCC ID becomes the `login_customer_id` in your config — it tells the API to route every request through the manager account.

### Step 6 — Write the credentials file and install the daemon

The fastest path is the helper script:

```bash
./scripts/configure.sh
```

It prompts for your client_id, client_secret, refresh_token, developer_token, and MCC ID, then writes `~/.google-ads.yaml`, chmods it 600, and installs the launchd daemon. Verify it's listening:

```bash
lsof -iTCP:8000 -sTCP:LISTEN -n -P
```

Should show a Python process owning `*:8000`.

Manual path if you prefer: see [`SKILL.md`](SKILL.md#step-4--write-the-credentials-file) and [`references/daemon-macos.md`](references/daemon-macos.md).

### Step 7 — Register the MCP with Claude Code

Add an entry to `~/.claude.json` under `mcpServers`:

```json
{
  "mcpServers": {
    "google-ads": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "http://127.0.0.1:8000/mcp"]
    }
  }
}
```

Note: this MCP uses HTTP transport via `mcp-remote`, not stdio. The daemon stays warm in the background; Claude reconnects on every session start.

For **Claude Desktop**: same JSON shape in `~/Library/Application Support/Claude/claude_desktop_config.json`. Restart the app.

For **Claude Code**: restart the CLI or reload connectors from Settings → Customize → Connectors.

### Step 8 — Verify end-to-end

Open a fresh Claude Code session. Ask:

> List the tools available from the google-ads MCP.

You should see `execute_gaql` and `list_accessible_accounts`. If "no MCP called google-ads is connected," the daemon isn't running (`launchctl list | grep google-ads-mcp`) or the JSON syntax in `~/.claude.json` broke the block.

Then:

> Show me the customer IDs accessible from my MCC, plus their account names.

Claude calls `list_accessible_accounts` and returns the IDs your auth can see (typically the MCC itself plus any other accounts the OAuth user owns directly).

Then:

> Show me last 7 days spend and ROAS for every account under my MCC.

Claude queries `customer_client` on the MCC to enumerate sub-accounts, then runs a GAQL `SELECT metrics.cost_micros, metrics.conversions_value FROM customer WHERE segments.date DURING LAST_7_DAYS` against each. Real numbers come back.

Don't run write operations against live spend until you've also wired up the safety harness (Google Sheet propose → second-AI review → human approve). The pattern is documented in the [Complete Guide post](https://nickchristensen.co/blog/complete-guide-managing-google-and-meta-with-ai).

## Install as a Claude Code skill

If you want the SKILL.md to be discoverable by Claude Code's skill system, clone into your skills directory:

```bash
git clone https://github.com/nickyc1/google-ads-mcp-setup.git ~/.claude/skills/google-ads-mcp-setup
```

Restart Claude Code. Then say:

> Run google-ads-mcp-setup. Walk me through it.

Claude reads `SKILL.md` and steps you through the same flow above, pausing for verification at each step.

## Troubleshooting (top three gotchas)

**`Connection closed` on an MCP tool call.** The MCP client lost its persistent socket, usually because the daemon restarted. Retry — Claude reconnects on the next request. If that doesn't fix it: `launchctl kickstart -k gui/$(id -u)/com.google-ads-mcp` and reload the connector in Claude.

**`PERMISSION_DENIED` on every account.** Your `login_customer_id` is wrong, or the OAuth user doesn't have access to that MCC. Re-run step 5 to confirm which MCC IDs the auth actually sees, and update the yaml.

**Wrong API version (404 on `/v21/`).** Google ships a new Google Ads API version about every quarter and deprecates old ones at ~14 months. If `v21` returns 404, the pinned version in the MCP package is out of date. Fix is `pipx upgrade google-ads-mcp`.

Full troubleshooting list in [`SKILL.md`](SKILL.md#troubleshooting).

## What it does NOT do

This skill is the setup layer. After it runs, you use:

- [`google-ads-manager`](https://github.com/nickyc1/google-ads-manager) — for weekly reviews, budget proposals, search-term mining
- [`paid-channel-recap`](https://github.com/nickyc1/paid-channel-recap) — for stakeholder-facing performance dashboards
- [`weekly-ops-review`](https://github.com/nickyc1/weekly-ops-review) — for the one-page Monday review
- [`attribution-modeling`](https://github.com/nickyc1/attribution-modeling) — for profit-first attribution joining

This skill produces nothing on its own. It's the connector that makes the others work.

## Related skills

| Skill | Relationship |
|---|---|
| [`google-ads-manager`](https://github.com/nickyc1/google-ads-manager) | The primary consumer — runs against the MCP server this skill sets up |
| [`paid-channel-recap`](https://github.com/nickyc1/paid-channel-recap) | Pulls Google Ads data via the same MCP server |
| [`attribution-modeling`](https://github.com/nickyc1/attribution-modeling) | Reads from the same MCP server when ingesting spend data |
| [`weekly-ops-review`](https://github.com/nickyc1/weekly-ops-review) | Reads via this MCP server when assembling the Monday review |
| [`paid-ads-context`](https://github.com/nickyc1/paid-ads-context) | Section 2 (Ad accounts & access) is where you record the MCC ID this skill connects to |
| [`n8n-recipes`](https://github.com/nickyc1/n8n-recipes) | Several recipes (`daily-ad-spend-to-sheet`, `utm-attribution-join`) call this MCP server from n8n workflows |

## Repo structure

```
google-ads-mcp-setup/
├── SKILL.md                         # the skill prompt Claude Code reads
├── references/
│   ├── gcp-oauth-client.md         # creating the OAuth 2.0 desktop client (the fiddly part)
│   └── daemon-macos.md             # launchd plist + start/stop/log commands
├── scripts/
│   └── configure.sh                # writes ~/.google-ads.yaml + installs the daemon
└── README.md
```

## License

MIT — see [LICENSE](LICENSE).

Built by [Nick Christensen](https://github.com/nickyc1). Part of the [paid ads agent stack](https://github.com/nickyc1).
