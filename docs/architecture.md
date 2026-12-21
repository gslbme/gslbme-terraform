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
  participant API as api.gslb.me/2.0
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

These come from the public API docs. The mock in `tests/mock-api/` reproduces the behaviour observed so far
(required fields, `newname`, id ranges), but it is not the real service, so confirm the following on a real
account (use a throw-away zone):

1. `GET /geohost/{fqdn}` and `GET /target/...` return the object (HTTP 200) **before** it is committed;
   the provider reads each object right after creating it.
2. Deleting the last target of a geohost, and deleting a geohost that still has targets, is allowed
   (destroy deletes targets first, then the geohost).
3. A geohost removed from a zone with `DELETE` is gone immediately, as documented.
4. `alerts: []` on `PUT` clears the alert list.
5. Sending fields as JSON strings is accepted for numeric fields (it matches every example in the vendor docs).
6. The API tolerates the request rate set by `rate_limit` (default 5/s).

If one of these fails, the error comes straight from the API; see [troubleshooting](troubleshooting.md) and please
open an issue so the modules and this list can be corrected.
