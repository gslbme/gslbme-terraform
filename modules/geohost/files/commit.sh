#!/usr/bin/env bash
# Commit a GSLB.me geohost (or zone) so pending changes become active.
#
#   commit.sh geohost www.example.com
#   commit.sh zone    example.com
#
# Environment:
#   GSLBME_API_URL    default https://api.gslb.me/3.0 (falls back to TF_VAR_api_url)
#   GSLBME_USERNAME   API username (falls back to TF_VAR_gslbme_username)
#   GSLBME_PASSWORD   API password (falls back to TF_VAR_gslbme_password)
#
# Credentials are passed to curl through stdin (--config -), never on the
# command line, so they do not show up in `ps`.
set -euo pipefail

usage() {
  echo "usage: ${0##*/} <geohost|zone> <name>" >&2
  exit 2
}

[[ $# -eq 2 ]] || usage
kind=$1
name=$2
case "$kind" in
  geohost | zone) ;;
  *) usage ;;
esac

api=${GSLBME_API_URL:-${TF_VAR_api_url:-https://api.gslb.me/3.0}}
api=${api%/}
user=${GSLBME_USERNAME:-${TF_VAR_gslbme_username:-}}
pass=${GSLBME_PASSWORD:-${TF_VAR_gslbme_password:-}}

if [[ -z "$user" || -z "$pass" ]]; then
  echo "error: set GSLBME_USERNAME and GSLBME_PASSWORD (or TF_VAR_gslbme_username/_password)" >&2
  exit 2
fi

# Escape for a double-quoted curl config value.
esc() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  printf '%s' "$s"
}

body=$(mktemp)
trap 'rm -f "$body"' EXIT

url="$api/commit/$kind/$name"
echo "committing $kind $name ..."

http_code=$(
  printf 'user = "%s:%s"\n' "$(esc "$user")" "$(esc "$pass")" |
    curl --silent --show-error --config - \
      --request POST \
      --header 'Accept: application/json' \
      --max-time 60 --retry 2 --retry-connrefused \
      --output "$body" --write-out '%{http_code}' \
      "$url"
)

if [[ "$http_code" =~ ^2 ]] && grep -Eq '"returncode"[[:space:]]*:[[:space:]]*"?0"?' "$body"; then
  echo "ok: $kind $name committed (HTTP $http_code)"
  exit 0
fi

echo "error: commit of $kind $name failed (HTTP $http_code)" >&2
[[ "$http_code" != 401 ]] || echo "authentication failed: check the username and the API password (it can differ from the web password)" >&2
cat "$body" >&2
echo >&2
exit 1
