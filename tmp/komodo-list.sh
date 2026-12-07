#!/usr/bin/env bash
export PATH=/run/current-system/sw/bin:$PATH
TOKEN=$(cat /tmp/.kt)
API() { curl -s -m 15 -X POST "http://127.0.0.1:9120/$1" -H "Content-Type: application/json" -H "Authorization: Bearer $TOKEN" -d "$2"; }
echo "=== ListStacks"
API read '{"type":"ListStacks","params":{}}' | jq -r '.[]? | "\(.name)  id=\(.id)"'
echo "=== ListVariables"
API read '{"type":"ListVariables","params":{}}' | jq -r '.[]? | "\(.name)  id=\(.id)"'
echo "=== ListSecrets"
API read '{"type":"ListSecrets","params":{}}' | jq -r '.[]? | "\(.name)  id=\(.id)"'
echo "=== ListDeployments"
API read '{"type":"ListDeployments","params":{}}' | jq -r '.[]? | "\(.name)  id=\(.id)"'

