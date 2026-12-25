# Every resource in this repo is a `restapi_object` talking to the GSLB.me REST API v3.0 (HTTP Basic auth).
provider "restapi" {
  uri      = var.api_url
  username = var.gslbme_username
  password = var.gslbme_password

  headers = {
    "Accept"       = "application/json"
    "Content-Type" = "application/json"
  }

  timeout    = 30
  rate_limit = var.rate_limit
}
