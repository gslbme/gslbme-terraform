output "name" {
  description = "Zone name."
  value       = var.name

  depends_on = [terraform_data.zone]
}

output "id" {
  description = "Zone id (equals the zone name)."
  value       = var.name

  depends_on = [terraform_data.zone]
}
