# Arquitectura de Infraestructura — Votium

## Descripción general

Este repositorio (`votium-infrastructure`) aprovisiona la infraestructura de AWS para el sistema de votación electrónica **Votium** mediante Terraform y despliega las aplicaciones Kubernetes mediante **GitOps con Argo CD**. La infraestructura se despliega en la región `us-east-2` y soporta dos entornos: `development` y `production`.

La infraestructura se divide en dos capas:

- **Plataforma (Terraform)**: VPC, subnets, Security Groups, ECR, EKS y el IAM OIDC de GitHub Actions.
- **Aplicaciones (Argo CD)**: el estado de los recursos Kubernetes dentro del clúster (backend, PostgreSQL y los recursos transversales).

Diagrama de la arquitectura actual:

```mermaid
graph TB
    subgraph "AWS us-east-2"
        subgraph "VPC (10.0.0.0/16)"
            subgraph "Public Subnets"
                PUBLIC1["public-az-a<br/>10.0.1.0/24"]
                PUBLIC2["public-az-b<br/>10.0.2.0/24"]
                PUBLIC3["public-az-c<br/>10.0.3.0/24"]
            end

            subgraph "Private Subnets"
                PRIV1["private-az-a<br/>10.0.10.0/24"]
                PRIV2["private-az-b<br/>10.0.11.0/24"]
                PRIV3["private-az-c<br/>10.0.12.0/24"]
            end

            IGW["Internet Gateway"]
            IGW --> PUBLIC1
            IGW --> PUBLIC2
            IGW --> PUBLIC3

            subgraph "VPC Endpoints"
                S3_EP["S3 Gateway Endpoint"]
                ECR_API["ECR API Interface Endpoint"]
                ECR_DKR["ECR DKR Interface Endpoint"]
                STS["STS Interface Endpoint"]
            end

            subgraph "Security Groups"
                SG_ALB["ALB SG<br/>(80,443 from 0.0.0.0/0)"]
                SG_EKS_CLUSTER["EKS Cluster SG<br/>(443 from VPC)"]
                SG_EKS_NODES["EKS Nodes SG<br/>(1025-65535, 443)"]
                SG_BASTION["Bastion SG<br/>(22 from trusted CIDRs)"]
                SG_INTERNAL["Internal SG<br/>(all traffic within VPC)"]
                SG_RDS["RDS SG<br/>(5432,3306 from private)"]
            end

            PUBLIC1 --- SG_ALB
            PRIV1 --- SG_EKS_CLUSTER
            PRIV1 --- SG_EKS_NODES
            PRIV1 --- SG_BASTION
            PRIV1 --- SG_INTERNAL
            PRIV1 --- SG_RDS
        end

        subgraph "ECR"
            ECR_FRONTEND["votium-dev-frontend"]
            ECR_BACKEND["votium-dev-backend"]
            ECR_CHAINCODES["votium-dev-chaincodes"]
        end

        subgraph "State Backend (S3 + DynamoDB)"
            S3_BUCKET["votium-terraform-state-dev"]
            DYNAMODB["votium-terraform-locks-dev"]
        end
    end
```

## Componentes implementados

### 1. Red (VPC)

El módulo `networking` crea una VPC completa con conectividad a Internet y a servicios gestionados de AWS.

| Recurso | Descripción |
|---------|-------------|
| **VPC** | CIDR `10.0.0.0/16` con DNS resolution y hostnames habilitados |
| **Subnets públicas** | Una por zona de disponibilidad, con IP pública automática y etiquetadas para ELB de Kubernetes |
| **Subnets privadas** | Una por zona de disponibilidad, etiquetadas para ELB interno de Kubernetes |
| **Internet Gateway** | Conecta las subnets públicas a Internet |
| **Route tables** | Tabla pública con ruta `0.0.0.0/0` → IGW; tabla privada por AZ sin ruta a Internet |
| **VPC Flow Logs** | Opcional por entorno (deshabilitado en dev, habilitado en prod con 90 días de retención) |
| **IAM Role para Flow Logs** | Rol y política para que VPC Flow Logs publique en CloudWatch Logs |

**VPC Endpoints** (para tráfico privado sin NAT):

| Endpoint | Tipo | Propósito |
|----------|------|-----------|
| S3 | Gateway | Acceso a S3 desde subnets públicas y privadas |
| ECR API | Interface | Llamadas a la API de ECR desde subnets privadas |
| ECR DKR | Interface | Pull/push de imágenes Docker desde subnets privadas |
| STS | Interface | Obtención de tokens STS desde subnets privadas |

Los endpoints de interfaz comparten un Security Group dedicado que permite tráfico HTTPS (443) desde toda la VPC.

### 2. Seguridad (Security Groups)

El módulo `security-groups` define seis grupos de seguridad. Todos se crean en todas las configuraciones; el Bastion SG solo se crea si `allowed_ssh_cidrs` tiene al menos un elemento.

| Security Group | Reglas de entrada | Reglas de salida |
|----------------|------------------|-------------------|
| **ALB** | HTTP(80) y HTTPS(443) desde `0.0.0.0/0` | Todo el tráfico |
| **EKS Cluster** | HTTPS(443) desde la VPC y subnets privadas | Todo el tráfico |
| **EKS Nodes** | TCP(1025-65535) desde EKS Cluster SG; HTTPS(443) desde subnets privadas | Todo el tráfico |
| **Bastion** | SSH(22) desde CIDR autorizados | Todo el tráfico |
| **Internal** | Todo el tráfico interno desde el CIDR de la VPC | Todo el tráfico |
| **RDS** | PostgreSQL(5432) y MySQL(3306) desde subnets privadas | Todo el tráfico |

### 3. Repositorios de imágenes (ECR)

El módulo `ecr` crea tres repositorios para las imágenes de la aplicación:

| Repositorio | Nomenclatura | Propósito |
|-------------|-------------|-----------|
| Frontend | `{prefix}-frontend` | Aplicación frontend |
| Backend | `{prefix}-backend` | API backend |
| Chaincodes | `{prefix}-chaincodes` | Chaincodes de Hyperledger Fabric |

Todos los repositorios comparten estas características:

- **Etiquetas inmutables** (`IMMUTABLE`): no se permite sobrescribir una etiqueta existente.
- **Cifrado AES256** en reposo.
- **Escaneo automático** de vulnerabilidades al subir imágenes (`scan_on_push`).
- **Política de ciclo de vida**: elimina imágenes no etiquetadas después de 14 días y conserva solo las últimas N imágenes etiquetadas (5 en dev, 20 en prod).

### 4. Backend de estado remoto

El estado de Terraform se almacena en un bucket S3 con DynamoDB para bloqueo concurrente, ambos creados mediante el script `bootstrap.sh`:

- **Bucket S3**: `votium-terraform-state-dev` con versionado, cifrado AES256 y bloqueo de acceso público.
- **Tabla DynamoDB**: `votium-terraform-locks-dev` con clave primaria `LockID` (String) y facturación bajo demanda (`PAY_PER_REQUEST`).

El backend se configura en `terraform/backend.tf` y es sobreescribible mediante `BACKEND_CONFIG` durante `terraform init`.

### 5. Integración continua (CI)

El flujo de trabajo de GitHub Actions (`flow.yaml`) se ejecuta en pull requests y pushes a `main` que modifican archivos en `terraform/` o `templates/`. Pasos:

1. `terraform fmt -check -recursive` — verifica formato.
2. `terraform init -backend=false` — inicializa módulos sin backend remoto.
3. `terraform validate` — valida la configuración.

## Estrategia de entornos

| Aspecto | development | producción |
|---------|-------------|------------|
| Zonas de disponibilidad | 2 (`a`, `b`) | 3 (`a`, `b`, `c`) |
| VPC Flow Logs | Deshabilitado | Habilitado (90 días) |
| SSH entrante | Sin reglas | `10.0.0.0/8` |
| Retención de imágenes ECR | 5 | 20 |
| Prefijo de recursos | `votium-development-*` | `votium-production-*` |

## Flujo de despliegue

```mermaid
flowchart LR
    DEV["Editar código\nTerraform"] --> VALIDATE["make validate\n(fmt + validate)"]
    VALIDATE --> PLAN["make plan\n(ENV=development)"]
    PLAN --> APPLY["make apply"]
    APPLY --> TEST["Verificar\ninfraestructura"]
    TEST --> PR["Abrir PR a main"]
    PR --> CI["CI: fmt + init + validate"]
    CI --> MERGE["Merge a main"]
    MERGE --> PROD_PLAN["make plan\nENV=production"]
    PROD_PLAN --> PROD_APPLY["make apply\nENV=production"]
```

## Dependencias entre componentes

```mermaid
graph LR
    VPC["networking\n(VPC + subnets + endpoints)"] --> SG["security-groups\n(Security Groups)"]
    VPC --> ECR["ecr\n(ECR Repositories)"]
```

El módulo `networking` debe desplegarse primero porque `security-groups` consume el `vpc_id` y los CIDR de las subnets.

## GitOps con Argo CD

Argo CD se despliega con el patrón **app-of-apps** (`kubernetes/argocd/`):

- `votium-base` (`Directory`): namespaces, network-policies, resource-quotas, limit-ranges y rbac.
- `votium-backend` y `votium-database` (Kustomize): `base` + `overlays/<env>` para variar la imagen por entorno.
- `votium-argocd`: auto-gestionado; el bootstrap (`kubernetes/argocd/bootstrap`) aplica únicamente el namespace y la Application raíz.

Flujo de despliegue del backend:

```mermaid
flowchart LR
    API["votium-api (GitHub Actions)"] --> ECR["push imagen a ECR"]
    ECR --> PR["PR actualiza image tag\nen overlay Kustomize"]
    PR --> REPO["merge en votium-infrastructure"]
    REPO --> ARGO["Argo CD detecta el cambio"]
    ARGO --> SYNCDEP["app sync: deploy nuevo backend en ns backend"]
```

Prerrequisito de red: el repo-server de Argo CD necesita egreso a GitHub (HTTPS 443 / SSH 22), habilitado por el **NAT Gateway** (`enable_nat_gateway`).

## Notas importantes

- El clúster EKS está desplegado (módulo `eks`) y los recursos de aplicación se gestionan con GitOps mediante Argo CD; no se aplican de forma imperativa con `kubectl` salvo el bootstrap inicial.
- No existe balanceador de carga, WAF, monitoreo ni sistema de logging desplegados.
- El script `kubeconfig.sh` actualiza el kubeconfig del clúster EKS de destino.
