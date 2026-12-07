#!/usr/bin/env bash
export PATH=/run/current-system/sw/bin:$PATH
TOKEN=$(cat /tmp/.kt)
API() { curl -s -m 15 -X POST "http://127.0.0.1:9120/$1" -H "Content-Type: application/json" -H "Authorization: Bearer $TOKEN" -d "$2"; }
echo "=== ListSecrets"
API read '{"type":"ListSecrets","params":{}}' | jq -r '.[]? | "\(.name) id=\(.id)"'
echo "=== ListApiKeys"
API read '{"type":"ListApiKeys","params":{}}' | jq -r '.[]? | "\(.name) id=\(.id)"'
echo "=== stack file_contents keys"
API read '{"type":"GetStack","params":{"stack":"twodb-stack"}}' | jq -r '.config.file_contents | keys'
echo "=== stack links"
API read '{"type":"GetStack","params":{"stack":"twodb-stack"}}' | jq -r '.config.links | tostring'
echo "=== ResourceSyncs"
API read '{"type":"ListResourceSyncs","params":{}}' | jq -r '.[]? | "\(.name) id=\(.id)"'

