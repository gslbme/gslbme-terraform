# API mapping

Base URL `https://api.gslb.me/3.0`, HTTP Basic auth, `Accept: application/json`.
Reference: <https://docs.gslb.me/>. All values are sent as JSON **strings**, as in the vendor examples.

| Operation | Resource | Request | Body (abridged) |
|---|---|---|---|
| Create zone | `zone` | `POST /zone` | `name, contactemail, active, ttl`, and `vanitydns` if set |
| Update zone | `zone` | `PUT /zone/{zone}` | `contactemail, active, ttl, vanitydns` |
| Read zone | `zone` | `GET /zone/{zone}` | |
| Delete zone | `zone` | `DELETE /zone/{zone}` | |
| Create geohost | `geohost` | `POST /geohost/{zone}` | `name, active, alerts[], howmanyreplies, lbalgorithm, ttl, cdn_*` |
| Update geohost | `geohost` | `PUT /geohost/{name}.{zone}` | same, without `name` |
| Read / delete geohost | `geohost` | `GET` / `DELETE /geohost/{name}.{zone}` | |
| Create target | `target` | `POST /target/{name}.{zone}` | `address, active, alias, priority, weight, schedule, requiredchecks, checks[]` |
| Update target | `target` | `PUT /target/{name}.{zone}/{address}` | same, with `newname` (= the address) instead of `address` |
| Read / delete target | `target` | `GET` / `DELETE /target/{name}.{zone}/{address}` | |
| Commit | `terraform_data.commit` | `POST /commit/geohost/{name}.{zone}` | none |

Not used by the modules (but wrapped by `scripts/gslbme-reference.sh`): `GET /utils/checks`, `/utils/alerts`,
`/utils/lbalgorithms`, `/utils/countries`; and by `scripts/gslbme-stats.sh`: `GET /statistics/zones`, `/statistics/zone/{zone}`,
`/statistics/geohosts`, `/statistics/geohost/{geohost}`. Not covered at all: records (`/record/{zone}`), reporting,
Prometheus endpoints (`/prometheus/zones`, `/prometheus/geohosts`: point your Prometheus server at them).

## How the `restapi` provider is configured

| Setting | Why |
|---|---|
| `object_id` = zone name / geohost FQDN / target address | The create calls return only `{"message":"Done"}`, no id, so the id is supplied explicitly. |
| `path`, `read_path`, `update_path`, `destroy_path` | Create posts to a collection (`/geohost/{zone}`) but read/update/delete address the object (`/geohost/{fqdn}`); the `{id}` placeholder is substituted. |
| `update_data` | `PUT` bodies must omit `name` / `address`. |
| `ignore_server_additions` + `ignore_changes_to` | GET responses are shaped differently from POST bodies, so value comparison can't work; see [architecture](architecture.md#why-no-drift-detection). |
