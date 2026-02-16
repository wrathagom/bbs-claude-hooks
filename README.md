# bbs-claude-hooks

A heads-up display for Claude Code on [Big Beautiful Screens](https://bigbeautifulscreens.com).

Shows a persistent, stateful HUD that always tells you: whether Claude is working, what it's working on, the current prompt, and how long it's been going. Special states for "no session", "idle", and "permission needed" are visually distinct.

## Prerequisites

- [Claude Code](https://docs.anthropic.com/en/docs/claude-code) installed and working
- A Big Beautiful Screens account with a screen created
- `curl` and `jq` installed

## Quick Start

```bash
git clone https://github.com/youruser/bbs-claude-hooks.git
cd bbs-claude-hooks
./install.sh
```

The installer will:
1. Ask for your BBS screen URL and API key
2. Test the connection
3. Let you choose which events to display
4. Register hooks in `~/.claude/settings.json`

## HUD States

| State | Triggered by | Display |
|-------|-------------|---------|
| **Working** | UserPromptSubmit, PostToolUse, PostToolUseFailure, SubagentStart/Stop, TaskCompleted | 3-column dashboard with project/elapsed time, current tool activity, clock, and prompt in footer |
| **Idle** | SessionStart, Stop | Dashboard with project name, "Waiting for prompt...", clock, and last prompt dimmed in footer |
| **Permission Needed** | Notification (permission_prompt) | Full-screen amber alert with "Action Required" heading and prompt context |
| **No Session** | SessionEnd | Muted "No Active Session" with clock |
| **Notification** | Notification (other types) | Notification title/message with prompt context |

## Events

| Event | Default | HUD Behavior |
|-------|---------|-------------|
| **SessionStart** | On | Initializes HUD state, shows idle dashboard with project name |
| **Notification** | On | Permission prompts show full-screen alert; others show notification with context |
| **Stop** | On | Transitions to idle dashboard, keeps last prompt visible (dimmed) |
| **PostToolUse** | Off | Updates tool activity panel (tool name + detail), shows elapsed time |
| **UserPromptSubmit** | On | Starts work timer, shows prompt in footer, transitions to working state |
| **PostToolUseFailure** | On | Updates tool panel with red error styling |
| **SubagentStart** | Off | Shows subagent type in tool activity panel |
| **SubagentStop** | Off | Shows subagent completion in tool activity panel |
| **TaskCompleted** | Off | Shows completed task name in tool activity panel |
| **SessionEnd** | On | Clears state, shows "No Active Session" screen |

Toggle events during installation, or re-run `./install.sh` to change them.

## Configuration

Config is stored at `~/.config/bbs-claude-hooks/config`:

```
BBS_BASE_URL=https://your-bbs-instance.com
BBS_SCREEN_ID=your_screen_id
BBS_API_KEY=sk_xxx
BBS_EVENTS=SessionStart,Notification,Stop
HOOK_SCRIPT_PATH=/path/to/hooks/bbs-hook.sh
```

HUD state is persisted at `~/.config/bbs-claude-hooks/state.json` so that each event builds on the previous one instead of replacing the screen.

Hooks are registered in `~/.claude/settings.json` with `async: true` so they never block Claude Code.

## Uninstall

```bash
./uninstall.sh
```

This removes hook entries from `~/.claude/settings.json` and optionally deletes the config file.

## Troubleshooting

**Screen not updating?**
- Check that your API key is correct: `cat ~/.config/bbs-claude-hooks/config`
- Verify the hook is registered: `cat ~/.claude/settings.json | jq '.hooks'`
- Test manually: `echo '{"hook_event_name":"SessionStart","session_id":"test","cwd":"/tmp"}' | ./hooks/bbs-hook.sh`

**Want to change events?**
- Re-run `./install.sh` - it's idempotent and will update your selections

**Hook errors?**
- All hooks run async with `|| true`, so they should never affect Claude Code
- Check that `curl` and `jq` are installed and on your PATH

**Stale state?**
- Remove the state file: `rm ~/.config/bbs-claude-hooks/state.json`
