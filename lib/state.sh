#!/usr/bin/env bash
# State management for BBS Claude Hooks HUD
# Persists state to ~/.config/bbs-claude-hooks/state.json

STATE_FILE="${HOME}/.config/bbs-claude-hooks/state.json"

# Read state from disk into STATE_* variables. Sets defaults if file missing.
state_read() {
  if [[ -f "$STATE_FILE" ]]; then
    STATE_SESSION_ID=$(jq -r '.session_id // ""' "$STATE_FILE")
    STATE_PROJECT=$(jq -r '.project // ""' "$STATE_FILE")
    STATE_CWD=$(jq -r '.cwd // ""' "$STATE_FILE")
    STATE_PROMPT=$(jq -r '.prompt // ""' "$STATE_FILE")
    STATE_PROMPT_TIME=$(jq -r '.prompt_time // ""' "$STATE_FILE")
    STATE_SESSION_START=$(jq -r '.session_start // ""' "$STATE_FILE")
    STATE_STATUS=$(jq -r '.status // "idle"' "$STATE_FILE")
    STATE_LAST_TOOL=$(jq -r '.last_tool // ""' "$STATE_FILE")
    STATE_LAST_TOOL_DETAIL=$(jq -r '.last_tool_detail // ""' "$STATE_FILE")
    STATE_LAST_EVENT_TIME=$(jq -r '.last_event_time // ""' "$STATE_FILE")
  else
    STATE_SESSION_ID=""
    STATE_PROJECT=""
    STATE_CWD=""
    STATE_PROMPT=""
    STATE_PROMPT_TIME=""
    STATE_SESSION_START=""
    STATE_STATUS="idle"
    STATE_LAST_TOOL=""
    STATE_LAST_TOOL_DETAIL=""
    STATE_LAST_EVENT_TIME=""
  fi
}

# Write current STATE_* variables to JSON state file.
# Uses atomic write (temp file + mv) to prevent race conditions
# when multiple async hooks fire simultaneously.
state_write() {
  mkdir -p "$(dirname "$STATE_FILE")"
  local tmp="${STATE_FILE}.$$"
  jq -n \
    --arg session_id "$STATE_SESSION_ID" \
    --arg project "$STATE_PROJECT" \
    --arg cwd "$STATE_CWD" \
    --arg prompt "$STATE_PROMPT" \
    --arg prompt_time "${STATE_PROMPT_TIME:-}" \
    --arg session_start "${STATE_SESSION_START:-}" \
    --arg status "$STATE_STATUS" \
    --arg last_tool "$STATE_LAST_TOOL" \
    --arg last_tool_detail "$STATE_LAST_TOOL_DETAIL" \
    --arg last_event_time "$STATE_LAST_EVENT_TIME" \
    '{
      session_id: $session_id,
      project: $project,
      cwd: $cwd,
      prompt: $prompt,
      prompt_time: $prompt_time,
      session_start: $session_start,
      status: $status,
      last_tool: $last_tool,
      last_tool_detail: $last_tool_detail,
      last_event_time: $last_event_time
    }' > "$tmp" && mv "$tmp" "$STATE_FILE"
}

# Remove state file.
state_clear() {
  rm -f "$STATE_FILE"
}
