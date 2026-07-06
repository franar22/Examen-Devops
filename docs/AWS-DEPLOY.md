# Despliegue en AWS (modo económico para cuentas de estudiante)

## 1. Arquitectura que se despliega

```
Internet → ALB (puerto 80) → ECS Fargate (VPC propia, 2 subredes públicas, sin NAT Gateway)
                                ├── frontend-service     (Nginx)
                                ├── ventas-backend-service   (Spring Boot :8080)
                                ├── despacho-backend-service (Spring Boot :8081)
                                └── mysql-db-service     (MySQL 8, ubicado via Cloud Map DNS)
```

**Decisiones para cuidar el crédito de estudiante:**

| Decisión | Por qué |
|---|---|
| Sin NAT Gateway (subredes públicas + IP pública en cada tarea) | El NAT Gateway cuesta ~$0.045/hora **fijo** aunque no lo uses (~$32/mes). Al usar subredes públicas para las tareas Fargate, se evita por completo. |
| MySQL como tarea Fargate (no RDS) | RDS cobra por hora aunque esté "detenido" ocasionalmente reinicia igual; al ser todo Fargate, si apagas todo con `stop.sh` el costo se detiene por completo. |
| Fargate (no EC2 + ECS) | Solo pagas por segundo mientras las tareas están `RUNNING`. Si corres la demo 2 horas, pagas ~2 horas, no un servidor 24/7. |
| Tamaños de tarea mínimos (0.25 vCPU / 512MB) | Es el tier más barato de Fargate. |
| Secretos en SSM Parameter Store (no Secrets Manager) | Secrets Manager cobra ~US$0.40/secreto/mes; SSM Parameter Store estándar es **gratis**. |
| ECR en vez de Docker Hub | Capa gratuita de 500MB–1GB/mes, evita límites de pull de Docker Hub durante la demo. |

**Costo estimado de una sesión de 3-4 horas (build + demo + defensa):** típicamente menos de US$1-2 en Fargate + ALB + transferencia de datos. **Siempre corre `stop.sh` al terminar.**

## 2. Configurar los GitHub Secrets (una sola vez)

Ve a tu repositorio → **Settings → Secrets and variables → Actions → New repository secret**, y crea:

| Secret | Valor | Dónde lo sacas |
|---|---|---|
| `AWS_ACCESS_KEY_ID` | tu access key | AWS Academy → "AWS Details" → "AWS CLI" (o `aws configure` en una cuenta normal) |
| `AWS_SECRET_ACCESS_KEY` | tu secret key | mismo lugar |
| `AWS_SESSION_TOKEN` | tu session token | mismo lugar — **solo existe en AWS Academy** (credenciales temporales). En una cuenta AWS normal con usuario IAM permanente, crea este secret vacío o no lo agregues. |
| `AWS_REGION` | `us-east-1` | la región donde vas a trabajar |

> ⚠️ **En AWS Academy estas credenciales expiran cada pocas horas.** Cuando la sesión de tu Learner Lab expire, tienes que volver a copiar los 3 valores (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`) desde "AWS Details" y actualizar esos mismos 3 secrets en GitHub antes de correr el workflow de nuevo.

No necesitas configurar ni editar nada más: la contraseña de la base de datos ya viene fija en `aws/scripts/00-config.sh` (`dbpassword22`) y se guarda cifrada en SSM Parameter Store automáticamente.

## 3. Levantar todo (desde GitHub, sin usar tu terminal)

1. En GitHub, ve a la pestaña **Actions**.
2. En la lista de workflows a la izquierda, selecciona **"AWS - Levantar infraestructura (manual)"**.
3. Click en **"Run workflow"** → rama `main` → **Run workflow**.
4. Espera ~5-8 minutos. Al final, revisa los logs del step "Levantar infraestructura completa en AWS": ahí aparece la URL pública del ALB (`http://<algo>.us-east-1.elb.amazonaws.com`).

Este workflow además sube automáticamente un "artifact" (`aws-infra-state`) con los IDs de todo lo que creó — lo necesita el workflow de apagado para saber qué borrar.

## 4. Apagar todo (SIEMPRE al terminar)

1. Actions → **"AWS - Apagar infraestructura (manual)"** → **Run workflow**.
2. (Opcional) marca `delete_ecr` si además quieres borrar las imágenes de ECR.
3. Run workflow. Espera a que termine en verde.

Verifica en **AWS Billing → Cost Explorer** y en la consola de **ECS/EC2/VPC** que no queden recursos (`Running tasks = 0`, sin Load Balancers, sin VPCs de sobra) 30 minutos después.

## 5. Alternativa: correrlo desde tu propia terminal

Si prefieres no depender de GitHub Actions (por ejemplo, si tu sesión de Academy va a expirar a mitad del workflow y quieres controlarlo tú), puedes seguir usando los mismos scripts en local:

```bash
cd ProyectoExamenDevops
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export AWS_SESSION_TOKEN=...       # solo en AWS Academy
export AWS_REGION=us-east-1
source aws/scripts/00-config.sh
bash aws/scripts/start.sh
# ... demo ...
bash aws/scripts/stop.sh
```

Es exactamente el mismo `start.sh`/`stop.sh` que corre el workflow de GitHub — la única diferencia es de dónde salen las credenciales.

---

# Checklist de capturas de pantalla (informe + presentación)

Organizado según los puntos exactos que pide cada rúbrica.

## Para el Encargo (informe Word) — Documento "Instrucciones y pauta EFT"

### IE1 — Gestión de versiones y arquitectura
- [ ] **Repositorio de GitHub**: vista general con ramas y commits (`Insights → Network` o vista de commits).
- [ ] **Diagrama de arquitectura**: exportar el diagrama Mermaid de `docs/ARQUITECTURA.md` como imagen (GitHub lo renderiza automáticamente al ver el `.md`; captura esa vista).

### IE2 — Contenerización para desarrollo local
- [ ] Terminal con `docker compose up -d --build` corriendo y terminando en verde.
- [ ] `docker ps` mostrando los 4-6 contenedores (`mysql-db`, `ventas-backend`, `despacho-backend`, `frontend`, opcionalmente `prometheus`/`grafana`) con estado `Up`/`healthy`.
- [ ] Contenido de un `Dockerfile` multietapa abierto en el editor (para explicar las etapas).

### IE3 — Configuración del pipeline CI/CD
- [ ] **GitHub → Actions**: lista de workflows ejecutados, con al menos uno en verde (✅).
- [ ] Captura del workflow **"AWS - Levantar infraestructura (manual)"** corriendo en verde — evidencia de que toda la infraestructura se crea automáticamente desde GitHub, usando Secrets (sin credenciales locales).
- [ ] Detalle de un run: las 5 etapas (`test-ventas`, `test-despacho`, `test-frontend`, `build-and-push`, `deploy`) expandidas mostrando logs.
- [ ] Logs del step `docker push` mostrando el push exitoso a ECR.
- [ ] **Amazon ECR → Repositorios**: lista de los 3 repos (`ventas-backend`, `despacho-backend`, `frontend`) con al menos una imagen y su tag (SHA del commit).

### IE4 — Despliegue y orquestación en la nube (AWS ECS)
- [ ] **ECS → Clusters**: el clúster `proyecto-devops-cluster` con sus 4 servicios en estado `ACTIVE`.
- [ ] **ECS → Cluster → Services**: cada servicio (`ventas-backend-service`, `despacho-backend-service`, `frontend-service`, `mysql-db-service`) con "Running tasks / Desired tasks" en verde (ej. 1/1).
- [ ] **ECS → Tasks**: detalle de una tarea corriendo (`ventas-backend`), mostrando IP privada, estado `RUNNING`, y los logs de arranque de Spring Boot.
- [ ] **EC2 → Load Balancers**: el ALB `proyecto-devops-alb` en estado `Active`, con su DNS name.
- [ ] **EC2 → Target Groups**: los 3 target groups (`tg-frontend`, `tg-ventas`, `tg-despacho`) mostrando targets en estado `healthy`.
- [ ] Navegador mostrando la aplicación funcionando en la URL pública del ALB (`http://<alb-dns>`).

### IE5 — Verificación y funcionalidad del sistema
- [ ] Captura del navegador realizando una acción real (crear una venta / un despacho) y viendo el resultado reflejado en la tabla.
- [ ] `curl http://<alb-dns>/api/v1/ventas/actuator/health` — respuesta `{"status":"UP"}` (o vía Postman/navegador).
- [ ] **CloudWatch → Log groups → /ecs/ventas-backend**: logs de la aplicación mostrando requests HTTP procesados sin errores.

### Extra — Seguridad y observabilidad (mencionado en instrucciones específicas)
- [ ] **EC2 → Security Groups**: los 3 SGs (`sg-alb`, `sg-app`, `sg-db`) mostrando sus reglas de entrada (evidenciar que `sg-db` solo permite `3306` desde `sg-app`, no desde Internet).
- [ ] **Systems Manager → Parameter Store**: los parámetros `/proyecto-devops/db-username` y `/proyecto-devops/db-password` (mostrar que este último es tipo `SecureString`, sin revelar el valor).
- [ ] **VPC → Resource Map**: la VPC con sus 2 subredes públicas, tabla de rutas e Internet Gateway.
- [ ] (Si usas Prometheus/Grafana local) Captura del dashboard de Grafana o de `http://localhost:9090/targets` en Prometheus mostrando los 2 backends como `UP`.

## Para la Defensa (presentación en vivo) — Documento "Presentación / Defensa"

### IE8 — Fundamentos de orquestación
- [ ] Tener abierta la consola de **ECS → Services** para mostrar en vivo el conteo de tareas y, si es posible, matar una tarea (`Stop`) y mostrar cómo ECS la reemplaza sola en segundos.
- [ ] Mostrar el `HorizontalPodAutoscaler` (si usan la variante EKS) o explicar el `Target Tracking Scaling` de ECS con la captura del target group.

### IE9 — Demostración del pipeline CI/CD
- [ ] Tener abierta la pestaña **Actions** de GitHub para mostrar un run completo en vivo (o el más reciente).
- [ ] Mostrar el `.github/workflows/ci-cd.yml` en el editor, explicando cada job.
- [ ] Mostrar la imagen recién publicada en ECR con su tag = SHA del commit actual.

### IE10 — Defensa técnica individual
- [ ] Ninguna captura extra: preparar respuestas usando `docs/DEFENSA-CHECKLIST.md`.

### IE11 — Claridad, estructura y presentación
- [ ] Diapositivas con el diagrama de arquitectura, capturas de ECS/ALB/Security Groups ya insertadas (no solo texto).
- [ ] Tener 2-3 pestañas del navegador ya abiertas antes de empezar: (1) app funcionando, (2) consola AWS ECS, (3) GitHub Actions — para no perder tiempo navegando en vivo.

---

## Tips prácticos para el día de la defensa

1. **Corre `start.sh` 30-45 minutos antes** de tu horario de presentación (no justo antes, por si algo falla y necesitas reintentar).
2. Ingresa datos de prueba (una venta, un despacho) apenas la app esté arriba, antes de tomar las capturas "definitivas" para el informe.
3. Ten el comando `curl` o Postman ya preparado para mostrar los `/actuator/health` sin depender de que el navegador cargue bien.
4. Al terminar tu bloque de defensa, corre `stop.sh` — no lo dejes para "después", se te puede olvidar y seguir gastando crédito.
