# Despliegue del Backend de Votium en AWS EKS

## 1. Introducción

Este documento describe el procedimiento de despliegue del backend de Votium en un clúster Amazon Elastic Kubernetes Service (EKS), utilizando servicios administrados de AWS y recursos de Kubernetes.

El backend está desarrollado con NestJS y utiliza Prisma ORM para la interacción con una base de datos PostgreSQL desplegada en Amazon RDS. Adicionalmente, integra Hyperledger Fabric para las operaciones relacionadas con la infraestructura blockchain.

El despliegue contempla la construcción y publicación de imágenes Docker en Amazon Elastic Container Registry (ECR), la configuración de identidades y permisos mediante EKS Pod Identity, la gestión de credenciales mediante AWS Secrets Manager y External Secrets Operator, y la ejecución controlada de migraciones de base de datos.

## 2. Arquitectura del despliegue

La arquitectura está compuesta por los siguientes servicios y componentes:

| Componente                 | Tecnología                | Responsabilidad                                             |
| -------------------------- | ------------------------- | ----------------------------------------------------------- |
| Backend                    | NestJS                    | API y lógica de negocio de Votium.                          |
| Contenedores               | Docker                    | Empaquetamiento de la aplicación.                           |
| Registro de imágenes       | Amazon ECR                | Almacenamiento de imágenes Docker.                          |
| Orquestación               | Amazon EKS                | Ejecución y administración de contenedores.                 |
| Base de datos              | Amazon RDS PostgreSQL     | Persistencia de información relacional.                     |
| ORM                        | Prisma 7                  | Acceso a datos y migraciones.                               |
| Gestión de secretos        | AWS Secrets Manager       | Almacenamiento de credenciales y configuraciones sensibles. |
| Sincronización de secretos | External Secrets Operator | Sincronización de secretos de AWS con Kubernetes.           |
| Identidad de workloads     | EKS Pod Identity          | Acceso seguro de los pods a servicios AWS.                  |
| Blockchain                 | Hyperledger Fabric        | Infraestructura distribuida para operaciones de votación.   |

### 2.1. Flujo general

El proceso de despliegue sigue este flujo:

1. Construcción de la imagen Docker del backend.
2. Publicación de la imagen en Amazon ECR.
3. Configuración de permisos IAM y asociaciones EKS Pod Identity.
4. Instalación y configuración de External Secrets Operator.
5. Sincronización de credenciales desde AWS Secrets Manager.
6. Configuración de la conexión con Amazon RDS.
7. Ejecución de migraciones mediante un Kubernetes Job.
8. Despliegue del backend mediante un Deployment.
9. Exposición interna de la aplicación mediante un Service.
10. Verificación del funcionamiento de la aplicación y sus integraciones.

## 3. Infraestructura AWS

### 3.1. Región y entorno

El despliegue utiliza los siguientes parámetros:

| Parámetro             | Valor                                          |
| --------------------- | ---------------------------------------------- |
| Entorno               | Producción (`prod`)                            |
| Región AWS            | `us-east-1`                                    |
| Cuenta AWS            | `205080701190`                                 |
| Clúster EKS           | `votium-prod`                                  |
| Namespace del backend | `backend`                                      |
| Registro ECR          | `205080701190.dkr.ecr.us-east-1.amazonaws.com` |
| Repositorio ECR       | `votium/backend`                               |

La infraestructura se administra mediante Terraform.

Los cambios de infraestructura y manifiestos se preparan localmente, se publican en GitHub y posteriormente se aplican desde el bastion administrativo.

### 3.2. Amazon EKS

El clúster EKS proporciona el entorno de ejecución de la aplicación.

Los nodos utilizan arquitectura ARM64 (AWS Graviton), por lo que las imágenes Docker deben ser compatibles con `linux/arm64`.

La aplicación se ejecuta en el namespace `backend`.

El Deployment utiliza dos réplicas para proporcionar disponibilidad ante fallos de un pod.

### 3.3. Amazon ECR

El repositorio utilizado para almacenar la imagen del backend es:

```text
205080701190.dkr.ecr.us-east-1.amazonaws.com/votium/backend
```

Las imágenes se identifican mediante versiones o tags.

Ejemplo:

```text
205080701190.dkr.ecr.us-east-1.amazonaws.com/votium/backend:v1.0.0
```

El uso de tags versionadas permite identificar qué versión de la aplicación está desplegada y facilita la trazabilidad de los despliegues.

### 3.4. Amazon RDS PostgreSQL

La persistencia de datos se realiza mediante una instancia PostgreSQL de Amazon RDS.

La aplicación se conecta utilizando el endpoint privado de RDS y el puerto TCP `5432`.

La base de datos utilizada por la aplicación es:

```text
votium
```

La instancia se encuentra en subredes privadas y el acceso está restringido mediante Security Groups.

El Security Group de RDS debe permitir:

- Tráfico TCP 5432 desde el Security Group del bastion para tareas administrativas.
- Tráfico TCP 5432 desde el Security Group correspondiente a los workloads de EKS para las conexiones de la aplicación.

No se debe habilitar acceso público a PostgreSQL.

## 4. Construcción y publicación de la imagen Docker

### 4.1. Dockerfile

El backend utiliza una imagen Docker multi-stage para separar las dependencias, compilación y ejecución.

La etapa final contiene:

- Dependencias necesarias para producción.
- Código compilado de NestJS.
- Esquema y migraciones de Prisma.
- Configuración de Prisma.
- Usuario no privilegiado para ejecutar la aplicación.

La imagen utiliza un usuario sin privilegios administrativos:

```dockerfile
USER 10001:10001
```

El contenedor expone el puerto:

```dockerfile
EXPOSE 3000
```

Y ejecuta la aplicación mediante:

```dockerfile
CMD ["node", "dist/src/main.js"]
```

### 4.2. Arquitectura de la imagen

Las imágenes deben construirse para ARM64 debido a la arquitectura de los nodos EKS.

Ejemplo:

```bash
docker buildx build \
  --platform linux/arm64 \
  -t 205080701190.dkr.ecr.us-east-1.amazonaws.com/votium/backend:v1.0.0 \
  .
```

Es importante verificar la arquitectura publicada:

```bash
docker buildx imagetools inspect \
  205080701190.dkr.ecr.us-east-1.amazonaws.com/votium/backend:v1.0.0
```

### 4.3. Autenticación con ECR

Para publicar imágenes desde el entorno autorizado:

```bash
aws ecr get-login-password --region us-east-1 | \
docker login \
  --username AWS \
  --password-stdin 205080701190.dkr.ecr.us-east-1.amazonaws.com
```

### 4.4. Publicación de la imagen

Etiquetar la imagen:

```bash
docker tag backend:latest \
  205080701190.dkr.ecr.us-east-1.amazonaws.com/votium/backend:v1.0.0
```

Publicarla:

```bash
docker push \
  205080701190.dkr.ecr.us-east-1.amazonaws.com/votium/backend:v1.0.0
```

La imagen publicada debe contener el código compilado, las dependencias y las migraciones correspondientes a esa versión.

## 5. Gestión de identidades y permisos AWS

### 5.1. EKS Pod Identity

Se utiliza EKS Pod Identity para proporcionar credenciales temporales de AWS a los workloads de Kubernetes.

Esta estrategia evita almacenar credenciales IAM estáticas dentro de los contenedores.

El agente EKS Pod Identity debe estar instalado en el clúster.

Se utilizan las siguientes asociaciones:

| IAM Role                       | Namespace          | ServiceAccount     |
| ------------------------------ | ------------------ | ------------------ |
| `votium-prod-backend`          | `backend`          | `backend`          |
| `votium-prod-external-secrets` | `external-secrets` | `external-secrets` |

### 5.2. ServiceAccount del backend

Archivo: `kubernetes/backend/service-account.yaml`

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: backend
  namespace: backend
```

Este ServiceAccount está asociado al IAM Role correspondiente mediante EKS Pod Identity.

El rol del backend dispone de los permisos necesarios para acceder a los recursos AWS que utiliza la aplicación, como el almacenamiento de llaves criptográficas.

### 5.3. ServiceAccount de External Secrets

External Secrets utiliza su propio ServiceAccount:

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: external-secrets
  namespace: external-secrets
```

Su IAM Role dispone de permisos para consultar los secretos autorizados en AWS Secrets Manager.

Entre las acciones utilizadas se encuentran:

- `secretsmanager:GetSecretValue`
- `secretsmanager:DescribeSecret`

Los permisos se limitan a los secretos necesarios para la aplicación y las identidades de Hyperledger Fabric.

## 6. Instalación de External Secrets Operator

### 6.1. Objetivo

External Secrets Operator permite sincronizar automáticamente los valores almacenados en AWS Secrets Manager con objetos Secret de Kubernetes.

De esta forma, las credenciales no se almacenan directamente en los manifiestos de despliegue.

### 6.2. Instalación

Se utiliza la versión `2.13.0` del chart de External Secrets.

```bash
helm repo add external-secrets \
  https://charts.external-secrets.io

helm repo update
```

Instalación:

```bash
helm upgrade --install external-secrets \
  external-secrets/external-secrets \
  --namespace external-secrets \
  --create-namespace \
  --version 2.13.0 \
  --values kubernetes/helm/external-secrets/values.yaml \
  --wait
```

El archivo de valores debe configurar la creación del ServiceAccount y la instalación de los CRDs:

```yaml
installCRDs: true

serviceAccount:
  create: true
  name: external-secrets
  automount: true
```

### 6.3. SecretStore

Se configura un SecretStore para utilizar AWS Secrets Manager.

Archivo: `kubernetes/backend/secret-store.yaml`

```yaml
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: aws-secretsmanager
  namespace: backend
spec:
  provider:
    aws:
      service: SecretsManager
      region: us-east-1
```

La autenticación se realiza mediante EKS Pod Identity y el IAM Role asociado al ServiceAccount del controlador de External Secrets.

### 6.4. ExternalSecret del backend

Archivo: `kubernetes/backend/votium-api-secret.yaml`

Este recurso sincroniza las variables de configuración de la aplicación desde el secreto:

```text
votium/prod/api
```

Las claves utilizadas son:

| Clave                    | Propósito                                           |
| ------------------------ | --------------------------------------------------- |
| `DATABASE_URL`           | Conexión PostgreSQL de la aplicación.               |
| `MIGRATION_DATABASE_URL` | Conexión PostgreSQL para migraciones.               |
| `JWT_SECRET`             | Firma y validación de tokens.                       |
| `SMTP_USER`              | Usuario del servicio SMTP.                          |
| `SMTP_PASS`              | Contraseña del servicio SMTP.                       |
| `VOTER_HASH_SALT`        | Sal utilizada para operaciones de hash de votantes. |

El recurso genera el Secret de Kubernetes:

```text
votium-api-secrets
```

La definición debe utilizar el SecretStore `aws-secretsmanager` y el secreto remoto `votium/prod/api`.

### 6.5. Secretos de Hyperledger Fabric

También se sincronizan los secretos necesarios para las identidades de los clientes de Fabric.

Se utilizan configuraciones independientes para:

- `fabric-writer`
- `fabric-auditor`

Los secretos remotos contienen las identidades, certificados TLS y archivos de conexión correspondientes a las organizaciones configuradas.

Los Secret de Kubernetes resultantes son:

```text
fabric-writer
fabric-auditor
```

Estos recursos permiten montar los archivos necesarios dentro del contenedor del backend sin incluir certificados ni identidades privadas en la imagen Docker.

### 6.6. Verificación

Consultar los ExternalSecrets:

```bash
kubectl -n backend get externalsecrets
```

Consultar el estado de sincronización:

```bash
kubectl -n backend describe externalsecret votium-api-secret
```

El estado esperado es:

```text
Ready: True
```

Verificar la existencia de los Secret:

```bash
kubectl -n backend get secrets
```

La presencia de los recursos y su estado de sincronización deben comprobarse antes de desplegar el backend.

## 7. Configuración de PostgreSQL y credenciales

### 7.1. Separación de usuarios

Se utilizan dos usuarios independientes para separar las responsabilidades de ejecución de la aplicación y administración del esquema.

| Usuario           | Responsabilidad                                        |
| ----------------- | ------------------------------------------------------ |
| `votium_app`      | Operaciones de lectura y escritura de la aplicación.   |
| `votium_migrator` | Ejecución de migraciones y modificaciones del esquema. |

El usuario maestro administrado por RDS se reserva para tareas administrativas y no debe utilizarse como credencial de conexión del backend.

### 7.2. Permisos de votium_app

El usuario de aplicación dispone de:

- Conexión a la base de datos `votium`.
- Uso del esquema `public`.
- Lectura de tablas.
- Inserción de registros.
- Actualización de registros.
- Eliminación de registros.
- Uso de secuencias.

Los permisos sobre tablas y secuencias existentes se conceden mediante `GRANT`.

### 7.3. Permisos de votium_migrator

El usuario de migraciones tiene los permisos necesarios para crear y modificar los objetos de base de datos requeridos por Prisma.

Los privilegios predeterminados se configuran para que los objetos creados por `votium_migrator` concedan automáticamente permisos de lectura y escritura a `votium_app`.

Ejemplo:

```sql
ALTER DEFAULT PRIVILEGES
IN SCHEMA public
GRANT SELECT, INSERT, UPDATE, DELETE
ON TABLES TO votium_app;
```

```sql
ALTER DEFAULT PRIVILEGES
IN SCHEMA public
GRANT USAGE, SELECT, UPDATE
ON SEQUENCES TO votium_app;
```

Estos comandos deben ejecutarse como `votium_migrator` o mediante un rol autorizado para modificar sus privilegios predeterminados.

### 7.4. Cadenas de conexión

Las cadenas de conexión se almacenan en AWS Secrets Manager.

El secreto `votium/prod/api` contiene:

```text
DATABASE_URL
MIGRATION_DATABASE_URL
```

La primera utiliza `votium_app`, mientras que la segunda utiliza `votium_migrator`.

Ambas conexiones deben utilizar SSL y verificar el certificado del servidor.

Las contraseñas deben codificarse correctamente cuando contienen caracteres reservados para URLs.

## 8. Configuración TLS para Amazon RDS

### 8.1. Problema identificado

Durante el arranque de NestJS se presentó el siguiente error:

```text
Error opening a TLS connection:
self-signed certificate in certificate chain
```

El problema estaba relacionado con la validación de la cadena de certificados presentada por Amazon RDS.

El backend utiliza Prisma 7.8.0 con `@prisma/adapter-pg`, por lo que es necesario proporcionar una autoridad certificadora de confianza para validar la conexión TLS.

### 8.2. Descarga del bundle CA

Se utiliza el bundle de certificados de Amazon RDS correspondiente a `us-east-1`.

```bash
mkdir -p kubernetes/backend/certs

curl -fsSL \
  https://truststore.pki.rds.amazonaws.com/us-east-1/us-east-1-bundle.pem \
  -o kubernetes/backend/certs/us-east-1-bundle.pem
```

### 8.3. ConfigMap de certificados

Se crea un ConfigMap denominado:

```text
rds-ca-bundle
```

Este recurso almacena el bundle de certificados en la clave:

```text
global-bundle.pem
```

El ConfigMap se encuentra en el namespace `backend`.

Archivo:

```text
kubernetes/backend/rds-ca-configmap.yaml
```

### 8.4. Integración con Node.js

El Deployment monta el ConfigMap en:

```text
/etc/rds-ca
```

Y configura la variable:

```yaml
- name: NODE_EXTRA_CA_CERTS
  value: /etc/rds-ca/global-bundle.pem
```

Node.js utiliza esta variable para incorporar los certificados adicionales de confianza.

La verificación TLS debe permanecer habilitada. No se debe desactivar la validación mediante `rejectUnauthorized: false`.

La configuración personalizada de SSL del adaptador PostgreSQL debe revisarse para asegurar que no reemplace accidentalmente la configuración de confianza.

## 9. Ejecución de migraciones con Prisma

### 9.1. Objetivo

Las migraciones de Prisma se ejecutan mediante un Kubernetes Job independiente del Deployment del backend.

Esta separación evita que cada réplica de la aplicación intente ejecutar migraciones durante su inicialización.

El Job utiliza la misma imagen Docker del backend, ya que contiene:

- Prisma CLI.
- Dependencias de producción.
- Esquema de Prisma.
- Directorio de migraciones.
- Configuración de Prisma.

### 9.2. Credenciales del Job

El Job obtiene la conexión desde el Secret:

```text
votium-api-secrets
```

Utiliza la clave:

```text
MIGRATION_DATABASE_URL
```

Sin embargo, dentro del contenedor se expone como:

```text
DATABASE_URL
```

Esto permite que Prisma utilice la variable de entorno esperada sin modificar la configuración de conexión de la aplicación.

### 9.3. Configuración del Job

Archivo:

```text
kubernetes/backend/migration-job.yaml
```

La ejecución utiliza:

```bash
./node_modules/.bin/prisma migrate deploy
```

La configuración contempla:

- Una única ejecución.
- Una única instancia en paralelo.
- Política de reintentos limitada.
- Tiempo máximo de ejecución.
- Ejecución como usuario no privilegiado.
- Arquitectura ARM64.
- Credenciales independientes de las utilizadas por el backend.

### 9.4. Despliegue del Job

Antes de ejecutarlo, verificar que el ExternalSecret esté sincronizado y que la imagen contenga las migraciones esperadas.

Consultar los Jobs existentes:

```bash
kubectl -n backend get jobs
```

Crear el Job:

```bash
kubectl apply \
  -f kubernetes/backend/migration-job.yaml
```

Consultar su estado:

```bash
kubectl -n backend get jobs -w
```

Consultar los logs:

```bash
kubectl -n backend logs \
  job/backend-migrate-v1-0-0 \
  -f
```

El resultado esperado es:

```text
All migrations have been successfully applied.
```

El Job debe finalizar con una ejecución satisfactoria (`Complete`).

No se debe repetir una migración fallida sin revisar previamente sus logs y el estado de `_prisma_migrations`.

### 9.5. Verificación en PostgreSQL

Se puede consultar el historial de migraciones:

```sql
SELECT
    migration_name,
    finished_at,
    rolled_back_at
FROM "_prisma_migrations"
ORDER BY started_at;
```

Esta consulta permite comprobar las migraciones registradas por Prisma.

## 10. Despliegue del backend en Kubernetes

### 10.1. Namespace

La aplicación se despliega en:

```text
backend
```

Si el namespace no existe:

```bash
kubectl create namespace backend
```

### 10.2. ConfigMap de configuración general

El archivo:

```text
kubernetes/backend/configmap.yaml
```

almacena las variables de configuración no sensibles.

Entre ellas:

| Variable               | Descripción                            |
| ---------------------- | -------------------------------------- |
| `NODE_ENV`             | Entorno de ejecución.                  |
| `PORT`                 | Puerto de escucha de NestJS.           |
| `JWT_EXPIRES_IN`       | Tiempo de expiración de los tokens.    |
| `SMTP_HOST`            | Servidor SMTP.                         |
| `SMTP_PORT`            | Puerto SMTP.                           |
| `SMTP_SECURE`          | Configuración de conexión SMTP.        |
| `EMAIL_FROM`           | Dirección de envío.                    |
| `AUTH_COOKIE_NAME`     | Nombre de la cookie de autenticación.  |
| `AUTH_COOKIE_SECURE`   | Uso de cookies seguras.                |
| `AUTH_COOKIE_SAMESITE` | Política SameSite.                     |
| `CORS_ORIGINS`         | Orígenes permitidos.                   |
| `KEY_STORE`            | Mecanismo de almacenamiento de llaves. |

Las contraseñas y otros valores sensibles no deben almacenarse en este ConfigMap.

### 10.3. ServiceAccount

El Deployment utiliza:

```text
backend
```

como ServiceAccount.

Este recurso está asociado al IAM Role `votium-prod-backend` mediante EKS Pod Identity.

### 10.4. Deployment

Archivo:

```text
kubernetes/backend/deployment.yaml
```

El Deployment utiliza dos réplicas:

```yaml
replicas: 2
```

La estrategia de actualización es RollingUpdate:

```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxSurge: 1
    maxUnavailable: 0
```

La configuración contempla:

- Ejecución en nodos ARM64.
- Usuario no privilegiado `10001`.
- Perfil seccomp `RuntimeDefault`.
- Restricción de escalamiento de privilegios.
- Eliminación de capacidades Linux innecesarias.
- Límites y solicitudes de CPU y memoria.
- Distribución de pods mediante `topologySpreadConstraints`.
- Montaje de los secretos de Hyperledger Fabric.
- Montaje del bundle CA de Amazon RDS.

### 10.5. Variables de entorno

El contenedor consume:

- Configuración general desde `backend-config`.
- Credenciales y secretos desde `votium-api-secrets`.
- Rutas de configuración de Fabric mediante variables como `FABRIC_WRITER_DIR` y `FABRIC_AUDITOR_DIR`.
- Certificados CA de RDS mediante `NODE_EXTRA_CA_CERTS`.

El backend utiliza exclusivamente:

```text
DATABASE_URL
```

No debe recibir `MIGRATION_DATABASE_URL`, ya que esta credencial está reservada para el proceso de migraciones.

### 10.6. Volúmenes de Hyperledger Fabric

Los Secret de Kubernetes:

```text
fabric-writer
fabric-auditor
```

se montan en:

```text
/etc/fabric/writer
/etc/fabric/auditor
```

Los volúmenes se configuran como solo lectura.

Esto permite que el backend acceda a las identidades y certificados de las organizaciones configuradas sin incluirlos en la imagen.

### 10.7. Recursos del contenedor

La configuración inicial utiliza:

| Recurso | Request | Limit |
| ------- | ------: | ----: |
| CPU     |    100m |  500m |
| Memoria |   256Mi | 512Mi |

Estos valores deben revisarse y ajustarse según las métricas de consumo observadas en producción.

## 11. Servicio interno de Kubernetes

El backend se expone mediante un Service de tipo ClusterIP.

Archivo:

```text
kubernetes/backend/service.yaml
```

La configuración utiliza:

| Parámetro             | Valor     |
| --------------------- | --------- |
| Tipo                  | ClusterIP |
| Puerto del Service    | 80        |
| Puerto del contenedor | 3000      |
| Protocolo             | TCP       |

El Service permite que otros componentes dentro del clúster accedan al backend sin exponer directamente los pods.

La exposición externa de la aplicación debe realizarse mediante la infraestructura de entrada correspondiente, como un Ingress o un balanceador de carga.

## 12. Procedimiento completo de despliegue

El flujo operativo recomendado es el siguiente.

### Paso 1. Preparar la imagen

Construir la imagen Docker para ARM64 y publicarla en ECR.

Verificar que la imagen contiene el código compilado, dependencias y migraciones.

### Paso 2. Actualizar el repositorio en el bastion

Los cambios de configuración deben publicarse en GitHub.

Desde el bastion:

```bash
git pull origin develop
```

### Paso 3. Verificar los componentes de infraestructura

Comprobar el clúster:

```bash
kubectl get nodes
```

Comprobar los namespaces:

```bash
kubectl get namespaces
```

Comprobar External Secrets:

```bash
kubectl -n external-secrets get pods
```

### Paso 4. Aplicar la configuración

Aplicar los manifiestos correspondientes:

```bash
kubectl apply -f kubernetes/backend/service-account.yaml

kubectl apply -f kubernetes/backend/configmap.yaml

kubectl apply -f kubernetes/backend/secret-store.yaml

kubectl apply -f kubernetes/backend/votium-api-secret.yaml

kubectl apply -f kubernetes/backend/fabric-writer.yaml

kubectl apply -f kubernetes/backend/fabric-auditor.yaml

kubectl apply -f kubernetes/backend/rds-ca-configmap.yaml
```

Los nombres y rutas deben corresponder a los manifiestos existentes en el repositorio.

### Paso 5. Verificar los secretos

```bash
kubectl -n backend get externalsecrets
```

Comprobar que los secretos se hayan sincronizado correctamente.

### Paso 6. Ejecutar migraciones

Verificar el Job y ejecutar:

```bash
kubectl apply -f kubernetes/backend/migration-job.yaml
```

Esperar su finalización satisfactoria antes de continuar.

### Paso 7. Desplegar el backend

```bash
kubectl apply -f kubernetes/backend/deployment.yaml

kubectl apply -f kubernetes/backend/service.yaml
```

### Paso 8. Comprobar el estado

```bash
kubectl -n backend get all
```

Esperar a que las dos réplicas estén disponibles.

### Paso 9. Revisar los logs

```bash
kubectl -n backend logs \
  deployment/backend \
  --all-pods=true \
  --tail=100
```

Comprobar que NestJS finalice correctamente su inicialización y que Prisma pueda conectarse a PostgreSQL.

## 13. Actualización de credenciales y configuración

External Secrets sincroniza los valores desde AWS Secrets Manager, pero las variables de entorno de los contenedores existentes no se actualizan automáticamente.

Cuando se modifica un secreto que consume el backend mediante variables de entorno, es necesario reiniciar el Deployment:

```bash
kubectl -n backend rollout restart deployment/backend
```

Verificar la actualización:

```bash
kubectl -n backend rollout status deployment/backend
```

Para cambios en ConfigMaps o certificados montados como volúmenes, debe considerarse también la recarga de configuración del proceso. En esta implementación se utiliza el reinicio de los pods para asegurar que Node.js cargue nuevamente los certificados CA.

## 14. Diagnóstico y solución de problemas

### 14.1. Error de conexión a PostgreSQL

Error:

```text
Connection timed out
```

Posibles causas:

- Security Group de RDS sin permisos desde EKS.
- Reglas egress insuficientes.
- Network ACL restrictivas.
- Problemas de enrutamiento entre subredes.

Comprobar conectividad TCP:

```bash
nc -vz <RDS_ENDPOINT> 5432
```

### 14.2. Error de autenticación

Error:

```text
password authentication failed
```

Comprobar:

- Existencia del usuario PostgreSQL.
- Contraseña configurada.
- Cadena de conexión almacenada en Secrets Manager.
- Sincronización del ExternalSecret.
- Actualización de los pods después de cambiar credenciales.

### 14.3. Error de certificados TLS

Error:

```text
self-signed certificate in certificate chain
```

Comprobar:

- Existencia del ConfigMap `rds-ca-bundle`.
- Montaje del archivo PEM.
- Configuración de `NODE_EXTRA_CA_CERTS`.
- Configuración SSL del adaptador PostgreSQL.
- Validez y vigencia del bundle CA.

### 14.4. Error de permisos Prisma

Comprobar los permisos de `votium_app` y `votium_migrator`.

El backend no debe utilizar el usuario migrator para las operaciones normales de la aplicación.

### 14.5. Problemas de imagen Docker

Si los pods presentan errores de arquitectura, comprobar:

```bash
docker buildx imagetools inspect \
  205080701190.dkr.ecr.us-east-1.amazonaws.com/votium/backend:v1.0.0
```

La imagen debe incluir soporte para `linux/arm64`.

### 14.6. Consultar eventos de Kubernetes

```bash
kubectl -n backend get events \
  --sort-by='.lastTimestamp'
```

Consultar el estado detallado del Deployment:

```bash
kubectl -n backend describe deployment backend
```

## 15. Consideraciones de seguridad

La implementación contempla las siguientes medidas:

1. Uso de IAM Roles y EKS Pod Identity para evitar credenciales AWS estáticas.
2. Almacenamiento de secretos en AWS Secrets Manager.
3. Separación de permisos entre el backend y External Secrets Operator.
4. Separación de usuarios PostgreSQL para aplicación y migraciones.
5. Uso de conexiones TLS verificadas hacia RDS.
6. Ejecución de contenedores como usuarios no privilegiados.
7. Restricción de capacidades Linux y escalamiento de privilegios.
8. Montaje de identidades y certificados de Fabric en modo de solo lectura.
9. Restricción de acceso a RDS mediante Security Groups.
10. Uso de imágenes versionadas en Amazon ECR.

## 16. Estructura de archivos relacionada con el despliegue

La siguiente estructura representa los principales archivos involucrados:

```text
kubernetes/
├── backend/
│   ├── certs/
│   │   └── us-east-1-bundle.pem
│   ├── configmap.yaml
│   ├── deployment.yaml
│   ├── service.yaml
│   ├── service-account.yaml
│   ├── secret-store.yaml
│   ├── votium-api-secret.yaml
│   ├── fabric-writer.yaml
│   ├── fabric-auditor.yaml
│   ├── rds-ca-configmap.yaml
│   └── migration-job.yaml
│
└── helm/
    └── external-secrets/
        └── values.yaml
```

La estructura debe mantenerse sincronizada con los manifiestos realmente utilizados en el repositorio.

## 17. Resultado del despliegue

Al finalizar el procedimiento, el backend de Votium queda desplegado en Amazon EKS con las siguientes características:

- Dos réplicas administradas mediante Kubernetes Deployment.
- Imagen Docker almacenada en Amazon ECR y compatible con ARM64.
- Acceso a PostgreSQL mediante Amazon RDS.
- Migraciones administradas mediante Kubernetes Jobs y Prisma.
- Gestión centralizada de credenciales mediante AWS Secrets Manager.
- Sincronización automática de secretos mediante External Secrets Operator.
- Acceso a recursos AWS mediante EKS Pod Identity.
- Integración con las identidades y certificados de Hyperledger Fabric.
- Conexiones TLS verificadas con Amazon RDS.
- Exposición interna mediante un Service de Kubernetes.

El despliegue mantiene separadas las responsabilidades de infraestructura, configuración, ejecución de la aplicación y administración del esquema de base de datos.

---

**Fin de la documentación.**
