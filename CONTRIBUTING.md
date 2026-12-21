# Contributing

Thanks for helping! Bug reports about real GSLB.me behaviour are especially valuable: see the
[assumptions list](docs/architecture.md#assumptions-to-confirm-on-your-first-real-apply).

## Setup

You need `terraform` **or** `tofu` (≥ 1.6), `tflint`, `shellcheck`, `jq`, `python3`, `openssl`, `curl`.

```bash
make check              # fmt-check, validate, unit tests, shellcheck, tflint, e2e
make check TF=tofu      # force OpenTofu
```

No GSLB.me account or credentials are needed.

## Test layers

| Layer | Where | What it proves |
|---|---|---|
| Validation + plan unit tests | `tests/validation.tftest.hcl` (mocked provider) | Input rules, flattening, outputs |
| End-to-end lifecycle | `tests/e2e.sh` + `tests/mock-api/server.py` | Real provider + modules: create order, payloads, no-op re-plan, update, target removal, commit-all, recovery, destroy order |
| Lint | tflint, shellcheck | Style and common mistakes |

The mock is built from <https://docs.gslb.me/> and the API 3.0 source. When you learn how the real API behaves differently, fix the
mock **and** the docs together. Changes that touch resource wiring must keep `make e2e` green and consider
update, removal and destroy, not just create.

## Style

- `terraform fmt`; variables and outputs always have descriptions and types.
- Keep provider-specific details inside the modules.
- Update `docs/` and `CHANGELOG.md` ("Unreleased") with behaviour changes.

## Releasing

Move "Unreleased" entries under a new version heading, tag `vX.Y.Z`. Breaking changes to the `zones` variable bump the major version.
