variable "name" {
  description = "Zone (domain) name, e.g. example.com. Lower-case, no trailing dot."
  type        = string
}

variable "contact_email" {
  description = "E-mail address of the zone contact (becomes the SOA postmaster)."
  type        = string
}

variable "ttl" {
  description = "Default zone TTL in seconds (GSLB.me accepts 5-86400)."
  type        = number
  default     = 3600

  validation {
    condition     = var.ttl >= 5 && var.ttl <= 86400
    error_message = "ttl must be between 5 and 86400 seconds."
  }
}

variable "active" {
  description = "Whether the zone is served."
  type        = bool
  default     = true
}

variable "vanity_dns" {
  description = "Whether the zone uses vanity name servers (ns1/ns2.<zone>). Null: off for a new zone, unchanged for an existing one."
  type        = bool
  default     = null
}

variable "api_url" {
  description = "GSLB.me REST API base URL (used by the zone helper script)."
  type        = string
  default     = "https://api.gslb.me/3.0"
}

variable "username" {
  description = "GSLB.me API username (used by the zone helper script)."
  type        = string
  default     = null
}

variable "password" {
  description = "GSLB.me API password (used by the zone helper script)."
  type        = string
  default     = null
  sensitive   = true
}
