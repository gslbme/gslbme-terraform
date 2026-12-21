# Getting started

## Prerequisites

| Need | Notes |
|---|---|
| GSLB.me account | Sign up at <https://www.gslb.me>. |
| API credentials | Username is the e-mail you registered with. Set/change the **API password** in the web GUI ([docs](https://docs.gslb.me/api-overview/)). |
| Terraform ≥ 1.6 **or** OpenTofu ≥ 1.6 | |
| `bash` and `curl` | Used by the commit helper. On Windows use WSL or Git Bash. |
| `jq` | Only for `scripts/gslbme-commit-all.sh`. |
| A domain you can delegate | Needed for real traffic, not for provisioning. |

## 1. Configure credentials

Never put credentials in files. Use the environment:

```bash
export TF_VAR_gslbme_username='you@example.com'
export TF_VAR_gslbme_password='********'
```

The helper scripts read the same variables (or `GSLBME_USERNAME` / `GSLBME_PASSWORD`).

## 2. Describe your zones

```bash
cp zones.auto.tfvars.example zones.auto.tfvars
```

`zones.auto.tfvars` is loaded automatically and is meant to be committed: it *is* your infrastructure definition.
Look up IDs for health checks and alerts in your account:

```bash
scripts/gslbme-reference.sh checks       # ids for check_ids
scripts/gslbme-reference.sh alerts       # ids for alert_ids
scripts/gslbme-reference.sh algorithms   # valid algorithm tags
```

## 3. Remote state (recommended)

```bash
cp backend.tf.example backend.tf   # edit bucket/key/region
```

State records which GSLB.me objects Terraform owns. Losing it means Terraform will try to re-create objects
that already exist (the API answers `Zone already exists`). Use a backend with locking.
For a quick local experiment you can skip this step.

## 4. Plan and apply

```bash
terraform init
terraform plan
make apply
```

`make apply` runs `terraform apply` and then commits every geohost. With the default `auto_commit = true`
the commit also happens inside the apply; the extra pass is idempotent and publishes target removals
([why](operations.md#commit-semantics)).

## 5. Delegate the domain

Zones answer authoritatively only once the registrar points at GSLB.me:

```bash
terraform output nameservers     # ns1.gslb.me, ns2.gslb.me
```

Set those as the NS records for the domain at your registrar. Verify:

```bash
dig +short NS example.com
dig +short www.example.com @ns1.gslb.me
```

## 6. Tear down

```bash
terraform destroy
```

Geohosts are deleted immediately by the API (no commit), so destroying removes them from DNS right away.
