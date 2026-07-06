# Checklist para la Defensa Técnica

Guía rápida de lo que hay que **mostrar en vivo** y **saber explicar** el día de la defensa (10–15 min por dupla + preguntas individuales). Ordenado según los indicadores de la pauta de Presentación/Defensa.

## Antes de la defensa

- [ ] Repositorio en GitHub es **público** y tiene `README.md` completo.
- [ ] Historial de commits con mensajes descriptivos (evitar "fix", "cambios").
- [ ] Pipeline de GitHub Actions **verde** en el último commit de `main` (Actions → último run).
- [ ] Imágenes publicadas en Amazon ECR con tag del commit actual (SHA corto) y `latest`.
- [ ] Aplicación desplegada y accesible (URL/IP del frontend funcionando).
- [ ] Secrets de GitHub y de AWS configurados y probados al menos una vez.

## IE8 — Fundamentos de orquestación (25%)

Debes poder explicar, sin leer:
- [ ] Qué es un **clúster**, un **nodo** y una **tarea/pod**, con tus propias palabras.
- [ ] Cómo funciona el **autoscaling** en tu proyecto (`HorizontalPodAutoscaler` en `k8s/10-ventas-backend.yaml` o Target Tracking en ECS): qué métrica dispara el escalado (CPU) y los límites (`minReplicas`/`maxReplicas`).
- [ ] Cómo se hace el **balanceo de carga**: el Load Balancer (ALB) reparte tráfico entre las réplicas sanas de cada servicio, usando el `healthcheck-path`.
- [ ] Qué pasa si un contenedor se cae: el orquestador lo reinicia automáticamente (self-healing), muéstralo si es posible matando una tarea/pod en vivo.

## IE9 — Demostración del pipeline CI/CD (25%)

En vivo, muestra:
- [ ] El archivo `.github/workflows/ci-cd.yml` y explica cada job (test → build/push → deploy).
- [ ] Una ejecución real y exitosa en la pestaña **Actions** de GitHub.
- [ ] Los logs del job `build-and-push`, mostrando el `docker push` exitoso.
- [ ] La imagen recién publicada en Amazon ECR (con su tag = SHA del commit).
- [ ] El job `deploy` actualizando el servicio en AWS y esperando la estabilización (`services-stable`).

## IE10 — Defensa técnica individual (25%)

Prepárate para responder (cada integrante debe poder responder TODAS):
- [ ] ¿Por qué separaron Ventas y Despachos en dos servicios y dos bases de datos?
- [ ] ¿Cómo maneja el sistema las credenciales de base de datos? ¿Por qué no están en el código?
- [ ] ¿Qué pasa si cambias una variable de entorno en producción? ¿Hay que reconstruir la imagen?
- [ ] ¿Por qué la imagen del backend usa `eclipse-temurin:17-jre-alpine` y no la imagen completa del JDK?
- [ ] ¿Qué diferencia hay entre el Dockerfile del frontend (2 etapas: build Node + runtime Nginx) y por qué no se sirve con `npm run dev` en producción?
- [ ] ¿Cómo verificarías, sin acceder a la consola de AWS, que el sistema está sano? (`/actuator/health`, `/healthz`)

## IE11 — Claridad, estructura y calidad de la presentación (25%)

- [ ] Presentación en vivo (no video), 10–15 min, con diagrama de arquitectura visible (`docs/ARQUITECTURA.md`).
- [ ] Orden sugerido: (1) arquitectura general → (2) contenedores/Dockerfiles → (3) pipeline CI/CD en vivo → (4) despliegue y evidencia en AWS → (5) seguridad y observabilidad → (6) preguntas.
- [ ] Lenguaje técnico correcto, evitar leer directamente de las diapositivas.
- [ ] Tener a mano, además de las diapositivas: el repo abierto, GitHub Actions abierto, y la consola de AWS (o `kubectl get pods` / `aws ecs describe-services`) para mostrar evidencia real.

## Comandos útiles para la demo

```bash
# Levantar todo localmente (incluye stack de monitoreo)
cp .env.example .env
docker compose --profile monitoring up -d --build

# Ver logs de un servicio
docker compose logs -f ventas-backend

# Probar los healthchecks
curl http://localhost:8080/actuator/health
curl http://localhost:8081/actuator/health
curl http://localhost:5173/healthz

# EKS: ver pods, escalado y logs
kubectl get pods -n proyecto-devops
kubectl get hpa -n proyecto-devops
kubectl logs -f deployment/ventas-backend -n proyecto-devops

# ECS: ver estado de los servicios
aws ecs describe-services --cluster <cluster> --services ventas-backend-service
```
