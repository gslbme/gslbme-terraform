locals {
  # GSLB.me geohosts are addressed as <name>.<zone>; flatten the nested input
  # into one map keyed by that FQDN so each geohost becomes one module instance.
  geohosts = merge({}, [
    for zone_name, zone in var.zones : {
      for gh_name, gh in zone.geohosts : "${gh_name}.${zone_name}" => merge(gh, {
        zone_name = zone_name
        name      = gh_name
      })
    }
  ]...)

  # GSLB.me's authoritative name servers (fixed list; see docs/getting-started.md).
  nameservers = ["ns1.gslb.me", "ns2.gslb.me"]
}

module "zone" {
  source   = "./modules/zone"
  for_each = var.zones

  name          = each.key
  contact_email = each.value.contact_email
  ttl           = each.value.ttl
  active        = each.value.active
  vanity_dns    = each.value.vanity_dns

  api_url  = var.api_url
  username = var.gslbme_username
  password = var.gslbme_password
}

module "geohost" {
  source   = "./modules/geohost"
  for_each = local.geohosts

  zone_name = each.value.zone_name
  name      = each.value.name
  active    = each.value.active
  ttl       = each.value.ttl
  algorithm = each.value.algorithm
  replies   = each.value.replies
  alert_ids = each.value.alert_ids
  cdn       = each.value.cdn
  targets   = each.value.targets

  auto_commit = var.auto_commit
  api_url     = var.api_url
  username    = var.gslbme_username
  password    = var.gslbme_password

  # Geohosts can only be created inside an existing zone.
  depends_on = [module.zone]
}
