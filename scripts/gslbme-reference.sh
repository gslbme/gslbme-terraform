#!/usr/bin/env bash
# Print the reference data you need to fill in zones.auto.tfvars:
# check IDs, alert IDs, balancing algorithm tags and georouting countries.
#
#   scripts/gslbme-reference.sh checks|alerts|algorithms|countries
#
# Requires curl; uses jq for pretty printing when available.
set -euo pipefail

what=${1:-}
case "$what" in
  checks) path=utils/checks ;;
  alerts) path=utils/alerts ;;
  algorithms) path=utils/lbalgorithms ;;
  countries) path=utils/countries ;;
  *)
    echo "usage: ${0##*/} checks|alerts|algorithms|countries" >&2
    exit 2
    ;;
esac

api=${GSLBME_API_URL:-${TF_VAR_api_url:-https://api.gslb.me/3.0}}
api=${api%/}
user=${GSLBME_USERNAME:-${TF_VAR_gslbme_username:-}}
pass=${GSLBME_PASSWORD:-${TF_VAR_gslbme_password:-}}
if [[ -z "$user" || -z "$pass" ]]; then
  echo "error: set GSLBME_USERNAME and GSLBME_PASSWORD (or TF_VAR_gslbme_username/_password)" >&2
  exit 2
fi

esc() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  printf '%s' "$s"
}

out=$(
  printf 'user = "%s:%s"\n' "$(esc "$user")" "$(esc "$pass")" |
    curl --silent --show-error --fail-with-body --config - \
      --header 'Accept: application/json' --max-time 60 "$api/$path"
)

if command -v jq >/dev/null; then
  jq . <<<"$out"
else
  printf '%s\n' "$out"
fi
