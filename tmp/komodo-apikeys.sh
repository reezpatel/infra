#!/usr/bin/env bash
export PATH=/run/current-system/sw/bin:$PATH
TOKEN=$(cat /tmp/.kt)
API() { curl -s -m 15 -X POST "http://127.0.0.1:9120/$1" -H "Content-Type: application/json" -H "Authorization: Bearer $TOKEN" -d "$2"; }
echo "=== ListUsers"
API read '{"type":"ListUsers","params":{}}' | jq -r '.[]? | "\(.username) id=\(.id) admin=\(.admin // .is_admin // .type)"'
echo "=== GetApiKey twodb"
API read '{"type":"ListApiKeys","params":{}}' | jq '.'

