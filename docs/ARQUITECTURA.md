# Arquitectura de la Solución

## 1. Visión general

El sistema está compuesto por 3 componentes independientes, cada uno contenerizado:

- **Frontend** (`front_despacho`): SPA en React + Vite, servida en producción por Nginx.
- **Backend Ventas** (`back-Ventas_SpringBoot`): API REST en Spring Boot (puerto 8080), gestiona la entidad `Venta`.
- **Backend Despachos** (`back-Despachos_SpringBoot`): API REST en Spring Boot (puerto 8081), gestiona la entidad `Despacho` y consulta al backend de Ventas.
- **Base de datos**: MySQL 8 (una base de datos lógica por servicio: `ventas_db` y `despachos_db`), en producción se recomienda **Amazon RDS**.

## 2. Diagrama de arquitectura (despliegue en AWS)

```mermaid
flowchart TB
    subgraph Internet
        U[Usuario / Navegador]
    end

    subgraph VPC["VPC AWS (10.0.0.0/16)"]
        subgraph PublicSubnets["Subredes públicas"]
            ALB[Application Load Balancer]
        end

        subgraph PrivateSubnets["Subredes privadas"]
            subgraph Cluster["Clúster ECS / EKS"]
                FE[Frontend<br/>Nginx :80]
                VB[Backend Ventas<br/>Spring Boot :8080]
                DB_S[Backend Despachos<br/>Spring Boot :8081]
            end
            RDS[(Amazon RDS<br/>MySQL 8)]
        end

        SG1[[Security Group ALB<br/>80/443 desde Internet]]
        SG2[[Security Group Apps<br/>8080/8081 solo desde ALB]]
        SG3[[Security Group DB<br/>3306 solo desde Apps]]
    end

    ECR[(Amazon ECR)]
    SM[AWS Secrets Manager]
    CW[Amazon CloudWatch<br/>Logs y Métricas]

    U -->|HTTPS| ALB
    ALB --> FE
    ALB --> VB
    ALB --> DB_S
    FE -->|/api/v1/ventas| VB
    FE -->|/api/v1/despachos| DB_S
    DB_S -->|consulta venta asociada| VB
    VB --> RDS
    DB_S --> RDS

    Cluster -. pull de imágenes .-> ECR
    Cluster -. lee credenciales .-> SM
    Cluster -. logs y métricas .-> CW
```

## 3. Comunicación entre componentes

- El **frontend** llama directamente a cada backend mediante `axios`, usando las URLs configuradas en variables de entorno de build (`VITE_API_VENTAS_URL`, `VITE_API_DESPACHO_URL`; ver `front_despacho/src/config/api.js`). En producción, ambas rutas pasan detrás del mismo Load Balancer (`/api/v1/ventas` y `/api/v1/despachos`).
- El **backend de Despachos** invoca al **backend de Ventas** para validar/actualizar el estado de una venta al momento de generar o cerrar un despacho.
- Ambos backends se conectan a **MySQL** vía JDBC, usando exclusivamente variables de entorno (`DB_ENDPOINT`, `DB_PORT`, `DB_NAME`, `DB_USERNAME`, `DB_PASSWORD`) — nunca credenciales hardcodeadas.

## 4. Red y seguridad (mínimo privilegio)

| Grupo de seguridad | Puerto | Origen permitido |
|---|---|---|
| SG-ALB | 80/443 | 0.0.0.0/0 (Internet) |
| SG-Apps (Frontend/Backends) | 80, 8080, 8081 | Solo SG-ALB |
| SG-DB (RDS) | 3306 | Solo SG-Apps |

- Las instancias/tareas de los backends y el frontend viven en **subredes privadas**; solo el ALB está en subred pública.
- Los roles IAM de las tareas ECS (`ecsTaskExecutionRole`, `ecsTaskRole`) siguen el principio de **mínimo privilegio**: solo permisos para leer de ECR, escribir logs en CloudWatch y leer los secretos específicos del proyecto en Secrets Manager.

## 5. Orquestación y escalabilidad

Se eligió un servicio de orquestación (**Amazon ECS con Fargate**, o alternativamente **Amazon EKS**, ver `k8s/`) en vez de un despliegue manual en EC2 porque:

- **Autoescalado**: ajusta automáticamente la cantidad de instancias de cada servicio según CPU/memoria (ver `HorizontalPodAutoscaler` en `k8s/10-ventas-backend.yaml` o Target Tracking Scaling en ECS).
- **Auto-recuperación**: si un contenedor falla el healthcheck, el orquestador lo reemplaza automáticamente, sin intervención manual.
- **Despliegues sin downtime**: soporta rolling updates, controlando cuántas tareas viejas/nuevas conviven durante el despliegue.
- **Gestión declarativa**: la infraestructura de los servicios se define como código (task definitions / manifiestos YAML), versionable y reproducible — a diferencia de configurar manualmente instancias EC2.
- **Menor superficie operativa**: con Fargate no se administran servidores (sin parchado de SO, sin gestión de AMIs).

## 6. Observabilidad

- **Logs del pipeline**: disponibles en la pestaña *Actions* de GitHub, por cada job (test, build, push, deploy).
- **Logs de aplicación**: enviados a **Amazon CloudWatch Logs** (grupo `/ecs/<servicio>`) mediante el driver `awslogs` (ver task definitions en `aws/ecs/`).
- **Métricas de aplicación**: ambos backends exponen `/actuator/health` y `/actuator/prometheus` (Spring Boot Actuator + Micrometer). Localmente se pueden visualizar con el stack `prometheus` + `grafana` incluido en `docker-compose.yml` (perfil `monitoring`).
- **Métricas de infraestructura**: CPU/memoria/red de los servicios visibles en **Amazon CloudWatch Container Insights**.
