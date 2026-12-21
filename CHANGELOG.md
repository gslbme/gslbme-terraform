# Changelog

All notable changes are documented here. Format based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [3.0.0]

The modules now use the GSLB.me REST API 3.0. The version number follows the API version.
See [Upgrading to 3.0](docs/operations.md#upgrading-to-30-api-30).

### Added
- `scripts/gslbme-stats.sh`: statistics of one zone or geohost, or of all of them. It needs the API 3.0.
- `vanity_dns` on zones.

### Changed
- The default `api_url` is `https://api.gslb.me/3.0`. The API 2.0 still works if you set `api_url`, except for the statistics.
- Values that the API refuses now fail at plan time: geohost `ttl` below 15, `replies` above 16,
  `cdn.offload_percentage` 0, `priority`, `weight` or `schedule` out of range, IPv6 or malformed target addresses and aliases.
- The mock API follows the API 3.0 source: value ranges, 401 answers, vanity DNS, zone deletion, statistics.
- `make shellcheck` also covers the zone helper.
- `tests/mock-api/server.py` now enforces the rules the real API was observed to apply: all `cdn_*`
  fields on geohost POST/PUT, all target fields on target POST/PUT, `requiredchecks` in 1-9999, and
  `newname` on target PUT (HTTP 500 without it). The three bugs fixed above are therefore caught by
  `make e2e` instead of only by a live account.
- Comment in the root `main.tf` no longer claims the name servers are read from the API; they are a
  fixed list.

### Fixed
- Updating a zone, or adopting an existing one, silently switched its vanity DNS off. The setting is now kept unless you set `vanity_dns`.
- Destroying a zone with a wrong `api_url` reported success (`already gone`) and dropped it from the state. A 404 that does
  not come from the API is now an error.
- The zone and commit helpers say so when the credentials are wrong (401).
- Zones are now create-or-update: an existing zone is adopted and updated in place instead of failing with
  `Zone already exists`. The zone is now `terraform_data` instead of `restapi_object`; a zone already in state needs
  `terraform state rm 'module.zone["<zone>"].restapi_object.zone'` once, the next apply adopts it.
- Geohost create failed with `'cdn_cname' not found`: the `cdn_*` fields are now always sent
  (offload disabled when no `cdn` block is set).
- Target create failed with `'alias' not found`: `alias`, `priority`, `weight`, `schedule` and
  `requiredchecks` are now always sent, with defaults (alias = address, priority 1, weight 1,
  schedule 60, required checks = number of attached checks, at least 1). `required_checks`
  is validated to 1-9999, the API's range.
- Target update (PUT) failed with a server error: the body now includes `newname`, as the API
  documents.

- Geohost create failed with `Invalid CDN CNAME`: without a `cdn` block the module now sends the
  placeholder CNAME `unused.example.com` (offload disabled, 100%) instead of an empty string, and
  `cdn.cname` is validated to be non-empty. Default `cdn.offload_percentage` is now 100.
- Target create failed intermittently with `POST .../target/... giving up after 1 attempt(s)` when a
  geohost had several targets: Terraform created them in parallel and the API failed one of the
  concurrent writes to the same geohost. `make apply` and the Apply workflow now run with
  `-parallelism=1`.

## [0.1.0] - 2026-12-10

### Added
- Root module that provisions GSLB.me zones, geohosts and geohost targets from one
  `zones` variable
- `modules/zone` and `modules/geohost` (geohost + targets + commit step).
- Input validation: zone/geohost naming, TTL ranges, algorithm tag format, weighted and
  priority algorithms require weights/priorities, at least one target per geohost.
- Helper scripts: commit one or all geohosts, list check/alert/algorithm/country reference data.
- Plan-only unit tests (mocked provider) and an end-to-end lifecycle test against a local
  mock of the GSLB.me API.
- CI (Terraform and OpenTofu), opt-in plan/apply workflows, Dependabot, documentation.

### Known limitations
- Zone records (A, TXT, MX, ...) are not managed yet.
- Georouting country/region assignment is not part of the documented target API and is not managed.
- Drift in field values is not detected; see `docs/operations.md`.
- Live behaviour is only partly verified; see "Assumptions" in `docs/architecture.md`. The 0.1.0 code was
  corrected after first live runs (see Unreleased), but a full create/read/update/delete cycle against
  api.gslb.me has not been recorded in this repository yet.
