# Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `401` / `Unauthorized` | Wrong username, or you used your login password | Use the e-mail as username and the **API password** from the GUI. |
| `'cdn_cname' not found` (HTTP 400, returncode 3) on geohost create | Older module versions omitted the `cdn_*` fields when no `cdn` block was set; the API requires them | Use the current `modules/geohost`, which always sends them. |
| `'alias' not found` (or another field) on target create | Older module versions omitted unset target fields; the API requires all of them | Use the current `modules/geohost`, which always sends every field with a default. |
| `Invalid required checks, must be between 1 and 9999` | `required_checks` of 0 (older module versions defaulted to 0 with no checks) | Use the current module; it defaults to at least 1. |
| `Invalid CDN CNAME` (HTTP 400, returncode 3) on geohost create | The `cdn_cname` field was empty; the API rejects that even with offload disabled | Use the current `modules/geohost`, which sends the placeholder `unused.example.com` when no `cdn` block is set. If you set a `cdn` block, give `cname` a real, non-empty hostname. |
| `Could not update API object: PUT .../target/... giving up after 1 attempt(s)` | The provider hides the response body of a 5xx. Older module versions sent no `newname` in the target PUT; an unknown check id can also trigger it | Use the current module. To see the real response, replay the call with `curl -i` (see [operations](operations.md)) or run `TF_LOG=DEBUG` and scrub the Authorization header. Verify ids with `scripts/gslbme-reference.sh checks`. |
| `Could not create API object: POST .../target/... giving up after 1 attempt(s)` while other targets of the same geohost were created | Concurrent writes to one geohost: the API fails some of them with a 5xx the provider hides | Apply serially: `make apply`, or `terraform apply -parallelism=1` (or `export TF_CLI_ARGS_apply=-parallelism=1`). Then check whether the failed target was created anyway (see [operations](operations.md#after-a-failed-apply)) before re-running. |
| `Zone already exists` (HTTP 403, returncode 6) on a **zone** | Fixed: zones are create-or-update, an existing zone is adopted and updated in place. Seeing this means you run an older module version | Update the repo. (For targets/geohosts it still means the object exists but is not in state: [import it](operations.md#adopting-existing-objects-import).) |
| `'ttl' invalid, must be between 5 and 86400` | Zone TTL out of range | Fix `ttl`. Validation catches this before the API does. |
| `Error Parsing Plan Data` / `Invalid JSON String Value` on plan | An object was deleted outside Terraform | [`state rm` and re-apply](operations.md#drift-and-recovery). |
| `Provider produced inconsistent result after apply` | You enabled `ignore_all_server_changes` on a resource | Remove it; this repo uses `ignore_server_additions` + `ignore_changes_to` instead. |
| Plan shows changes every run | You removed `ignore_*` settings from a module | Restore them ([why](architecture.md#why-no-drift-detection)). |
| `commit of geohost … failed (HTTP 4xx)` | Geohost missing, or bad credentials in the provisioner environment | Read the printed API message; re-run `make commit-all`. |
| `curl: command not found` / `/bin/bash: not found` during apply | The commit step needs bash + curl | Install them (Windows: WSL / Git Bash) or set `auto_commit = false` and commit elsewhere. |
| Removed a target but it still answers | Deletion not committed yet | `make commit-all`. |
| Names don't resolve | Domain not delegated, or zone `active = false` | Check `dig NS`, delegate to `ns1/ns2.gslb.me`, check `active`. |
| `Too many requests` or timeouts | Rate limiting | Lower `rate_limit`. |
| Wrong/unknown algorithm | Tag not valid for your account | `scripts/gslbme-reference.sh algorithms`. |

Verbose provider logs: `TF_LOG=DEBUG terraform plan` — **they contain the Authorization header**; scrub before sharing.
To inspect the calls without a GSLB.me account, run `tests/e2e.sh` and read the request log it prints on failure.
