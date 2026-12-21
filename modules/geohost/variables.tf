variable "zone_name" {
  description = "Zone the geohost lives in, e.g. example.com. The zone must already exist."
  type        = string
}

variable "name" {
  description = "Geohost name relative to the zone, e.g. \"www\" for www.example.com."
  type        = string
}

variable "active" {
  description = "Whether the geohost is served."
  type        = bool
  default     = true
}

variable "ttl" {
  description = "TTL of DNS answers for this geohost, in seconds."
  type        = number
  default     = 60

  validation {
    condition     = var.ttl >= 15 && var.ttl <= 86400
    error_message = "ttl must be between 15 and 86400 seconds (GSLB.me API limit)."
  }
}

variable "algorithm" {
  description = "Balancing algorithm tag: geolb.any, geolb.georouting, geolb.priority, geolb.proximity, geolb.roundrobin or geolb.weighted (authoritative list: GET /utils/lbalgorithms)."
  type        = string
  default     = "geolb.roundrobin"
}

variable "replies" {
  description = "Number of addresses returned in each DNS reply."
  type        = number
  default     = 1

  validation {
    condition     = var.replies >= 1 && var.replies <= 16
    error_message = "replies must be between 1 and 16 (GSLB.me API limit)."
  }
}

variable "alert_ids" {
  description = "IDs of alerts to notify on target state changes (GET /utils/alerts)."
  type        = list(string)
  default     = []
}

variable "cdn" {
  description = "Optional CDN offload settings. When null, the geohost is sent with offload disabled (placeholder cname unused.example.com, offload=false, 100%) because the API requires valid cdn_* fields; an empty cname is rejected."
  type = object({
    cname              = string
    minimum_targets    = optional(number, 1)
    offload            = optional(bool, false)
    offload_percentage = optional(number, 100)
  })
  default = null

  validation {
    condition     = var.cdn == null ? true : length(trimspace(var.cdn.cname)) > 0
    error_message = "cdn.cname must not be empty (the API rejects an empty CDN CNAME)."
  }

  validation {
    condition     = var.cdn == null ? true : (var.cdn.offload_percentage >= 1 && var.cdn.offload_percentage <= 100)
    error_message = "cdn.offload_percentage must be between 1 and 100 (GSLB.me API limit)."
  }
}

variable "targets" {
  description = "Map of target address (IP or FQDN) => target settings. The address is the target's identity. Unset fields are sent with defaults because the API requires all of them: alias = address, priority = 1, weight = 1, schedule = 60, required_checks = number of check_ids (minimum 1)."
  type = map(object({
    active          = optional(bool, true)
    alias           = optional(string)
    priority        = optional(number)
    weight          = optional(number)
    schedule        = optional(number)
    required_checks = optional(number)
    check_ids       = optional(list(string), [])
  }))

  validation {
    condition     = length(var.targets) > 0
    error_message = "A geohost needs at least one target."
  }

  validation {
    condition = alltrue([
      for t in values(var.targets) : t.required_checks == null ? true : (t.required_checks >= 1 && t.required_checks <= 9999)
    ])
    error_message = "required_checks must be between 1 and 9999 (GSLB.me API limit)."
  }

  validation {
    condition = alltrue(flatten([
      for t in values(var.targets) : [
        t.priority == null ? true : (t.priority >= 1 && t.priority <= 9999),
        t.weight == null ? true : (t.weight >= 1 && t.weight <= 99),
        t.schedule == null ? true : (t.schedule >= 5 && t.schedule <= 86400),
      ]
    ]))
    error_message = "priority must be 1-9999, weight 1-99 and schedule 5-86400 seconds (GSLB.me API limits)."
  }
}

variable "auto_commit" {
  description = "Commit the geohost after changes so they become active."
  type        = bool
  default     = true
}

variable "api_url" {
  description = "GSLB.me REST API base URL (used by the commit step)."
  type        = string
  default     = "https://api.gslb.me/3.0"
}

variable "username" {
  description = "GSLB.me API username (used by the commit step)."
  type        = string
  default     = null
}

variable "password" {
  description = "GSLB.me API password (used by the commit step)."
  type        = string
  default     = null
  sensitive   = true
}

variable "commit_script_path" {
  description = "Override the path of the commit helper. Defaults to files/commit.sh inside this module."
  type        = string
  default     = null
}
