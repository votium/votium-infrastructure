# Plan de Implementación: Infraestructura de Red en AWS con Terraform

> **Proyecto:** Votium — Infraestructura como Código  
> **Repositorio:** `votium-infrastructure`  
> **Objetivo:** Aprovisionar la infraestructura de red en AWS mediante Terraform para soportar el despliegue del sistema de votación electrónica Votium.

---

## Estructura actual del repositorio (referencia)

```
votium-infrastructure/
├── terraform/
│   ├── backend.tf             # Vacío
│   ├── environment/
│   │   ├── development/       # Directorio vacío
│   │   └── production/        # Directorio vacío
│   ├── locals.tf              # Vacío
│   ├── modules/
│   │   └── structure.md       # Define: networking/, security-groups/, iam/, ecr/, eks/, ...
│   ├── outputs.tf             # Vacío
│   ├── providers.tf           # Vacío
│   ├── variables.tf           # Vacío
│   └── versions.tf            # Vacío
├── templates/
│   ├── terraform.tfvars.example  # Vacío
│   └── backend.hcl.example       # Vacío
├── scripts/
│   ├── init.sh / plan.sh / apply.sh / validate.sh / lint.sh / destroy.sh / bootstrap.sh / cleanup.sh
│   └── kubeconfig.sh          # Todos vacíos
├── plans/                     # Directorio para planes (vacío)
├── .terraform-version         # Vacío
├── Makefile                   # Vacío
├── .gitignore                 # Vacío
└── README.md
```

## Cambios necesarios sobre la estructura existente

Se crean únicamente los archivos que la estructura ya define implícitamente o que son estrictamente necesarios para la implementación:

| Archivo | Justificación |
|---|---|
| `terraform/main.tf` | No existe en la estructura actual pero es necesario como punto de entrada del root module para orquestar las llamadas a los módulos. Es el archivo central de configuración de Terraform. |
| `terraform/modules/networking/*.tf` | Ya declarado en `modules/structure.md`. Se materializa el directorio y archivos del módulo. |
| `terraform/modules/security-groups/*.tf` | Idem. |
| `terraform/environment/development/terraform.tfvars` | Ya declarado en `environment/structure.md`. |
| `terraform/environment/production/terraform.tfvars` | Idem. |
| `templates/terraform.tfvars.example` | Archivo ya existe (vacío), se completa con valores de ejemplo. |
| `templates/backend.hcl.example` | Archivo ya existe (vacío), se completa. |

No se modifican ni mueven archivos existentes; solo se completan los que están vacíos y se crean los estrictamente necesarios.

---

## Fases de implementación

---

### Fase 0: Configuración inicial de Terraform y bootstrapping

**Objetivo:** Establecer la base del proyecto Terraform: versiones, provider de AWS, backend remoto, variables fundamentales y convenciones de nomenclatura.

**Dependencias:** Ninguna (es el punto de partida).

**Archivos a implementar o modificar:**

| Archivo | Acción |
|---|---|
| `.terraform-version` | Definir la versión de Terraform (ej. `1.9.0`). Usar [tfenv](https://github.com/tfutils/tfenv) o [tenv](https://github.com/tofuutils/tenv) para gestionarla. |
| `terraform/versions.tf` | Bloque `terraform {}` con `required_version` y `required_providers` (AWS provider). |
| `terraform/providers.tf` | Configuración del provider `aws` con `region`, `default_tags`, y perfil de credenciales. |
| `terraform/backend.tf` | Configuración del backend S3 con DynamoDB para state locking. Usar `bucket`, `key`, `region`, `dynamodb_table`, `encrypt`. |
| `terraform/variables.tf` | Declarar variables raíz: `project_name`, `environment`, `aws_region`, `vpc_cidr`, `availability_zones`, `subnet_tags`, `enable_nat_gateway`, `single_nat_gateway` (para entornos no productivos), `enable_vpn_gateway`, `enable_flow_logs`, `tags`. |
| `terraform/locals.tf` | Definir `common_tags` con valores como `Project = var.project_name`, `Environment = var.environment`, `ManagedBy = "Terraform"`, `Repo = "votium-infrastructure"`. Incluir `name_prefix` reutilizable. |
| `terraform/main.tf` | Crear el archivo con la estructura inicial (aún sin llamadas a módulos). Servirá como placeholder hasta la Fase 3. |
| `.gitignore` | Ignorar `*.tfstate`, `*.tfstate.*`, `.terraform/`, `*.tfvars` (excepto `*.example`), `crash.log`, `override.tf`, `override.tf.json`. |
| `templates/backend.hcl.example` | Template del backend con valores placeholder para `bucket`, `dynamodb_table`, `key`, `region`. |

**Recursos de AWS creados en esta fase:**

- **S3 bucket** para el backend de Terraform state (debe crearse fuera de Terraform, vía AWS CLI o script bootstrap).
- **Tabla DynamoDB** para state locking (también fuera de Terraform).

> **Nota:** Estos recursos se aprovisionan manualmente o con un script de bootstrap. Terraform no puede gestionar su propio backend.

**Validación:**

```bash
# 1. Verificar que los archivos HCL tienen sintaxis válida
terraform -chdir=terraform fmt -check -recursive

# 2. Inicializar Terraform con backend remoto
scripts/bootstrap.sh   # Crea S3 + DynamoDB vía AWS CLI
terraform -chdir=terraform init -backend-config=../templates/backend.hcl.example

# 3. Validar configuración sin recursos
terraform -chdir=terraform validate

# 4. Verificar formato
terraform -chdir=terraform fmt -recursive
```

**Buenas prácticas:**
- No hardcodear el nombre del bucket S3; parametrizarlo o usar un script de bootstrap.
- Usar `default_tags` en el provider AWS para que todos los recursos hereden tags automáticamente.
- Bloquear versiones de providers con `~>` para evitar roturas por cambios mayores no controlados.

---

### Fase 1: Módulo de red (`networking`)

**Objetivo:** Crear un módulo reutilizable que encapsule toda la infraestructura de red: VPC, subnets, gateway, tablas de enrutamiento y endpoints.

**Dependencias:** Fase 0 completada (estructura del root module lista).

**Archivos a implementar:**

```
terraform/modules/networking/
├── versions.tf       # required_providers heredado
├── variables.tf      # Entradas del módulo
├── main.tf           # Recursos de red
└── outputs.tf        # Salidas del módulo
```

**Variables del módulo (`variables.tf`):**

| Variable | Propósito |
|---|---|
| `vpc_cidr` | Bloque CIDR de la VPC (ej. `10.0.0.0/16`). |
| `availability_zones` | Lista de AZs donde desplegar subnets (mínimo 2, recomendado 3). |
| `public_subnet_cidrs` | Lista de CIDR para subnets públicas (debe coincidir en longitud con AZs). |
| `private_subnet_cidrs` | Lista de CIDR para subnets privadas. |
| `enable_nat_gateway` | Booleano para crear NAT Gateway. |
| `single_nat_gateway` | Booleano: `true` para una sola NAT (ahorro en dev), `false` para una por AZ (HA en prod). |
| `enable_vpn_gateway` | Booleano para VPN Gateway (futuro). |
| `enable_flow_logs` | Booleano para VPC Flow Logs. |
| `flow_logs_retention_days` | Días de retención de logs. |
| `name_prefix` | Prefijo para nombres de recursos. |
| `common_tags` | Mapa de tags estándar. |

**Recursos de AWS creados en el módulo:**

| Recurso | Cantidad | Propósito |
|---|---|---|
| `aws_vpc` | 1 | Red aislada para Votium. DNS support y hostnames habilitados. |
| `aws_subnet` (public) | `length(var.availability_zones)` | Subredes públicas para Load Balancers, NAT Gateways, bastion. |
| `aws_subnet` (private) | `length(var.availability_zones)` | Subredes privadas para EKS worker nodes y aplicaciones. |
| `aws_internet_gateway` | 1 | Salida a Internet desde subnets públicas. |
| `aws_eip` (NAT) | 1 o `length(AZs)` | IPs elásticas para NAT Gateways. |
| `aws_nat_gateway` | 1 o `length(AZs)` | Traducción de direcciones para subnets privadas. |
| `aws_route_table` (public) | 1 | Ruta por defecto `0.0.0.0/0` → IGW. |
| `aws_route_table` (private) | 1 o `length(AZs)` | Ruta por defecto `0.0.0.0/0` → NAT GW. |
| `aws_route_table_association` | `sum(subnets)` | Asociar cada subnet a su tabla de rutas. |
| `aws_vpc_endpoint` (S3) | 1 | Gateway endpoint para tráfico S3 sin pasar por NAT. |
| `aws_vpc_endpoint` (ECR API) | `length(AZs)` | Interface endpoint para ECR API (necesario para EKS). |
| `aws_vpc_endpoint` (ECR DKR) | `length(AZs)` | Interface endpoint para ECR Docker. |
| `aws_vpc_endpoint` (STS) | `length(AZs)` | Interface endpoint para STS (necesario para EKS IRSA). |
| `aws_flow_log` | 1 | Registro de tráfico de red en CloudWatch Logs. |
| `aws_cloudwatch_log_group` | 1 | Grupo de logs para Flow Logs. |
| `aws_vpc_ipv4_cidr_block_association` | *opcional* | CIDR secundario si se requiere expansión futura. |

> **Decisión de diseño:** Los VPC Endpoints para ECR y STS se incluyen porque son recursos de red (no de aplicación) y son prerrequisitos para que EKS funcione correctamente. Sin ellos, el tráfico hacia estos servicios saldría por NAT incrementando costos y latencia.

**Salidas del módulo (`outputs.tf`):**

| Salida | Descripción |
|---|---|
| `vpc_id` | ID de la VPC. |
| `public_subnet_ids` | Lista de IDs de subnets públicas. |
| `private_subnet_ids` | Lista de IDs de subnets privadas. |
| `public_route_table_id` | ID de la tabla de rutas pública. |
| `private_route_table_ids` | IDs de tablas de rutas privadas. |
| `nat_gateway_ips` | IPs públicas de los NAT Gateways. |
| `vpc_cidr` | CIDR de la VPC. |
| `s3_gateway_endpoint_id` | ID del endpoint S3 Gateway. |
| `availability_zones` | AZs utilizadas. |

**Validación:**

```bash
terraform -chdir=terraform/modules/networking init
terraform -chdir=terraform/modules/networking validate
terraform -chdir=terraform fmt -check -recursive
```

**Buenas prácticas:**
- Usar `cidrsubnet()` para calcular CIDR de subnets dinámicamente en vez de hardcodearlos.
- Asignar tags descriptivos a cada subnet (ej. `Tier = "public"`, `Tier = "private"`, `kubernetes.io/role/elb = "1"` para etiquetado automático de ALB).
- Utilizar `lifecycle` con `create_before_destroy` en recursos críticos como NAT Gateways para minimizar downtime.
- Para VPC Endpoints de interfaz, asociar los Security Groups apropiados desde el módulo `security-groups`.
- Habilitar `enable_dns_hostnames` y `enable_dns_support` en la VPC (requisito para EKS).

---

### Fase 2: Módulo de grupos de seguridad (`security-groups`)

**Objetivo:** Crear un módulo reutilizable que defina los Security Groups necesarios para los distintos componentes del sistema, siguiendo el principio de mínimo privilegio.

**Dependencias:** Fase 1 (necesita `vpc_id` como entrada).

**Archivos a implementar:**

```
terraform/modules/security-groups/
├── versions.tf       # required_providers
├── variables.tf      # Entradas del módulo (vpc_id, vpc_cidr, etc.)
├── main.tf           # Definición de Security Groups y reglas
└── outputs.tf        # IDs de los Security Groups creados
```

**Recursos de AWS creados:**

| Security Group | Propósito | Reglas de entrada principales |
|---|---|---|
| `alb` | Para el futuro Application Load Balancer | HTTP (80) y HTTPS (443) desde `0.0.0.0/0`. |
| `eks_cluster` | Plano de control de EKS | Puerto 443 (Kubernetes API) desde CIDR de VPC + subnets privadas. |
| `eks_nodes` | Nodos worker de EKS | Puertos del cluster (TCP 1025-65535) desde `eks_cluster`; puerto 443 (pods) desde subnets privadas. |
| `bastion` | Host de salto (opcional) | SSH (22) desde IPs de administración o VPN. |
| `internal` | Comunicación entre servicios | Todo tráfico interno desde CIDR de VPC (regla por defecto). |
| `rds` | Base de datos (futuro) | TCP 5432 (PostgreSQL) o 3306 (MySQL) desde subnets privadas. |
| `vpc_endpoints` | Endpoints de VPC (ECR, STS) | HTTPS (443) desde subnets privadas. |

**Variables del módulo:**

| Variable | Propósito |
|---|---|
| `vpc_id` | VPC donde crear los Security Groups. |
| `vpc_cidr` | CIDR de la VPC para reglas internas. |
| `private_subnet_cidrs` | CIDR de subnets privadas. |
| `allowed_ssh_cidrs` | Lista de CIDR permitidos para SSH (bastion). |
| `name_prefix` | Prefijo para nombres. |
| `common_tags` | Tags estándar. |

**Salidas del módulo:**

| Salida | Descripción |
|---|---|
| `alb_security_group_id` | ID del SG del ALB. |
| `eks_cluster_security_group_id` | ID del SG del plano de control EKS. |
| `eks_nodes_security_group_id` | ID del SG de nodos EKS. |
| `bastion_security_group_id` | ID del SG del bastion. |
| `internal_security_group_id` | ID del SG de comunicación interna. |
| `vpc_endpoints_security_group_id` | ID del SG de endpoints. |

**Validación:**

```bash
terraform -chdir=terraform/modules/security-groups init
terraform -chdir=terraform/modules/security-groups validate
```

**Buenas prácticas:**
- Usar `aws_security_group` con `name_prefix` en lugar de `name` fijo para evitar conflictos en destroying/recreating.
- Referenciar otros Security Groups por ID en lugar de CIDR cuando sea posible (ej. `source_security_group_id` en lugar de `cidr_blocks`), para un control más granular y dinámico.
- Incluir reglas de egreso explícitas — no confiar en la regla `allow_all` por defecto.
- Documentar cada regla con `description` para trazabilidad.

---

### Fase 3: Integración en el módulo raíz

**Objetivo:** Conectar los módulos creados en las fases 1 y 2 dentro del root module (`terraform/`), cableando entradas y salidas.

**Dependencias:** Fases 1 y 2 completadas.

**Archivos a modificar:**

| Archivo | Acción |
|---|---|
| `terraform/main.tf` | Añadir llamadas a los módulos `networking` y `security-groups`. |
| `terraform/variables.tf` | Verificar que todas las variables necesarias por los módulos están declaradas a nivel raíz. |
| `terraform/outputs.tf` | Exponer salidas del root module con valores provenientes de los módulos. |
| `terraform/locals.tf` | Refinar `common_tags` y añadir valores de mapping si es necesario. |

**Estructura del `main.tf`:**

```
module "networking" {
  source = "./modules/networking"

  vpc_cidr               = var.vpc_cidr
  availability_zones     = var.availability_zones
  public_subnet_cidrs    = var.public_subnet_cidrs
  private_subnet_cidrs   = var.private_subnet_cidrs
  enable_nat_gateway     = var.enable_nat_gateway
  single_nat_gateway     = var.single_nat_gateway
  enable_flow_logs       = var.enable_flow_logs
  name_prefix            = local.name_prefix
  common_tags            = local.common_tags
}

module "security_groups" {
  source = "./modules/security-groups"

  vpc_id                = module.networking.vpc_id
  vpc_cidr              = module.networking.vpc_cidr
  private_subnet_cidrs  = module.networking.private_subnet_cidrs
  allowed_ssh_cidrs     = var.allowed_ssh_cidrs
  name_prefix           = local.name_prefix
  common_tags           = local.common_tags

  depends_on = [module.networking]
}
```

**Outputs del root module:**

| Output | Fuente |
|---|---|
| `vpc_id` | `module.networking.vpc_id` |
| `public_subnet_ids` | `module.networking.public_subnet_ids` |
| `private_subnet_ids` | `module.networking.private_subnet_ids` |
| `alb_security_group_id` | `module.security_groups.alb_security_group_id` |
| `eks_cluster_security_group_id` | `module.security_groups.eks_cluster_security_group_id` |
| `eks_nodes_security_group_id` | `module.security_groups.eks_nodes_security_group_id` |

**Validación:**

```bash
terraform -chdir=terraform init
terraform -chdir=terraform validate
terraform -chdir=terraform fmt -check -recursive
```

**Buenas prácticas:**
- Usar `depends_on` explícito para definir el orden correcto de creación entre módulos. Terraform infiere la mayoría de dependencias vía referencias, pero es mejor ser explícito cuando un módulo entero depende de otro.
- Exponer outputs con descripciones claras para que otros equipos (backend/frontend) sepan qué valores consumir en sus pipelines.

---

### Fase 4: Configuración por entorno

**Objetivo:** Definir valores específicos para los entornos `development` y `production`, y crear ejemplos para facilitar la incorporación de nuevos entornos.

**Dependencias:** Fase 3 (variables del root module definidas).

**Archivos a implementar o modificar:**

| Archivo | Acción |
|---|---|
| `terraform/environment/development/terraform.tfvars` | Crear con valores de desarrollo. |
| `terraform/environment/production/terraform.tfvars` | Crear con valores de producción. |
| `templates/terraform.tfvars.example` | Completar con un ejemplo genérico con placeholders. |

**Diferencias clave entre entornos:**

| Parámetro | Development | Production |
|---|---|---|
| `vpc_cidr` | `10.0.0.0/16` | `10.0.0.0/16` (o diferente si hay peering) |
| `availability_zones` | 2 AZs | 3 AZs |
| `single_nat_gateway` | `true` (ahorro) | `false` (alta disponibilidad) |
| `enable_flow_logs` | `false` (ahorro) | `true` (auditoría) |
| `flow_logs_retention_days` | 7 | 90 o 365 |
| `allowed_ssh_cidrs` | IPs del equipo | IPs de administración + VPN corporativa |

**Validación:**

```bash
# Plan para development
terraform -chdir=terraform plan \
  -var-file=environment/development/terraform.tfvars \
  -out=dev-plan.tfplan

# Plan para production
terraform -chdir=terraform plan \
  -var-file=environment/production/terraform.tfvars \
  -out=prod-plan.tfplan

# Verificar que los planes son válidos
terraform -chdir=terraform show -json dev-plan.tfplan | jq '.'
```

**Buenas prácticas:**
- No hardcodear valores sensibles en `terraform.tfvars`. Usar variables de entorno o AWS Secrets Manager para secretos.
- Versionar los `*.tfvars` en el repositorio (no son secretos per se; contienen configuración, no credenciales).
- Mantener `backend.hcl` separado por entorno, no dentro de `terraform.tfvars`.

---

### Fase 5: Automatización y scripts

**Objetivo:** Completar los scripts auxiliares y la integración continua para que el flujo de trabajo sea repetible y automatizable.

**Dependencias:** Fases 0-4 completadas.

**Archivos a implementar o modificar:**

| Archivo | Acción |
|---|---|
| `scripts/bootstrap.sh` | Script para crear el bucket S3 y tabla DynamoDB del backend. Usar `aws s3api` y `aws dynamodb`. |
| `scripts/init.sh` | `terraform init -backend-config=../templates/backend.hcl.example -reconfigure` |
| `scripts/plan.sh` | `terraform plan -var-file=environment/${ENV}/terraform.tfvars -out=${ENV}-plan.tfplan` |
| `scripts/apply.sh` | `terraform apply ${ENV}-plan.tfplan` |
| `scripts/validate.sh` | `terraform validate && terraform fmt -check -recursive` |
| `scripts/lint.sh` | `tflint --recursive` (si se adopta tflint) o `terraform fmt -check -recursive`. |
| `scripts/destroy.sh` | `terraform destroy -var-file=environment/${ENV}/terraform.tfvars` con confirmación. |
| `scripts/cleanup.sh` | Script para eliminar el backend S3 + DynamoDB (solo para destrucción completa). |
| `Makefile` | Simplificar comandos comunes: `make init`, `make plan`, `make apply`, `make destroy`, `make validate`, `make lint`. |
| `.github/workflows/flow.yaml` | Workflow básico de CI: `terraform fmt`, `terraform validate`, `tflint`, `terraform plan` en cada PR. |

**Scripts clave - comportamiento esperado:**

1. **`bootstrap.sh`** — Verifica si el bucket S3 existe; si no, lo crea con versioning y cifrado. Crea la tabla DynamoDB con `BillingMode=PAY_PER_REQUEST` y `HashKey=LockID`.

2. **`init.sh`** — Ejecuta `terraform init` apuntando al backend correcto según la variable `ENV`.

3. **`plan.sh`** — Ejecuta `terraform plan` con el `-var-file` correspondiente al entorno, y opcionalmente guarda el plan.

4. **`apply.sh`** — Aplica el plan generado por `plan.sh`.

**Validación:**

```bash
# Ciclo completo de validación
scripts/validate.sh            # Lint + formato
scripts/init.sh                # Inicialización
scripts/plan.sh                # Plan (sin aplicar)
# Revisar plan manualmente
```

**Buenas prácticas:**
- Encerrar todos los scripts con `set -euo pipefail` para fallar ante cualquier error.
- Usar variables de entorno (`ENV`, `AWS_PROFILE`) en lugar de parámetros posicionales.
- En CI/CD, ejecutar `terraform plan` en Pull Requests y `terraform apply` solo en merge a rama principal.
- Incluir un paso de aprobación manual antes de `apply` en producción.

---

## Árbol final esperado (solo archivos de red)

```
votium-infrastructure/
├── .terraform-version
├── .gitignore
├── Makefile
├── README.md
├── plans/
│   └── networking-infrastructure-plan.md
├── templates/
│   ├── terraform.tfvars.example
│   └── backend.hcl.example
├── scripts/
│   ├── bootstrap.sh
│   ├── init.sh
│   ├── plan.sh
│   ├── apply.sh
│   ├── destroy.sh
│   ├── validate.sh
│   ├── lint.sh
│   ├── cleanup.sh
│   └── kubeconfig.sh
├── .github/
│   └── workflows/
│       └── flow.yaml
└── terraform/
    ├── main.tf                   # Llamadas a módulos
    ├── versions.tf               # Versiones
    ├── providers.tf              # Provider AWS
    ├── backend.tf                # Backend S3 + DynamoDB
    ├── variables.tf              # Variables raíz
    ├── locals.tf                 # Tags y locales
    ├── outputs.tf                # Outputs raíz
    ├── modules/
    │   ├── networking/
    │   │   ├── versions.tf
    │   │   ├── variables.tf
    │   │   ├── main.tf
    │   │   └── outputs.tf
    │   └── security-groups/
    │       ├── versions.tf
    │       ├── variables.tf
    │       ├── main.tf
    │       └── outputs.tf
    └── environment/
        ├── development/
        │   └── terraform.tfvars
        └── production/
            └── terraform.tfvars
```

---

## Recursos explícitamente excluidos del plan

| Recurso | Motivo |
|---|---|
| EKS cluster | Pertenece al plano de aplicaciones/Kubernetes. Se desplegará posteriormente. |
| ECR repositories | Gestión de imágenes de contenedores, fuera del alcance de red. |
| WAF / AWS Shield | Seguridad a nivel de aplicación, no de red. |
| Load Balancer (ALB/NLB) | Recurso de aplicación, se creará junto con EKS o servicios. |
| IAM roles/policies | Relacionado con identidad y acceso, no con red. |
| CloudWatch dashboards/alarms | Observabilidad de aplicación, no de red (salvo Flow Logs que sí se incluyen). |
| Certificates (ACM) | TLS es capa de aplicación; se gestionará con el Load Balancer. |

---

## Consideraciones de arquitectura

- **Alta disponibilidad:** Mínimo 2 AZs (recomendado 3) para todos los componentes de red. En producción, un NAT Gateway por AZ.
- **Costo en desarrollo:** Usar `single_nat_gateway = true` y `enable_flow_logs = false` para reducir costos.
- **VPC Endpoints:** Incluir endpoints para S3 (Gateway), ECR API, ECR DKR y STS (Interface). Son prerrequisitos de red para EKS y reducen dependencia de NAT para tráfico AWS.
- **Tags:** Todos los recursos deben heredar `common_tags` vía `default_tags` del provider. No confiar únicamente en `tags` en cada recurso.
- **Flow Logs:** Habilitar en producción para auditoría y troubleshooting de conectividad. Enviar a CloudWatch Logs con retención configurable.
- **CIDR planning:** Reservar espacio para expansión futura. Ejemplo orientativo:
  - VPC: `10.0.0.0/16`
  - Subnets públicas: `10.0.1.0/24`, `10.0.2.0/24`, `10.0.3.0/24`
  - Subnets privadas: `10.0.10.0/24`, `10.0.11.0/24`, `10.0.12.0/24`
  - Reservar bloques `/20` adicionales para futuros peering o CIDR secundarios.

---

## Criterios de aceptación

Al finalizar la Fase 5, se debe cumplir:

1. `terraform validate` y `terraform fmt -check` pasan sin errores en el root module y en cada módulo.
2. `terraform plan` genera un plan válido para cada entorno sin errores.
3. El plan muestra creación de: VPC, subnets (públicas y privadas), IGW, NAT GW(s), route tables, asociaciones, VPC Endpoints, Flow Logs, y Security Groups.
4. No aparecen recursos no pertenecientes a infraestructura de red (EKS, ECR, WAF, ALB, etc.).
5. Los scripts `init.sh`, `plan.sh`, `validate.sh` funcionan correctamente.
6. El plan aplicado (`terraform apply`) despliega la infraestructura completa sin errores.
7. Se verifica conectividad: una instancia temporal en subnet privada puede alcanzar Internet vía NAT y S3 vía Gateway Endpoint.
