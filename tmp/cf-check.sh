#!/usr/bin/env bash
set -uo pipefail
export PATH=/run/current-system/sw/bin:$PATH
tok="$(sed -n '1p' /run/agenix/cloudflare-dns-token | tr -d '\r')"
tok="${tok#CF_DNS_API_TOKEN=}"
echo "len=${#tok} first4=${tok:0:4}"
printf '%s' "$tok" > /tmp/.t; chmod 600 /tmp/.t
T="$(cat /tmp/.t)"
echo "=== verify"
curl -s -H "Authorization: Bearer $T" https://api.cloudflare.com/client/v4/user/tokens/verify; echo
echo "=== zones list"
curl -s -H "Authorization: Bearer $T" "https://api.cloudflare.com/client/v4/zones?per_page=50" | jq -r '.success, (.errors|tostring), (.result[]? | "\(.name) \(.id) \(.status)")'
echo "=== zone unpatch.io"
curl -s -H "Authorization: Bearer $T" "https://api.cloudflare.com/client/v4/zones?name=unpatch.io" | jq -r '.success, (.errors|tostring), (.result[]? | "\(.name) \(.id) \(.status)")'
echo "=== zone twodb.io"
curl -s -H "Authorization: Bearer $T" "https://api.cloudflare.com/client/v4/zones?name=twodb.io" | jq -r '.success, (.errors|tostring), (.result[]? | "\(.name) \(.id) \(.status)")'
rm -f /tmp/.t

