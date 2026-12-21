# Developer and operator shortcuts. Works with Terraform or OpenTofu:
#   make check TF=tofu
SHELL := /usr/bin/env bash
TF    ?= $(shell command -v terraform 2>/dev/null || command -v tofu 2>/dev/null)

.DEFAULT_GOAL := help
.PHONY: help init fmt fmt-check validate test e2e shellcheck lint check plan apply commit-all docs

help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

init: ## Initialise providers (uses backend.tf if present)
	$(TF) init -input=false

fmt: ## Format all .tf and .tfvars files
	$(TF) fmt -recursive

fmt-check: ## Fail if formatting is needed
	$(TF) fmt -recursive -check -diff

validate: ## Validate configuration (no backend, no credentials)
	$(TF) init -backend=false -input=false
	$(TF) validate

test: ## Plan-only unit tests with a mocked provider
	$(TF) init -backend=false -input=false
	$(TF) test

e2e: ## Full apply/update/destroy lifecycle against the local mock API
	TF_BIN=$(TF) tests/e2e.sh

shellcheck: ## Lint the shell scripts
	shellcheck scripts/*.sh modules/geohost/files/*.sh tests/e2e.sh

lint: ## Run tflint on the root and all modules
	tflint --recursive

check: fmt-check validate test shellcheck lint e2e ## Everything CI runs

plan: ## Show what would change (needs credentials in TF_VAR_gslbme_*)
	$(TF) plan -input=false

apply: ## Apply, then commit every geohost (see docs/operations.md)
	$(TF) apply -parallelism=1
	$(MAKE) commit-all

commit-all: ## Publish all managed geohosts (idempotent)
	TF_BIN=$(TF) scripts/gslbme-commit-all.sh

docs: ## Regenerate the input/output tables in module READMEs (needs terraform-docs)
	terraform-docs modules/zone
	terraform-docs modules/geohost
