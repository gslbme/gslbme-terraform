output "fqdn" {
  description = "Fully qualified name of the geohost (<name>.<zone>)."
  value       = local.fqdn
}

output "target_addresses" {
  description = "Addresses of the geohost's targets."
  value       = sort(keys(var.targets))
}

output "payload_hash" {
  description = "Hash of the geohost + target configuration; changes whenever a commit is needed."
  value       = local.payload_hash
}
