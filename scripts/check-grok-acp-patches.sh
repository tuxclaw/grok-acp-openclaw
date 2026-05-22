#!/usr/bin/env bash
# check-grok-acp-patches.sh — Verify ACPX runtime hot patches for Grok ACP compatibility
# Run after OpenClaw or @openclaw/acpx updates

set -euo pipefail

PASS=0
FAIL=0

check_patch() {
    local file="$1"
    local pattern="$2"
    local label="$3"
    
    if [ ! -f "$file" ]; then
        echo "❌ $label — file not found: $file"
        FAIL=$((FAIL + 1))
        return
    fi
    
    if grep -q "$pattern" "$file" 2>/dev/null; then
        echo "✅ $label — patch present"
        PASS=$((PASS + 1))
    else
        echo "❌ $label — patch MISSING"
        FAIL=$((FAIL + 1))
    fi
}

echo "=== Grok ACP Patch Verification ==="
echo ""

# Find the active ACPX runtime bundle
ACPX_DIR="${HOME}/.openclaw/npm/node_modules/@openclaw/acpx/dist"
if [ ! -d "$ACPX_DIR" ]; then
    ACPX_DIR="${HOME}/.npm-global/lib/node_modules/openclaw/node_modules/@openclaw/acpx/dist"
fi

RUNTIME_FILE=$(find "$ACPX_DIR" -name "runtime-*.js" 2>/dev/null | head -1)
STORE_FILE=$(find "${HOME}/.npm-global/lib/node_modules/openclaw/dist" -name "store-*.js" 2>/dev/null | head -1)
ACPSAWN_FILE=$(find "${HOME}/.npm-global/lib/node_modules/openclaw/dist" -name "acp-spawn-*.js" 2>/dev/null | head -1)
MAINTENANCE_FILE=$(find "${HOME}/.npm-global/lib/node_modules/openclaw/dist" -name "task-registry.maintenance-*.js" 2>/dev/null | head -1)

echo "Checking runtime bundle..."
check_patch "$RUNTIME_FILE" "timeout.*timeout_seconds" "setConfigOption timeout guard"

echo ""
echo "Checking store bundle..."
check_patch "$STORE_FILE" "existing.acp" "Session store ACP metadata preservation"

echo ""
echo "Checking acp-spawn bundle..."
check_patch "$ACPSAWN_FILE" "entry.acp" "ACP spawn metadata write"

echo ""
echo "Checking maintenance bundle..."
check_patch "$MAINTENANCE_FILE" "clearMeta.*false" "Task maintenance metadata retention"

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="

if [ "$FAIL" -gt 0 ]; then
    echo "⚠️  Some patches are missing. Reapply before testing Grok ACP sessions."
    exit 1
else
    echo "All patches verified. Grok ACP should work correctly."
    exit 0
fi
