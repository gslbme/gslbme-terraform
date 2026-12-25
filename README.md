# gslbme-terraform

Provision [GSLB.me](https://www.gslb.me) **zones**, **geohosts** and **geohost targets** as code, with Terraform or OpenTofu.

This repo drives the [GSLB.me REST API v3.0](https://docs.gslb.me/) and wraps that in a small,
validated, declarative interface: you describe zones and geohosts in one
variable, and the modules take care of API paths, payload shapes, ordering and the commit step.

> **Upgrading from an API 2.0 version?** See [Upgrading to 3.0](docs/operations.md#upgrading-to-30-api-30).

## Features

- One `zones` variable describes everything: zones, geohosts, targets, health checks, alerts, CDN offload.
- Strong input validation with clear error messages (names, TTL ranges, weighted/priority requirements).
- Handles GSLB.me's **commit** model: geohosts are committed automatically after changes (or on demand with `make commit-all`).
- Correct ordering on create and destroy: zone → geohost → targets → commit; the reverse on destroy.
- Works with Terraform ≥ 1.6 and OpenTofu ≥ 1.6.
- CI for both tools, opt-in plan/apply pipelines with approval gate, Dependabot.
- `scripts/gslbme-stats.sh` prints the API 3.0 query statistics of your zones and geohosts.
- Self-contained test suite: no GSLB.me account needed to run `make check`.

## How it fits together

```mermaid
flowchart LR
  V["zones variable<br/>(zones.auto.tfvars)"] --> R[root module]
  R --> Z["module.zone<br/>POST /zone"]
  R --> G["module.geohost<br/>POST /geohost/{zone}"]
  G --> T["targets<br/>POST /target/{geohost}"]
  T --> C["commit<br/>POST /commit/geohost/{geohost}"]
  Z -. must exist first .-> G
```

## Quick start

```bash
git clone https://github.com/gslbme/gslbme-terraform gslbme-terraform && cd gslbme-terraform

# 1. credentials: API username (your e-mail) and the API password set in the GSLB.me GUI
export TF_VAR_gslbme_username='you@example.com'
export TF_VAR_gslbme_password='********'

# 2. describe what you want
cp zones.auto.tfvars.example zones.auto.tfvars   # edit it
cp backend.tf.example backend.tf                 # remote state, strongly recommended

# 3. go
terraform init
terraform plan
make apply          # = terraform apply + commit every geohost
```

Then delegate your domain to the name servers shown in the `nameservers` output
(`ns1.gslb.me`, `ns2.gslb.me`) at your registrar. Full walkthrough:
[docs/getting-started.md](docs/getting-started.md).

## Example

```hcl
zones = {
  "example.com" = {
    contact_email = "hostmaster@example.com"

    geohosts = {
      api = {
        algorithm = "geolb.weighted"
        ttl       = 30
        alert_ids = ["34"]

        targets = {
          "198.51.100.10" = { weight = 90, required_checks = 1, check_ids = ["29"] }
          "198.51.100.20" = { weight = 10, required_checks = 1, check_ids = ["29"] }
        }
      }
    }
  }
}
```

More in [`examples/`](examples/): `basic`, `weighted-canary`, `priority-failover`.
Try one without touching your config: `terraform plan -var-file=examples/basic.tfvars`.

## What gets created

| You declare | Terraform resource | GSLB.me API |
|---|---|---|
| a zone | `terraform_data.upsert` + `terraform_data.zone` (curl helper, create-or-update) | `GET/POST /zone`, `PUT/DELETE /zone/{zone}` |
| a geohost | `restapi_object.geohost` | `POST /geohost/{zone}`, `PUT/DELETE /geohost/{name}.{zone}` |
| a target | `restapi_object.target` | `POST /target/{geohost}`, `PUT/DELETE /target/{geohost}/{address}` |
| publishing | `terraform_data.commit` | `POST /commit/geohost/{geohost}` |

Details: [docs/api-mapping.md](docs/api-mapping.md).

## Commands

Run `make help`. The important ones: `make plan`, `make apply`, `make commit-all`, and `make check`
(format, validate, unit tests, shellcheck, tflint and the end-to-end lifecycle test; needs
`terraform` or `tofu`, `tflint`, `shellcheck`, `jq`, `python3`, `openssl`, `curl`).

## Limitations (read before relying on it)

- **Records** (A, MX, TXT, ...) in a zone are **not managed**: the API identifies them by server-assigned IDs,
  which doesn't map cleanly onto Terraform. Manage them in the GSLB.me GUI/API alongside this repo.
- **Georouting** country/region assignment isn't part of the documented target API, so it isn't managed
  (`geolb.georouting` can be selected, the mapping must be done in the GUI).
- **Drift in values isn't detected.** The API's GET responses don't match the POST shape, so Terraform treats
  your configuration as the source of truth and re-applies on config changes. Out-of-band *deletions* need a
  manual `state rm` ([docs/operations.md](docs/operations.md#drift-and-recovery)).
- Removing a target is only published by the next commit; CI and `make apply` do that for you.

## Documentation

| | |
|---|---|
| [Getting started](docs/getting-started.md) | Account, credentials, first apply, DNS delegation, teardown |
| [Configuration reference](docs/configuration.md) | Every field, defaults, algorithms, patterns |
| [Architecture](docs/architecture.md) | Design, id strategy, commit model, assumptions |
| [API mapping](docs/api-mapping.md) | Exactly which HTTP calls each resource makes |
| [Operations](docs/operations.md) | Day-2: commits, drift, import, state, upgrades, CI/CD |
| [Troubleshooting](docs/troubleshooting.md) | Errors and fixes |
| [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md) | |

## License

Apache License, Version 2.0 — see [LICENSE](/LICENSE)
