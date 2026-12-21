# Configuration reference

All desired state lives in the `zones` variable (a map keyed by zone name). Defaults shown are the
defaults of this repo, not necessarily of the GSLB.me service. The API rejects creates that omit fields
(`'<field>' not found`), so every field it requires is always sent, with the default shown here when you don't set it.

## Connection variables

| Variable | Default | Description |
|---|---|---|
| `gslbme_username` | required | API username (e-mail). Use `TF_VAR_gslbme_username`. |
| `gslbme_password` | required, sensitive | API password. Use `TF_VAR_gslbme_password`. |
| `api_url` | `https://api.gslb.me/3.0` | HTTPS only, no trailing slash. |
| `rate_limit` | `5` | Max requests per second from the provider. |
| `auto_commit` | `true` | Commit geohosts at the end of an apply that changed them. |

## `zones.<name>`

Key: lower-case FQDN without trailing dot (`example.com`).

| Field | Type | Default | API field | Notes |
|---|---|---|---|---|
| `contact_email` | string | required | `contactemail` | Zone contact / SOA postmaster. |
| `ttl` | number | `3600` | `ttl` | 5–86400 (API limit). |
| `active` | bool | `true` | `active` | |
| `vanity_dns` | bool | none | `vanitydns` | Name servers `ns1`/`ns2.<zone>` instead of `ns1`/`ns2.gslb.me`. Unset: off for a new zone, unchanged for an existing one. The `nameservers` output does not reflect it. |
| `geohosts` | map | `{}` | | See below. |

Zone changes take effect immediately; no commit is needed. They also publish any record change still pending in that zone.

## `zones.<name>.geohosts.<geohost>`

Key: name relative to the zone (`www` → `www.example.com`).

| Field | Type | Default | API field | Notes |
|---|---|---|---|---|
| `active` | bool | `true` | `active` | |
| `ttl` | number | `60` | `ttl` | 15–86400 (API limit). TTL of answers. Short TTLs make failover faster. |
| `algorithm` | string | `geolb.roundrobin` | `lbalgorithm` | See [algorithms](#balancing-algorithms). |
| `replies` | number | `1` | `howmanyreplies` | Addresses per DNS reply, 1–16 (API limit). |
| `alert_ids` | list(string) | `[]` | `alerts[].id` | From `gslbme-reference.sh alerts`. Always sent, so removing an id clears it. |
| `cdn` | object | none | `cdn_*` | Always sent (the API requires `cdn_cname` on create); without a block: placeholder CNAME `unused.example.com` (the API rejects an empty one), `offload=false`, 100%. |
| `targets` | map | required, ≥ 1 | | See below. |

`cdn` object: `cname` (required), `minimum_targets` (1), `offload` (false), `offload_percentage` (100, range 1–100).
Without a `cdn` block the geohost is created with CDN offload disabled.

## `…targets.<address>`

Key: the target's IPv4 address or FQDN (the API rejects IPv6 addresses). The address **is** the target's identity in the API,
so changing the key destroys and re-creates the target.

| Field | Type | Default | API field | Notes |
|---|---|---|---|---|
| `active` | bool | `true` | `active` | |
| `alias` | string | the target address | `alias` | Label for the target: letters, digits, `.`, `-`, `_` only. |
| `priority` | number | `1` | `priority` | 1–9999. Only used by `geolb.priority`, which requires you to set it explicitly. |
| `weight` | number | `1` | `weight` | 1–99. Only used by `geolb.weighted`, which requires you to set it explicitly. |
| `schedule` | number | `60` | `schedule` | Seconds between check runs, 5–86400. |
| `required_checks` | number | number of `check_ids`, minimum `1` | `requiredchecks` | How many checks must succeed. The API accepts 1–9999. |
| `check_ids` | list(string) | `[]` | `checks[].id` | From `gslbme-reference.sh checks`. |

## Balancing algorithms

Tags returned by `GET /utils/lbalgorithms` (run `scripts/gslbme-reference.sh algorithms` for your account's list):

| Tag | Meaning (per API) | Extra requirements here |
|---|---|---|
| `geolb.any` | Any available | |
| `geolb.georouting` | Georouting | Country mapping is not managed (see README, limitations) |
| `geolb.priority` | Priority | `priority` on every target |
| `geolb.proximity` | Proximity | |
| `geolb.roundrobin` | Round robin | |
| `geolb.weighted` | Weighted | `weight` on every target |

The module validates only the tag *format* (`geolb.<word>`), so new algorithms added by GSLB.me work without a release.

## Validation rules

Plans fail early with a message when: a zone name isn't a lower-case FQDN; a zone TTL is outside 5–86400; a geohost
name isn't a lower-case label; a geohost has no targets; a weighted/priority geohost has a target without
weight/priority; a target address or alias is not an IPv4 address or FQDN; a geohost or target number is outside the API's range (see the tables above); `api_url` isn't HTTPS.

## Patterns

**Several zones, same geohost name** – fine; geohosts are keyed `name.zone`.

**Splitting configuration** – Terraform does not merge multiple definitions of one variable; the last
`*.auto.tfvars` wins. Keep `zones` in one file, or use separate working directories/workspaces per environment
with `-var-file=envs/prod.tfvars`.

**Reusing the modules** – `modules/zone` and `modules/geohost` can be called from your own root module;
see their READMEs. The geohost module needs `username`/`password` only for the commit step.
