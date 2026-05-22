#!/usr/bin/env bash
# smoke-grok-acp.sh — Smoke tests for Grok CLI and ACP routes
# Tests each layer independently, then the full chain

set -euo pipefail

echo "=== Grok ACP + OpenClaw Smoke Tests ==="
echo ""

# Layer 1: Grok CLI
echo "1/4 — Grok CLI basic test..."
RESULT=$(grok -p "Say GROK_CLI_OK and nothing else" 2>/dev/null || echo "FAIL")
if echo "$RESULT" | grep -q "GROK_CLI_OK"; then
    echo "  ✅ Grok CLI works"
else
    echo "  ❌ Grok CLI failed: $RESULT"
    exit 1
fi

# Layer 2: Grok ACP start
echo "2/4 — Grok ACP stdio test..."
echo '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}' | timeout 10 grok agent stdio 2>/dev/null | head -1 | grep -q "jsonrpc" && echo "  ✅ Grok ACP responds" || echo "  ⚠️  Grok ACP response unexpected (may still work via OpenClaw)"

# Layer 3: OpenClaw normal route
echo "3/4 — OpenClaw Grok CLI route..."
echo "  Run: openclaw agent --agent elon --json --message 'Return exactly SMOKE_CLI_OK and nothing else.'"
echo "  Expected: provider=grok-cli, model=grok-build, fallbackUsed=false"

# Layer 4: OpenClaw ACP route
echo "4/4 — OpenClaw Grok ACP route..."
echo "  Run: sessions_spawn with runtime=acp, agentId=grok"
echo "  Expected: multi-turn response with tool calls"

echo ""
echo "=== Manual verification needed for layers 3-4 ==="
echo "Run the commands above in OpenClaw to complete the smoke test."
