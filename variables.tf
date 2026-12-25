# ---------------------------------------------------------------------------
# Credentials / connection
# ---------------------------------------------------------------------------
variable "gslbme_username" {
  description = "GSLB.me API username (the e-mail address you registered with). Prefer TF_VAR_gslbme_username over a tfvars file."
  type        = string
}

variable "gslbme_password" {
  description = "GSLB.me API password (set in the GSLB.me web GUI; not necessarily your login password). Prefer TF_VAR_gslbme_password."
  type        = string
  sensitive   = true
}

variable "api_url" {
  description = "Base URL of the GSLB.me REST API (HTTPS only)."
  type        = string
  default     = "https://api.gslb.me/3.0"

  validation {
    condition     = startswith(var.api_url, "https://") && !endswith(var.api_url, "/")
    error_message = "api_url must start with https:// and must not end with a trailing slash."
  }
}

variable "rate_limit" {
  description = "Maximum API requests per second issued by the provider. Be conservative; GSLB.me does not publish a limit."
  type        = number
  default     = 5

  validation {
    condition     = var.rate_limit > 0
    error_message = "rate_limit must be a positive number."
  }
}

variable "auto_commit" {
  description = <<-EOT
    Commit each geohost (POST /commit/geohost/...) at the end of every apply that changed it.
    Set to false if you prefer to publish explicitly with `make commit-all`.
  EOT
  type        = bool
  default     = true
}

# ---------------------------------------------------------------------------
# Desired state
# ---------------------------------------------------------------------------
variable "zones" {
  description = <<-EOT
    Map of zone (domain) name => zone definition, including the geohosts that live in it.
    See docs/configuration.md for every field and examples/ for ready-to-use files.
  EOT

  type = map(object({
    contact_email = string
    ttl           = optional(number, 3600)
    active        = optional(bool, true)
    vanity_dns    = optional(bool)

    geohosts = optional(map(object({
      active    = optional(bool, true)
      ttl       = optional(number, 60)
      algorithm = optional(string, "geolb.roundrobin")
      replies   = optional(number, 1)
      alert_ids = optional(list(string), [])

      cdn = optional(object({
        cname              = string
        minimum_targets    = optional(number, 1)
        offload            = optional(bool, false)
        offload_percentage = optional(number, 100)
      }))

      # Key = target address (IP or FQDN). The address is the target's identity
      # in the GSLB.me API, so changing it replaces the target.
      targets = map(object({
        active          = optional(bool, true)
        alias           = optional(string)
        priority        = optional(number)
        weight          = optional(number)
        schedule        = optional(number)
        required_checks = optional(number)
        check_ids       = optional(list(string), [])
      }))
    })), {})
  }))

  default = {}

  validation {
    condition = alltrue([
      for name in keys(var.zones) : can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", name))
    ])
    error_message = "Zone names must be lower-case fully qualified domain names without a trailing dot (e.g. example.com)."
  }

  validation {
    condition     = alltrue([for z in values(var.zones) : z.ttl >= 5 && z.ttl <= 86400])
    error_message = "Zone ttl must be between 5 and 86400 seconds (GSLB.me API limit)."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for name in keys(z.geohosts) : can(regex("^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$", name))
      ]
    ]))
    error_message = "Geohost names are relative to the zone (e.g. \"www\" for www.example.com) and must be lower-case labels."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for g in values(z.geohosts) : can(regex("^geolb\\.[a-z]+$", g.algorithm))
      ]
    ]))
    error_message = "Geohost algorithm must be a GSLB.me balancing algorithm tag such as geolb.roundrobin. Run scripts/gslbme-reference.sh to list the valid tags."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for g in values(z.geohosts) : g.ttl >= 15 && g.ttl <= 86400 && g.replies >= 1 && g.replies <= 16
      ]
    ]))
    error_message = "Geohost ttl must be 15-86400 seconds and replies must be 1-16 (GSLB.me API limits)."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for g in values(z.geohosts) : length(g.targets) > 0
      ]
    ]))
    error_message = "Every geohost needs at least one target."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for g in values(z.geohosts) : [
          for addr, t in g.targets : [
            for v in [addr, t.alias == null || t.alias == "" ? addr : t.alias] :
            can(regex("^(\\*\\.)?[0-9A-Za-z_]([0-9A-Za-z._-]*[0-9A-Za-z_])?$", v)) && !can(regex("\\.\\.|--", v)) && length(v) <= 128
          ]
        ]
      ]
    ]))
    error_message = "Target addresses (map keys) and aliases must be IPv4 addresses or FQDNs: letters, digits, '.', '-' and '_', at most 128 characters, no \"--\". The GSLB.me API rejects anything else, including IPv6 addresses."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for g in values(z.geohosts) : [
          for t in values(g.targets) : t.weight != null
        ] if g.algorithm == "geolb.weighted"
      ]
    ]))
    error_message = "Geohosts using geolb.weighted need a weight on every target."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for g in values(z.geohosts) : [
          for t in values(g.targets) : t.priority != null
        ] if g.algorithm == "geolb.priority"
      ]
    ]))
    error_message = "Geohosts using geolb.priority need a priority on every target."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for g in values(z.geohosts) : g.cdn == null ? true : (g.cdn.offload_percentage >= 1 && g.cdn.offload_percentage <= 100)
      ]
    ]))
    error_message = "cdn.offload_percentage must be between 1 and 100 (GSLB.me API limit)."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for g in values(z.geohosts) : [
          for t in values(g.targets) : t.required_checks == null ? true : (t.required_checks >= 1 && t.required_checks <= 9999)
        ]
      ]
    ]))
    error_message = "Target required_checks must be between 1 and 9999 (GSLB.me API limit)."
  }

  validation {
    condition = alltrue(flatten([
      for z in values(var.zones) : [
        for g in values(z.geohosts) : [
          for t in values(g.targets) : [
            t.priority == null ? true : (t.priority >= 1 && t.priority <= 9999),
            t.weight == null ? true : (t.weight >= 1 && t.weight <= 99),
            t.schedule == null ? true : (t.schedule >= 5 && t.schedule <= 86400),
          ]
        ]
      ]
    ]))
    error_message = "Target priority must be 1-9999, weight 1-99 and schedule 5-86400 seconds (GSLB.me API limits)."
  }
}
