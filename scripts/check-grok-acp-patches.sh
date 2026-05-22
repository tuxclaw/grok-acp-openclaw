#!/bin/bash
# Verify the local Grok ACP hot patches that OpenClaw npm updates can overwrite.
set -euo pipefail

OPENCLAW_DIST="${OPENCLAW_DIST:-$HOME/.npm-global/lib/node_modules/openclaw/dist}"
ACPX_DIST="${ACPX_DIST:-$HOME/.openclaw/npm/node_modules/@openclaw/acpx/dist}"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

find_one() {
  local pattern="$1"
  local label="$2"
  local file
  file=$(ls -t $pattern 2>/dev/null | head -n 1 || true)
  [ -n "$file" ] || fail "missing $label bundle matching $pattern"
  printf "%s" "$file"
}

find_matching() {
  local pattern="$1"
  local label="$2"
  local regex="$3"
  local file
  file=$(rg -l "$regex" $pattern 2>/dev/null | head -n 1 || true)
  [ -n "$file" ] || fail "missing $label bundle matching $pattern with $regex"
  printf "%s" "$file"
}

STORE_FILE=$(find_matching "$OPENCLAW_DIST/store-*.js" "OpenClaw store" "updateSessionStoreEntry")
SPAWN_FILE=$(find_matching "$OPENCLAW_DIST/acp-spawn-*.js" "OpenClaw acp-spawn" "initializeAcpSpawnRuntime")
TASK_MAINT_FILE=$(find_matching "$OPENCLAW_DIST/task-registry.maintenance-*.js" "OpenClaw task-registry maintenance" "closeAcpSession")
MANAGER_FILE=$(find_matching "$OPENCLAW_DIST/manager-*.js" "OpenClaw ACP manager" "resolveMissingMetaError")
RUNTIME_FILE=$(find_one "$ACPX_DIST/runtime-*.js" "ACPX runtime")

rg -q 'previousAcp = existing\.acp \?\? null' "$STORE_FILE" || fail "store patch missing previousAcp capture in $STORE_FILE"
rg -q 'next = \{ \.\.\.next, acp: previousAcp \}' "$STORE_FILE" || fail "store patch missing ACP preservation guard in $STORE_FILE"
rg -q 'acp: pendingAcpMeta' "$SPAWN_FILE" || fail "acp-spawn patch missing pending ACP metadata write in $SPAWN_FILE"
rg -q 'clearMeta: false' "$TASK_MAINT_FILE" || fail "task maintenance patch still clears ACP metadata in $TASK_MAINT_FILE"
rg -q 'recoverAcpMetaFromSessionKey' "$MANAGER_FILE" || fail "ACP manager missing stale metadata recovery in $MANAGER_FILE"
rg -q 'mode: "oneshot"' "$MANAGER_FILE" || fail "ACP manager recovery missing oneshot mode in $MANAGER_FILE"
rg -q 'key === "timeout" \|\| key === "timeout_seconds"' "$RUNTIME_FILE" || fail "ACPX runtime missing timeout guard in $RUNTIME_FILE"
rg -q 'key === "reasoning_effort"' "$RUNTIME_FILE" || fail "ACPX runtime missing non-Codex reasoning guard in $RUNTIME_FILE"

echo "PASS: Grok ACP hot patches present"
echo "store: $STORE_FILE"
echo "acp-spawn: $SPAWN_FILE"
echo "task-maintenance: $TASK_MAINT_FILE"
echo "manager: $MANAGER_FILE"
echo "acpx-runtime: $RUNTIME_FILE"
