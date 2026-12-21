#!/usr/bin/env bash
# Idempotently manage a GSLB.me zone.
#
#   zone.sh ensure example.com   create the zone if missing, otherwise update it in place
#   zone.sh delete example.com   delete the zone (already gone = success)
#
# Environment:
#   ZONE_CREATE_JSON  body for POST /zone            (ensure only)
#   ZONE_UPDATE_JSON  body for PUT  /zone/{name}     (ensure only)
#   GSLBME_API_URL    default https://api.gslb.me/3.0 (falls back to TF_VAR_api_url)
#   GSLBME_USERNAME   API username (falls back to TF_VAR_gslbme_username)
#   GSLBME_PASSWORD   API password (falls back to TF_VAR_gslbme_password)
#
# Credentials go to curl through stdin (--config -), never on the command line.
set -euo pipefail

usage() {
  echo "usage: ${0##*/} <ensure|delete> <zone>" >&2
  exit 2
}

[[ $# -eq 2 ]] || usage
action=$1
name=$2
case "$action" in
  ensure | delete) ;;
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

esc() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  printf '%s' "$s"
}

body=$(mktemp)
trap 'rm -f "$body"' EXIT

# call <METHOD> <path> [json]  -> sets $code, response body in $body
call() {
  local method=$1 path=$2 data=${3:-}
  local args=(--silent --show-error --config - --request "$method"
    --header 'Accept: application/json' --max-time 60
    --output "$body" --write-out '%{http_code}')
  if [[ -n "$data" ]]; then
    args+=(--header 'Content-Type: application/json' --data "$data")
  fi
  code=$(printf 'user = "%s:%s"\n' "$(esc "$user")" "$(esc "$pass")" | curl "${args[@]}" "$api$path")
}

fail() {
  [[ "$code" != 401 ]] || echo "authentication failed: check the username and the API password (it can differ from the web password)" >&2
  echo "error: $1 (HTTP $code)" >&2
  cat "$body" >&2
  echo >&2
  exit 1
}

ok() { [[ "$code" =~ ^2 ]] && grep -Eq '"returncode"[[:space:]]*:[[:space:]]*"?0"?' "$body"; }

# True if the API itself says the object does not exist. Any other 404 means that api_url is wrong,
# and must not be mistaken for a missing zone.
not_found() { [[ "$code" == 404 ]] && grep -Eq '"returncode"[[:space:]]*:[[:space:]]*"?2"?[[:space:]]*[,}]' "$body"; }

case "$action" in
  ensure)
    : "${ZONE_CREATE_JSON:?ZONE_CREATE_JSON is required}" "${ZONE_UPDATE_JSON:?ZONE_UPDATE_JSON is required}"
    call GET "/zone/$name"
    if [[ "$code" == 200 ]]; then
      echo "zone $name already exists, updating it in place"
      # The API switches vanity DNS off when a PUT omits it: keep the zone's current setting.
      if [[ "$ZONE_UPDATE_JSON" != *'"vanitydns"'* ]] &&
        grep -Eq '"vanitydns"[[:space:]]*:[[:space:]]*"?true' "$body"; then
        ZONE_UPDATE_JSON="${ZONE_UPDATE_JSON%\}},\"vanitydns\":\"true\"}"
      fi
      call PUT "/zone/$name" "$ZONE_UPDATE_JSON"
      ok || fail "update of zone $name failed"
    elif not_found; then
      echo "zone $name not found, creating it"
      call POST "/zone" "$ZONE_CREATE_JSON"
      ok || fail "create of zone $name failed"
    else
      fail "lookup of zone $name failed"
    fi
    echo "ok: zone $name is in the desired state"
    ;;
  delete)
    call DELETE "/zone/$name"
    if not_found; then
      echo "zone $name is already gone"
    else
      ok || fail "delete of zone $name failed"
      echo "ok: zone $name deleted"
    fi
    ;;
esac
