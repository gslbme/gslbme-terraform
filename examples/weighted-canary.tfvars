# Weighted traffic split with health checks: 90% stable, 10% canary.
# Find check/alert IDs for YOUR account with scripts/gslbme-reference.sh.
#   tofu plan -var-file=examples/weighted-canary.tfvars
zones = {
  "example.com" = {
    contact_email = "hostmaster@example.com"
    ttl           = 1800

    geohosts = {
      api = {
        algorithm = "geolb.weighted"
        ttl       = 30
        replies   = 1
        alert_ids = ["34"] # e.g. "HTML Mail to support"

        targets = {
          "198.51.100.10" = {
            weight          = 90
            required_checks = 1
            check_ids       = ["29"] # e.g. TCP/80
          }
          "198.51.100.20" = {
            alias           = "canary.example.net"
            weight          = 10
            required_checks = 1
            check_ids       = ["29"]
          }
        }
      }
    }
  }
}
