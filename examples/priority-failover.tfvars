# Active/passive failover across two zones. Lower priority number = preferred
# (verify the direction for your account in the GSLB.me GUI before relying on it).
#   tofu plan -var-file=examples/priority-failover.tfvars
zones = {
  "example.com" = {
    contact_email = "hostmaster@example.com"

    geohosts = {
      app = {
        algorithm = "geolb.priority"
        ttl       = 30

        targets = {
          "203.0.113.10" = { priority = 1, check_ids = ["29"], required_checks = 1 }
          "203.0.113.20" = { priority = 2, check_ids = ["29"], required_checks = 1 }
        }
      }
    }
  }

  "example.org" = {
    contact_email = "hostmaster@example.org"

    geohosts = {
      "status" = {
        algorithm = "geolb.any"

        targets = {
          "203.0.113.50" = {}
        }
      }
    }
  }
}
