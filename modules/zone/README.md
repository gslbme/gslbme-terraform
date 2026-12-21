# modules/zone

Creates and manages one GSLB.me zone (domain) through `POST /zone`,
`PUT /zone/{zone}` and `DELETE /zone/{zone}`.

Zones are live immediately; no commit step is needed (unlike geohosts and records).

Create is an upsert: if the zone already exists in GSLB.me it is updated in place instead of failing with
`Zone already exists`. The module shells out to `files/zone.sh` (bash + curl). Destroying the zone needs
`TF_VAR_gslbme_username` / `TF_VAR_gslbme_password` in the environment, because destroy provisioners cannot read variables.

```hcl
module "zone" {
  source = "./modules/zone"

  name          = "example.com"
  contact_email = "hostmaster@example.com"
  ttl           = 3600
}
```

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `name` | Zone (domain) name, lower-case, no trailing dot. | `string` | n/a | yes |
| `contact_email` | Zone contact e-mail (SOA postmaster). | `string` | n/a | yes |
| `ttl` | Default zone TTL in seconds (5-86400). | `number` | `3600` | no |
| `active` | Whether the zone is served. | `bool` | `true` | no |
| `vanity_dns` | Use vanity name servers. Null: off for a new zone, unchanged for an existing one. | `bool` | `null` | no |
| `api_url` | GSLB.me API base URL. | `string` | `https://api.gslb.me/3.0` | no |
| `username` / `password` | API credentials for the helper script. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `name` | Zone name. |
| `id` | Zone id (equals the zone name). |

<!-- Regenerate with `make docs` if you change variables or outputs. -->
