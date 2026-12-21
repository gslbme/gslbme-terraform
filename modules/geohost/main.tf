locals {
  fqdn = "${var.name}.${var.zone_name}"

  # The API wants every value as a string and rejects a create that omits a field
  # ("'cdn_cname' not found", returncode 3), so every field is always sent. It also
  # rejects an empty CNAME ("Invalid CDN CNAME"), so with no `cdn` block the cdn_*
  # fields carry placeholder values: a reserved, never-resolving CNAME (example.com is
  # RFC 2606 reserved), offload disabled. The placeholder is unused while offload is off.
  geohost_update = {
    active                = tostring(var.active)
    alerts                = [for id in var.alert_ids : { id = id }]
    howmanyreplies        = tostring(var.replies)
    lbalgorithm           = var.algorithm
    ttl                   = tostring(var.ttl)
    cdn_cname             = try(var.cdn.cname, "unused.example.com")
    cdn_minimumtargets    = tostring(try(var.cdn.minimum_targets, 1))
    cdn_offload           = tostring(try(var.cdn.offload, false))
    cdn_offloadpercentage = tostring(try(var.cdn.offload_percentage, 100))
  }

  # The API rejects a target create when any of these fields is missing
  # ("'alias' not found", returncode 3), so every field is always sent. Unset
  # inputs get the defaults below:
  #   alias           -> the target address itself
  #   priority        -> 1   (only used by geolb.priority)
  #   weight          -> 1   (only used by geolb.weighted)
  #   schedule        -> 60  (seconds between check runs)
  #   required_checks -> number of attached checks, minimum 1 (the API accepts 1-9999)
  target_update = {
    for addr, t in var.targets : addr => {
      active         = tostring(t.active)
      alias          = t.alias == null ? addr : t.alias
      priority       = tostring(t.priority == null ? 1 : t.priority)
      weight         = tostring(t.weight == null ? 1 : t.weight)
      schedule       = tostring(t.schedule == null ? 60 : t.schedule)
      requiredchecks = tostring(t.required_checks == null ? max(1, length(t.check_ids)) : t.required_checks)
      checks         = [for id in t.check_ids : { id = id }]
    }
  }

  commit_script = coalesce(var.commit_script_path, "${path.module}/files/commit.sh")

  # Any change to the geohost or its targets re-runs the commit step.
  payload_hash = sha256(jsonencode({
    geohost = local.geohost_update
    targets = local.target_update
  }))
}

# API: POST /geohost/{zone}, GET|PUT|DELETE /geohost/{name}.{zone}
# Changes only go live after POST /commit/geohost/{name}.{zone}.
resource "restapi_object" "geohost" {
  path         = "/geohost/${var.zone_name}"
  read_path    = "/geohost/{id}"
  update_path  = "/geohost/{id}"
  destroy_path = "/geohost/{id}"
  object_id    = local.fqdn

  data        = jsonencode(merge(local.geohost_update, { name = var.name }))
  update_data = jsonencode(local.geohost_update)

  # Drift handling: see the comment in modules/zone/main.tf and docs/operations.md.
  # (ignore_all_server_changes is deliberately NOT used: provider 3.0.0 produces
  # "inconsistent result after apply" errors on in-place updates when it is set.)
  ignore_server_additions = true
  ignore_changes_to       = keys(merge(local.geohost_update, { name = var.name }))
}

# API: POST /target/{name}.{zone}, GET|PUT|DELETE /target/{name}.{zone}/{address}
# The target address is the object id, so the default read/update/destroy paths
# (<path>/{id}) already match the API.
resource "restapi_object" "target" {
  for_each = var.targets

  path      = "/target/${local.fqdn}"
  object_id = each.key

  data = jsonencode(merge(local.target_update[each.key], { address = each.key }))
  # PUT /target/... takes the same fields as the create, plus `newname` (the
  # address the target should have afterwards; we keep it unchanged). Without it
  # the API answers with a server error.
  update_data = jsonencode(merge(local.target_update[each.key], { newname = each.key }))

  ignore_server_additions = true
  ignore_changes_to       = keys(merge(local.target_update[each.key], { address = each.key }))

  depends_on = [restapi_object.geohost]
}

# Publishes the geohost. Runs after every apply that changed the geohost or any
# of its targets. See docs/operations.md for the case where a target is *removed*
# (the removal can be ordered after this step; `make commit-all` fixes that).
resource "terraform_data" "commit" {
  count = var.auto_commit ? 1 : 0

  triggers_replace = local.payload_hash

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = "\"$COMMIT_SCRIPT\" geohost \"$GEOHOST_FQDN\""

    environment = {
      COMMIT_SCRIPT   = local.commit_script
      GEOHOST_FQDN    = local.fqdn
      GSLBME_API_URL  = var.api_url
      GSLBME_USERNAME = coalesce(var.username, "")
      GSLBME_PASSWORD = coalesce(var.password, "")
    }
  }

  depends_on = [restapi_object.geohost, restapi_object.target]
}
