# Runbook: despliegue y operación de Votium en EKS

Guía de operación del repo `votium-infrastructure`. Todo se ejecuta con `make` (atajos sobre `scripts/*.sh`).

- **Terraform** se ejecuta desde tu PC.
- **Kubernetes y pruebas** se ejecutan desde el Bastion (`make ENV=prod ...`).
- **Dev (kind)** es `make ...` sin `ENV`. Solo sirve para probar bootstrap, monitoreo y K6 contra el mock; backend y frontend no se despliegan en kind.

---

## 0. Convenciones

| Concepto | Detalle |
|---|---|
| Ambiente | `ENV=dev` (kind, por defecto) o `ENV=prod` (EKS) |
| Guarda de contexto | Cada script aborta si el contexto de `kubectl` no coincide con el ambiente (`kind-*` o `arn:aws:eks:*/<CLUSTER_NAME>`) |
| Confirmación en prod | Toda acción que modifica el clúster pide confirmación. `YES=1` la omite |
| Configuración | Orden de carga (el último gana): `kubernetes/helm/versions.env` → `scripts/env/<ambiente>.env` → `~/cluster.env` (solo prod) → `.env` de la raíz |
| Datos de infraestructura | Vienen de `~/cluster.env`, que Terraform publica en S3 y se descarga con `sync-cluster-env`. No se escriben a mano |
| Placeholders | Los manifiestos usan `${VAR}`; los scripts los rinden a un archivo temporal. El repo nunca se modifica al desplegar |
| Versiones de imagen | Se guardan en el Bastion, en `~/.votium/app-versions.env`, no en el repo |

Parámetros de `make`: `NS=<namespace>`, `V=<versión>`, `R=<ronda>`, `POD=<pod|deployment>`, `YES=1`.

---

## 1. Fase 0: Terraform (tu PC)

1. Aplica la infraestructura base (VPC, EKS, RDS, ECR, KMS, S3, IAM, Pod Identity, Bastion). Fase 1 del despliegue de Fabric: clúster básico.
2. Confirma que Terraform publicó `s3://<bucket>/infra/cluster.env`.
3. Pendiente: el `terraform plan` del node group `loadtest`. **Si el plan modifica o destruye algún node group existente, no lo apliques.** Debe mostrar `1 to add` (o un launch template adicional), `desired_size = 0`, `min_size = 0`, label `workload = "loadtest"` y taint `dedicated=loadtest`.
4. Antes de la ronda 2 de carga: `loadtest_instance_types = ["c7g.4xlarge"]`.

**Verifica:** el clúster EKS existe, el addon `eks-pod-identity-agent` está activo y existen las asociaciones de Pod Identity para `aws-load-balancer-controller` (namespace `kube-system`) y para el operador de External Secrets (namespace `external-secrets`).

---

## 2. Fase 1: preparar el Bastion

```bash
# 1. Repo y configuración de infraestructura
git clone <repo> votium-infrastructure && cd votium-infrastructure
sync-cluster-env                      # guarda ~/cluster.env
source ~/cluster.env

# 2. Contexto de kubectl
aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$AWS_REGION"
kubectl config current-context        # debe terminar en /<CLUSTER_NAME>

# 3. Diagnóstico y versiones
make ENV=prod doctor
make ENV=prod bootstrap-versions
```

**Verifica:**
- `doctor` termina en `Todo listo para el ambiente 'prod'`. Si falla en `cluster.env`, repite `sync-cluster-env`.
- `bootstrap-versions` marca OK las cinco versiones (LBC, cert-manager, external-secrets, traefik, kube-prometheus-stack 94.5.0).

> El Bastion no tiene Node. Todo lo que se empaqueta con Node (`load-testing/scripts/dist/`) se construye en tu Mac, se versiona en git y llega al Bastion con `git pull`.

---

## 3. Fase 2: bootstrap del clúster

Opción A, todo junto (pide confirmación una sola vez):

```bash
make ENV=prod bootstrap
```

Opción B, por etapas (recomendada la primera vez):

| Orden | Comando | Qué hace | Verifica |
|---|---|---|---|
| 1 | `make ENV=prod bootstrap-namespaces` | Aplica `namespaces.yaml` | `make ENV=prod ns` muestra `fabric`, `backend`, `frontend`, `traefik`, `monitoring` |
| 2 | `make ENV=prod bootstrap-storage` | StorageClass `gp3` con la clave KMS | `make ENV=prod sc` muestra `gp3` |
| 3 | `make ENV=prod bootstrap-lbc` | AWS Load Balancer Controller | `NS=kube-system make ENV=prod pods` con 2 réplicas Running |
| 4 | `make ENV=prod bootstrap-cert-manager` | cert-manager y ClusterIssuers | Pods Running en `cert-manager`; el script reintenta el webhook hasta 12 veces |
| 5 | `make ENV=prod bootstrap-external-secrets` | Operador External Secrets | Pods Running en `external-secrets` |
| 6 | `make ENV=prod bootstrap-traefik` | Traefik (genera el NLB interno) | 3 pods Running en `traefik`; `make ENV=prod svc NS=traefik` muestra el Service `LoadBalancer` |

Notas:
- `storage`, `lbc` y `traefik` solo aplican en prod; en kind se omiten.
- Traefik exige que el LBC esté instalado: es el LBC quien crea el NLB.
- Los namespaces `cert-manager` y `external-secrets` se crean con `--create-namespace` (no están en `namespaces.yaml`).
- El script **no muestra el NLB ni el DNS**. Eso se gestiona en Terraform.

### 3.1 Fase 2 de Fabric (tu PC)

Cuando Traefik esté Running y el NLB exista, activa desde tu PC la variable de Terraform que continúa con DNS y Route 53. No se hace desde el Bastion.

---

## 4. External Secrets

**Requisito previo:** los secrets deben existir en AWS Secrets Manager (solo nombres):

- `votium/fabric/org1/api-identity`, `.../client-tls`, `.../connection`
- `votium/fabric/org5/api-identity`, `.../client-tls`, `.../connection`
- `votium/prod/api`, con las propiedades `DATABASE_URL`, `MIGRATION_DATABASE_URL`, `JWT_SECRET`, `SMTP_USER`, `SMTP_PASS`, `VOTER_HASH_SALT`

```bash
make ENV=prod es-check      # operador, Pod Identity, existencia de secrets y propiedades (no imprime valores)
make ENV=prod es-apply      # SecretStore -> Ready -> ExternalSecrets -> Ready
make ENV=prod es-status
```

**Verifica:** `SecretStore aws-secretsmanager` en `Ready`, y los Secrets `fabric-auditor`, `fabric-writer` y `votium-api-secrets` presentes en `backend`.

Si `es-check` avisa de permisos (`GetSecretValue`, `ListPodIdentityAssociations`), no es un fallo: solo omite esa comprobación.

---

## 5. Monitoreo

```bash
make ENV=prod mon-install     # namespace, secret, kube-prometheus-stack 94.5.0, dashboards
make ENV=prod mon-status
make ENV=prod mon-password    # usuario y contraseña de Grafana
make ENV=prod mon-grafana     # port-forward en el puerto 3100
```

En prod la contraseña de Grafana se genera al azar la primera vez (o se toma de `GRAFANA_ADMIN_PASSWORD`) y se conserva en ejecuciones posteriores.

Para abrir Grafana desde tu PC, usa un túnel SSM hacia el puerto 3100 del Bastion.

**Verifica:**
- Pods de `monitoring` en `Running` (Grafana `3/3`) y el PVC de Prometheus `Bound` con `gp3`.
- Dashboard **Votium / Clúster y namespaces** en la carpeta `Votium`.
- En EKS **deben mostrar datos** los paneles que en kind salían vacíos: `Disco de los nodos`, `Volúmenes PVC` y `Uso de PVC por namespace`. Si alguno sigue vacío, revisa en Explore `node_filesystem_size_bytes{mountpoint="/"}` y `kubelet_volume_stats_used_bytes`.
- La comparación con periodos anteriores funciona cuando hay historia (retención de 7 días).

**Eliminar:** `make ENV=prod mon-delete` desinstala y borra los volúmenes. `gp3` tiene `reclaimPolicy: Retain`; el script cambia la política a `Delete` antes de borrar los PVC para no dejar un EBS huérfano cobrando. Se pierde el historial.

---

## 6. Backend y frontend

### 6.1 Primer despliegue

```bash
make ENV=prod backend-tags                    # versiones disponibles en ECR
make ENV=prod backend-deploy V=v1.0.5
make ENV=prod frontend-tags
make ENV=prod frontend-deploy V=v1.0.9
make ENV=prod versions                        # guardada vs corriendo
```

Qué hace `backend-deploy`:
1. Verifica que la imagen exista en ECR y que los ExternalSecrets estén `Ready`.
2. Aplica limits, quota, serviceaccount, configmaps (incluido el bundle de RDS) y service.
3. Ejecuta el **Job de migración de Prisma** (`backend-migrate-<versión>`) con la misma imagen y espera a que termine. Si falla, **no se despliega el código nuevo**.
4. Aplica deployment, HPA e ingress y espera el rollout.
5. Borra los Jobs de migración de versiones anteriores.

El Job de migración y el deployment usan siempre la misma versión (`BACKEND_VERSION`); no pueden divergir.

**Verifica:**
- `make ENV=prod backend-status` y `frontend-status`: pods Running, HPA activo (backend 3 a 6 réplicas), ingress con dirección del ALB.
- El ingress tarda unos minutos en provisionar el ALB y registrar los targets.

### 6.2 Actualizar una versión

```bash
make ENV=prod backend-deploy V=v1.0.6
```

No hay que editar ni hacer push al repo. Si cambias un manifiesto, haz `git pull` en el Bastion y ejecuta `make ENV=prod backend-deploy` sin `V` para reaplicar la versión guardada.

### 6.3 Rollback

```bash
make ENV=prod backend-rollback
make ENV=prod frontend-rollback
```

Vuelve a la versión anterior guardada. **Solo cambia la imagen: no revierte la base de datos.** Es seguro mientras las migraciones sean compatibles hacia atrás.

### 6.4 Solo migrar

```bash
make ENV=prod backend-migrate V=v1.0.6
```

### 6.5 Eliminar

`make ENV=prod backend-delete` y `frontend-delete`. Borrar el ingress elimina su ALB.

---

## 7. Pruebas de carga con K6

El Job de K6 corre en el namespace `loadtest`, en un node group dedicado (`workload=loadtest`, taint `dedicated=loadtest`, arm64). En prod apunta al Service interno `http://backend.backend.svc.cluster.local`.

### 7.1 Preparación (una sola vez)

En tu **Mac**:

```bash
make lt-build            # empaqueta los scripts de K6 en load-testing/scripts/dist
git add load-testing/scripts/dist && git commit -m "build k6" && git push
make lt-csv              # genera load-testing/data/voters.csv (4000 filas)
```

En la **UI de administración**:
1. Sube `voters.csv` (columnas `studentCode, firstName, lastName, programCode, email`; delimitador coma).
2. Crea la **elección de pruebas** (no la de producción: cada voto escribe en el ledger), añade candidatos, añade los votantes al padrón e **inícialas**.
3. Anota el `id` (uuid) de la elección: es el `ELECTION_ID`.
4. Comprueba con `curl` que el primer votante entra por `login-direct`: email `loadtest.290000001@votium.com`, contraseña `LO290000001TE` (2 letras del nombre en mayúscula + código + 2 letras del apellido).

En el **Bastion**:

```bash
git pull
make ENV=prod lt-setup   # namespace, cuota y NetworkPolicies
```

### 7.2 Antes de cada ronda

1. **Sube el node group** desde tu PC (el Bastion no tiene el permiso):
   ```bash
   make ENV=prod lt-nodegroup-up        # imprime el comando; ejecútalo en tu PC
   ```
   Espera a que el nodo esté `Ready` (`make ENV=prod lt-status`).
2. **Verifica:** `make ENV=prod lt-check` (archivos empaquetados, namespace, Service `backend` con endpoints, nodo loadtest Ready).
3. **Abre Grafana** y deja el dashboard Votium con el namespace `backend` y `fabric`.

### 7.3 Rondas

```bash
make ENV=prod lt-render R=1                                  # revisa sin lanzar
ELECTION_ID=<uuid> make ENV=prod lt-run R=0                  # humo
ELECTION_ID=<uuid> make ENV=prod lt-run R=1                  # línea base
ELECTION_ID=<uuid> make ENV=prod lt-run R=2                  # objetivo (~2000 votos)
```

| Ronda | START_INDEX | COUNT | Votantes/s | Rampa / meseta | Lectores | CPU req/lim | Mem req/lim | Instancia |
|---|---|---|---|---|---|---|---|---|
| 0 | 0 | 150 | 2 | 20s / 40s | 2 | 2 / 4 | 1Gi / 3Gi | `c7g.xlarge` |
| 1 | 150 | 900 | 5 | 60s / 120s | 5 | 5 / 7 | 3Gi / 6Gi | `c7g.2xlarge` |
| 2 | 1050 | 2100 | 10 | 60s / 120s | 10 | 10 / 14 | 6Gi / 10Gi | `c7g.4xlarge` |

Cualquier valor se sobrescribe: `PEAK_RATE=8 START_INDEX=3000 make ENV=prod lt-run R=custom`.

**Antes de la ronda 2:**
- Terraform: `loadtest_instance_types = ["c7g.4xlarge"]` (desde tu PC).
- `load-testing/k8s/overlays/eks/patch-quota.yaml`: `requests.cpu` de `"8"` a `"12"`; luego `make ENV=prod lt-setup`. Sin eso la cuota rechaza el Job.

**Reglas importantes:**
- Cada votante solo puede votar **una vez por elección**. El script registra los rangos usados en `~/.votium/loadtest-used.txt` y se niega a repetirlos. Si cambias de elección, usa otra o ejecuta `make ENV=prod lt-forget`.
- `COUNT` debe alcanzar para la rampa y la meseta; si no, el script aborta antes de lanzar.
- Los votantes de `START_INDEX`/`COUNT` deben existir en el padrón de la elección (el CSV de 4000 filas cubre las tres rondas con margen: 150 + 900 + 2100 = 3150).

### 7.4 Leer el resultado

El script termina con un veredicto:

| Veredicto | Significado |
|---|---|
| `PRUEBA SUPERADA` | Todos los thresholds en verde |
| `PRUEBA NO SUPERADA` (código 99) | Thresholds cruzados: es un resultado, no un fallo de despliegue |
| `FALLO ... OOMKilled` | K6 se quedó sin memoria: sube `K6_MEM_LIMIT` o baja `PEAK_RATE` |

Thresholds: `checks > 99%`, `http_req_failed < 1%`, `dropped_iterations == 0`, `vote_flow_ms p(95) < 5 s`, `POST signature` y `POST votes` p95 < 2 s, `GET results` p95 < 1 s.

**Interpretación:**
- `dropped_iterations > 0`: el generador no sostuvo la tasa. Estás midiendo a K6, no al sistema. Sube CPU del Job o baja `PEAK_RATE`.
- Latencia de `POST votes` alta con backend sano: el cuello está en gRPC/Fabric (peers, CouchDB, orderers).
- Mira durante la prueba: HPA del backend (`make ENV=prod hpa NS=backend`), reinicios (`make ENV=prod restarts NS=backend`), throttling de CPU en Grafana, y `make ENV=prod top`.
- Límites del backend que fijan el techo: HPA 3 a 6 réplicas (sube 2 pods por minuto), CPU por contenedor máximo 1 y quota del namespace `backend`.

### 7.5 Al terminar

```bash
make ENV=prod lt-clean              # borra el Job (se borra solo 1 h después)
make ENV=prod lt-nodegroup-down     # imprime el comando; ejecútalo en tu PC
```

**No olvides bajar el node group**: se factura por hora. Para desmontar todo el namespace: `make ENV=prod lt-teardown`.

> Guarda los logs antes de limpiar si los necesitas: `FOLLOW=0 make ENV=prod lt-logs > ronda1.log`.

---

## 8. Solución de problemas

| Síntoma | Causa probable | Qué hacer |
|---|---|---|
| Un script aborta por el contexto | `kubectl` apunta a otro clúster | `aws eks update-kubeconfig ...` o `kubectl config use-context` |
| `Faltan variables: ...` | `cluster.env` ausente o desactualizado | `sync-cluster-env` |
| `bootstrap-traefik`: LBC no instalado | Etapa 3 sin hacer | `make ENV=prod bootstrap-lbc` |
| Pod en `ImagePullBackOff` (Grafana, K6, etc.) | Sin salida a Docker Hub/quay.io por el NAT, o límite de descargas (429) | Verifica rutas a los NAT; si es 429, usa un pull-through cache en ECR |
| `backend-deploy`: imagen no existe en ECR | Tag incorrecto | `make ENV=prod backend-tags` |
| `backend-deploy`: ExternalSecrets no Ready | Secret ausente en AWS o Pod Identity sin permiso | `es-check`, luego `es-status` |
| La migración falla | Error de Prisma o conexión a RDS | Los logs se imprimen al fallar; revisa `MIGRATION_DATABASE_URL` y el SG de RDS |
| Job de migración no arranca | Nombre de secret | Debe leer `votium-api-secrets` (el `target.name` del ExternalSecret) |
| K6: `Pending` | Node group `loadtest` en 0 | `lt-nodegroup-up` y espera el nodo Ready |
| K6: `Forbidden` por cuota | Cuota de `loadtest` menor que los recursos del Job | Ajusta `patch-quota.yaml` y `lt-setup` |
| K6: timeout hacia el backend | NetworkPolicy o SG `app` | Revisa `allow-egress-backend` (puerto 3000, label `app.kubernetes.io/name: backend`) y el SG |
| K6: 401 en todo el flujo | Cookie con flag `Secure` por HTTP | Ya se maneja con `keepSessionCookie`; confirma que el bundle de `dist/` está actualizado |
| K6: 409 `ALREADY_VOTED` | Votantes ya usados | Cambia `START_INDEX` o la elección |
| K6: login falla | El elector no existe o no está en el padrón | Revisa la carga del CSV y el padrón |
| Grafana no abre en prod | Sin túnel | SSM port forwarding al 3100 |
| Panel de PVC vacío | Sin volúmenes CSI o `ServiceMonitor` de kubelet | Verifica `kubelet_volume_stats_used_bytes` en Explore |

---

## 9. Pendientes y riesgos conocidos

- **`terraform plan` del node group `loadtest`**: sin aplicar. Revisar que no toque node groups existentes.
- **Política de salida de K6**: confirmada la label `app.kubernetes.io/name: backend`; validar en EKS que la política realmente bloquea/permite (el CNI debe tener las network policies habilitadas).
- **Security Group `app`**: se espera que el tráfico entre nodos al puerto 3000 ya esté permitido; confirmar en el primer despliegue.
- **ACM**: `ACM_CERT_ARN` está en `scripts/env/prod.env`. Conviene moverlo a `cluster.env` desde Terraform.
- **`metrics-server`**: EKS lo tiene; `make ENV=prod top` lo usa.
- **Métricas HTTP (RPS y latencia p50/p95/p99) y K6 en Grafana**: no se implementaron. Opciones: Traefik, remote write de K6 o `prom-client` en Nest.js.
- **Elección de pruebas**: cada voto es una transacción real en el ledger. No usar la elección de producción.
- **Rollback**: no revierte migraciones de base de datos.
- **Limpieza**: el antiguo `scripts/cluster-bootstrap.sh` queda como referencia hasta que se borre.

---

## 10. Referencia rápida

```bash
make help                                   # todos los objetivos
make ENV=prod doctor                        # diagnóstico
make ENV=prod status                        # nodos, pods con problemas, deployments
make ENV=prod pods NS=backend               # pods de un namespace
make ENV=prod logs POD=backend NS=backend   # logs (FOLLOW=1 para seguir)
make ENV=prod events NS=backend WARN=1      # solo eventos Warning
make ENV=prod versions                      # versiones de backend y frontend
make ENV=prod backend-deploy V=v1.0.6       # desplegar
make ENV=prod backend-rollback              # volver atrás
make ENV=prod lt-run R=1                    # prueba de carga
```
