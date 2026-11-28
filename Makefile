CLOUD   ?=
ACTION  ?= apply
TFVARS  ?= $(CURDIR)/partner.tfvars
NAME    ?= cuelearn
TF      ?= $(shell command -v tofu 2>/dev/null || command -v terraform 2>/dev/null || echo tofu)
TARGETS := docker gcp aws azure
DIRS    := $(addprefix examples/,$(TARGETS)) $(addprefix modules/,$(TARGETS)) modules/contract

.DEFAULT_GOAL := help
.PHONY: help tfvars deploy plan destroy validate lint fmt fmt-check contract-check check

help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  %-16s %s\n", $$1, $$2}' $(MAKEFILE_LIST)
	@echo ""
	@echo "Variables: CLOUD=docker|gcp|aws|azure  ACTION=plan|apply|destroy  TFVARS=partner.tfvars  NAME=cuelearn"

tfvars: ## Copy the example partner.tfvars for CLOUD (edit it before deploying)
	@case "$(CLOUD)" in docker|gcp|aws|azure) ;; *) echo "error: set CLOUD to docker, gcp, aws or azure" >&2; exit 1 ;; esac
	@[ ! -f "$(TFVARS)" ] || { echo "error: $(TFVARS) already exists" >&2; exit 1; }
	cp examples/$(CLOUD)/partner.tfvars.example $(TFVARS)

deploy: ## Apply to CLOUD, creating the state bucket and printing the DNS records (ACTION=plan|destroy changes the action)
	CLOUD="$(CLOUD)" TFVARS="$(TFVARS)" NAME="$(NAME)" ./deploy.sh "$(ACTION)"

plan: ACTION = plan
plan: deploy ## Plan against CLOUD without changing anything

destroy: ACTION = destroy
destroy: deploy ## Destroy everything in CLOUD (the state bucket is kept)

validate: ## Run init and validate on every example and module
	@set -e; for d in $(DIRS); do \
		echo "== $$d"; \
		$(TF) -chdir=$$d init -backend=false -input=false >/dev/null; \
		$(TF) -chdir=$$d validate; \
	done

lint: ## Run tflint on every example and module
	@set -e; for d in $(DIRS); do echo "== $$d"; tflint --config=$(CURDIR)/.tflint.hcl --chdir=$$d; done

fmt: ## Format all Terraform files
	$(TF) fmt -recursive

fmt-check: ## Fail when a Terraform file is not formatted
	$(TF) fmt -recursive -check

contract-check: ## Check the cloud modules match modules/contract
	scripts/check-contract.sh

check: fmt-check contract-check validate lint ## Run every check
