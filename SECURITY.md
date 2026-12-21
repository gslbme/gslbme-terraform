# Security

- **Credentials** only via environment (`TF_VAR_gslbme_*`) or your CI secret store. Never commit them;
  `terraform.tfvars` and `*.secret.tfvars` are git-ignored.
- The password is a sensitive variable and not stored in state. The state does contain the request bodies
  (zone/geohost/target settings), so protect the backend like any infrastructure state.
- `TF_LOG=DEBUG` and the provider's `debug` option print the `Authorization` header.
- The apply workflow should sit behind a GitHub Environment with required reviewers.
- Use a GSLB.me account/API password dedicated to automation so it can be rotated independently.

Report vulnerabilities privately via the repository's security advisories rather than public issues.
