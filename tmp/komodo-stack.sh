#!/usr/bin/env bash
export PATH=/run/current-system/sw/bin:$PATH
TOKEN=$(cat /tmp/.kt)
API() { curl -s -m 15 -X POST "http://127.0.0.1:9120/$1" -H "Content-Type: application/json" -H "Authorization: Bearer $TOKEN" -d "$2"; }
API read '{"type":"GetStack","params":{"stack":"twodb-stack"}}' > /tmp/.stack
echo "=== environment (redacted secrets)"
jq -r '.config.environment' /tmp/.stack | sed -E 's/=[^=]*(TOKEN|SECRET|PASSWORD|KEY)[^=]*$/=<redacted>/I' | head -60
echo "=== env_file_path"
jq -r '.config.env_file_path' /tmp/.stack
echo "=== file_paths"
jq -r '.config.file_paths[]?' /tmp/.stack
echo "=== files_on_host"
jq -r '.config.files_on_host' /tmp/.stack
echo "=== additional_env_files"
jq -r '.config.additional_env_files[]?' /tmp/.stack
echo "=== clone_path / repo"
jq -r '.config.clone_path, .config.repo, .config.project_name, .config.server_id' /tmp/.stack

