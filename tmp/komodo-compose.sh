#!/usr/bin/env bash
export PATH=/run/current-system/sw/bin:$PATH
TOKEN=$(cat /tmp/.kt)
API() { curl -s -m 15 -X POST "http://127.0.0.1:9120/$1" -H "Content-Type: application/json" -H "Authorization: Bearer $TOKEN" -d "$2"; }
API read '{"type":"GetStack","params":{"stack":"twodb-stack"}}' | jq -r '.config.file_contents' > /tmp/.compose
echo "compose lines: $(wc -l < /tmp/.compose)"
echo "=== cloudflare / unpatch / acme mentions"
grep -niE "cloudflare|unpatch|acme|6400|sites_domain|catch" /tmp/.compose | head -40

