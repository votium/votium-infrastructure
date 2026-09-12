-include .env
export

ENV ?= development

.PHONY: init plan apply destroy validate lint bootstrap cleanup kubeconfig k8s-apply k8s-delete k8s-validate k8s-status k8s-db-secret ecr-push-postgres argo-bootstrap argo-sync argo-status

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

# DEPRECATED (mutadores): desde la adopción de Argo CD estos recursos están
# gobernados por el repo (GitOps). Conservar solo para el bootstrap inicial.
k8s-apply:
	@echo "WARNING: k8s-apply is deprecated for Argo CD managed resources." >&2
	scripts/k8s-apply.sh

k8s-delete:
	@echo "WARNING: k8s-delete is deprecated; Argo CD owns these resources." >&2
	scripts/k8s-delete.sh

k8s-validate:
	scripts/k8s-validate.sh

k8s-status:
	scripts/k8s-status.sh

k8s-db-secret:
	scripts/k8s-db-secret.sh

ecr-push-postgres:
	scripts/ecr-push-postgres.sh

argo-bootstrap:
	scripts/argo-bootstrap.sh

argo-sync:
	scripts/argo-sync.sh

argo-status:
	scripts/argo-status.sh
