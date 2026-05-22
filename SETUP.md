# Grok CLI / ACP Setup for OpenClaw

## What This Setup Does

This setup wires Grok into OpenClaw through the local Grok CLI subscription route, not through the xAI API provider.

There are two related pieces:

1. **Grok CLI model route**
   - OpenClaw can call the local `grok` CLI as a model backend.
   - The working model id is `grok-cli/grok-build`.
   - This uses the local Grok CLI login/subscription path.
   - It does not require keeping an `xai` API provider in OpenClaw.

2. **Grok ACP runtime**
   - ACP means Agent Client Protocol.
   - Instead of treating Grok as a plain one-shot CLI command, OpenClaw can start Grok as an agent process over JSON-RPC.
   - The command is:

```bash
grok agent stdio
```

OpenClaw starts that through `@openclaw/acpx`, then talks to it using ACP methods like `initialize`, `authenticate`, `session/new`, and `session/prompt`.

## High-Level Architecture

The flow looks like this:

```text
OpenClaw agent
  -> @openclaw/acpx runtime
    -> grok agent stdio
      -> local Grok CLI auth/session
        -> Grok subscription-backed model
```

For normal OpenClaw agent routing, the Grok-backed agents should show evidence like this:

```text
model: grok-cli/grok-build
runner: cli
provider: grok-cli
fallbackUsed: false
```

That evidence matters because it proves OpenClaw is not silently falling back to another provider.

## Why Use This Instead of the xAI API Provider?

The xAI API route and the Grok CLI subscription route are different things.

The API-style route looks conceptually like this:

```text
xai/grok-4.3
```

That depends on an xAI API provider and API key billing.

The local CLI subscription route looks like this:

```text
grok-cli/grok-build
```

That goes through the locally authenticated Grok CLI. If the goal is to use the Grok subscription through the CLI, avoid keeping a separate OpenClaw `xai` API provider unless you intentionally want API-key billing as another route.

## Grok CLI Prerequisites

On the target machine:

1. Install Grok CLI.
2. Log in locally:

```bash
grok login
```

3. Confirm the CLI works:

```bash
grok -p "Say GROK_OK and nothing else"
```

4. Confirm ACP starts:

```bash
grok agent stdio
```

That command will sit there waiting for JSON-RPC input. That is expected. Stop it with Ctrl+C if testing manually.

## OpenClaw ACPX Config

OpenClaw needs `@openclaw/acpx` enabled with a Grok agent entry that starts `grok agent stdio`.

The important config shape is:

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

The key part is this ACP target:

```json
"grok": {
  "command": "grok",
  "args": ["agent", "stdio"]
}
```

That gives OpenClaw an ACP target named `grok`.

## OpenClaw Agent Config

A Grok-backed OpenClaw agent can be configured conceptually like this:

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

Important fields:

- `model: "grok-cli/grok-build"`
- `runtime.type: "acp"`
- `runtime.acp.agent: "grok"`
- `runtime.acp.backend: "acpx"`
- `runtime.acp.mode: "persistent"`

Use the same pattern for any other Grok-backed agents.

## The Compatibility Bug We Hit

Grok ACP does not implement every optional config method that OpenClaw/acpx may try to call.

The failing method was:

```text
session/set_config_option
```

OpenClaw was forwarding values like:

```text
timeout=120
model=grok-build
```

Grok rejected that with:

```text
ACP -32601 Method not found
```

That does not mean Grok auth is broken. Direct ACP can still work. The issue is OpenClaw forwarding config options that Grok ACP does not support.

## Local Hot Patches

The installed ACPX runtime file was patched here:

```text
~/.openclaw/npm/node_modules/@openclaw/acpx/dist/runtime-QqpvXys6.js
```

The fix does two things:

1. Drops `timeout` and `timeout_seconds` immediately after key normalization.
2. For non-Codex ACP commands, drops Codex-style config keys before forwarding:
   - `model`
   - `thinking`
   - `thought_level`
   - `reasoning_effort`

Conceptually:

```js
const key = input.key.trim().toLowerCase();

if (key === "timeout" || key === "timeout_seconds") return;

if (!isCodexAcpCommand(command)) {
  if (
    key === "model" ||
    key === "thinking" ||
    key === "thought_level" ||
    key === "reasoning_effort"
  ) return;
}
```

That keeps OpenClaw-side runtime settings from being sent to Grok as unsupported ACP calls.

OpenClaw also needs session-metadata hot patches so webchat follow-ups can find ACP metadata after completion, cleanup, maintenance sweeps, and restarts:

- **Store bundle:** preserve existing `entry.acp` inside `updateSessionStoreEntry()` when a patch omits ACP metadata.
- **ACP spawn bundle:** write pending `entry.acp` metadata before `initializeSession()`.
- **Task maintenance bundle:** close/discard runtime state with `clearMeta: false` so cleanup does not erase OpenClaw registry metadata.
- **ACP manager bundle:** recover minimal metadata for stale `agent:*:acp:*` session keys instead of failing with `ACP_SESSION_INIT_FAILED`.

Current v2026.5.20 bundle examples:

```text
~/.npm-global/lib/node_modules/openclaw/dist/store-8Ap-LawL.js
~/.npm-global/lib/node_modules/openclaw/dist/acp-spawn-CrNRwS0r.js
~/.npm-global/lib/node_modules/openclaw/dist/task-registry.maintenance-C0869Y8U.js
~/.npm-global/lib/node_modules/openclaw/dist/manager-D45rTaxR.js
~/.openclaw/npm/node_modules/@openclaw/acpx/dist/runtime-QqpvXys6.js
```

## Important Warning

These are `node_modules` hot patches.

That means an OpenClaw or `@openclaw/acpx` update may overwrite them. After updates, run the verifier and a live follow-up smoke before trusting Grok ACP persistence.

A better upstream fix would be capability-aware ACP config forwarding:

- Do not send optional config keys to adapters that do not support them.
- Treat `-32601 Method not found` for optional config as non-fatal.
- Keep Codex-specific config normalization on the Codex path only.

## Verification Commands

After setup, validate OpenClaw config:

```bash
openclaw config validate
```

Check agents:

```bash
openclaw agents list --json
```

Smoke the normal Grok CLI route:

```bash
openclaw agent --agent elon --json --message 'Return exactly OPENCLAW_GROK_CLI_OK and nothing else.'
```

Expected evidence:

```text
OPENCLAW_GROK_CLI_OK
provider: grok-cli
model: grok-build
runner: cli
fallbackUsed: false
```

Smoke the ACP runtime path from OpenClaw:

```text
runtime="acp"
agentId="grok"
```

Expected example result:

```text
GROK_ACP_FINAL_OK
```

Explicit model smoke after the compatibility fix:

```text
model="grok-build"
GROK_ACP_MODEL_FINAL_OK
```

Explicit Grok 4.3 ACP model selection can use the Grok CLI-normalized spelling:

```text
model="grok-4-3"
OPENCLAW_GROK_43_ACP_OK
```

Note the spelling distinction:

- `grok-4-3` is the Grok CLI-normalized local model id.
- `xai/grok-4.3` is the API-provider style route.
- The recommended squad/default route remains `grok-cli/grok-build`.

## Working Final State

The verified working state (May 2026, OpenClaw v2026.5.20):

- `xai` OpenClaw API provider removed to avoid accidental API usage.
- Grok-backed agents route through `grok-cli/grok-build`.
- ACPX has a `grok` target that starts `grok agent stdio`.
- ACP runtime compatibility patch is active.
- Store, acp-spawn, task-maintenance, and ACP manager metadata patches are active.
- Gateway restart completed successfully.
- Normal Grok CLI route passed.
- Grok ACP route passed.
- Explicit `model: "grok-build"` ACP route passed.
- Previously failed v2026.5.20 Grok ACP session recovered and accepted a follow-up.
- Fresh session passed initial turn, immediate follow-ups, later follow-up after a >75s maintenance window, and post-restart follow-up.
- Session registry `entry.acp` metadata persisted across maintenance sweeps and restarts.
- Parent review sent an additional same-session follow-up and received `GROK_ACP_V520_PARENT_REVIEW_FOLLOWUP_OK`.
- Grok-backed agents in squad: Elon ⚡, Frozone 🧊, Voyd 🌀, Edna ✂️.

Note: OpenClaw webchat ACP runs are effectively oneshot-per-turn. The verified requirement is that OpenClaw keeps enough ACP metadata in the registry to route later follow-up turns correctly.

## Critical Lesson: Dispatch Grok Agents via ACP, Not CLI Subagent Route

When spawning Grok-backed agents as sub-agents from OpenClaw, **always use the ACP runtime**, not the Grok CLI model route.

**Wrong** (returns empty responses):
```json
{ "task": "...", "model": "grok-cli/grok-build" }
```

**Correct** (works reliably):
```json
{ "task": "...", "runtime": "acp", "agentId": "grok" }
```

The `grok-cli/grok-build` model route works for direct agent turns (e.g., `openclaw agent --agent elon`), but fails silently when used as a sub-agent spawn model. The ACP route handles multi-turn sessions, tool calls, and context properly.

**Applies to all Grok-backed agents:** Elon, Frozone, Voyd, Edna.

## Hot Patch Maintenance

The Grok ACP patches are `node_modules` edits. They can be overwritten by:
- `npm update @openclaw/acpx`
- OpenClaw package updates
- `npm install` in the OpenClaw directory

After any such update:
1. Run `bash scripts/check-grok-acp-patches.sh`.
2. If any signature is missing, reapply the relevant patch before testing Grok ACP follow-ups.
3. Run a live Grok ACP initial turn, immediate follow-up, later follow-up after task maintenance, and post-restart follow-up if the session stays healthy.

A post-update verification script is maintained at:
```
~/.openclaw/workspace/scripts/check-grok-acp-patches.sh
```

## Short Setup Checklist

Minimum reproducible path:

1. Install and authenticate Grok CLI.
2. Confirm `grok -p "test"` works.
3. Install/enable OpenClaw ACPX.
4. Add an ACPX agent named `grok` that runs `grok agent stdio`.
5. Add a Grok CLI model route named `grok-cli/grok-build`.
6. Configure OpenClaw agents to use `model: "grok-cli/grok-build"` and ACP runtime `agent: "grok"`.
7. Patch or update ACPX so unsupported Grok config options are not forwarded through `session/set_config_option`.
8. Restart OpenClaw gateway.
9. Smoke test both:
   - normal agent route
   - ACP runtime route

The critical lesson is that Grok CLI auth, Grok ACP transport, and OpenClaw model/provider routing are three separate layers. Test each layer separately, then test the full chain.
