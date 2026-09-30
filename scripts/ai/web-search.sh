#!/usr/bin/env bash

# Web search for the sidebar assistant's `web_search` function.
# Queries OmniRoute's /v1/search, which uses Ollama Search with the same key as
# the Ollama Cloud provider, and prints the results as plain text for the model.
#
# Usage: web-search.sh <query>

OMNIROUTE_HOST="${OMNIROUTE_HOST:-localhost}"
OMNIROUTE_PORT="${OMNIROUTE_PORT:-20128}"
SEARCH_PROVIDER="${SEARCH_PROVIDER:-ollama-search}"
MAX_RESULTS="${MAX_RESULTS:-5}"
# Result snippets can hold most of an article; cap each so a handful of results
# stays within the context of the smaller free models.
SNIPPET_CHARS="${SNIPPET_CHARS:-1500}"

query="$1"
if [ -z "$query" ]; then
    echo "No search query given."
    exit 0
fi

body=$(QUERY="$query" PROVIDER="$SEARCH_PROVIDER" MAX_RESULTS="$MAX_RESULTS" python3 -c '
import json, os
print(json.dumps({
    "query": os.environ["QUERY"],
    "provider": os.environ["PROVIDER"],
    "max_results": int(os.environ["MAX_RESULTS"]),
}))
')

response=$(curl -s --max-time 30 -X POST "http://${OMNIROUTE_HOST}:${OMNIROUTE_PORT}/v1/search" \
    -H 'content-type: application/json' --data "$body")

if [ -z "$response" ]; then
    echo "Web search failed: OmniRoute did not answer at ${OMNIROUTE_HOST}:${OMNIROUTE_PORT}."
    exit 0
fi

SNIPPET_CHARS="$SNIPPET_CHARS" python3 -c '
import json, os, sys

limit = int(os.environ["SNIPPET_CHARS"])
try:
    data = json.load(sys.stdin)
except Exception:
    print("Web search failed: unreadable response from OmniRoute.")
    sys.exit(0)

if data.get("error"):
    print("Web search failed:", data["error"].get("message", data["error"]))
    sys.exit(0)

results = data.get("results") or []
if not results:
    print("No results found.")
    sys.exit(0)

for i, result in enumerate(results, 1):
    snippet = (result.get("snippet") or result.get("content") or "").strip()
    if len(snippet) > limit:
        snippet = snippet[:limit].rstrip() + " [...]"
    title = result.get("title") or "(untitled)"
    url = result.get("url") or ""
    date = result.get("published_date") or result.get("date")
    print(f"## [{i}] {title}")
    print(f"URL: {url}")
    if date:
        print(f"Date: {date}")
    print()
    print(snippet)
    print()
' <<<"$response"
