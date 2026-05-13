# macOS launchd setup for google-ads-mcp

Run the MCP server as a persistent user-level daemon. Auto-starts on login, auto-restarts on crash, survives reboots.

## The plist

Save at `~/Library/LaunchAgents/com.google-ads-mcp.plist`. Replace `RUN_MCP_SERVER_PATH` with `$(which run-mcp-server)` output — must be absolute, no `$HOME` expansion inside plists.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.google-ads-mcp</string>

    <key>ProgramArguments</key>
    <array>
        <string>RUN_MCP_SERVER_PATH</string>
    </array>

    <key>EnvironmentVariables</key>
    <dict>
        <key>GOOGLE_ADS_CREDENTIALS</key>
        <string>/Users/YOUR_USER/.google-ads.yaml</string>

        <key>FASTMCP_HOST</key>
        <string>0.0.0.0</string>

        <key>PATH</key>
        <string>/usr/local/bin:/usr/bin:/bin:/opt/homebrew/bin</string>
    </dict>

    <key>KeepAlive</key>
    <true/>

    <key>RunAtLoad</key>
    <true/>

    <key>StandardOutPath</key>
    <string>/tmp/google-ads-mcp.log</string>

    <key>StandardErrorPath</key>
    <string>/tmp/google-ads-mcp.err</string>
</dict>
</plist>
```

## Load it

```bash
launchctl load -w ~/Library/LaunchAgents/com.google-ads-mcp.plist
```

`-w` removes any "Disabled" flag in launchd's database — without it, `KeepAlive` won't actually keep it alive across reboots.

## Common operations

| Action | Command |
|---|---|
| Status | `launchctl list \| grep google-ads-mcp` |
| Logs (errors) | `tail -f /tmp/google-ads-mcp.err` |
| Logs (stdout) | `tail -f /tmp/google-ads-mcp.log` |
| Restart | `launchctl kickstart -k gui/$(id -u)/com.google-ads-mcp` |
| Stop temporarily | `launchctl stop com.google-ads-mcp` |
| Unload | `launchctl unload ~/Library/LaunchAgents/com.google-ads-mcp.plist` |
| Confirm port :8000 listening | `lsof -iTCP:8000 -sTCP:LISTEN -n -P` |

`launchctl kickstart -k` is the right "restart" — it sends SIGKILL and lets KeepAlive bring it back. `launchctl stop` is for temporary stops; KeepAlive will *also* restart from `stop`, which is usually not what you want for debugging.

## Plist gotchas

- **No `$HOME`, `~`, or any env-var expansion** inside plists. macOS won't expand them. Use absolute paths everywhere — that includes `GOOGLE_ADS_CREDENTIALS`.

- **`PATH` must include Homebrew paths.** `run-mcp-server` is a Python script with a shebang to the pipx venv interpreter, but the venv interpreter itself may shell out to system utilities. Without `/opt/homebrew/bin` (Apple Silicon) or `/usr/local/bin` (Intel) on PATH, you'll see weird "not found" errors deep in stack traces.

- **`KeepAlive: true` is unconditional restart.** If the process crashes immediately on startup (bad credentials, missing yaml), launchd will respawn it every 10s forever. Watch `/tmp/google-ads-mcp.err` for crash loops and `launchctl unload` until you fix it.

- **Per-user agent, not system daemon.** This plist lives in `~/Library/LaunchAgents`, runs as you, and only starts when you're logged in. That's correct for an MCP server that's only useful when you're using Claude. Don't move it to `/Library/LaunchDaemons` — it'd run as root and have a harder time reaching `~/.google-ads.yaml`.

## Updating credentials

The daemon reads `~/.google-ads.yaml` at startup. After editing the yaml (e.g. swapping refresh_token or `login_customer_id`), kick the daemon:

```bash
launchctl kickstart -k gui/$(id -u)/com.google-ads-mcp
```

Then reload the connector in Claude — restarting the daemon kills any persistent MCP sockets from Claude Code's side, and the first tool call after restart may fail with `Connection closed` before Claude reconnects.
