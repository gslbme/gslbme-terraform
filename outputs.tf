output "zones" {
  description = "Managed zone names."
  value       = sort(keys(var.zones))
}

output "geohost_fqdns" {
  description = "FQDNs of all managed geohosts. Consumed by scripts/gslbme-commit-all.sh."
  value       = sort(keys(local.geohosts))
}

output "geohosts" {
  description = "Summary of every managed geohost: algorithm and target addresses."
  value = {
    for fqdn, gh in local.geohosts : fqdn => {
      zone      = gh.zone_name
      algorithm = gh.algorithm
      targets   = sort(keys(gh.targets))
    }
  }
}

output "nameservers" {
  description = "Delegate your domain to these name servers at your registrar so GSLB.me answers for the zones above."
  value       = local.nameservers
}
