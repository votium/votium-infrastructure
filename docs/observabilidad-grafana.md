# Guía: instalar y revisar Grafana en el clúster

Esta guía sirve para instalar el monitoreo (Prometheus + Grafana) en el clúster EKS, entrar a Grafana desde tu portátil y comprobar que todo funciona. No hace falta saber Prometheus.

Configuración: [`kubernetes/helm/kube-prometheus-stack/`](../kubernetes/helm/kube-prometheus-stack/).

---

## Resumen

```
Tu portátil (navegador :3000)
   │  túnel SSM (terminal 2)
   ▼
Bastión  ── kubectl port-forward (terminal 1) ──►  Grafana (namespace monitoring)
                                                      │
                                                      ▼
                                                  Prometheus ◄── nodos, pods, kubelet
```

Grafana no está publicada en internet ni en Traefik. Se entra solo con port-forward, así que vas a tener **dos terminales abiertas** al mismo tiempo.

---

## 0. Requisitos

En tu portátil:

- AWS CLI con credenciales de la cuenta (`aws sts get-caller-identity` debe responder).
- El plugin de Session Manager: [instalación](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html). Compruébalo con `session-manager-plugin --version`.

En AWS:

- El clúster levantado con `terraform apply`.
- El bootstrap base del clúster ya hecho (`scripts/cluster-bootstrap.sh all` o, como mínimo, los pasos `namespaces` y `storage`).

El ID del bastión sale de Terraform:

```bash
terraform -chdir=terraform/environments/prod output -raw bastion_instance_id
```

---

## 1. Entrar al bastión y preparar kubectl

**Terminal 1** (portátil):

```bash
aws ssm start-session --target <ID_BASTION> --region us-east-1
```

Ya dentro del bastión:

```bash
sudo su - ssm-user
eks-login            # configura kubectl
sync-cluster-env     # descarga ~/cluster.env (lo necesita el script)
kubectl get nodes    # deben salir los nodos en Ready
```

Si el repo no está en el bastión, clónalo y cámbiate a la rama con los cambios de observabilidad. Si el repo es privado, `git clone` te va a pedir usuario y un token personal de GitHub.

```bash
git clone https://github.com/votium/votium-infrastructure.git
cd votium-infrastructure
git checkout <rama-de-observabilidad>
```

---

## 2. Instalar el monitoreo

Sigue en el bastión, dentro del repo:

```bash
./scripts/cluster-bootstrap.sh monitoring
```

(`make monitoring` hace lo mismo si `make` está instalado.)

Tarda entre 3 y 6 minutos. Al terminar imprime los pods y el disco. El resultado esperado es este (los sufijos cambian):

```
pod/monitoring-grafana-xxxxx                               3/3   Running
pod/monitoring-kube-prometheus-operator-xxxxx              1/1   Running
pod/monitoring-kube-state-metrics-xxxxx                    1/1   Running
pod/monitoring-prometheus-node-exporter-xxxxx              1/1   Running   (uno por nodo)
pod/prometheus-monitoring-kube-prometheus-prometheus-0     2/2   Running

persistentvolumeclaim/prometheus-...-0   Bound   10Gi   gp3
```

No debe aparecer ningún pod de `alertmanager`: está desactivado a propósito.

Para comprobarlo después en cualquier momento:

```bash
kubectl -n monitoring get pods,pvc
```

---

## 3. Abrir Grafana en tu navegador

**Terminal 1** (la del bastión):

```bash
./scripts/cluster-bootstrap.sh grafana
```

Imprime el usuario (`admin`) y la contraseña, y deja el port-forward abierto. **Anota la contraseña y no cierres esta terminal.**

**Terminal 2** (una nueva en tu portátil): abre el túnel desde tu portátil hasta el bastión:

```bash
aws ssm start-session --target <ID_BASTION> --region us-east-1 \
  --document-name AWS-StartPortForwardingSession \
  --parameters portNumber=3000,localPortNumber=3000
```

Cuando diga `Waiting for connections...`, abre **http://localhost:3000** en el navegador y entra con `admin` y la contraseña.

> Si el puerto 3000 está ocupado en tu portátil, usa `localPortNumber=3001` y abre `http://localhost:3001`.

---

## 4. Qué revisar en Grafana

Menú izquierdo → **Dashboards**. Escribe el nombre en el buscador. Arriba de cada dashboard hay listas desplegables (`namespace`, `node`, `pod`...) para filtrar. El selector de tiempo está arriba a la derecha (por defecto, la última hora).

### Checklist de pruebas

Marca cada punto y anota lo que veas raro (o haz captura).

| # | Dashboard | Filtro | Qué debe verse |
|---|---|---|---|
| 1 | **Kubernetes / Compute Resources / Cluster** | — | Uso total de CPU y RAM del clúster y una tabla por namespace (`fabric`, `traefik`, `monitoring`, `kube-system`...) |
| 2 | **Kubernetes / Compute Resources / Nodes Overview** | — | Una fila por nodo (3, uno por zona) con su CPU y RAM |
| 3 | **Kubernetes / Compute Resources / Node (Pods)** | `node` = cada nodo | Qué pods corren en ese nodo y cuánto consume cada uno |
| 4 | **Kubernetes / Compute Resources / Namespace (Pods)** | `namespace` = `fabric` | CPU y RAM de peers, orderers, CouchDB y CAs |
| 5 | **Kubernetes / Compute Resources / Pod** | `namespace` = `fabric`, `pod` = un peer | Consumo del peer contra sus requests/limits (líneas punteadas) |
| 6 | **Node Exporter / Nodes** | `instance` = cada nodo | CPU, RAM, disco y red del servidor (nivel sistema operativo) |
| 7 | **Kubernetes / Persistent Volumes** | `namespace` = `fabric` | Ocupación de los discos de los peers y de CouchDB |
| 8 | **Node & Pod Count** (o **Kubernetes / Kubelet**) | — | Número de nodos y de pods en marcha |
| 9 | **Prometheus / Overview** | — | Prometheus funcionando y sin errores de scrape |

**Prueba del histórico:** vuelve a abrir el dashboard 1 después de varias horas (o al día siguiente) y pon el rango en **Last 24 hours**. Las gráficas deben tener datos de todo ese tiempo. El máximo que se guarda es **7 días**.

### Cómo leer las gráficas de CPU y RAM

- **CPU** en *cores*: `0.5` es medio núcleo. Cada nodo `m6g.xlarge` tiene 4.
- **Memory** en bytes (MiB/GiB). Cada nodo tiene 16 GiB.
- **Requests / Limits**: lo que el pod reservó y su máximo. Si un pod va pegado a su límite de memoria, Kubernetes puede reiniciarlo (OOMKilled).

---

## 5. (Opcional) Revisar Prometheus directamente

Sirve para ver si algún objetivo de scraping está fallando. En la terminal 1, para Grafana con `Ctrl+C` y ejecuta:

```bash
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
```

En la terminal 2 repite el túnel con `portNumber=9090,localPortNumber=9090` y abre **http://localhost:9090** → **Status → Targets**. Todos deben estar en verde (`UP`).

---

## 6. Problemas comunes

| Síntoma | Qué revisar |
|---|---|
| El script dice `Falta la StorageClass gp3` | Ejecuta `./scripts/cluster-bootstrap.sh storage` y repite |
| `prometheus-...-0` se queda en `Pending` | `kubectl -n monitoring describe pvc` y `describe pod prometheus-monitoring-kube-prometheus-prometheus-0`. Suele ser el driver EBS CSI: `kubectl -n kube-system get pods \| grep ebs` |
| Un pod en `CrashLoopBackOff` / `OOMKilled` | `kubectl -n monitoring describe pod <pod>` y `kubectl -n monitoring logs <pod> --all-containers`. Pasa los logs al equipo |
| El navegador no carga `localhost:3000` | Las dos terminales deben seguir abiertas. La terminal 1 debe mostrar `Forwarding from 127.0.0.1:3000` |
| Grafana dice que la contraseña es incorrecta | `kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' \| base64 -d` |
| Dashboards vacíos ("No data") | Espera 2-3 minutos tras instalar. Comprueba que arriba a la derecha el rango sea reciente y revisa el paso 5 |
| Falta un namespace en los filtros | Solo salen los namespaces con pods en marcha |

Si algo falla, pasa la salida de:

```bash
kubectl -n monitoring get pods,pvc
kubectl get events -n monitoring --sort-by=.lastTimestamp | tail -20
kubectl top nodes
```

---

## 7. Al terminar las pruebas

- Para cerrar el acceso: `Ctrl+C` en las dos terminales. El monitoreo sigue instalado y recogiendo datos.
- **Antes de destruir la infraestructura** (`terraform destroy`), en el bastión:

  ```bash
  ./scripts/cluster-bootstrap.sh monitoring-delete
  ```

  Este paso borra el disco EBS de Prometheus. Si no se ejecuta, el volumen queda huérfano en AWS y **sigue cobrando**. Para comprobar que no quedó nada:

  ```bash
  aws ec2 describe-volumes --region us-east-1 \
    --filters Name=status,Values=available \
    --query 'Volumes[].[VolumeId,Size,Tags[?Key==`kubernetes.io/created-for/pvc/namespace`].Value|[0]]' \
    --output table
  ```

  No debe aparecer ningún volumen con `monitoring`.
