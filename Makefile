-include .env
export

ENV ?= development

.PHONY: init plan apply destroy validate lint bootstrap cleanup kubeconfig k8s-apply k8s-delete k8s-validate k8s-status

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

k8s-apply:
	scripts/k8s-apply.sh

k8s-delete:
	scripts/k8s-delete.sh

k8s-validate:
	scripts/k8s-validate.sh

k8s-status:
	scripts/k8s-status.sh
