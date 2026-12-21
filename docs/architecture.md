# Architecture

## Layout

```
root module (main.tf)
├── module.zone["example.com"]            modules/zone
│     └── terraform_data.upsert / terraform_data.zone   (create-or-update, adopts existing zones)
└── module.geohost["www.example.com"]     modules/geohost
      ├── restapi_object.geohost
      ├── restapi_object.target["192.0.2.10"], …
      └── terraform_data.commit            (runs files/commit.sh)
```

The root flattens `zones.<z>.geohosts.<g>` into one map keyed `g.z`, so each geohost is one module instance
and the same geohost name can exist in several zones. `module.geohost` has `depends_on = [module.zone]`.

## Apply sequence

```mermaid
sequenceDiagram
  participant TF as Terraform
  participant API as api.gslb.me/3.0
  TF->>API: POST /zone (live immediately)
  TF->>API: POST /geohost/{zone}
  TF->>API: POST /target/{geohost} (one per target)
  TF->>API: POST /commit/geohost/{geohost}
  Note over TF,API: destroy runs the reverse: targets, geohost, zone
```

## Identity strategy

The API's create calls return no id and every object is addressed by a natural key:
zone name, `name.zone`, and target address. Each `restapi_object` therefore sets `object_id` to that key.
Consequences: renaming something (zone, geohost, target address) is a replace, never an in-place rename.

## Commit semantics

Geohost and target changes are staged by the API and become active only after
`POST /commit/geohost/{fqdn}`. `terraform_data.commit` re-runs whenever a hash of the geohost + target
payloads changes. Terraform orders the removal of a deleted target *after* updates of resources that
referenced it, so on a pure target removal the in-apply commit can run before the delete. The remedy is
`make commit-all` / `scripts/gslbme-commit-all.sh` after every apply (the Makefile and the Apply workflow do it).
Set `auto_commit = false` to publish only explicitly.

## Why no drift detection

`GET /zone/{zone}` nests its fields under `"zone"` and returns numbers as strings. The provider's built-in
comparison of your `data` against the response therefore never matches: with comparison on, every plan shows a
change. (The alternative setting `ignore_all_server_changes` was tried and makes provider 3.0.0 fail with
"inconsistent result after apply" on in-place updates.) The repo uses `ignore_server_additions` plus
`ignore_changes_to` for every managed field: Terraform trusts your configuration, applies config changes
as `PUT`s, and does not notice someone editing values in the GUI. A later `apply` after a config change
overwrites such edits for the touched object.

## Secrets

Credentials are provider arguments and are not stored in state. `data` bodies contain no secrets. The commit
helper receives credentials via environment and hands them to `curl` on stdin, so they don't appear in `ps`.
Debug logging (`TF_LOG=DEBUG`) prints the `Authorization` header; don't enable it in shared logs.

## Assumptions to confirm on your first real apply

The mock in `tests/mock-api/` follows the source of the API 3.0, but it is not the real service. The source
confirms these points, on which the modules rely:

1. `GET /geohost/{fqdn}` and `GET /target/...` return the object **before** it is committed.
2. Deleting the last target of a geohost, or a geohost that still has targets, is allowed.
3. `DELETE /geohost/...` takes effect immediately.
4. `alerts: []` on `PUT` clears the alert list.
5. Numeric fields are accepted as JSON strings.

Not confirmed: that the live service tolerates the request rate set by `rate_limit` (default 5/s), and a full
create/update/delete cycle against `api.gslb.me/3.0` (use a throw-away zone, see
[operations](operations.md#verifying-crud-against-the-live-api)).

If something fails, the error comes straight from the API; see [troubleshooting](troubleshooting.md) and please
open an issue so the modules and this list can be corrected.
