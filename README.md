# Proyecto Examen DevOps — ISY1101

Automatización del ciclo de integración y entrega continua (CI/CD) de una plataforma compuesta por **frontend**, **backend (2 microservicios)** y **base de datos relacional**, contenerizada y desplegada en un entorno de producción orquestado en AWS.

> Evaluación Final Transversal — ISY1101 Introducción a Herramientas DevOps.

## 1. Componentes del sistema

| Componente | Tecnología | Puerto | Carpeta |
|---|---|---|---|
| Frontend | React + Vite (servido con Nginx en prod) | 80 (prod) / 5173 (dev) | [`front_despacho/`](./front_despacho) |
| Backend Ventas | Spring Boot 3 / Java 17 | 8080 | [`back-Ventas_SpringBoot/`](./back-Ventas_SpringBoot) |
| Backend Despachos | Spring Boot 3 / Java 17 | 8081 | [`back-Despachos_SpringBoot/`](./back-Despachos_SpringBoot) |
| Base de datos | MySQL 8 (`ventas_db`, `despachos_db`) | 3306 | — (RDS en producción) |

Diagrama de arquitectura completo, comunicación entre componentes y decisiones de red/seguridad: **[`docs/ARQUITECTURA.md`](./docs/ARQUITECTURA.md)**.

## 2. Cómo levantar el proyecto localmente

Requisitos: Docker y Docker Compose.

```bash
cp .env.example .env
# (opcional) editar .env con tus propias credenciales

# Levantar frontend + 2 backends + MySQL
docker compose up -d --build

# Levantar además el stack de monitoreo (Prometheus + Grafana)
docker compose --profile monitoring up -d --build
```

Servicios disponibles:

- Frontend: http://localhost:5173
- API Ventas: http://localhost:8080/swagger-ui.html
- API Despachos: http://localhost:8081/swagger-ui.html
- Healthchecks: `/actuator/health` en cada backend, `/healthz` en el frontend
- Prometheus: http://localhost:9090 · Grafana: http://localhost:3000 (perfil `monitoring`)

Para bajar todo:

```bash
docker compose down -v
```

## 3. Contenedores — buenas prácticas aplicadas

- **Dockerfile multietapa** en los 3 componentes: una etapa de build (Maven / Node) y una etapa runtime minimalista (`eclipse-temurin:17-jre-alpine`, `nginx:1.27-alpine`).
- **Imágenes base minimalistas** (`alpine`) para reducir superficie de ataque y tamaño de imagen.
- **Usuario no-root** en los backends (`spring:spring`).
- **`.dockerignore`** en cada componente para no filtrar `.git`, `target/`, `node_modules`, `.env`, etc. al contexto de build.
- **Variables de entorno** para toda configuración sensible (credenciales de BD, URLs de API) — nunca hardcodeadas en el código (ver corrección de URLs en `front_despacho/src/config/api.js`).
- **`docker-compose.yml`** para orquestar el entorno de desarrollo local, con `healthcheck` y `depends_on: condition: service_healthy` para levantar los servicios en el orden correcto.
- **HEALTHCHECK** definido en cada Dockerfile.

## 4. CI/CD

Pipeline completo en [`.github/workflows/ci-cd.yml`](./.github/workflows/ci-cd.yml): build → test → build de imágenes Docker → push al registro → despliegue automático en AWS ECS.

Detalle de cada etapa, manejo de secretos y variante para EKS: **[`docs/CI-CD.md`](./docs/CI-CD.md)**.

## 5. Despliegue en la nube

- **Guía paso a paso + scripts `start.sh`/`stop.sh` para AWS (pensada para cuentas de estudiante con crédito limitado)**: **[`docs/AWS-DEPLOY.md`](./docs/AWS-DEPLOY.md)** — incluye también el checklist exacto de capturas de pantalla a tomar para el informe y la presentación.
- **Task definitions de ECS Fargate**: [`aws/ecs/`](./aws/ecs) (plantillas de referencia) y [`aws/scripts/`](./aws/scripts) (scripts ejecutables que crean todo automáticamente).
- **Manifiestos de Kubernetes para EKS** (alternativa a ECS): [`k8s/`](./k8s) — incluye `Deployment`, `Service`, `HorizontalPodAutoscaler` (autoescalado) e `Ingress` (ALB).
- Gestión de secretos vía **AWS Secrets Manager / SSM Parameter Store** (ECS) o `Secret` de Kubernetes (EKS) — nunca en texto plano en el repositorio.
- Observabilidad: logs en **CloudWatch**, métricas de aplicación vía **Spring Boot Actuator + Micrometer** (`/actuator/prometheus`), visualizables con el stack local de Prometheus/Grafana.

## 6. Para la defensa

**[`docs/DEFENSA-CHECKLIST.md`](./docs/DEFENSA-CHECKLIST.md)** contiene el checklist punto por punto alineado a la pauta de evaluación (IE8–IE11), preguntas frecuentes a preparar y comandos útiles para la demo en vivo.

## 7. Estructura del repositorio

```
ProyectoExamenDevops/
├── front_despacho/                      # Frontend React + Vite + Dockerfile + nginx.conf
├── back-Ventas_SpringBoot/              # Microservicio Ventas + Dockerfile
├── back-Despachos_SpringBoot/           # Microservicio Despachos + Dockerfile
├── db/init.sql                          # Script de creación de bases de datos
├── monitoring/prometheus.yml            # Config de scraping de métricas
├── aws/ecs/*.json                       # Task definitions ECS Fargate
├── k8s/*.yaml                           # Manifiestos EKS (Deployment/Service/HPA/Ingress)
├── docs/                                # Arquitectura, CI/CD y checklist de defensa
├── .github/workflows/ci-cd.yml          # Pipeline de CI/CD
├── docker-compose.yml                   # Orquestación local
└── .env.example                         # Variables de entorno de ejemplo
```
