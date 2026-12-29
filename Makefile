# Works with the stock macOS tools: bash 3.2 and GNU make 3.81. That make ignores .SHELLFLAGS, so
# recipes with several commands on one line start with $(STRICT).
SHELL := /bin/bash
STRICT := set -euo pipefail;
.DEFAULT_GOAL := help

-include .env
export

ENV ?= sandbox
PROJECT ?= eks-lab
MODULES := $(wildcard modules/*)
TG := terragrunt run --all --non-interactive --working-dir live/$(ENV)

ifeq ($(filter $(ENV),sandbox staging prod account),)
$(error ENV must be sandbox, staging, prod or account)
endif

.PHONY: help
help: ## Show this help
	@grep -hE '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'
	@echo; echo "  ENV=sandbox (default) | staging | prod | account"

##@ Environment

.PHONY: deploy
deploy: ## Create or update an environment. Costs money
ifeq ($(ENV),account)
	@source scripts/lib.sh && check_account
	$(TG) --backend-bootstrap -- apply
else
	@scripts/preflight.sh
	$(TG) --backend-bootstrap -- apply
	@$(if $(filter sandbox,$(ENV)),scripts/ttl.sh set)
endif

.PHONY: plan
plan: ## Show changes without applying them
	$(TG) -- plan -lock=false

.PHONY: destroy
destroy: ## Delete the environment and check that nothing billable is left
	@scripts/destroy.sh

.PHONY: extend
extend: ## Restart the sandbox timer: make extend HOURS=4
	@scripts/ttl.sh set $(HOURS)

.PHONY: kubeconfig
kubeconfig: ## Add the cluster to your kubeconfig
	aws eks update-kubeconfig --region $(AWS_REGION) --name $(PROJECT)-$(ENV)

.PHONY: argocd
argocd: ## Open Argo CD on https://localhost:8080
	@$(STRICT) echo "user: admin, password:"; kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
	kubectl -n argocd port-forward svc/argocd-server 8080:443

.PHONY: grafana
grafana: ## Open Grafana on http://localhost:3000
	@$(STRICT) echo "user: admin, password:"; kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.password}' | base64 -d; echo
	kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80

##@ Tests

.PHONY: test
test: ## Smoke and integration tests against a running cluster
	@tests/smoke.sh
ifneq ($(ENV),prod)
	@tests/integration.sh
endif

.PHONY: chaos-test
chaos-test: ## Chaos experiments in sandbox: make chaos-test EXPERIMENTS="pod-kill spot-interruption"
	@tests/chaos.sh $(EXPERIMENTS)

##@ Code

.PHONY: check
check: fmt-check validate lint security manifests ## All static checks, no AWS access needed

.PHONY: fmt
fmt: ## Format Terraform and Terragrunt files
	terraform fmt -recursive modules
	terragrunt hcl fmt --working-dir live

.PHONY: fmt-check
fmt-check:
	terraform fmt -check -recursive modules
	terragrunt hcl fmt --check --working-dir live

.PHONY: validate
validate: ## terraform validate and terraform test with mocked providers
	@$(STRICT) for m in $(MODULES); do echo "==> $$m"; \
	  terraform -chdir=$$m init -backend=false -input=false >/dev/null; \
	  terraform -chdir=$$m validate; terraform -chdir=$$m test; done
	@echo "==> live: inputs match module variables"
	@AWS_REGION=$${AWS_REGION:-us-east-1} AWS_ACCOUNT_ID=$${AWS_ACCOUNT_ID:-111122223333} \
	  GITOPS_REPO_URL=$${GITOPS_REPO_URL:-https://github.com/example/repo.git} \
	  terragrunt hcl validate --inputs --strict --working-dir live --log-level error

# Syntax that appeared after bash 3.2. shellcheck cannot target a bash version.
BASH4 := (declare|local|typeset) -[a-zA-Z]*[An]|mapfile|readarray|&>>|\|&|\$$\{[A-Za-z_]+(\^|,)|@[QEPA]\}|wait -n|EPOCHSECONDS

.PHONY: lint
lint:
	tflint --init >/dev/null
	tflint --recursive --config "$(CURDIR)/.tflint.hcl"
	shellcheck -x -e SC1091,SC2016,SC2034 scripts/*.sh tests/*.sh
	@$(STRICT) for f in scripts/*.sh tests/*.sh; do /bin/bash -n "$$f"; done
	@! grep -nE '$(BASH4)' scripts/*.sh tests/*.sh || { echo "error: this needs bash 4, macOS has 3.2"; exit 1; }
	actionlint

.PHONY: security
security:
	trivy config --config trivy.yaml .
	trivy fs --scanners secret --exit-code 1 --quiet .

.PHONY: manifests
manifests: ## Render every chart for every profile and validate it against API schemas
	@tests/manifests.sh

.PHONY: lock
lock: ## Record provider checksums for macOS and Linux
	@$(STRICT) for m in $(MODULES); do terraform -chdir=$$m init -backend=false -input=false >/dev/null; \
	  terraform -chdir=$$m providers lock -platform=darwin_arm64 -platform=linux_amd64 -platform=linux_arm64; done

.PHONY: addon-versions
addon-versions: ## Print pinned EKS addon versions for live/_versions.hcl
	@scripts/addon-versions.sh
