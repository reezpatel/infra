#!/usr/bin/env bash
set -uo pipefail
# read token from slayer over ssh (root), use it locally
ssh -p 7272 reezpatel@147.93.171.18 'echo reez1234 | sudo -S cat /run/agenix/cloudflare-dns-token' 2>/dev/null | grep -v "password for" > /tmp/.cfraw
wc -l /tmp/.cfraw
