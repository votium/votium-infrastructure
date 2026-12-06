# Atajos sobre scripts/*.sh. Ambiente: make ENV=prod <objetivo>  (por defecto dev)
SHELL := /bin/bash
.DEFAULT_GOAL := help

ENV ?= $(or $(VOTIUM_ENV),dev)
export VOTIUM_ENV := $(ENV)
export NS
export YES
export FOLLOW
export TAIL
export WARN

S := scripts

# need_var,NOMBRE,ejemplo -> aborta si la variable está vacía
need_var = $(if $($(1)),,$(error Falta $(1)=<valor>. Ejemplo: make $(MAKECMDGOALS) $(1)=$(2)))

.PHONY: help
help: ## Muestra esta ayuda
	@echo "Ambiente actual: $(ENV)   (cámbialo con: make ENV=prod <objetivo>)"
	@echo "Parámetros: NS=<namespace> V=<versión> R=<ronda> POD=<pod|deployment> YES=1"
	@echo
	@grep -hE '^[a-zA-Z0-9_-]+:.*## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*## "} {printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2}'

# ------------------------------------------------------------------
# Diagnóstico
# ------------------------------------------------------------------
.PHONY: doctor
doctor: ## Verifica herramientas, config y acceso al clúster
	@$(S)/doctor.sh

# ------------------------------------------------------------------
# Bootstrap
# ------------------------------------------------------------------
.PHONY: bootstrap bootstrap-list bootstrap-versions bootstrap-namespaces bootstrap-storage \
        bootstrap-lbc bootstrap-cert-manager bootstrap-external-secrets bootstrap-traefik
bootstrap: ## Todas las etapas del bootstrap, en orden
	@$(S)/bootstrap.sh all
bootstrap-list: ## Etapas y cuáles aplican al ambiente
	@$(S)/bootstrap.sh list
bootstrap-versions: ## Verifica que las versiones de chart existen
	@$(S)/bootstrap.sh versions
bootstrap-namespaces: ## Etapa: namespaces
	@$(S)/bootstrap.sh namespaces
bootstrap-storage: ## Etapa: StorageClass (solo prod)
	@$(S)/bootstrap.sh storage
bootstrap-lbc: ## Etapa: AWS Load Balancer Controller (solo prod)
	@$(S)/bootstrap.sh lbc
bootstrap-cert-manager: ## Etapa: cert-manager y ClusterIssuers
	@$(S)/bootstrap.sh cert-manager
bootstrap-external-secrets: ## Etapa: operador External Secrets
	@$(S)/bootstrap.sh external-secrets
bootstrap-traefik: ## Etapa: Traefik (solo prod)
	@$(S)/bootstrap.sh traefik

# ------------------------------------------------------------------
# Consultas (NS=<namespace> opcional)
# ------------------------------------------------------------------
.PHONY: status nodes ns pods bad restarts deploy svc ing hpa jobs pvc pv sc cm secrets sa netpol \
        images events top logs describe
status: ## Resumen: nodos, pods con problemas, deployments
	@$(S)/status.sh summary
nodes: ## Nodos con arquitectura e instancia
	@$(S)/status.sh nodes
ns: ## Namespaces
	@$(S)/status.sh ns
pods: ## Pods (NS=...)
	@$(S)/status.sh pods
bad: ## Pods que no están sanos (NS=...)
	@$(S)/status.sh bad
restarts: ## Pods con sus reinicios (NS=...)
	@$(S)/status.sh restarts
deploy: ## Deployments (NS=...)
	@$(S)/status.sh deploy
svc: ## Services (NS=...)
	@$(S)/status.sh svc
ing: ## Ingress (NS=...)
	@$(S)/status.sh ing
hpa: ## HPAs (NS=...)
	@$(S)/status.sh hpa
jobs: ## Jobs (NS=...)
	@$(S)/status.sh jobs
pvc: ## PVCs (NS=...)
	@$(S)/status.sh pvc
pv: ## PersistentVolumes
	@$(S)/status.sh pv
sc: ## StorageClasses
	@$(S)/status.sh sc
cm: ## ConfigMaps (NS=...)
	@$(S)/status.sh cm
secrets: ## Secrets, solo nombres (NS=...)
	@$(S)/status.sh secrets
sa: ## ServiceAccounts (NS=...)
	@$(S)/status.sh sa
netpol: ## NetworkPolicies (NS=...)
	@$(S)/status.sh netpol
images: ## Imágenes que corre cada pod (NS=...)
	@$(S)/status.sh images
events: ## Últimos eventos (NS=..., WARN=1 solo Warning)
	@$(S)/status.sh events
top: ## CPU y memoria (requiere metrics-server)
	@$(S)/status.sh top
logs: ## Logs: POD=<nombre> NS=<ns> (FOLLOW=1, TAIL=200)
	@$(call need_var,POD,backend)
	@$(call need_var,NS,backend)
	@$(S)/status.sh logs $(POD) $(NS)
describe: ## Describe: K=<tipo> POD=<nombre> NS=<ns>
	@$(call need_var,K,pod)
	@$(call need_var,POD,mi-pod)
	@$(S)/status.sh describe $(K) $(POD) $(NS)

# ------------------------------------------------------------------
# External Secrets (solo prod)
# ------------------------------------------------------------------
.PHONY: es-check es-apply es-status es-refresh
es-check: ## Verifica operador, Pod Identity y secrets en AWS
	@$(S)/external-secrets.sh check
es-apply: ## Aplica SecretStore y ExternalSecrets
	@$(S)/external-secrets.sh apply
es-status: ## Estado de los ExternalSecrets
	@$(S)/external-secrets.sh status
es-refresh: ## Fuerza la sincronización
	@$(S)/external-secrets.sh refresh

# ------------------------------------------------------------------
# Monitoreo
# ------------------------------------------------------------------
.PHONY: mon-install mon-dashboards mon-status mon-password mon-grafana mon-delete
mon-install: ## Instala Prometheus, Grafana y dashboards
	@$(S)/monitoring.sh install
mon-dashboards: ## Aplica solo los dashboards propios
	@$(S)/monitoring.sh dashboards
mon-status: ## Estado del monitoreo
	@$(S)/monitoring.sh status
mon-password: ## Usuario y contraseña de Grafana
	@$(S)/monitoring.sh password
mon-grafana: ## Port-forward a Grafana (GRAFANA_PORT=3100)
	@$(S)/monitoring.sh grafana
mon-delete: ## Desinstala el monitoreo y borra los volúmenes
	@$(S)/monitoring.sh delete

# ------------------------------------------------------------------
# Backend y frontend (solo prod)
# ------------------------------------------------------------------
.PHONY: versions backend-deploy backend-rollback backend-migrate backend-tags backend-status \
        backend-render backend-delete frontend-deploy frontend-rollback frontend-tags \
        frontend-status frontend-render frontend-delete
versions: ## Versión guardada vs corriendo (backend y frontend)
	@$(S)/app.sh versions
backend-deploy: ## Despliega backend: V=v1.0.5 (sin V reaplica la guardada)
	@$(S)/app.sh deploy backend $(V)
backend-rollback: ## Vuelve a la versión anterior del backend
	@$(S)/app.sh rollback backend
backend-migrate: ## Solo la migración de Prisma (V=opcional)
	@$(S)/app.sh migrate $(V)
backend-tags: ## Últimas imágenes del backend en ECR
	@$(S)/app.sh tags backend
backend-status: ## Estado del backend
	@$(S)/app.sh status backend
backend-render: ## Rinde los manifiestos del backend (V=...)
	@$(S)/app.sh render backend $(V)
backend-delete: ## Elimina el backend
	@$(S)/app.sh delete backend
frontend-deploy: ## Despliega frontend: V=v1.0.9 (sin V reaplica la guardada)
	@$(S)/app.sh deploy frontend $(V)
frontend-rollback: ## Vuelve a la versión anterior del frontend
	@$(S)/app.sh rollback frontend
frontend-tags: ## Últimas imágenes del frontend en ECR
	@$(S)/app.sh tags frontend
frontend-status: ## Estado del frontend
	@$(S)/app.sh status frontend
frontend-render: ## Rinde los manifiestos del frontend (V=...)
	@$(S)/app.sh render frontend $(V)
frontend-delete: ## Elimina el frontend
	@$(S)/app.sh delete frontend

# ------------------------------------------------------------------
# Pruebas de carga (R=0|1|2|custom)
# ------------------------------------------------------------------
.PHONY: lt-build lt-csv lt-setup lt-check lt-render lt-run lt-status lt-logs lt-clean \
        lt-teardown lt-nodegroup-up lt-nodegroup-down lt-forget
lt-build: ## Empaqueta los scripts de K6 (en tu Mac)
	@$(S)/loadtest.sh build
lt-csv: ## Genera el CSV de votantes para la UI
	@$(S)/loadtest.sh csv
lt-setup: ## Namespace, cuota y NetworkPolicies de loadtest
	@$(S)/loadtest.sh setup
lt-check: ## Verificaciones previas
	@$(S)/loadtest.sh check
lt-render: ## Muestra los manifiestos de la ronda: R=0
	@$(call need_var,R,0)
	@$(S)/loadtest.sh render $(R)
lt-run: ## Lanza la ronda y da el veredicto: R=0
	@$(call need_var,R,0)
	@$(S)/loadtest.sh run $(R)
lt-status: ## Job, pods, cuota y nodos
	@$(S)/loadtest.sh status
lt-logs: ## Logs del último Job (FOLLOW=1)
	@$(S)/loadtest.sh logs
lt-clean: ## Borra el Job
	@$(S)/loadtest.sh clean
lt-teardown: ## Borra Job, cuota, políticas y namespace
	@$(S)/loadtest.sh teardown
lt-nodegroup-up: ## Imprime el comando para subir el node group (N=1|2)
	@$(S)/loadtest.sh nodegroup up $(N)
lt-nodegroup-down: ## Imprime el comando para bajar el node group
	@$(S)/loadtest.sh nodegroup down
lt-forget: ## Olvida los rangos de votantes usados
	@$(S)/loadtest.sh forget