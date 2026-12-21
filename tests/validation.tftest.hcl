# Plan-only unit tests: no network and no credentials needed.
#   terraform test      (or: tofu test)
mock_provider "restapi" {}

variables {
  gslbme_username = "tester@example.com"
  gslbme_password = "not-a-real-password"
  auto_commit     = false
}

run "minimal_valid_config" {
  command = plan

  variables {
    zones = {
      "example.com" = {
        contact_email = "hostmaster@example.com"
        geohosts = {
          www = {
            targets = {
              "192.0.2.10" = {}
              "192.0.2.11" = {}
            }
          }
        }
      }
    }
  }

  assert {
    condition     = join(",", output.zones) == "example.com"
    error_message = "expected exactly one zone"
  }

  assert {
    condition     = join(",", output.geohost_fqdns) == "www.example.com"
    error_message = "geohost FQDN should be <name>.<zone>"
  }

  assert {
    condition     = join(",", output.geohosts["www.example.com"].targets) == "192.0.2.10,192.0.2.11"
    error_message = "targets should be listed by address"
  }
}

run "empty_config_is_valid" {
  command = plan

  variables {
    zones = {}
  }

  assert {
    condition     = length(output.geohost_fqdns) == 0
    error_message = "no zones means no geohosts"
  }
}

run "geohosts_in_several_zones" {
  command = plan

  variables {
    zones = {
      "example.com" = {
        contact_email = "a@example.com"
        geohosts      = { www = { targets = { "192.0.2.1" = {} } } }
      }
      "example.org" = {
        contact_email = "b@example.org"
        geohosts = {
          www = { targets = { "192.0.2.2" = {} } }
          api = { targets = { "192.0.2.3" = {} } }
        }
      }
    }
  }

  assert {
    condition     = join(",", output.geohost_fqdns) == "api.example.org,www.example.com,www.example.org"
    error_message = "same geohost name in different zones must stay distinct"
  }
}

run "rejects_uppercase_or_dotted_zone_name" {
  command = plan

  variables {
    zones = {
      "Example.COM." = { contact_email = "a@example.com" }
    }
  }

  expect_failures = [var.zones]
}

run "rejects_zone_ttl_out_of_range" {
  command = plan

  variables {
    zones = {
      "example.com" = { contact_email = "a@example.com", ttl = 1 }
    }
  }

  expect_failures = [var.zones]
}

run "rejects_geohost_without_targets" {
  command = plan

  variables {
    zones = {
      "example.com" = {
        contact_email = "a@example.com"
        geohosts      = { www = { targets = {} } }
      }
    }
  }

  expect_failures = [var.zones]
}

run "rejects_weighted_without_weights" {
  command = plan

  variables {
    zones = {
      "example.com" = {
        contact_email = "a@example.com"
        geohosts = {
          www = {
            algorithm = "geolb.weighted"
            targets   = { "192.0.2.1" = { weight = 10 }, "192.0.2.2" = {} }
          }
        }
      }
    }
  }

  expect_failures = [var.zones]
}

run "rejects_priority_without_priorities" {
  command = plan

  variables {
    zones = {
      "example.com" = {
        contact_email = "a@example.com"
        geohosts = {
          www = {
            algorithm = "geolb.priority"
            targets   = { "192.0.2.1" = {} }
          }
        }
      }
    }
  }

  expect_failures = [var.zones]
}

run "rejects_malformed_algorithm_tag" {
  command = plan

  variables {
    zones = {
      "example.com" = {
        contact_email = "a@example.com"
        geohosts      = { www = { algorithm = "roundrobin", targets = { "192.0.2.1" = {} } } }
      }
    }
  }

  expect_failures = [var.zones]
}

run "rejects_bad_api_url" {
  command = plan

  variables {
    api_url = "http://api.gslb.me/2.0"
    zones   = {}
  }

  expect_failures = [var.api_url]
}
