#!/usr/bin/env bash
# Configure google-ads-mcp: write ~/.google-ads.yaml, install launchd plist, start daemon.
# Run AFTER: pipx install google-ads-mcp, AND after you have a refresh_token from google-oauthlib-tool.
#
# Usage:
#   CLIENT_ID=... CLIENT_SECRET=... REFRESH_TOKEN=... \
#   DEVELOPER_TOKEN=... LOGIN_CUSTOMER_ID=... \
#   ./configure.sh
#
# All five env vars are required.

set -euo pipefail

: "${CLIENT_ID:?missing CLIENT_ID}"
: "${CLIENT_SECRET:?missing CLIENT_SECRET}"
: "${REFRESH_TOKEN:?missing REFRESH_TOKEN}"
: "${DEVELOPER_TOKEN:?missing DEVELOPER_TOKEN}"
: "${LOGIN_CUSTOMER_ID:?missing LOGIN_CUSTOMER_ID (your MCC, 10 digits, no dashes)}"

YAML_PATH="$HOME/.google-ads.yaml"
PLIST_PATH="$HOME/Library/LaunchAgents/com.google-ads-mcp.plist"

RUN_MCP_SERVER="$(command -v run-mcp-server || true)"
if [[ -z "$RUN_MCP_SERVER" ]]; then
  echo "ERROR: run-mcp-server not on PATH. Run: pipx install google-ads-mcp && pipx ensurepath" >&2
  exit 1
fi

echo "→ Writing $YAML_PATH"
if [[ -f "$YAML_PATH" ]]; then
  cp "$YAML_PATH" "$YAML_PATH.bak.$(date +%s)"
  echo "  (backed up existing yaml)"
fi
cat > "$YAML_PATH" <<EOF
client_id: $CLIENT_ID
client_secret: $CLIENT_SECRET
refresh_token: $REFRESH_TOKEN
developer_token: $DEVELOPER_TOKEN
login_customer_id: $LOGIN_CUSTOMER_ID
use_proto_plus: True
EOF
chmod 600 "$YAML_PATH"

echo "→ Writing $PLIST_PATH"
mkdir -p "$(dirname "$PLIST_PATH")"
cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.google-ads-mcp</string>
    <key>ProgramArguments</key>
    <array>
        <string>$RUN_MCP_SERVER</string>
    </array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>GOOGLE_ADS_CREDENTIALS</key>
        <string>$YAML_PATH</string>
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
EOF

echo "→ Loading launchd job"
launchctl unload "$PLIST_PATH" 2>/dev/null || true
launchctl load -w "$PLIST_PATH"

echo "→ Waiting for daemon to listen on :8000..."
for _ in {1..10}; do
  if lsof -iTCP:8000 -sTCP:LISTEN -n -P 2>/dev/null | grep -q LISTEN; then
    echo "✓ Daemon is up."
    break
  fi
  sleep 1
done

if ! lsof -iTCP:8000 -sTCP:LISTEN -n -P 2>/dev/null | grep -q LISTEN; then
  echo "✗ Daemon did not start. Check /tmp/google-ads-mcp.err" >&2
  tail -30 /tmp/google-ads-mcp.err 2>/dev/null || true
  exit 1
fi

echo ""
echo "Next: register the MCP with Claude Code/Desktop:"
echo ""
echo '  {'
echo '    "google-ads": {'
echo '      "command": "npx",'
echo '      "args": ["-y", "mcp-remote", "http://127.0.0.1:8000/mcp"]'
echo '    }'
echo '  }'
echo ""
echo "Then ask Claude to call list_accessible_accounts to verify."
