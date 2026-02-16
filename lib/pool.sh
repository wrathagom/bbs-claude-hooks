#!/usr/bin/env bash
# Pool claiming logic for BBS Claude Hooks
# Atomically claims a screen from a pre-configured pool.
# Expects BBS_POOL_COUNT and BBS_POOL_{N}_SCREEN_ID / BBS_POOL_{N}_API_KEY
# in the environment (sourced from config).

# Claim an available screen from the pool for the given session.
# Sets STATE_ASSIGNED_SCREEN_ID and STATE_ASSIGNED_API_KEY on success.
# Returns 1 if all screens are already claimed (pool exhaustion).
# Usage: pool_claim_screen "$SESSION_ID"
pool_claim_screen() {
  local sid="$1"
  local lock_dir="${SESSIONS_DIR}/.locks"
  mkdir -p "$lock_dir"

  # Collect already-claimed screen IDs from active sessions
  local claimed
  claimed=$(state_list_active)

  local i=1
  while [[ $i -le ${BBS_POOL_COUNT:-0} ]]; do
    local var_screen="BBS_POOL_${i}_SCREEN_ID"
    local var_key="BBS_POOL_${i}_API_KEY"
    local pool_screen_id="${!var_screen:-}"
    local pool_api_key="${!var_key:-}"

    if [[ -z "$pool_screen_id" ]]; then
      ((i++))
      continue
    fi

    # Skip if already claimed by another session
    if echo "$claimed" | grep -qxF "$pool_screen_id"; then
      ((i++))
      continue
    fi

    # Atomic claim via mkdir (fails if another process gets there first)
    if mkdir "${lock_dir}/${pool_screen_id}.lock" 2>/dev/null; then
      STATE_ASSIGNED_SCREEN_ID="$pool_screen_id"
      STATE_ASSIGNED_API_KEY="$pool_api_key"
      # Clean up lock dir — the session file itself is the durable claim
      rmdir "${lock_dir}/${pool_screen_id}.lock" 2>/dev/null
      return 0
    fi

    ((i++))
  done

  # Pool exhausted
  return 1
}
