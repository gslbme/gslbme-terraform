#!/usr/bin/env bash
# Print DNS query statistics (JSON) from the GSLB.me API 3.0.
#
#   scripts/gslbme-stats.sh zones                      every zone of the account
#   scripts/gslbme-stats.sh zones example.com          one zone
#   scripts/gslbme-stats.sh geohosts                   every geohost of the account
#   scripts/gslbme-stats.sh geohosts www.example.com   one geohost
#
# Counters are cumulative: compare two readings to compute a rate.
# Requires curl; uses jq for pretty printing when available.
set -euo pipefail

usage() {
  echo "usage: ${0##*/} zones|geohosts [name]" >&2
  exit 2
}

[[ $# -eq 1 || $# -eq 2 ]] || usage
case "$1" in
  zones | geohosts) ;;
  *) usage ;;
esac
path=statistics/$1
if [[ $# -eq 2 ]]; then
  [[ "$2" =~ ^[A-Za-z0-9._-]+$ ]] || usage
  path=statistics/${1%s}/$2
fi

api=${GSLBME_API_URL:-${TF_VAR_api_url:-https://api.gslb.me/3.0}}
api=${api%/}
if [[ "$api" == */2.0 ]]; then
  echo "error: this script needs the API 3.0, but the API URL is $api" >&2
  exit 2
fi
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

if ! out=$(
  printf 'user = "%s:%s"\n' "$(esc "$user")" "$(esc "$pass")" |
    curl --silent --show-error --fail-with-body --config - \
      --header 'Accept: application/json' --max-time 60 "$api/$path"
); then
  printf '%s\n' "$out" >&2
  exit 1
fi

if command -v jq >/dev/null; then
  jq . <<<"$out"
else
  printf '%s\n' "$out"
fi
