#!/usr/bin/env bash
# End-to-end lifecycle test against the local mock API (no GSLB.me account needed):
# apply -> verify -> update -> remove a target -> commit-all -> statistics -> destroy,
# then adoption of an existing zone and the error paths of the zone helper.
#
#   tests/e2e.sh                 # uses terraform or tofu from PATH
#   TF_BIN=/path/to/tofu tests/e2e.sh
#
# Requires: python3, openssl, curl, jq.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tf=${TF_BIN:-$(command -v terraform || command -v tofu)}
work=$(mktemp -d)
port=${MOCK_PORT:-18443}
pids=()
cleanup() { for p in "${pids[@]:-}"; do kill "$p" 2>/dev/null || true; done; rm -rf "$work"; }
trap cleanup EXIT

openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" \
  -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null

python3 "$root/tests/mock-api/server.py" --port "$port" --cert "$work/cert.pem" --key "$work/key.pem" \
  --log "$work/requests.log" >"$work/server.out" 2>&1 &
pids+=($!)
for _ in $(seq 1 50); do grep -q listening "$work/server.out" 2>/dev/null && break; sleep 0.1; done

export SSL_CERT_FILE="$work/cert.pem" CURL_CA_BUNDLE="$work/cert.pem" NO_PROXY=localhost,127.0.0.1 no_proxy=localhost,127.0.0.1
export TF_VAR_gslbme_username="tester@example.com" TF_VAR_gslbme_password="not-a-real-password"
export TF_VAR_api_url="https://localhost:$port/3.0"
export TF_DATA_DIR="$work/.terraform"
export TF_IN_AUTOMATION=1
# Keep state out of the repo for every command that reads or writes it.
for cmd in plan apply destroy output; do
  export "TF_CLI_ARGS_$cmd=-state=$work/terraform.tfstate"
done

step() { printf '\n==> %s\n' "$*"; }
fail() { echo "FAIL: $*" >&2; echo "--- request log ---" >&2; cat "$work/requests.log" >&2; exit 1; }
reqs() { jq -r '"\(.method) \(.path)"' "$work/requests.log"; }
# has "<METHOD> <path>": true if that exact request was logged (no pipe, so no SIGPIPE race under pipefail).
has() { grep -qxF -- "$1" < <(reqs); }

cd "$root"
"$tf" init -input=false >/dev/null

cat >"$work/v1.tfvars" <<'TFV'
zones = {
  "example.com" = {
    contact_email = "hostmaster@example.com"
    geohosts = {
      www = {
        algorithm = "geolb.weighted"
        targets = {
          "192.0.2.10" = { weight = 70 }
          "192.0.2.11" = { weight = 30 }
        }
      }
    }
  }
}
TFV

step "apply (create zone, geohost, 2 targets, commit)"
"$tf" apply -input=false -auto-approve -var-file="$work/v1.tfvars" >"$work/apply1.out" 2>&1 || { cat "$work/apply1.out"; fail "apply 1"; }
has 'POST /3.0/zone' || fail "zone not created"
has 'POST /3.0/geohost/example.com' || fail "geohost not created"
has 'POST /3.0/target/www.example.com' || fail "targets not created"
has 'POST /3.0/commit/geohost/www.example.com' || fail "geohost not committed"
# ordering: zone < geohost < target < commit
order=$(reqs | grep -n -E '^POST /3.0/(zone|geohost/|target/|commit/)' | cut -d: -f2 | sed -E 's#(/3.0/[a-z]+).*#\1#' | uniq | tr '\n' ' ')
[[ "$order" == *"/3.0/zone"*"/3.0/geohost"*"/3.0/target"*"/3.0/commit"* ]] || fail "unexpected create order: $order"

step "second plan must be a no-op"
"$tf" plan -input=false -detailed-exitcode -var-file="$work/v1.tfvars" >/dev/null || fail "plan not empty after apply (exit $?)"

step "update: change TTL and weights"
sed -e 's/weight = 70/weight = 60/' -e 's/weight = 30/weight = 40/' "$work/v1.tfvars" >"$work/v2.tfvars"
sed -i 's/algorithm = "geolb.weighted"/algorithm = "geolb.weighted"\n        ttl = 120/' "$work/v2.tfvars"
: >"$work/requests.log"
"$tf" apply -input=false -auto-approve -var-file="$work/v2.tfvars" >"$work/apply2.out" 2>&1 || { cat "$work/apply2.out"; fail "apply 2"; }
has 'PUT /3.0/geohost/www.example.com' || fail "geohost not updated"
has 'PUT /3.0/target/www.example.com/192.0.2.10' || fail "target not updated"
has 'POST /3.0/commit/geohost/www.example.com' || fail "update not committed"
jq -e 'select(.method=="PUT" and (.path|test("/geohost/")) ) | .body | (has("name")|not) and .ttl=="120"' "$work/requests.log" >/dev/null || fail "geohost PUT body wrong"

step "remove a target, then publish with commit-all"
cat >"$work/v3.tfvars" <<'TFV'
zones = {
  "example.com" = {
    contact_email = "hostmaster@example.com"
    geohosts = {
      www = {
        algorithm = "geolb.weighted"
        ttl       = 120
        targets   = { "192.0.2.10" = { weight = 99 } }
      }
    }
  }
}
TFV
: >"$work/requests.log"
"$tf" apply -input=false -auto-approve -var-file="$work/v3.tfvars" >"$work/apply3.out" 2>&1 || { cat "$work/apply3.out"; fail "apply 3"; }
has 'DELETE /3.0/target/www.example.com/192.0.2.11' || fail "target not deleted"
: >"$work/requests.log"
TF_BIN="$tf" "$root/scripts/gslbme-commit-all.sh" >"$work/commit-all.out" 2>&1 || { cat "$work/commit-all.out"; fail "commit-all"; }
has 'POST /3.0/commit/geohost/www.example.com' || fail "commit-all did not commit the geohost"

step "statistics script"
"$root/scripts/gslbme-stats.sh" zones | jq -e '.zones[0].zoneName == "example.com"' >/dev/null || fail "zones statistics"
"$root/scripts/gslbme-stats.sh" geohosts www.example.com | jq -e '.geohostName == "www.example.com"' >/dev/null || fail "geohost statistics"
if "$root/scripts/gslbme-stats.sh" zones missing.example >"$work/stats.out" 2>&1; then fail "statistics of a missing zone must fail"; fi
grep -q 'Zone not found' "$work/stats.out" || fail "statistics error must show the API message"
if TF_VAR_api_url="https://localhost:$port/2.0" "$root/scripts/gslbme-stats.sh" zones 2>/dev/null; then fail "statistics must refuse the API 2.0"; fi

step "out-of-band deletion of the geohost: documented recovery path (docs/operations.md)"
curl --silent --fail --user "$TF_VAR_gslbme_username:$TF_VAR_gslbme_password" --request DELETE \
  "$TF_VAR_api_url/geohost/www.example.com" >/dev/null || fail "could not delete geohost out-of-band"
set +e
"$tf" plan -input=false -detailed-exitcode -var-file="$work/v3.tfvars" >"$work/drift.out" 2>&1
drift_rc=$?
set -e
if [[ "$drift_rc" -eq 1 ]]; then
  # restapi provider 3.0.0 errors on objects that vanished (HTTP 404) instead of planning a re-create.
  echo "plan failed as documented; forgetting the geohost from state and re-applying"
  "$tf" state rm -state="$work/terraform.tfstate" 'module.geohost["www.example.com"]' >/dev/null
elif [[ "$drift_rc" -ne 2 ]]; then
  fail "expected plan to fail (1) or show drift (2), got $drift_rc"
fi
"$tf" apply -input=false -auto-approve -var-file="$work/v3.tfvars" >"$work/heal.out" 2>&1 || { cat "$work/heal.out"; fail "re-apply after out-of-band deletion"; }
has 'POST /3.0/geohost/example.com' || fail "geohost was not recreated"
"$tf" plan -input=false -detailed-exitcode -var-file="$work/v3.tfvars" >/dev/null || fail "plan not empty after recovery"

step "destroy"
: >"$work/requests.log"
"$tf" destroy -input=false -auto-approve -var-file="$work/v3.tfvars" >"$work/destroy.out" 2>&1 || { cat "$work/destroy.out"; fail "destroy"; }
has 'DELETE /3.0/zone/example.com' || fail "zone not deleted"
d_gh=$(reqs | grep -n 'DELETE /3.0/geohost/' | cut -d: -f1)
d_z=$(reqs | grep -n 'DELETE /3.0/zone/' | cut -d: -f1)
[[ "$d_gh" -lt "$d_z" ]] || fail "geohost must be deleted before its zone"

step "adopting a zone keeps its vanity DNS setting unless vanity_dns is set"
api() { curl --silent --fail-with-body --user "$TF_VAR_gslbme_username:$TF_VAR_gslbme_password" --header 'Content-Type: application/json' "$@"; }
vanity() { api "$TF_VAR_api_url/zone/vanity.example" | jq -r .zone.vanitydns; }
api --data '{"name":"vanity.example","contactemail":"old@example.com","active":"true","ttl":"3600","vanitydns":"true"}' \
  "$TF_VAR_api_url/zone" >/dev/null || fail "could not create the zone out-of-band"
echo 'zones = { "vanity.example" = { contact_email = "new@example.com" } }' >"$work/v4.tfvars"
"$tf" apply -input=false -auto-approve -var-file="$work/v4.tfvars" >"$work/apply4.out" 2>&1 || { cat "$work/apply4.out"; fail "apply 4"; }
has 'PUT /3.0/zone/vanity.example' || fail "existing zone not updated"
[[ "$(vanity)" == true ]] || fail "adopting the zone switched vanity DNS off"
echo 'zones = { "vanity.example" = { contact_email = "new@example.com", vanity_dns = false } }' >"$work/v5.tfvars"
"$tf" apply -input=false -auto-approve -var-file="$work/v5.tfvars" >"$work/apply5.out" 2>&1 || { cat "$work/apply5.out"; fail "apply 5"; }
[[ "$(vanity)" == false ]] || fail "vanity_dns = false not applied"

step "zone helper: errors are reported as what they are"
zone_sh="$root/modules/zone/files/zone.sh"
if GSLBME_API_URL="https://localhost:$port/wrong" "$zone_sh" delete vanity.example >"$work/err.out" 2>&1; then
  fail "a 404 from a wrong api_url must not count as 'already gone'"
fi
"$zone_sh" delete missing.example >/dev/null || fail "deleting a missing zone must succeed"
if GSLBME_PASSWORD=wrong "$zone_sh" delete vanity.example >"$work/err.out" 2>&1; then fail "wrong password accepted"; fi
grep -q 'authentication failed' "$work/err.out" || fail "401 not reported as an authentication failure"
"$tf" destroy -input=false -auto-approve -var-file="$work/v5.tfvars" >"$work/destroy2.out" 2>&1 || { cat "$work/destroy2.out"; fail "destroy 2"; }
has 'DELETE /3.0/zone/vanity.example' || fail "adopted zone not deleted"

echo
echo "e2e: all checks passed"
