locals {
  zone_script = "${path.module}/files/zone.sh"

  # The API wants every value as a string. PUT /zone/{name} does not accept `name`.
  # `vanitydns` is sent only when set. The API turns vanity DNS off when a PUT omits it, so
  # zone.sh then fills in the zone's current value.
  zone_update = merge(
    {
      contactemail = var.contact_email
      active       = tostring(var.active)
      ttl          = tostring(var.ttl)
    },
    var.vanity_dns == null ? {} : { vanitydns = tostring(var.vanity_dns) }
  )
  zone_create = merge(local.zone_update, { name = var.name })
}

# API: POST /zone, GET|PUT|DELETE /zone/{zone_name}. Zones need no commit.
#
# Create-or-update ("upsert"): a zone that already exists in GSLB.me (created in the
# GUI, by an earlier run, ...) is adopted and updated in place instead of failing with
# "Zone already exists" (HTTP 403, returncode 6). A plain restapi_object cannot do that,
# so the zone is managed by a small curl helper, like the geohost commit step.
# Runs on create and whenever contact_email, ttl, active or vanity_dns change.
resource "terraform_data" "upsert" {
  triggers_replace = sha256(jsonencode(local.zone_create))

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = "\"$ZONE_SCRIPT\" ensure \"$ZONE_NAME\""

    environment = {
      ZONE_SCRIPT      = local.zone_script
      ZONE_NAME        = var.name
      ZONE_CREATE_JSON = jsonencode(local.zone_create)
      ZONE_UPDATE_JSON = jsonencode(local.zone_update)
      GSLBME_API_URL   = var.api_url
      GSLBME_USERNAME  = coalesce(var.username, "")
      GSLBME_PASSWORD  = coalesce(var.password, "")
    }
  }
}

# Owns the zone's lifetime: deleting the zone happens only when this resource is
# destroyed (terraform destroy / zone removed from the config), never on an update.
# Destroy provisioners can only see `self`, so the credentials come from the
# TF_VAR_gslbme_username / TF_VAR_gslbme_password environment variables.
resource "terraform_data" "zone" {
  input = {
    name    = var.name
    api_url = var.api_url
    script  = local.zone_script
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["/bin/bash", "-c"]
    command     = "\"$ZONE_SCRIPT\" delete \"$ZONE_NAME\""

    environment = {
      ZONE_SCRIPT    = self.input.script
      ZONE_NAME      = self.input.name
      GSLBME_API_URL = self.input.api_url
    }
  }

  depends_on = [terraform_data.upsert]
}
