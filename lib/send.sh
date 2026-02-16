#!/usr/bin/env bash
# BBS API helper - curl wrapper for Big Beautiful Screens
# Expects BBS_BASE_URL, BBS_SCREEN_ID, BBS_API_KEY in environment

bbs_send() {
  local content="$1"
  local layout="${2:-vertical}"

  local body
  # Layout can be a string preset or a JSON object
  if echo "$layout" | jq -e 'type == "object"' &>/dev/null; then
    body=$(jq -n \
      --argjson content "$content" \
      --argjson layout "$layout" \
      '{content: $content, layout: $layout}')
  else
    body=$(jq -n \
      --argjson content "$content" \
      --arg layout "$layout" \
      '{content: $content, layout: $layout}')
  fi

  curl -s -X POST \
    "${BBS_BASE_URL}/api/v1/screens/${BBS_SCREEN_ID}/message" \
    -H "Content-Type: application/json" \
    -H "X-API-Key: ${BBS_API_KEY}" \
    -d "$body" \
    --max-time 10 \
    -o /dev/null \
    -w "%{http_code}" 2>/dev/null || true
}

bbs_send_page() {
  local page_name="$1"
  local content="$2"
  local layout="${3:-vertical}"

  local body
  if echo "$layout" | jq -e 'type == "object"' &>/dev/null; then
    body=$(jq -n \
      --argjson content "$content" \
      --argjson layout "$layout" \
      '{content: $content, layout: $layout}')
  else
    body=$(jq -n \
      --argjson content "$content" \
      --arg layout "$layout" \
      '{content: $content, layout: $layout}')
  fi

  curl -s -X POST \
    "${BBS_BASE_URL}/api/v1/screens/${BBS_SCREEN_ID}/pages/${page_name}" \
    -H "Content-Type: application/json" \
    -H "X-API-Key: ${BBS_API_KEY}" \
    -d "$body" \
    --max-time 10 \
    -o /dev/null \
    -w "%{http_code}" 2>/dev/null || true
}

# Update screen settings (e.g., enable rotation).
# Usage: bbs_update_screen '{"rotation_enabled":true,"rotation_interval":10}'
bbs_update_screen() {
  local settings="$1"

  # Merge api_key into the body — the BBS API requires it for authentication
  local body
  body=$(echo "$settings" | jq --arg api_key "$BBS_API_KEY" '. + {api_key: $api_key}')

  curl -s -X PATCH \
    "${BBS_BASE_URL}/api/v1/screens/${BBS_SCREEN_ID}" \
    -H "Content-Type: application/json" \
    -H "X-API-Key: ${BBS_API_KEY}" \
    -d "$body" \
    --max-time 10 \
    -o /dev/null \
    -w "%{http_code}" 2>/dev/null || true
}

# Delete a named page from a screen.
# Returns HTTP status code; 404/405 means the API doesn't support deletion.
# Usage: bbs_delete_page "page_name"
bbs_delete_page() {
  local page_name="$1"

  curl -s -X DELETE \
    "${BBS_BASE_URL}/api/v1/screens/${BBS_SCREEN_ID}/pages/${page_name}" \
    -H "X-API-Key: ${BBS_API_KEY}" \
    --max-time 10 \
    -o /dev/null \
    -w "%{http_code}" 2>/dev/null || true
}
