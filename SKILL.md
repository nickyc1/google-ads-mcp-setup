---
name: google-ads-mcp-setup
description: First-time setup guide for the Google Ads MCP server (google-ads-mcp). Walks through GCP OAuth client creation, developer token, pipx install, refresh token generation, MCC routing, persistent daemon, and Claude Code registration. Works with both Claude Code and Claude Desktop — auto-detects which. Run once, then Claude can query and manage every ad account under your Google Ads manager (MCC) from natural language.
---

# Google Ads MCP Setup

Connect Claude (Code or Desktop) to your Google Ads manager account (MCC) via a local MCP server. Once set up, Claude can run any GAQL query, pull spend/ROAS/conversions, mine search terms, optimize budgets, and manage every sub-account under your MCC from natural language.

The MCP server is `google-ads-mcp`, an unofficial-but-Google-authored package from `google-marketing-solutions/google_ads_mcp`. It speaks the Google Ads API on your behalf, with auth driven by a YAML config at `~/.google-ads.yaml`.

## What you end up with

- A local MCP server (`google-ads-mcp`) running on `127.0.0.1:8000`
- Persistent daemon via launchd (macOS) or systemd (Linux) so it auto-restarts on reboot
- `~/.google-ads.yaml` holding your refresh token, client credentials, developer token, and login_customer_id (MCC)
- Claude Code/Desktop registered against the MCP, so tools like `list_accessible_accounts` and `execute_gaql` appear in the chat
- Access to *every* sub-account under the MCC through one auth — no per-account setup

## Prerequisites

Before you start, you need three things from Google. The skill will pause and ask if any are missing.

1. **Google Ads Manager (MCC) account** with at least one client account under it. Free to create at [ads.google.com/aw/managers/new](https://ads.google.com/aw/managers/new) if you don't have one. Linking existing client accounts to it takes 5 minutes from the MCC dashboard.

2. **Google Ads API Developer Token** — request from the MCC. Tools & Settings → API Center. Test-level token works immediately for accounts inside your own MCC. Production-level needs a short application but is approved in 1–2 days.

3. **OAuth 2.0 Desktop Client** in Google Cloud Console — gives you a `client_id` and `client_secret`. Walk-through in [references/gcp-oauth-client.md](references/gcp-oauth-client.md).

If the user doesn't have these yet, point them at the references and stop. Don't try to grind through setup without them — every downstream step depends on them.

## Setup flow

Follow these in order. Each step is independently verifiable.

### Step 1 — Install the MCP server

```bash
# Requires Python 3.12+ and pipx
brew install pipx 2>/dev/null; pipx ensurepath
pipx install google-ads-mcp
```

After install, confirm the entry point exists:

```bash
which run-mcp-server
```

Should print a path under `~/.local/pipx/`. If not, `pipx ensurepath` and reload your shell.

### Step 2 — Generate an OAuth refresh token

The MCP server authenticates against Google Ads with a long-lived refresh token. Generate it once with the helper script bundled in the venv:

```bash
# Find the google-oauthlib-tool that pipx installed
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

The tool prints an auth URL **and** opens a local listener on `127.0.0.1:8080`. Open the URL in a browser, sign in with the Google account that owns (or is linked to) the MCC, approve the Google Ads scope, and Google redirects back to `localhost:8080` where the tool captures the code.

When it exits, it prints a JSON blob containing `refresh_token`. Save that value — it's the credential.

If running headless (the tool launches in the background and stdout is buffered), construct the auth URL manually:

```
https://accounts.google.com/o/oauth2/auth?client_id=YOUR_CLIENT_ID&redirect_uri=http%3A%2F%2Flocalhost%3A8080%2F&scope=https%3A%2F%2Fwww.googleapis.com%2Fauth%2Fadwords&response_type=code&access_type=offline&prompt=consent
```

Clean up: `rm /tmp/google-ads-client-secrets.json` — that file holds your client secret in plaintext.

### Step 3 — Find your MCC customer ID

`login_customer_id` in the yaml tells the API which manager account to route requests through. It's a 10-digit number (no dashes). You can find it in three places:

- **Top right of ads.google.com** when logged into the MCC — shown under the MCC name
- **Programmatically** via the Google Ads API's `listAccessibleCustomers` (requires the refresh token from step 2):

  ```bash
  ACCESS_TOKEN=$(curl -s -X POST https://oauth2.googleapis.com/token \
    -d "client_id=YOUR_CLIENT_ID" \
    -d "client_secret=YOUR_CLIENT_SECRET" \
    -d "refresh_token=YOUR_REFRESH_TOKEN" \
    -d "grant_type=refresh_token" \
    | python3 -c "import sys,json; print(json.load(sys.stdin)['access_token'])")

  curl -s "https://googleads.googleapis.com/v21/customers:listAccessibleCustomers" \
    -H "Authorization: Bearer $ACCESS_TOKEN" \
    -H "developer-token: YOUR_DEVELOPER_TOKEN"
  ```

  Returns `resourceNames: ["customers/XXXXXXXXXX", ...]`. The IDs that are managers (vs clients) are your MCC candidates. To distinguish, query each one:

  ```bash
  curl -s "https://googleads.googleapis.com/v21/customers/CUSTOMER_ID/googleAds:searchStream" \
    -H "Authorization: Bearer $ACCESS_TOKEN" \
    -H "developer-token: YOUR_DEVELOPER_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"query":"SELECT customer.descriptive_name, customer.manager FROM customer"}'
  ```

  The one with `"manager": true` is your MCC.

### Step 4 — Write the credentials file

Create `~/.google-ads.yaml` with all five values:

```yaml
client_id: YOUR_CLIENT_ID
client_secret: YOUR_CLIENT_SECRET
refresh_token: YOUR_REFRESH_TOKEN
developer_token: YOUR_DEVELOPER_TOKEN
login_customer_id: YOUR_MCC_ID
use_proto_plus: True
```

Lock it down: `chmod 600 ~/.google-ads.yaml`. This file holds enough to take over the account — treat it like an SSH key.

### Step 5 — Run the daemon persistently

The MCP server runs as an HTTP server on `:8000`. Claude Code/Desktop talks to it via `mcp-remote`. You want it to auto-start on login and auto-restart on crash.

**macOS (launchd):** see [references/daemon-macos.md](references/daemon-macos.md) for the full plist. Short version:

```bash
cat > ~/Library/LaunchAgents/com.google-ads-mcp.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>com.google-ads-mcp</string>
    <key>ProgramArguments</key>
    <array><string>$(which run-mcp-server)</string></array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>GOOGLE_ADS_CREDENTIALS</key><string>$HOME/.google-ads.yaml</string>
        <key>FASTMCP_HOST</key><string>0.0.0.0</string>
        <key>PATH</key><string>/usr/local/bin:/usr/bin:/bin:/opt/homebrew/bin</string>
    </dict>
    <key>KeepAlive</key><true/>
    <key>RunAtLoad</key><true/>
    <key>StandardOutPath</key><string>/tmp/google-ads-mcp.log</string>
    <key>StandardErrorPath</key><string>/tmp/google-ads-mcp.err</string>
</dict>
</plist>
EOF

launchctl load -w ~/Library/LaunchAgents/com.google-ads-mcp.plist
```

**Linux (systemd):** equivalent user-level unit at `~/.config/systemd/user/google-ads-mcp.service`. Same env vars, then `systemctl --user enable --now google-ads-mcp`.

Verify it's listening:

```bash
lsof -iTCP:8000 -sTCP:LISTEN -n -P
```

Should show a Python process owning `*:8000`.

### Step 6 — Register the MCP with Claude

**Claude Code:** add to the user's plugin (or project) MCP config. The connection is via `mcp-remote` over HTTP, not stdio:

```json
{
  "google-ads": {
    "command": "npx",
    "args": ["-y", "mcp-remote", "http://127.0.0.1:8000/mcp"]
  }
}
```

Restart Claude Code (or reload connectors in Settings → Customize → Connectors).

**Claude Desktop:** same JSON under `mcpServers` in `~/Library/Application Support/Claude/claude_desktop_config.json`. Restart the app.

### Step 7 — Verify end-to-end

Two quick checks from inside Claude:

1. **MCP transport works** — ask Claude to call `list_accessible_accounts`. You should get back the customer IDs the auth has direct access to (typically your MCC plus any other accounts the Google account owns directly).

2. **MCC routing works** — ask Claude to run a GAQL query on a sub-account. The MCC ID isn't in the list_accessible_accounts response (because it returns accounts the *user* directly owns, not sub-accounts under management), but queries to sub-account IDs route through the MCC automatically because of `login_customer_id` in the yaml.

   Example one-liner the user can ask: *"Show me spend and ROAS from the last 7 days for each account under my MCC."*

   Under the hood Claude will query `customer_client` on the MCC to discover sub-accounts, then run a GAQL `SELECT metrics.cost_micros, metrics.conversions_value FROM customer WHERE segments.date DURING LAST_7_DAYS` against each.

## Troubleshooting

**`Connection closed` on MCP tool call.** The MCP client lost its persistent socket — typically because the daemon was restarted. Retry the tool call; Claude reconnects on the next request. If that doesn't fix it: `launchctl kickstart -k gui/$(id -u)/com.google-ads-mcp` and reload the connector in Claude.

**`CUSTOMER_NOT_ENABLED` from a sub-account.** That account is disabled, billing-suspended, or otherwise inactive. Confirm in ads.google.com. Not a setup issue.

**`PERMISSION_DENIED` on every account.** Your `login_customer_id` is wrong, or the OAuth user doesn't have access to that MCC. Re-run step 3 to confirm which MCC IDs the auth actually sees, and update the yaml.

**`USER_PERMISSION_DENIED` or scopes errors after auth.** OAuth was completed but the user denied the `adwords` scope, or the OAuth client is missing the scope in the consent screen config. Redo step 2 — the URL must include `scope=https://www.googleapis.com/auth/adwords` and the consent screen must list it.

**Token revoked after editing yaml.** Refresh tokens get invalidated if the OAuth user revokes access at [myaccount.google.com/permissions](https://myaccount.google.com/permissions) or if the user changes their password with "sign out of all sessions" selected. Redo step 2.

**Wrong API version (404 on `/v21/`).** Google ships a new Google Ads API version roughly every quarter and deprecates old ones at ~14 months. If `v21` returns 404, try `v22`/`v23` — the MCP package's `pyproject` pins a specific version of `google-ads`, so upgrading via `pipx upgrade google-ads-mcp` is the fix.

**Daemon won't stay up.** Tail `/tmp/google-ads-mcp.err`. Most common: `Google Ads credentials YAML file is not found` (the launchd `GOOGLE_ADS_CREDENTIALS` env var doesn't point at an existing file — `$HOME` expansion can fail in plists, use absolute paths).

## What this unlocks

Once configured, every Claude Code skill that uses the google-ads MCP works against *every* sub-account under your MCC with no per-account credentials. Pair with skills like `weekly-review`, `budget-optimization`, and `mine-search-terms` (or `/loop` for recurring runs) and you have natural-language ad ops for your entire portfolio.

## References

- [GCP OAuth client setup](references/gcp-oauth-client.md) — the Cloud Console part of step 2
- [macOS launchd plist details](references/daemon-macos.md) — full plist + troubleshooting
- [Configure script](scripts/configure.sh) — assembles the yaml + plist once credentials are gathered
- Upstream repo: <https://github.com/google-marketing-solutions/google_ads_mcp>
