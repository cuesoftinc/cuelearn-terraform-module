#!/usr/bin/env bash
# Fails when a target module drifts from modules/contract: variables.tf and contract.tf must be identical, outputs must match.
set -euo pipefail
cd "$(dirname "$0")/.."
want="api_url client_url dns_records ready_url secret_refs db_endpoint"
checked=0
for m in docker gcp aws azure; do
  [ -d modules/$m ] || continue
  cmp -s modules/contract/variables.tf modules/$m/variables.tf || { echo "FAIL $m: variables.tf differs from modules/contract/variables.tf"; exit 3; }
  [ -f modules/$m/contract.tf ] && cmp -s modules/docker/contract.tf modules/$m/contract.tf || { echo "FAIL $m: contract.tf differs from modules/docker/contract.tf"; exit 3; }
  for o in $want; do grep -q "^output \"$o\"" modules/$m/outputs.tf || { echo "FAIL $m: output $o missing"; exit 3; }; done
  checked=$((checked+1))
done
[ "$checked" -gt 0 ] || { echo "FAIL: no module read"; exit 1; }
echo "contract ok: $checked modules checked, 6 outputs each"
