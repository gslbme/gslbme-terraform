#!/usr/bin/env bash
# Commit every geohost managed by this configuration. Safe to run repeatedly.
# Run it after `terraform apply` (the Makefile and CI do) so that removals of
# targets, which can be ordered after the in-apply commit, are published too.
#
# Requires: terraform or tofu, jq, curl, and the credentials in the environment.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tf=${TF_BIN:-$(command -v terraform || command -v tofu || true)}
[[ -n "$tf" ]] || { echo "error: neither terraform nor tofu found (set TF_BIN)" >&2; exit 2; }
command -v jq >/dev/null || { echo "error: jq is required" >&2; exit 2; }

mapfile -t fqdns < <("$tf" -chdir="$root" output -json geohost_fqdns | jq -r '.[]')

if [[ ${#fqdns[@]} -eq 0 ]]; then
  echo "no geohosts in state; nothing to commit"
  exit 0
fi

rc=0
for fqdn in "${fqdns[@]}"; do
  "$root/modules/geohost/files/commit.sh" geohost "$fqdn" || rc=1
done
exit "$rc"
