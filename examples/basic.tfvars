# One zone, one round-robin geohost with two targets.
#   tofu plan -var-file=examples/basic.tfvars
zones = {
  "example.com" = {
    contact_email = "hostmaster@example.com"

    geohosts = {
      www = {
        algorithm = "geolb.roundrobin"
        ttl       = 60
        replies   = 2

        targets = {
          "192.0.2.10" = {}
          "192.0.2.11" = {}
        }
      }
    }
  }
}
