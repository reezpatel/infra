#!/usr/bin/env bash
export PATH=/run/current-system/sw/bin:$PATH
P="$(cat /run/agenix/komodo-admin-password)"
# username from config.username = reezpatel
for typ in LoginLocalUser; do
for u in reezpatel admin; do
  cat > /tmp/.b <<EOF
{"type":"$typ","params":{"username":"$u","password":"$P"}}
EOF
  echo "--- $typ $u"
  curl -s -m 8 -X POST http://127.0.0.1:9120/read --data-binary @/tmp/.b -H "Content-Type: application/json" | head -c 200; echo
  curl -s -m 8 -X POST http://127.0.0.1:9120/auth/login --data-binary @/tmp/.b -H "Content-Type: application/json" | head -c 200; echo
done
done
rm -f /tmp/.b

