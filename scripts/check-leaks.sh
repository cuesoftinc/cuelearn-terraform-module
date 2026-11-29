#!/usr/bin/env bash
# Fails when a tracked file carries an internal path, an internal tool name, a real email, a literal GCP project id or a credential.
set -euo pipefail
cd "$(dirname "$0")/.."
self=':(exclude)scripts/check-leaks.sh'
files=$(git ls-files -- . "$self" | wc -l | tr -d ' ')
[ "$files" -gt 0 ] || { echo "FAIL: no file read"; exit 1; }
found=0
scan() {
  local label=$1 pattern=$2 allow=${3:-^$} hits
  hits=$(git grep -n -I -i -E -e "$pattern" -- . "$self" | grep -v -i -E -e "$allow" || true)
  if [ -n "$hits" ]; then echo "FAIL $label:"; echo "$hits"; found=$((found+1)); fi
}
scan "internal tool" 'aiven|doppler|cloudbox|homebox|cuesoft-iac|agent-sync'
scan "internal path" '/Users/|/home/[a-z]|~/(Code|work)|handoff/|PRACTICE\.md|\.claude/'
scan "real email" '[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}' '@example\.(com|org|net)'
scan "gcp project or service account" 'projects/[a-z][a-z0-9-]{4,}/|[a-z0-9-]+@[a-z0-9-]+\.iam\.gserviceaccount\.com|project(_id)?[[:space:]]*=[[:space:]]*"[a-z]' '"my-partner-project"'
scan "credential" 'AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{30,}|xox[bap]-[A-Za-z0-9-]{10,}'
[ "$found" -eq 0 ] || exit 3
echo "leaks ok: $files files read, 5 rules"
