# Observabilidad: Prometheus + Grafana

`kube-prometheus-stack` en el namespace `monitoring` (release `monitoring`). Solo dashboards, sin Alertmanager.

| Qué | Valor |
|---|---|
| Histórico | 7 días (`retention: 7d`, tope de 8 GB) |
| Disco | PVC de 10 Gi en `gp3` (EBS cifrado con la CMK) |
| Grafana | Sin disco; los dashboards se recrean en cada arranque |
| Acceso | Solo con port-forward (Service `ClusterIP`) |
| RAM pedida | ~1.4 Gi en total (Prometheus 1 Gi) |

Los dashboards por defecto incluyen CPU y RAM por nodo, por namespace y por pod
(`Kubernetes / Compute Resources / *` y `Node Exporter / Nodes`).

## Instalar

Desde el bastión, tras `eks-login` y `sync-cluster-env`:

```bash
make monitoring          # o: scripts/cluster-bootstrap.sh monitoring
```

También corre dentro de `scripts/cluster-bootstrap.sh all`. La contraseña de Grafana
sale de `GRAFANA_ADMIN_PASSWORD` si está definida; si no, se genera una al azar y se
guarda en el Secret `monitoring/grafana-admin`.

## Entrar a Grafana

```bash
make grafana             # imprime usuario/contraseña y abre http://localhost:3000
```

Si se ejecuta en el bastión, para verlo desde el portátil hay que reenviar el puerto por SSM:

```bash
aws ssm start-session --target <ID_BASTION> \
  --document-name AWS-StartPortForwardingSession \
  --parameters portNumber=3000,localPortNumber=3000
```

Si tu IP está en `eks_public_access_cidrs`, también puedes ejecutar `make grafana`
directamente en el portátil.

## Antes de `terraform destroy`

```bash
make monitoring-delete
```

La StorageClass `gp3` tiene `reclaimPolicy: Retain`. Este paso cambia el PV a `Delete`
antes de borrar el PVC para que el driver EBS elimine el volumen. Si no se ejecuta,
el volumen queda huérfano y sigue cobrando.

## Métricas de otras aplicaciones

Prometheus recoge cualquier `ServiceMonitor` o `PodMonitor` del clúster, no solo los de
este release. Para Traefik o Fabric basta con crear el ServiceMonitor en su namespace.
