#!/usr/bin/env bash
set -euo pipefail

# Resolve project root from script location
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Load config - exit silently if not configured
CONFIG_FILE="${HOME}/.config/bbs-claude-hooks/config"
if [[ ! -f "$CONFIG_FILE" ]]; then
  exit 0
fi
source "$CONFIG_FILE"

# Source helpers
source "${SCRIPT_DIR}/lib/send.sh"
source "${SCRIPT_DIR}/lib/state.sh"
source "${SCRIPT_DIR}/lib/pool.sh"

# Read all of stdin (Claude Code sends hook data as JSON on stdin)
INPUT=$(cat)

# Extract common fields
EVENT=$(echo "$INPUT" | jq -r '.hook_event_name // empty')
SESSION_ID=$(echo "$INPUT" | jq -r '.session_id // empty')
CWD=$(echo "$INPUT" | jq -r '.cwd // empty')
PROJECT_NAME=$(basename "${CWD:-unknown}")
TIMESTAMP=$(date '+%H:%M:%S')

# ── Session-aware send wrapper ───────────────────────────────────────

# Routes content to the correct destination based on BBS_SESSION_MODE.
# Pages mode: sends to a page named by session ID.
# Pool mode: sends to the claimed screen's default page.
hud_send() {
  local content="$1"
  local layout="${2:-vertical}"

  case "${BBS_SESSION_MODE:-pages}" in
    pages)
      bbs_send_page "$SESSION_ID" "$content" "$layout"
      ;;
    pool)
      bbs_send "$content" "$layout"
      ;;
  esac
}

# ── Render functions ─────────────────────────────────────────────────

render_working() {
  local error_style="${1:-}"  # "error" for failure styling on panel 2

  # Prompt display (truncated ~200 chars)
  local prompt_display="${STATE_PROMPT}"
  if [[ ${#prompt_display} -gt 200 ]]; then
    prompt_display="${prompt_display:0:197}..."
  fi

  # No tool yet — prompt-focused layout
  if [[ -z "$STATE_LAST_TOOL" ]]; then
    local layout='{"columns":"1fr 2fr","rows":"1fr 1fr 1fr"}'

    local content
    content=$(jq -n \
      --arg project "$STATE_PROJECT" \
      --arg prompt "${prompt_display}" \
      --arg session_start "${STATE_SESSION_START:-}" \
      '[
        {"type":"markdown","value":("## " + $project + "\n\nWorking...")},
        {"type":"text","value":$prompt,"grid_column":"2","grid_row":"1 / -1","wrap":true,"panel_color":"#1a1a2e"},
        {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"}},
        (if $session_start != "" then
          {"type":"widget","widget_type":"countup","widget_config":{"start":$session_start,"label":"Session","label_position":"above","show_days":false}}
        else
          {"type":"markdown","value":"","panel_color":"transparent","panel_shadow":"none"}
        end)
      ]')

    hud_send "$content" "$layout"
    return
  fi

  # Tool active — split right: tool info top, prompt bottom
  local tool_text
  if [[ -n "$STATE_LAST_TOOL_DETAIL" ]]; then
    tool_text="**${STATE_LAST_TOOL}:** ${STATE_LAST_TOOL_DETAIL}"
  else
    tool_text="**${STATE_LAST_TOOL}**"
  fi

  local tool_panel_color=""
  if [[ "$error_style" == "error" ]]; then
    tool_panel_color="#c62828"
  fi

  local layout='{"columns":"1fr 2fr","rows":"1fr 1fr 1fr"}'

  local content
  content=$(jq -n \
    --arg project "$STATE_PROJECT" \
    --arg tool "$tool_text" \
    --arg tool_panel_color "$tool_panel_color" \
    --arg prompt "${prompt_display}" \
    --arg session_start "${STATE_SESSION_START:-}" \
    '[
      {"type":"markdown","value":("## " + $project + "\n\nWorking...")},
      (if $tool_panel_color != "" then
        {"type":"markdown","value":$tool,"grid_column":"2","grid_row":"1","panel_color":$tool_panel_color,"font_color":"#ffffff"}
      else
        {"type":"markdown","value":$tool,"grid_column":"2","grid_row":"1"}
      end),
      {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"}},
      (if $session_start != "" then
        {"type":"widget","widget_type":"countup","widget_config":{"start":$session_start,"label":"Session","label_position":"above","show_days":false}}
      else
        {"type":"markdown","value":"","panel_color":"transparent","panel_shadow":"none"}
      end),
      {"type":"text","value":$prompt,"grid_column":"2","grid_row":"2 / -1","wrap":true,"panel_color":"#1a1a2e"}
    ]')

  hud_send "$content" "$layout"
}

render_idle() {
  local layout='{"columns":"1fr 2fr","rows":"1fr 1fr"}'

  local content
  content=$(jq -n \
    --arg project "${STATE_PROJECT:-unknown}" \
    --arg session_start "${STATE_SESSION_START:-}" \
    '[
      {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"}},
      (if $session_start != "" then
        {"type":"widget","widget_type":"countup","widget_config":{"start":$session_start,"label":"Session","label_position":"above","show_days":false}}
      else
        {"type":"markdown","value":"Waiting for prompt...","panel_color":"#263238","font_color":"#90a4ae"}
      end),
      {"type":"markdown","value":("## " + $project + "\n\nReady"),"grid_column":"2","grid_row":"1 / -1"}
    ]')

  hud_send "$content" "$layout"
}

render_permission() {
  local message="$1"
  local layout='{"columns":"1fr 2fr","rows":"1fr 1fr 1fr"}'

  local content
  content=$(jq -n \
    --arg project "${STATE_PROJECT:-unknown}" \
    --arg message "$message" \
    --arg session_start "${STATE_SESSION_START:-}" \
    '[
      {"type":"markdown","value":("## " + $project + "\n\nWorking...")},
      {"type":"markdown","value":"# Action Required","grid_column":"2","grid_row":"1","font_color":"#e65100"},
      {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"}},
      (if $session_start != "" then
        {"type":"widget","widget_type":"countup","widget_config":{"start":$session_start,"label":"Session","label_position":"above","show_days":false}}
      else
        {"type":"markdown","value":"","panel_color":"transparent","panel_shadow":"none"}
      end),
      {"type":"markdown","value":$message,"grid_column":"2","grid_row":"2 / -1","panel_color":"#e65100","font_color":"#ffffff"}
    ]')

  hud_send "$content" "$layout"
}

render_no_session() {
  local project="${STATE_PROJECT:-}"
  local layout='{"columns":"1fr 2fr","rows":"1fr 1fr"}'

  local content
  if [[ -n "$project" ]]; then
    content=$(jq -n \
      --arg project "$project" \
      '[
        {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"}},
        {"type":"markdown","value":("Last project: **" + $project + "**"),"font_color":"#78909c"},
        {"type":"text","value":"No Active Claude Code Session","grid_column":"2","grid_row":"1 / -1","font_color":"#78909c","wrap":true}
      ]')
  else
    content=$(jq -n \
      '[
        {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"},"grid_row":"1 / -1"},
        {"type":"text","value":"No Active Claude Code Session","grid_column":"2","grid_row":"1 / -1","font_color":"#78909c","wrap":true}
      ]')
  fi

  hud_send "$content" "$layout"
}

render_notification() {
  local title="$1"
  local message="$2"
  local layout='{"columns":"1fr 2fr","rows":"1fr 1fr 1fr"}'

  local content
  content=$(jq -n \
    --arg project "${STATE_PROJECT:-unknown}" \
    --arg title "$title" \
    --arg message "$message" \
    --arg session_start "${STATE_SESSION_START:-}" \
    '[
      {"type":"markdown","value":("## " + $project + "\n\nWorking...")},
      {"type":"markdown","value":("# " + $title),"grid_column":"2","grid_row":"1","font_color":"#b8860b"},
      {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"}},
      (if $session_start != "" then
        {"type":"widget","widget_type":"countup","widget_config":{"start":$session_start,"label":"Session","label_position":"above","show_days":false}}
      else
        {"type":"markdown","value":"","panel_color":"transparent","panel_shadow":"none"}
      end),
      {"type":"text","value":$message,"grid_column":"2","grid_row":"2 / -1","panel_color":"#b8860b","font_color":"#ffffff","wrap":true}
    ]')

  hud_send "$content" "$layout"
}

# ── Default page summary (pages mode) ────────────────────────────────

# Refreshes the default page with a summary of all active sessions.
# Called on SessionStart and SessionEnd in pages mode.
update_default_page() {
  local session_count
  session_count=$(state_count_sessions)

  local sessions_json
  sessions_json=$(state_summarize_sessions)

  # Build a markdown list of active sessions
  local session_lines
  session_lines=$(echo "$sessions_json" | jq -r '
    if length == 0 then "No active sessions"
    else .[] | "- **" + .project + "** — " + .status
    end
  ')

  local content
  content=$(jq -n \
    --arg count "$session_count" \
    --arg sessions "$session_lines" \
    '[
      {"type":"markdown","value":("# Claude Code HUD\n\n**Active Sessions:** " + $count)},
      {"type":"markdown","value":$sessions,"panel_color":"#1a1a2e"},
      {"type":"widget","widget_type":"clock","widget_config":{"style":"digital","format":"12h","timezone":"local"}}
    ]')

  bbs_send "$content" "vertical"
}

# ── Session credential loading ───────────────────────────────────────

# After state_read, if pool mode and session has a claimed screen,
# override BBS_SCREEN_ID/BBS_API_KEY so send.sh targets that screen.
load_pool_credentials() {
  if [[ "${BBS_SESSION_MODE:-pages}" == "pool" ]]; then
    if [[ -n "$STATE_ASSIGNED_SCREEN_ID" && -n "$STATE_ASSIGNED_API_KEY" ]]; then
      BBS_SCREEN_ID="$STATE_ASSIGNED_SCREEN_ID"
      BBS_API_KEY="$STATE_ASSIGNED_API_KEY"
    fi
  fi
}

# ── State machine ────────────────────────────────────────────────────

state_read "$SESSION_ID"
load_pool_credentials

# Pool mode early exit: if no screen was claimed and this isn't SessionStart, bail
if [[ "${BBS_SESSION_MODE:-pages}" == "pool" && "$EVENT" != "SessionStart" ]]; then
  if [[ -z "$STATE_ASSIGNED_SCREEN_ID" ]]; then
    exit 0
  fi
fi

case "$EVENT" in
  SessionStart)
    STATE_SESSION_ID="$SESSION_ID"
    STATE_PROJECT="$PROJECT_NAME"
    STATE_CWD="$CWD"
    STATE_PROMPT=""
    STATE_PROMPT_TIME=""
    STATE_SESSION_START=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    STATE_STATUS="idle"
    STATE_LAST_TOOL=""
    STATE_LAST_TOOL_DETAIL=""
    STATE_LAST_EVENT_TIME="$TIMESTAMP"

    case "${BBS_SESSION_MODE:-pages}" in
      pages)
        # Clean up stale pages from resumed sessions (same cwd, old session ID)
        state_cleanup_stale "$SESSION_ID" "$CWD"
        state_write "$SESSION_ID"
        render_idle
        # Refresh the default page summary and manage rotation
        update_default_page
        # Enable rotation when there's at least 1 session (default + session = 2 pages)
        if [[ $(state_count_sessions) -ge 1 ]]; then
          bbs_update_screen '{"rotation_enabled":true,"rotation_interval":10,"transition":"fade"}'
        fi
        ;;
      pool)
        if pool_claim_screen "$SESSION_ID"; then
          BBS_SCREEN_ID="$STATE_ASSIGNED_SCREEN_ID"
          BBS_API_KEY="$STATE_ASSIGNED_API_KEY"
          state_write "$SESSION_ID"
          render_idle
        else
          # Pool exhausted — exit silently, no display for this session
          exit 0
        fi
        ;;
    esac
    ;;

  UserPromptSubmit)
    PROMPT_TEXT=$(echo "$INPUT" | jq -r '.prompt // ""' | head -c 200)
    STATE_SESSION_ID="$SESSION_ID"
    STATE_PROJECT="$PROJECT_NAME"
    STATE_CWD="$CWD"
    STATE_PROMPT="$PROMPT_TEXT"
    STATE_PROMPT_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    STATE_STATUS="working"
    STATE_LAST_TOOL=""
    STATE_LAST_TOOL_DETAIL=""
    STATE_LAST_EVENT_TIME="$TIMESTAMP"
    state_write "$SESSION_ID"
    render_working
    ;;

  PostToolUse)
    TOOL=$(echo "$INPUT" | jq -r '.tool_name // "unknown"')
    case "$TOOL" in
      Bash)
        TOOL_DETAIL=$(echo "$INPUT" | jq -r '.tool_input.command // ""' | head -c 80)
        ;;
      Write|Edit)
        TOOL_DETAIL=$(echo "$INPUT" | jq -r '.tool_input.file_path // ""')
        ;;
      Grep|Glob)
        TOOL_DETAIL=$(echo "$INPUT" | jq -r '.tool_input.pattern // ""')
        ;;
      Read)
        TOOL_DETAIL=$(echo "$INPUT" | jq -r '.tool_input.file_path // ""')
        ;;
      *)
        TOOL_DETAIL=""
        ;;
    esac
    STATE_PROJECT="$PROJECT_NAME"
    STATE_CWD="$CWD"
    STATE_STATUS="working"
    STATE_LAST_TOOL="$TOOL"
    STATE_LAST_TOOL_DETAIL="$TOOL_DETAIL"
    STATE_LAST_EVENT_TIME="$TIMESTAMP"
    state_write "$SESSION_ID"
    render_working
    ;;

  PostToolUseFailure)
    TOOL=$(echo "$INPUT" | jq -r '.tool_name // "unknown"')
    ERROR_MSG=$(echo "$INPUT" | jq -r '.error // "Unknown error"' | head -c 200)
    STATE_PROJECT="$PROJECT_NAME"
    STATE_CWD="$CWD"
    STATE_STATUS="working"
    STATE_LAST_TOOL="$TOOL"
    STATE_LAST_TOOL_DETAIL="$ERROR_MSG"
    STATE_LAST_EVENT_TIME="$TIMESTAMP"
    state_write "$SESSION_ID"
    render_working "error"
    ;;

  SubagentStart)
    # Skip if Stop already fired (subagent events can arrive after Stop)
    [[ "$STATE_STATUS" == "idle" ]] && exit 0
    AGENT_TYPE=$(echo "$INPUT" | jq -r '.agent_type // "unknown"')
    STATE_PROJECT="$PROJECT_NAME"
    STATE_CWD="$CWD"
    STATE_STATUS="working"
    STATE_LAST_TOOL="Subagent: ${AGENT_TYPE}"
    STATE_LAST_TOOL_DETAIL=""
    STATE_LAST_EVENT_TIME="$TIMESTAMP"
    state_write "$SESSION_ID"
    render_working
    ;;

  SubagentStop)
    # Skip if Stop already fired (subagent events can arrive after Stop)
    [[ "$STATE_STATUS" == "idle" ]] && exit 0
    AGENT_TYPE=$(echo "$INPUT" | jq -r '.agent_type // "unknown"')
    STATE_PROJECT="$PROJECT_NAME"
    STATE_CWD="$CWD"
    STATE_STATUS="working"
    STATE_LAST_TOOL="Subagent done: ${AGENT_TYPE}"
    STATE_LAST_TOOL_DETAIL=""
    STATE_LAST_EVENT_TIME="$TIMESTAMP"
    state_write "$SESSION_ID"
    render_working
    ;;

  Notification)
    TITLE=$(echo "$INPUT" | jq -r '.title // "Notification"')
    MESSAGE=$(echo "$INPUT" | jq -r '.message // ""')
    NOTIF_TYPE=$(echo "$INPUT" | jq -r '.notification_type // ""')
    STATE_LAST_EVENT_TIME="$TIMESTAMP"
    state_write "$SESSION_ID"

    if [[ "$NOTIF_TYPE" == "permission_prompt" ]]; then
      render_permission "$MESSAGE"
    else
      render_notification "$TITLE" "$MESSAGE"
    fi
    ;;

  Stop)
    STATE_PROJECT="$PROJECT_NAME"
    STATE_CWD="$CWD"
    STATE_STATUS="idle"
    STATE_LAST_TOOL=""
    STATE_LAST_TOOL_DETAIL=""
    STATE_LAST_EVENT_TIME="$TIMESTAMP"
    state_write "$SESSION_ID"
    render_idle
    ;;

  TaskCompleted)
    TASK_SUBJECT=$(echo "$INPUT" | jq -r '.task_subject // "Task"')
    TASK_DESC=$(echo "$INPUT" | jq -r '.task_description // ""' | head -c 100)
    STATE_PROJECT="$PROJECT_NAME"
    STATE_CWD="$CWD"
    STATE_STATUS="working"
    STATE_LAST_TOOL="Task done"
    STATE_LAST_TOOL_DETAIL="$TASK_SUBJECT"
    STATE_LAST_EVENT_TIME="$TIMESTAMP"
    state_write "$SESSION_ID"
    render_working
    ;;

  SessionEnd)
    # Capture project before clearing
    local_project="$PROJECT_NAME"
    STATE_PROJECT="$local_project"
    state_clear "$SESSION_ID"

    if [[ "${BBS_SESSION_MODE:-pages}" == "pages" ]]; then
      # Try to delete the page; fall back to showing "no session" if unsupported
      delete_code=$(bbs_delete_page "$SESSION_ID")
      if [[ "$delete_code" != "200" && "$delete_code" != "204" ]]; then
        render_no_session
      fi
      # Refresh the default page summary and manage rotation
      update_default_page
      # Disable rotation only when no sessions remain
      if [[ $(state_count_sessions) -eq 0 ]]; then
        bbs_update_screen '{"rotation_enabled":false}'
      fi
    else
      render_no_session
    fi
    ;;

  *)
    # Unknown event - ignore silently
    exit 0
    ;;
esac
