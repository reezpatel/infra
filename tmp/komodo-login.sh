#!/usr/bin/env bash
export PATH=/run/current-system/sw/bin:$PATH
P="$(cat /run/agenix/komodo-admin-password)"
jq -n --arg u admin --arg p "$P" '{type:"LoginLocalUser",params:{username:$u,password:$p}}' > /tmp/.body
RESP=$(curl -s -m 8 -X POST http://127.0.0.1:9120/read --data-binary @/tmp/.body -H "Content-Type: application/json")
echo "FULL: $RESP"
rm -f /tmp/.body

