#!/usr/bin/env bash

# Lists the OmniRoute models to expose in the sidebar assistant.
# OmniRoute is a local AI gateway (Docker) that pools the free tiers of many
# providers behind one OpenAI-compatible endpoint. Since it runs on localhost,
# its models stay available even under `policies.ai: 2` (local-only).
#
# Prints a JSON object with the gateway endpoint and the available models, or
# an empty model list when the container isn't running -- so stopping and
# starting the service removes and restores the models in the picker.

OMNIROUTE_HOST="${OMNIROUTE_HOST:-localhost}"
OMNIROUTE_PORT="${OMNIROUTE_PORT:-20128}"
BASE="http://${OMNIROUTE_HOST}:${OMNIROUTE_PORT}"

# Models to offer, in order. Edit this list to taste; ids missing from the
# gateway's catalog are dropped automatically.
# free-chat and free-coding are combos defined in the OmniRoute dashboard
# (Combos) that only chain models the free tier can actually use; the
# built-in auto/* routes also pick retired or paid ones and fail.
PREFERRED=(
    "free-chat"
    "free-coding"
)

nothing() {
    echo '{"models":[]}'
    exit 0
}

# Bail out quietly unless the gateway is up and healthy.
health=$(curl -sf --max-time 2 "${BASE}/api/monitoring/health" 2>/dev/null) || nothing
grep -q '"status":"healthy"' <<<"$health" || nothing

catalog=$(curl -sf --max-time 5 "${BASE}/v1/models" 2>/dev/null) || nothing

# The catalog goes through stdin: it's far bigger than the 128 KiB a single
# environment variable may hold, and passing it that way makes exec fail.
PREFERRED_LIST="${PREFERRED[*]}" BASE="$BASE" python3 -c '
import json, os, sys

base = os.environ["BASE"]

try:
    available = {m["id"] for m in json.load(sys.stdin)["data"]}
except Exception:
    print(json.dumps({"models": []}))
    sys.exit(0)

print(json.dumps({
    "endpoint": f"{base}/v1/chat/completions",
    "homepage": f"{base}/dashboard",
    "models": [m for m in os.environ["PREFERRED_LIST"].split() if m in available],
}))
' <<<"$catalog"
