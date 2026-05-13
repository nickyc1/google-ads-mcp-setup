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

## Requirements

- macOS (the daemon setup is launchd-based; Linux works with systemd, plist replacement is documented)
- [Claude Code](https://claude.com/claude-code) or [Claude Desktop](https://claude.ai/download)
- A Google Cloud Platform account (any tier; can use a personal Google account)
- A Google Ads developer token (request from your Google Ads account — typically Basic access approves within a day)
- A Google Ads MCC (manager) account with at least one linked sub-account
- `pipx` (`brew install pipx`)
- Python 3.10+

## Install

```bash
git clone https://github.com/nickyc1/google-ads-mcp-setup.git ~/.claude/skills/google-ads-mcp-setup
```

Restart Claude Code. The skill becomes available.

## Usage

In Claude Code, say:

```
Run google-ads-mcp-setup. Walk me through it.
```

Claude reads `SKILL.md` and steps you through, in order:

1. Create a GCP OAuth desktop client (`references/gcp-oauth-client.md`)
2. Capture your developer token and MCC customer ID
3. `pipx install google-ads-mcp`
4. Generate a refresh token via `google-oauthlib-tool`
5. Run `scripts/configure.sh` to write `~/.google-ads.yaml` and install the launchd daemon
6. Verify Claude can call `execute_gaql` against your MCC

Total time: 30-45 minutes the first time. Most of it is the OAuth dance in the GCP console.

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
