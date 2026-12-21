# Operations

## Everyday changes

Edit `zones.auto.tfvars`, `terraform plan`, review, `make apply`. Typical changes and what they do:

| Change | Result |
|---|---|
| Edit zone TTL / contact / active | In-place `PUT /zone/…`, live immediately |
| Edit geohost fields | In-place `PUT /geohost/…`, then commit |
| Add a target | `POST /target/…`, then commit |
| Edit a target (weight, checks…) | In-place `PUT /target/…`, then commit |
| Change a target's address (its map key) | Delete old + create new, then commit |
| Remove a target / geohost | `DELETE`; geohost deletion is immediate, target deletion needs a commit |
| Rename a zone or geohost | Delete + create (new key) |

## Always apply serially

The API does not reliably handle concurrent writes to the same geohost: with several targets, Terraform's
default parallelism (10) made one `POST /target/...` fail with a 5xx while its siblings succeeded. Use
`make apply` (it passes `-parallelism=1`), or `terraform apply -parallelism=1`, or
`export TF_CLI_ARGS_apply=-parallelism=1`. The same applies to `terraform destroy`.

## After a failed apply

The provider only reports `giving up after 1 attempt(s)` for a 5xx, and the API may have stored the object
anyway. Check before re-applying, otherwise the retry can fail with `already exists` (HTTP 403, returncode 6):

```bash
curl -si -u "$TF_VAR_gslbme_username:$TF_VAR_gslbme_password" \
  https://api.gslb.me/3.0/target/<geohost>.<zone>/<address>
```

HTTP 200 means it exists: `terraform import` it (see below) or delete it in the GUI/API and re-apply. HTTP 404
means it does not: just re-apply (serially). To see the real error body, replay the create with `curl -i`.

## Commit semantics

`auto_commit = true` (default) commits each changed geohost inside the apply. Because Terraform can order a
*target removal* after that commit, always follow an apply with `make commit-all` (idempotent). `make apply`
and the Apply workflow already do. To make publishing a separate, deliberate step, set `auto_commit = false` and
run `make commit-all` yourself.

## Drift and recovery

Value drift (someone edits a geohost in the GUI) is **not detected**; your next change to that object overwrites it.

An object **deleted outside Terraform** is a different case. With `restapi` 3.0.0, refreshing an object that
now returns HTTP 404 leaves it in state with empty data, and `plan` fails with
`Error Parsing Plan Data` or `Invalid JSON String Value`. Recovery:

```bash
terraform state rm 'module.geohost["www.example.com"]'     # forget the whole geohost incl. targets
terraform apply                                            # re-creates and commits it
```

For a deleted zone: `terraform state rm 'module.zone["example.com"]'` and, because its geohosts are gone too,
also `module.geohost[...]` for each geohost in it. `tests/e2e.sh` exercises this path.

## Adopting existing objects (`import`)

Zones need no import: an existing zone is adopted and updated automatically on apply (and deleted on destroy, like any managed zone).
Deleting a zone deletes **everything** in it, including records and geohosts that Terraform does not manage.
Geohosts and targets that already exist in GSLB.me can be brought under management without re-creating them. Write the
matching configuration first, then import each object using `<path>/<id>`:

```bash
terraform import 'module.geohost["www.example.com"].restapi_object.geohost'              /geohost/www.example.com
terraform import 'module.geohost["www.example.com"].restapi_object.target["192.0.2.10"]' /target/www.example.com/192.0.2.10
terraform plan
```

After import, `plan` shows **in-place updates** for every imported object. That is expected: the apply pushes
*your configuration* over the remote values. Read the plan as "these will be overwritten", and fix the configuration
first if the remote values are the ones you want to keep. Imported `terraform_data.commit` resources don't exist;
the first apply creates them and commits.

## State

Use a remote backend with locking (`backend.tf.example`). State holds object ids and the request bodies, no
credentials. Do not edit it by hand except for `state rm` as above.

## Upgrades

- **Provider**: pinned `~> 3.0`. After `terraform init -upgrade`, commit the updated `.terraform.lock.hcl`
  (this repo ships none: run `terraform init` once and commit the generated file) and run `make check`.
- **This repo**: read `CHANGELOG.md`. Changes that rename resources will include `moved` blocks.

## Upgrading to 3.0 (API 3.0)

The configuration calls of the API 3.0 take the same payloads as 2.0, so your `zones` variable normally stays as it is.

1. If you set `api_url`, `TF_VAR_api_url` or `GSLBME_API_URL` to `https://api.gslb.me/2.0`, change it to
   `https://api.gslb.me/3.0`. Otherwise the new default applies.
2. Run `terraform plan`. Expect one in-place change per zone, on `terraform_data.zone` (the stored API URL).
   Applying it changes nothing in GSLB.me.
3. If the plan fails validation, a value is outside the range the API accepts (for example a target `weight` of 100).
   The API would have refused it during apply.
4. Zones with vanity DNS: earlier versions switched it **off** whenever they updated the zone. Check yours, and set
   `vanity_dns = true` to turn it back on.

## Statistics

```bash
scripts/gslbme-stats.sh zones                      # every zone, or: zones example.com
scripts/gslbme-stats.sh geohosts www.example.com   # one geohost, or all without a name
```

Statistics are a script and not a data source because the counters change all the time: every plan would show a difference.
For continuous monitoring, let Prometheus scrape `https://api.gslb.me/3.0/prometheus/zones` and `/geohosts`
(HTTP Basic auth, at most one call every 300 seconds per endpoint).

## CI/CD

`.github/workflows/ci.yml` runs on every PR for both Terraform and OpenTofu. `plan.yml` and `apply.yml` are
opt-in: set repository variable `GSLBME_CD_ENABLED=true`, commit a `backend.tf`, add secrets `GSLBME_USERNAME` and
`GSLBME_PASSWORD`, and create a GitHub Environment named `production` with required reviewers. The apply job
runs `terraform apply` then `scripts/gslbme-commit-all.sh`.

## Verifying CRUD against the live API

`make e2e` only proves the wiring against the local mock. To check a real account, use a throw-away zone
(for example `tf-smoke.<your-domain>`) and the credentials in `TF_VAR_gslbme_*`:

1. **Create** - `terraform apply`; then `terraform plan -detailed-exitcode` must exit 0.
2. **Read** - `curl -u "$USER:$PASS" https://api.gslb.me/3.0/zone/<zone>` and `/geohost/<name>.<zone>` return the objects.
3. **Update** - change a TTL and a target weight, `terraform apply`; confirm the `PUT`s succeed and the new values are returned.
4. **Delete a target** - remove one target, `terraform apply`, then `make commit-all`.
5. **Destroy** - `terraform destroy`; the geohost must be deleted before the zone.

Record any deviation in the "Assumptions" list in [architecture](architecture.md#assumptions-to-confirm-on-your-first-real-apply).
