# Votium Infrastructure

Infraestructura como código para el sistema de votación electrónica **Votium**. Este repositorio es el único responsable del aprovisionamiento de infraestructura en AWS mediante Terraform y sigue un enfoque multi-entorno (`development`, `production`).

[![Terraform CI](https://github.com/votium/votium-infrastructure/actions/workflows/flow.yaml/badge.svg)](https://github.com/votium/votium-infrastructure/actions/workflows/flow.yaml)

---

## Tabla de contenidos

- [Tecnologías](#tecnologías)
- [Arquitectura](#arquitectura)
- [Estructura del repositorio](#estructura-del-repositorio)
- [Requisitos previos](#requisitos-previos)
- [Configuración inicial](#configuración-inicial)
- [Scripts disponibles](#scripts-disponibles)
- [Comandos disponibles](#comandos-disponibles)
- [Flujo de trabajo básico](#flujo-de-trabajo-básico)
- [Infraestructura implementada](#infraestructura-implementada)
- [GitOps con Argo CD](#gitops-con-argo-cd)
- [Documentación](#documentación)
- [Convenciones](#convenciones)
- [Roadmap](#roadmap)

---

## Tecnologías

| Tecnología | Versión | Propósito |
|------------|---------|-----------|
| [Terraform](https://www.terraform.io/) | >= 1.9.0, < 2.0.0 (pin: 1.9.8) | Provisionamiento de infraestructura |
| [AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest) | ~> 5.0 | Interacción con API de AWS |
| [GitHub Actions](https://github.com/features/actions) | — | Integración continua |

---

## Arquitectura

```mermaid
graph TB
    subgraph "AWS us-east-2"
        VPC["VPC 10.0.0.0/16<br/>Public + Private Subnets"]
        SG["Security Groups<br/>ALB · EKS · Bastion · Internal · RDS"]
        ECR["ECR Repositories<br/>frontend · backend · chaincodes"]
    end
    subgraph "State"
        S3["S3 Bucket<br/>(terraform state)"]
        DDB["DynamoDB<br/>(state locking)"]
    end
```

La infraestructura cuenta con **red (VPC)**, **seguridad (Security Groups)**, **repositorios de imágenes (ECR)**, un **clúster EKS**, **IAM OIDC para GitHub Actions** y un flujo **GitOps con Argo CD**. Consulte [`docs/architecture.md`](docs/architecture.md) para el detalle completo.

---

## Estructura del repositorio

```
├── .env.example           # Plantilla de variables de entorno
├── .terraform-version     # Versión de Terraform (1.9.8)
├── AGENTS.md              # Instrucciones para asistentes de IA
├── Makefile               # Punto de entrada para comandos
├── docs/
│   └── architecture.md    # Documentación de arquitectura
├── kubernetes/            # Recursos Kubernetes (GitOps con Argo CD)
├── plans/                 # Documentos de planificación (gitignored)
├── scripts/
│   ├── init.sh            # terraform init
│   ├── plan.sh            # terraform plan
│   ├── apply.sh           # terraform apply
│   ├── destroy.sh         # terraform destroy
│   ├── validate.sh        # terraform validate + fmt
│   ├── lint.sh            # terraform fmt -check
│   ├── bootstrap.sh       # Crear backend remoto (S3 + DynamoDB)
│   ├── cleanup.sh         # Eliminar backend remoto
│   ├── kubeconfig.sh      # Actualizar kubeconfig del clúster EKS
│   ├── k8s-status.sh      # Estado de recursos Kubernetes (solo lectura)
│   ├── k8s-db-secret.sh   # Crear Secret de PostgreSQL
│   ├── argo-bootstrap.sh  # Bootstrap de Argo CD app-of-apps
│   ├── argo-sync.sh       # Sincronizar Applications de Argo CD
│   └── argo-status.sh     # Estado de Applications de Argo CD
├── templates/
│   ├── backend.hcl.example
│   └── terraform.tfvars.example
└── terraform/
    ├── main.tf            # Módulo raíz
    ├── backend.tf         # Backend S3 + DynamoDB
    ├── providers.tf       # Provider AWS
    ├── versions.tf        # Restricciones de versión
    ├── variables.tf       # Variables del módulo raíz
    ├── locals.tf          # Locales (name_prefix, tags)
    ├── outputs.tf         # Outputs de infraestructura
    ├── environment/
    │   ├── development/terraform.tfvars
    │   └── production/terraform.tfvars
    └── modules/
        ├── networking/        # VPC, subnets, endpoints, flow logs, NAT
        ├── security-groups/   # Security groups
        ├── ecr/               # Repositorios ECR
        ├── eks/               # Clúster EKS
        └── github-actions-iam/ # IAM OIDC para GitHub Actions
```

---

## Requisitos previos

- **AWS CLI** configurado con un perfil que tenga permisos para crear recursos.
- **Terraform** v1.9.8 (recomendado: usar [`tfenv`](https://github.com/tfutils/tfenv) con el `.terraform-version` del repo).
- **Make** (para usar los targets del `Makefile`).

---

## Configuración inicial

### 1. Credenciales de AWS

Configure un perfil de AWS CLI:

```bash
aws configure --profile votium
```

### 2. Variables de entorno

Copie y edite el archivo de entorno:

```bash
cp .env.example .env
```

Edite `.env` con sus valores:

```env
AWS_PROFILE=votium
AWS_REGION=us-east-2
ENV=development
TF_STATE_BUCKET=mi-bucket-de-estado
TF_LOCK_TABLE=mi-tabla-de-locks
BACKEND_CONFIG=../templates/backend.hcl.example
```

### 3. Inicializar backend remoto (primera vez)

```bash
make bootstrap
```

Esto crea el bucket S3 y la tabla DynamoDB necesarios para almacenar el estado de Terraform.

### 4. Inicializar Terraform

```bash
make init
```

---

## Scripts disponibles

Cada script puede ejecutarse directamente o mediante su target de Make:

| Script | Make target | Descripción |
|--------|-------------|-------------|
| `scripts/init.sh` | `make init` | `terraform init` con backend config para el entorno |
| `scripts/plan.sh` | `make plan` | Genera un plan y lo guarda como `{ENV}-plan.tfplan` |
| `scripts/apply.sh` | `make apply` | Aplica el plan generado (falla si no existe) |
| `scripts/destroy.sh` | `make destroy` | Destruye la infraestructura (pide confirmación) |
| `scripts/validate.sh` | `make validate` | Ejecuta `terraform validate` + `terraform fmt -check` |
| `scripts/lint.sh` | `make lint` | Verifica formato (`terraform fmt -check -recursive`) |
| `scripts/bootstrap.sh` | `make bootstrap` | Crea el backend remoto (S3 + DynamoDB) |
| `scripts/cleanup.sh` | `make cleanup` | Elimina el backend remoto (solo después de destroy) |
| `scripts/kubeconfig.sh` | `make kubeconfig` | Actualiza kubeconfig del clúster EKS |
| `scripts/argo-bootstrap.sh` | `make argo-bootstrap` | Bootstrap de Argo CD app-of-apps |
| `scripts/argo-sync.sh` | `make argo-sync` | Sincroniza Applications de Argo CD |
| `scripts/argo-status.sh` | `make argo-status` | Estado de Applications de Argo CD |
| `scripts/k8s-status.sh` | `make k8s-status` | Estado de clúster/namespaces en kubectl |

---

## Comandos disponibles

```bash
# Verificar formato y sintaxis
make validate

# Planificar cambios (development por defecto)
make plan

# Aplicar cambios
make apply

# Planificar en producción
ENV=production make plan

# Destruir infraestructura
make destroy
```

---

## Flujo de trabajo básico

```mermaid
flowchart LR
    A["make validate"] --> B["make plan"]
    B --> C["make apply"]
    C --> D["make plan ENV=production"]
    D --> E["make apply ENV=production"]
```

1. Editar archivos `.tf` en `terraform/`.
2. Validar: `make validate` (formato + sintaxis).
3. Planificar: `make plan` (genera `development-plan.tfplan`).
4. Aplicar: `make apply` (usa el plan generado).
5. Repetir para producción: `ENV=production make plan && ENV=production make apply`.

---

## Infraestructura implementada

| Componente | Estado | Módulo |
|-----------|--------|--------|
| VPC con subnets públicas/privadas | Implementado | `networking` |
| Internet Gateway | Implementado | `networking` |
| NAT Gateway (egress a Internet) | Implementado | `networking` |
| Tablas de ruteo públicas y privadas | Implementado | `networking` |
| VPC Endpoints (S3, ECR API, ECR DKR, STS) | Implementado | `networking` |
| VPC Flow Logs (opcional por entorno) | Implementado | `networking` |
| Security Groups (ALB, EKS, Bastion, Internal, RDS) | Implementado | `security-groups` |
| Repositorios ECR (frontend, backend, chaincodes, postgres) | Implementado | `ecr` |
| CI (fmt + validate + kustomize en GitHub Actions) | Implementado | `.github/workflows/flow.yaml` |
| Clúster EKS | Implementado | `eks` |
| GitHub Actions OIDC IAM | Implementado | `github-actions-iam` |
| GitOps con Argo CD (app-of-apps, backend, database) | Implementado | `kubernetes/argocd` |
| Balanceador de carga | No implementado | — |
| WAF | No implementado | — |
| Monitoreo y logging | No implementado | — |

---

## GitOps con Argo CD

- Los recursos de Kubernetes se gestionan con **Argo CD** vía el patrón **app-of-apps** (`kubernetes/argocd/`).
- El núcleo transversal (namespaces, network-policies, resource-quotas, limit-ranges, rbac) se aplica como `Directory` por la Application `votium-base`.
- El **backend** y la **base de datos PostgreSQL** usan Kustomize `base` + `overlays/<env>` para variar la imagen por entorno.
- El **bootstrap inicial** instala solo el namespace y la Application raíz: `make argo-bootstrap` (`kubectl apply -k kubernetes/argocd/bootstrap`).
- El egreso del repo-server hacia GitHub requiere **NAT Gateway** (`enable_nat_gateway`).

---

## Documentación

| Archivo | Propósito |
|---------|-----------|
| [`docs/architecture.md`](docs/architecture.md) | Arquitectura detallada con diagramas |
| [`AGENTS.md`](AGENTS.md) | Instrucciones para asistentes de IA |
| [`plans/`](plans/) | Documentos de planificación (gitignored) |

---

## Convenciones

- **Nomenclatura de recursos**: `{project}-{environment}-{recurso}` (ej. `votium-development-vpc`).
- **Tags**: Todos los recursos incluyen `Project`, `Environment`, `ManagedBy` y `Repository`.
- **Etiquetas ECR**: Inmutables (`IMMUTABLE`), no se permite sobrescribir tags.
- **Cifrado**: AES256 para repositorios ECR y bucket de estado.
- **Formato Terraform**: Se verifica con `terraform fmt -check -recursive` en CI y en `make validate`.
- **Scripts**: Todos usan `set -euo pipefail` para fail rápido.
- **Entornos**: Los cambios se planifican y aplican primero en `development`, luego en `production`.

---

## Roadmap

Los siguientes componentes están planificados para futuras iteraciones:

- [ ] Balanceador de carga (Application Load Balancer)
- [ ] Ingress/ALB en Kubernetes
- [ ] Frontend (despliegue vía Argo CD)
- [ ] Hyperledger Fabric (despliegue vía Argo CD)
- [ ] WAF (AWS Web Application Firewall)
- [ ] Monitoreo (Amazon CloudWatch, Prometheus)
- [ ] Logging centralizado
