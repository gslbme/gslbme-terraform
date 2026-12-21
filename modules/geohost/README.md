# modules/geohost

Manages one GSLB.me geohost, its targets, and the commit that publishes them.
The zone must already exist (the root module orders this with `depends_on`).

```hcl
module "geohost" {
  source = "./modules/geohost"

  zone_name = "example.com"
  name      = "www"
  algorithm = "geolb.weighted"
  ttl       = 60

  targets = {
    "192.0.2.10" = { weight = 70, check_ids = ["29"], required_checks = 1 }
    "192.0.2.11" = { weight = 30, check_ids = ["29"], required_checks = 1 }
  }

  api_url  = "https://api.gslb.me/2.0"
  username = var.gslbme_username
  password = var.gslbme_password
}
```

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `zone_name` | Zone the geohost lives in. | `string` | n/a | yes |
| `name` | Geohost name relative to the zone. | `string` | n/a | yes |
| `targets` | Map of target address => settings (`active`, `alias`, `priority`, `weight`, `schedule`, `required_checks`, `check_ids`). At least one. | `map(object)` | n/a | yes |
| `active` | Whether the geohost is served. | `bool` | `true` | no |
| `ttl` | TTL of DNS answers (seconds). | `number` | `60` | no |
| `algorithm` | Balancing algorithm tag. | `string` | `"geolb.roundrobin"` | no |
| `replies` | Addresses per DNS reply. | `number` | `1` | no |
| `alert_ids` | Alert ids to notify. | `list(string)` | `[]` | no |
| `cdn` | Optional CDN offload object. | `object` | `null` | no |
| `auto_commit` | Commit after changes. | `bool` | `true` | no |
| `api_url` | API base URL (commit step). | `string` | `"https://api.gslb.me/2.0"` | no |
| `username` / `password` | Credentials for the commit step. | `string` | `null` | no |
| `commit_script_path` | Override the commit helper path. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `fqdn` | `<name>.<zone>`. |
| `target_addresses` | Sorted target addresses. |
| `payload_hash` | Changes whenever a commit is needed. |

<!-- Regenerate the tables with `make docs` if you change variables or outputs. -->
