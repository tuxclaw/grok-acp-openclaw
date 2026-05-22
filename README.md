# Grok ACP + OpenClaw Setup Guide

Wire Grok CLI as an ACP agent backend for OpenClaw — bypassing xAI API billing, using the local Grok CLI subscription route.

## What This Does

This setup gives OpenClaw access to Grok through two paths:

1. **Grok CLI model route** (`grok-cli/grok-build`) — one-shot agent turns via the local Grok CLI
2. **Grok ACP runtime** (`grok agent stdio`) — OpenClaw-managed ACP turns and follow-ups over Agent Client Protocol

Both use your Grok subscription, not xAI API credits.

## Architecture

```
OpenClaw agent
  → @openclaw/acpx runtime
    → grok agent stdio
      → local Grok CLI auth/session
        → Grok subscription-backed model
```

## Quick Start

### Prerequisites

1. **Grok CLI** installed and authenticated:
   ```bash
   grok login
   grok -p "Say GROK_OK and nothing else"
   ```

2. **OpenClaw** with ACPX enabled

### OpenClaw Config

Add the ACPX agent target:

```json
{
  "plugins": {
    "entries": {
      "acpx": {
        "enabled": true,
        "config": {
          "agents": {
            "grok": {
              "command": "grok",
              "args": ["agent", "stdio"]
            }
          },
          "probeAgent": "grok",
          "timeoutSeconds": 240,
          "permissionMode": "approve-reads",
          "nonInteractivePermissions": "deny"
        }
      }
    }
  }
}
```

### Agent Config

```json
{
  "id": "elon",
  "name": "elon",
  "model": "grok-cli/grok-build",
  "runtime": {
    "type": "acp",
    "acp": {
      "agent": "grok",
      "backend": "acpx",
      "mode": "persistent",
      "cwd": "/home/tux/.openclaw/workspace"
    }
  }
}
```

## Dispatching Grok Agents

**⚠️ Critical:** Always dispatch Grok agents via ACP runtime, not as CLI sub-agents.

❌ Wrong (returns empty):
```json
{ "task": "...", "model": "grok-cli/grok-build" }
```

✅ Correct (works reliably):
```json
{ "task": "...", "runtime": "acp", "agentId": "grok" }
```

## Compatibility Patches

Grok ACP doesn't support `session/set_config_option`. The ACPX runtime needs patches to drop unsupported config keys before forwarding to Grok.

### What Gets Patched

ACPX runtime compatibility:
- `timeout` and `timeout_seconds` — dropped globally
- `model`, `thinking`, `thought_level`, `reasoning_effort` — dropped for non-Codex ACP commands

OpenClaw session persistence:
- Store metadata preservation — keeps existing `entry.acp` during session-store updates
- ACP spawn metadata write — persists pending `entry.acp` before session initialization
- Task maintenance retention — closes runtime state with `clearMeta: false` so cleanup does not erase registry metadata
- ACP manager recovery — reconstructs minimal metadata for stale `agent:*:acp:*` sessions instead of failing with `ACP_SESSION_INIT_FAILED`

### Where The Patches Live

- **Runtime bundle:** `~/.openclaw/npm/node_modules/@openclaw/acpx/dist/runtime-*.js`
- **Store bundle:** `~/.npm-global/lib/node_modules/openclaw/dist/store-*.js`
- **ACP spawn bundle:** `~/.npm-global/lib/node_modules/openclaw/dist/acp-spawn-*.js`
- **Maintenance bundle:** `~/.npm-global/lib/node_modules/openclaw/dist/task-registry.maintenance-*.js`
- **ACP manager bundle:** `~/.npm-global/lib/node_modules/openclaw/dist/manager-*.js`

### Post-Update Verification

```bash
bash scripts/check-grok-acp-patches.sh
```

The current verifier checks all five hot-patch areas: store, acp-spawn, task maintenance, ACP manager recovery, and ACPX runtime guards. Re-run it after every OpenClaw or `@openclaw/acpx` update, then run a live follow-up smoke.

## Smoke Tests

```bash
bash scripts/smoke-grok-acp.sh
```

Or manually:

```bash
# CLI route
openclaw agent --agent elon --json --message 'Return exactly OPENCLAW_GROK_CLI_OK and nothing else.'
# Expected: provider=grok-cli, model=grok-build, fallbackUsed=false

# ACP route
sessions_spawn task:"Return GROK_ACP_FINAL_OK" runtime:"acp" agentId:"grok"
```

## Why Not Use xAI API Provider?

| Route | Billing | Config |
|-------|---------|--------|
| `xai/grok-4.3` | xAI API key credits | `models.providers.xai` |
| `grok-cli/grok-build` | Grok subscription | Local Grok CLI auth |

If you want to use your Grok subscription (not API credits), remove the `xai` provider from OpenClaw and use the CLI route exclusively.

## The Compatibility Bug

Grok ACP rejects `session/set_config_option` with:

```
ACP -32601 Method not found
```

This happens because OpenClaw forwards runtime config values (timeout, model, reasoning) that Grok doesn't support. The patches intercept and drop these before they reach Grok.

**These are `node_modules` hot patches.** OpenClaw updates can overwrite them. Re-run the verifier and a live follow-up smoke after any update.

## Current Verified State

Verified on OpenClaw v2026.5.20:

- Previously failed Grok ACP session recovered and accepted a follow-up.
- Fresh Grok ACP session passed initial turn, immediate follow-ups, a follow-up after a task-maintenance sweep window, and a post-restart follow-up.
- Registry inspection retained `entry.acp` metadata with backend `acpx`, agent `grok`, mode `oneshot`, state `idle`, cwd/runtime options, and identity/status fields.
- Parent review sent an additional same-session follow-up and received `GROK_ACP_V520_PARENT_REVIEW_FOLLOWUP_OK`.

Webchat ACP runs are effectively oneshot-per-turn while OpenClaw preserves enough metadata for follow-up routing. That is sufficient for the current OpenClaw webchat workflow.

## License

MIT
