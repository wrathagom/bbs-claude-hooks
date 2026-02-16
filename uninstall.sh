#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${HOME}/.config/bbs-claude-hooks/config"
SETTINGS_FILE="${HOME}/.claude/settings.json"

echo "=== BBS Claude Hooks Uninstaller ==="
echo ""

# Load config if available
if [[ -f "$CONFIG_FILE" ]]; then
  source "$CONFIG_FILE"
  HOOK_CMD="${HOOK_SCRIPT_PATH:-${SCRIPT_DIR}/hooks/bbs-hook.sh}"
else
  echo "Config file not found at ${CONFIG_FILE}"
  HOOK_CMD="${SCRIPT_DIR}/hooks/bbs-hook.sh"
fi

# Remove hooks from settings.json
if [[ -f "$SETTINGS_FILE" ]]; then
  echo "Removing hooks from ${SETTINGS_FILE}..."

  SETTINGS=$(cat "$SETTINGS_FILE")
  SETTINGS=$(echo "$SETTINGS" | jq --arg path "$HOOK_CMD" '
    .hooks |= (
      if . then
        with_entries(
          .value |= map(
            .hooks |= map(select(.command != $path))
            | select(.hooks | length > 0)
          )
          | select(.value | length > 0)
        )
      else .
      end
    )
    | if .hooks == {} or .hooks == null then del(.hooks) else . end
  ')

  echo "$SETTINGS" | jq '.' > "$SETTINGS_FILE"
  echo "Hooks removed from settings."
else
  echo "No settings file found at ${SETTINGS_FILE}, skipping."
fi

echo ""

# Send farewell message if we have connection details
if [[ -n "${BBS_BASE_URL:-}" && -n "${BBS_SCREEN_ID:-}" && -n "${BBS_API_KEY:-}" ]]; then
  source "${SCRIPT_DIR}/lib/send.sh"

  FAREWELL=$(jq -n '[
    {"type":"markdown","value":"# BBS Hooks Uninstalled","panel_color":"transparent","panel_shadow":"none"},
    {"type":"markdown","value":"Hooks have been removed. Reinstall anytime with `./install.sh`."},
    {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"}}
  ]')

  bbs_send "$FAREWELL" "vertical" >/dev/null 2>&1 || true
  echo "Farewell message sent to screen."
fi

# Prompt to delete config
echo ""
read -rp "Delete config file at ${CONFIG_FILE}? [y/N] " delete_config
if [[ "$delete_config" =~ ^[Yy]$ ]]; then
  rm -f "$CONFIG_FILE"
  rmdir "${HOME}/.config/bbs-claude-hooks" 2>/dev/null || true
  echo "Config deleted."
else
  echo "Config kept at ${CONFIG_FILE}"
fi

echo ""
echo "=== Uninstall complete! ==="
