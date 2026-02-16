#!/usr/bin/env bash
# State management for BBS Claude Hooks HUD
# Per-session state files: ~/.config/bbs-claude-hooks/sessions/${SESSION_ID}.json

SESSIONS_DIR="${HOME}/.config/bbs-claude-hooks/sessions"

# Read state from disk into STATE_* variables. Sets defaults if file missing.
# Usage: state_read "$SESSION_ID"
state_read() {
  local sid="$1"
  local state_file="${SESSIONS_DIR}/${sid}.json"

  if [[ -f "$state_file" ]]; then
    STATE_SESSION_ID=$(jq -r '.session_id // ""' "$state_file")
    STATE_PROJECT=$(jq -r '.project // ""' "$state_file")
    STATE_CWD=$(jq -r '.cwd // ""' "$state_file")
    STATE_PROMPT=$(jq -r '.prompt // ""' "$state_file")
    STATE_PROMPT_TIME=$(jq -r '.prompt_time // ""' "$state_file")
    STATE_SESSION_START=$(jq -r '.session_start // ""' "$state_file")
    STATE_STATUS=$(jq -r '.status // "idle"' "$state_file")
    STATE_LAST_TOOL=$(jq -r '.last_tool // ""' "$state_file")
    STATE_LAST_TOOL_DETAIL=$(jq -r '.last_tool_detail // ""' "$state_file")
    STATE_LAST_EVENT_TIME=$(jq -r '.last_event_time // ""' "$state_file")
    STATE_ASSIGNED_SCREEN_ID=$(jq -r '.assigned_screen_id // ""' "$state_file")
    STATE_ASSIGNED_API_KEY=$(jq -r '.assigned_api_key // ""' "$state_file")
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
    STATE_ASSIGNED_SCREEN_ID=""
    STATE_ASSIGNED_API_KEY=""
  fi
}

# Write current STATE_* variables to JSON state file.
# Uses atomic write (temp file + mv) to prevent race conditions.
# Usage: state_write "$SESSION_ID"
state_write() {
  local sid="$1"
  local state_file="${SESSIONS_DIR}/${sid}.json"

  mkdir -p "$SESSIONS_DIR"
  local tmp="${state_file}.$$"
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
    --arg assigned_screen_id "${STATE_ASSIGNED_SCREEN_ID:-}" \
    --arg assigned_api_key "${STATE_ASSIGNED_API_KEY:-}" \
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
      last_event_time: $last_event_time,
      assigned_screen_id: $assigned_screen_id,
      assigned_api_key: $assigned_api_key
    }' > "$tmp" && mv "$tmp" "$state_file"
}

# Remove session state file.
# Usage: state_clear "$SESSION_ID"
state_clear() {
  local sid="$1"
  rm -f "${SESSIONS_DIR}/${sid}.json"
}

# Clean up stale sessions that share the same cwd as a new session.
# This handles resumed sessions where SessionEnd never fires for the old ID.
# Deletes their BBS pages (pages mode) and state files.
# Usage: state_cleanup_stale "$NEW_SESSION_ID" "$CWD"
state_cleanup_stale() {
  local new_sid="$1"
  local new_cwd="$2"

  if [[ ! -d "$SESSIONS_DIR" ]]; then
    return
  fi
  for f in "${SESSIONS_DIR}"/*.json; do
    [[ -f "$f" ]] || continue
    local old_sid old_cwd
    old_sid=$(jq -r '.session_id // empty' "$f" 2>/dev/null)
    old_cwd=$(jq -r '.cwd // empty' "$f" 2>/dev/null)

    # Skip the current session
    [[ "$old_sid" == "$new_sid" ]] && continue

    # If same cwd, this is likely a stale resumed session
    if [[ "$old_cwd" == "$new_cwd" ]]; then
      # Delete the BBS page (pages mode)
      bbs_delete_page "$old_sid" 2>/dev/null || true
      # Remove the state file
      rm -f "$f"
    fi
  done
}

# List assigned_screen_id values from all active session files.
# Outputs one screen ID per line.
state_list_active() {
  if [[ ! -d "$SESSIONS_DIR" ]]; then
    return
  fi
  for f in "${SESSIONS_DIR}"/*.json; do
    [[ -f "$f" ]] || continue
    jq -r '.assigned_screen_id // empty' "$f" 2>/dev/null
  done
}

# Count active session files.
state_count_sessions() {
  local count=0
  if [[ -d "$SESSIONS_DIR" ]]; then
    for f in "${SESSIONS_DIR}"/*.json; do
      [[ -f "$f" ]] && ((count++))
    done
  fi
  echo "$count"
}

# Output a JSON array summarizing all active sessions.
# Each element: {"project": "...", "status": "...", "session_start": "..."}
state_summarize_sessions() {
  local result="[]"
  if [[ ! -d "$SESSIONS_DIR" ]]; then
    echo "$result"
    return
  fi
  for f in "${SESSIONS_DIR}"/*.json; do
    [[ -f "$f" ]] || continue
    local entry
    entry=$(jq '{project: .project, status: .status, session_start: .session_start}' "$f" 2>/dev/null) || continue
    result=$(echo "$result" | jq --argjson e "$entry" '. + [$e]')
  done
  echo "$result"
}
