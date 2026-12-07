#!/usr/bin/env bash
export PATH=/run/current-system/sw/bin:$PATH
P="$(cat /run/agenix/komodo-admin-password)"
jq -n --arg u admin --arg p "$P" '{type:"Login",params:{username:$u,password:$p}}' > /tmp/.body
RESP=$(curl -s -m 8 -X POST http://127.0.0.1:9120/read --data-binary @/tmp/.body -H "Content-Type: application/json")
echo "$RESP" | head -c 300; echo
TOKEN=$(echo "$RESP" | jq -r '.token // empty')
echo "token_len=${#TOKEN}"
rm -f /tmp/.body
[ -n "$TOKEN" ] || exit 1
echo "$TOKEN" > /tmp/.kt
chmod 600 /tmp/.kt
echo "=== deployments"
curl -s -m 10 -X POST http://127.0.0.1:9120/read -H "Content-Type: application/json" \
  -d '{"type":"ListDeployments"}' -H "Authorization: Bearer $(cat /tmp/.kt)" | jq -r '.[]? | .name' | head -40

