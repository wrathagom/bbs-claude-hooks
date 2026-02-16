#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK_SCRIPT="${SCRIPT_DIR}/hooks/bbs-hook.sh"
CONFIG_DIR="${HOME}/.config/bbs-claude-hooks"
CONFIG_FILE="${CONFIG_DIR}/config"
SESSIONS_DIR="${CONFIG_DIR}/sessions"
SETTINGS_FILE="${HOME}/.claude/settings.json"

echo "=== BBS Claude Hooks Installer ==="
echo ""

# Check dependencies
for cmd in curl jq; do
  if ! command -v "$cmd" &>/dev/null; then
    echo "Error: '$cmd' is required but not installed."
    exit 1
  fi
done

# Check for existing config
RECONFIGURE=true
if [[ -f "$CONFIG_FILE" ]]; then
  source "$CONFIG_FILE"
  if [[ "${BBS_SESSION_MODE:-pages}" == "pool" ]]; then
    echo "Existing configuration found (pool mode, ${BBS_POOL_COUNT:-0} screens)"
  else
    echo "Existing configuration found (pages mode):"
    echo "  Screen: ${BBS_BASE_URL}/screen/${BBS_SCREEN_ID}"
  fi
  echo ""
  read -rp "Keep existing connection settings? [Y/n]: " keep_config
  if [[ "$keep_config" != "n" && "$keep_config" != "N" ]]; then
    RECONFIGURE=false
    echo ""
    echo "Keeping existing connection settings."
    echo ""
    source "${SCRIPT_DIR}/lib/send.sh"
  fi
fi

if $RECONFIGURE; then
  # Mode selection
  echo "Select session mode:"
  echo "  1) Pages — All sessions share one screen (each gets a rotating page)"
  echo "  2) Pool  — Each session claims its own screen from a pre-configured pool"
  echo ""
  read -rp "Mode [1]: " mode_choice
  case "${mode_choice:-1}" in
    2|pool)
      BBS_SESSION_MODE="pool"
      ;;
    *)
      BBS_SESSION_MODE="pages"
      ;;
  esac
  echo ""
  echo "Mode: ${BBS_SESSION_MODE}"
  echo ""

  source "${SCRIPT_DIR}/lib/send.sh"

  if [[ "$BBS_SESSION_MODE" == "pages" ]]; then
    # ── Pages mode: single screen ──────────────────────────────────
    echo "Paste your BBS screen URL (e.g. https://bbs.example.com/screen/abc123):"
    read -r SCREEN_URL

    if [[ "$SCREEN_URL" =~ ^(https?://[^/]+)/screen/([a-zA-Z0-9_-]+)/?$ ]]; then
      BBS_BASE_URL="${BASH_REMATCH[1]}"
      BBS_SCREEN_ID="${BASH_REMATCH[2]}"
    else
      echo "Error: Could not parse URL. Expected format: https://host/screen/SCREEN_ID"
      exit 1
    fi

    echo ""
    echo "  Base URL:   ${BBS_BASE_URL}"
    echo "  Screen ID:  ${BBS_SCREEN_ID}"
    echo ""

    echo "Enter your BBS API key (sk_xxx):"
    read -r BBS_API_KEY

    if [[ -z "$BBS_API_KEY" ]]; then
      echo "Error: API key cannot be empty."
      exit 1
    fi

    echo ""
    echo "Testing connection..."

    TEST_CONTENT='[{"type":"text","value":"Testing connection..."}]'
    HTTP_CODE=$(bbs_send "$TEST_CONTENT" "vertical")

    if [[ "$HTTP_CODE" != "200" ]]; then
      echo "Error: Connection test failed (HTTP ${HTTP_CODE})."
      echo "Please check your URL and API key."
      exit 1
    fi

    echo "Connection successful!"
    echo ""

  else
    # ── Pool mode: multiple screens ────────────────────────────────
    echo "Enter your BBS base URL (e.g. https://bbs.example.com):"
    read -r BBS_BASE_URL

    # Strip trailing slash
    BBS_BASE_URL="${BBS_BASE_URL%/}"

    if [[ -z "$BBS_BASE_URL" ]]; then
      echo "Error: Base URL cannot be empty."
      exit 1
    fi

    echo ""
    echo "How many screens in the pool?"
    read -r BBS_POOL_COUNT

    if ! [[ "$BBS_POOL_COUNT" =~ ^[0-9]+$ ]] || [[ "$BBS_POOL_COUNT" -lt 1 ]]; then
      echo "Error: Pool count must be a positive number."
      exit 1
    fi

    echo ""

    for ((i=1; i<=BBS_POOL_COUNT; i++)); do
      echo "--- Screen ${i} of ${BBS_POOL_COUNT} ---"

      echo "Paste screen URL (e.g. ${BBS_BASE_URL}/screen/abc123):"
      read -r POOL_URL

      if [[ "$POOL_URL" =~ ^(https?://[^/]+)/screen/([a-zA-Z0-9_-]+)/?$ ]]; then
        declare "BBS_POOL_${i}_SCREEN_ID=${BASH_REMATCH[2]}"
      else
        echo "Error: Could not parse URL. Expected format: https://host/screen/SCREEN_ID"
        exit 1
      fi

      echo "Enter API key for this screen (sk_xxx):"
      read -r POOL_KEY

      if [[ -z "$POOL_KEY" ]]; then
        echo "Error: API key cannot be empty."
        exit 1
      fi

      declare "BBS_POOL_${i}_API_KEY=${POOL_KEY}"

      # Test this screen
      echo "Testing screen ${i}..."
      local_screen_var="BBS_POOL_${i}_SCREEN_ID"
      BBS_SCREEN_ID="${!local_screen_var}"
      BBS_API_KEY="$POOL_KEY"

      TEST_CONTENT='[{"type":"text","value":"Testing pool screen..."}]'
      HTTP_CODE=$(bbs_send "$TEST_CONTENT" "vertical")

      if [[ "$HTTP_CODE" != "200" ]]; then
        echo "Error: Connection test failed for screen ${i} (HTTP ${HTTP_CODE})."
        echo "Please check the URL and API key."
        exit 1
      fi

      echo "Screen ${i} OK!"
      echo ""
    done

    # Clear the temp BBS_SCREEN_ID/BBS_API_KEY used for testing
    BBS_SCREEN_ID=""
    BBS_API_KEY=""
  fi
fi

# Event selection — start from saved config if available, otherwise defaults
declare -A EVENTS
EVENTS[SessionStart]=on
EVENTS[Notification]=on
EVENTS[Stop]=on
EVENTS[PostToolUse]=off
EVENTS[UserPromptSubmit]=on
EVENTS[PostToolUseFailure]=on
EVENTS[SubagentStart]=off
EVENTS[SubagentStop]=off
EVENTS[TaskCompleted]=off
EVENTS[SessionEnd]=on

EVENT_LIST=(SessionStart Notification Stop PostToolUse UserPromptSubmit PostToolUseFailure SubagentStart SubagentStop TaskCompleted SessionEnd)

# Override defaults with saved selections if config exists
if [[ -n "${BBS_EVENTS:-}" ]]; then
  # Turn everything off first, then enable saved ones
  for evt in "${EVENT_LIST[@]}"; do EVENTS[$evt]=off; done
  IFS=',' read -ra SAVED_EVENTS <<< "$BBS_EVENTS"
  for evt in "${SAVED_EVENTS[@]}"; do
    if [[ -n "${EVENTS[$evt]+x}" ]]; then
      EVENTS[$evt]=on
    fi
  done
fi

echo "Select events to display (enter number to toggle, 'done' to continue):"
while true; do
  echo ""
  i=1
  for evt in "${EVENT_LIST[@]}"; do
    if [[ "${EVENTS[$evt]}" == "on" ]]; then
      echo "  ${i}) [x] ${evt}"
    else
      echo "  ${i}) [ ] ${evt}"
    fi
    ((i++))
  done
  echo ""
  read -rp "Toggle (1-10), '*' to toggle all, or 'done': " choice

  case "$choice" in
    1|2|3|4|5|6|7|8|9|10)
      evt="${EVENT_LIST[$((choice-1))]}"
      if [[ "${EVENTS[$evt]}" == "on" ]]; then
        EVENTS[$evt]=off
      else
        EVENTS[$evt]=on
      fi
      ;;
    \*)
      # Toggle all: if any are on, turn all off; otherwise turn all on
      ANY_ON=false
      for evt in "${EVENT_LIST[@]}"; do
        if [[ "${EVENTS[$evt]}" == "on" ]]; then
          ANY_ON=true
          break
        fi
      done
      if $ANY_ON; then
        for evt in "${EVENT_LIST[@]}"; do EVENTS[$evt]=off; done
      else
        for evt in "${EVENT_LIST[@]}"; do EVENTS[$evt]=on; done
      fi
      ;;
    done|d|"")
      break
      ;;
    *)
      echo "Invalid choice."
      ;;
  esac
done

# Build comma-separated event list
ENABLED_EVENTS=""
for evt in "${EVENT_LIST[@]}"; do
  if [[ "${EVENTS[$evt]}" == "on" ]]; then
    if [[ -n "$ENABLED_EVENTS" ]]; then
      ENABLED_EVENTS="${ENABLED_EVENTS},${evt}"
    else
      ENABLED_EVENTS="${evt}"
    fi
  fi
done

echo ""
echo "Enabled events: ${ENABLED_EVENTS}"
echo ""

# Save config
mkdir -p "$CONFIG_DIR"
mkdir -p "$SESSIONS_DIR"

# Clean up old single state.json if present (migration)
rm -f "${CONFIG_DIR}/state.json"

{
  echo "BBS_SESSION_MODE=${BBS_SESSION_MODE:-pages}"
  echo "BBS_BASE_URL=${BBS_BASE_URL}"

  if [[ "${BBS_SESSION_MODE:-pages}" == "pages" ]]; then
    echo "BBS_SCREEN_ID=${BBS_SCREEN_ID}"
    echo "BBS_API_KEY=${BBS_API_KEY}"
  else
    echo "BBS_POOL_COUNT=${BBS_POOL_COUNT}"
    for ((i=1; i<=BBS_POOL_COUNT; i++)); do
      local_sid="BBS_POOL_${i}_SCREEN_ID"
      local_key="BBS_POOL_${i}_API_KEY"
      echo "BBS_POOL_${i}_SCREEN_ID=${!local_sid}"
      echo "BBS_POOL_${i}_API_KEY=${!local_key}"
    done
  fi

  echo "BBS_EVENTS=${ENABLED_EVENTS}"
  echo "HOOK_SCRIPT_PATH=${HOOK_SCRIPT}"
} > "$CONFIG_FILE"

echo "Config saved to ${CONFIG_FILE}"

# Register hooks in settings.json
echo "Registering hooks in ${SETTINGS_FILE}..."

# Read existing settings or start fresh
SETTINGS=$(cat "$SETTINGS_FILE" 2>/dev/null || echo '{}')

# Build the hook entry JSON
HOOK_ENTRY=$(jq -n --arg cmd "$HOOK_SCRIPT" '{
  "matcher": "",
  "hooks": [{
    "type": "command",
    "command": $cmd,
    "async": true,
    "timeout": 30
  }]
}')

# For Stop event, no matcher field
HOOK_ENTRY_NO_MATCHER=$(jq -n --arg cmd "$HOOK_SCRIPT" '{
  "hooks": [{
    "type": "command",
    "command": $cmd,
    "async": true,
    "timeout": 30
  }]
}')

# Remove any existing BBS hook entries first (idempotent), then add new ones
for evt in "${EVENT_LIST[@]}"; do
  if [[ "${EVENTS[$evt]}" == "on" ]]; then
    # Only PostToolUse uses the matcher entry; all others have no matcher
    if [[ "$evt" == "PostToolUse" ]]; then
      ENTRY="$HOOK_ENTRY"
    else
      ENTRY="$HOOK_ENTRY_NO_MATCHER"
    fi

    # Remove existing BBS entries for this event, then add the new one
    SETTINGS=$(echo "$SETTINGS" | jq --arg evt "$evt" --arg cmd "$HOOK_SCRIPT" --argjson entry "$ENTRY" '
      .hooks[$evt] = (
        [(.hooks[$evt] // [])[] | select(.hooks | all(.command != $cmd))]
        + [$entry]
      )
    ')
  else
    # Remove BBS entries for disabled events
    SETTINGS=$(echo "$SETTINGS" | jq --arg evt "$evt" --arg cmd "$HOOK_SCRIPT" '
      if .hooks[$evt] then
        .hooks[$evt] = [.hooks[$evt][] | select(.hooks | all(.command != $cmd))]
        | if .hooks[$evt] | length == 0 then del(.hooks[$evt]) else . end
      else . end
    ')
  fi
done

# Clean up empty hooks object
SETTINGS=$(echo "$SETTINGS" | jq 'if .hooks == {} then del(.hooks) else . end')

# Write settings
mkdir -p "$(dirname "$SETTINGS_FILE")"
echo "$SETTINGS" | jq '.' > "$SETTINGS_FILE"

echo "Hooks registered!"
echo ""

# Send confirmation to screen(s)
CONFIRM_CONTENT=$(jq -n \
  --arg events "$ENABLED_EVENTS" \
  --arg mode "${BBS_SESSION_MODE:-pages}" \
  '[
    {"type":"markdown","value":"# BBS Hooks Installed!","panel_color":"transparent","panel_shadow":"none"},
    {"type":"markdown","value":"Claude Code activity will appear here.","panel_color":"#2e7d32","font_color":"#ffffff"},
    {"type":"markdown","value":("**Mode:** " + $mode + " | **Events:** " + $events),"panel_color":"transparent","panel_shadow":"none"},
    {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"}}
  ]')

if [[ "${BBS_SESSION_MODE:-pages}" == "pool" ]]; then
  # Send confirmation to each pool screen
  for ((i=1; i<=BBS_POOL_COUNT; i++)); do
    local_sid="BBS_POOL_${i}_SCREEN_ID"
    local_key="BBS_POOL_${i}_API_KEY"
    BBS_SCREEN_ID="${!local_sid}"
    BBS_API_KEY="${!local_key}"
    bbs_send "$CONFIRM_CONTENT" "vertical" >/dev/null
  done
else
  bbs_send "$CONFIRM_CONTENT" "vertical" >/dev/null
fi

echo "=== Installation complete! ==="
echo ""
if [[ "${BBS_SESSION_MODE:-pages}" == "pool" ]]; then
  echo "Pool mode: ${BBS_POOL_COUNT} screens configured"
  for ((i=1; i<=BBS_POOL_COUNT; i++)); do
    local_sid="BBS_POOL_${i}_SCREEN_ID"
    echo "  Screen ${i}: ${BBS_BASE_URL}/screen/${!local_sid}"
  done
else
  echo "Pages mode: ${BBS_BASE_URL}/screen/${BBS_SCREEN_ID}"
fi
echo "Config location:  ${CONFIG_FILE}"
echo ""
echo "To uninstall, run: ${SCRIPT_DIR}/uninstall.sh"
