-include .env
export

ENV ?= development

.PHONY: init plan apply destroy validate lint bootstrap cleanup kubeconfig

init:
	scripts/init.sh

plan:
	scripts/plan.sh

apply:
	scripts/apply.sh

destroy:
	scripts/destroy.sh

validate:
	scripts/validate.sh

lint:
	scripts/lint.sh

bootstrap:
	scripts/bootstrap.sh

cleanup:
	scripts/cleanup.sh

kubeconfig:
	scripts/kubeconfig.sh
