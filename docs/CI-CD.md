# Pipeline de CI/CD

Archivo: [`.github/workflows/ci-cd.yml`](../.github/workflows/ci-cd.yml)

## 1. Diagrama del pipeline

```mermaid
flowchart LR
    A[Push / PR a main] --> B1[test-ventas<br/>mvn clean verify]
    A --> B2[test-despacho<br/>mvn clean verify]
    A --> B3[test-frontend<br/>npm ci · lint · build]

    B1 --> C{Rama main?}
    B2 --> C
    B3 --> C

    C -- sí --> D[build-and-push<br/>docker buildx + login ECR]
    D --> D1[Push ventas-backend a ECR]
    D --> D2[Push despacho-backend a ECR]
    D --> D3[Push frontend a ECR]

    D1 --> E[deploy<br/>AWS ECS]
    D2 --> E
    D3 --> E
    E --> F[aws ecs update-service<br/>--force-new-deployment]
    F --> G[aws ecs wait services-stable]
```

## 2. Etapas

| Etapa | Job | Qué hace |
|---|---|---|
| **Build & Test** | `test-ventas`, `test-despacho` | Compila con Maven y ejecuta pruebas unitarias (`mvn clean verify`) de cada microservicio. |
| **Build & Lint** | `test-frontend` | Instala dependencias, corre ESLint y genera el build de producción de la SPA. |
| **Build & Push** | `build-and-push` | Solo si los 3 jobs anteriores pasan y es la rama `main`. Construye las 3 imágenes Docker (multi-stage), crea los repositorios ECR si no existen y las publica en **Amazon ECR** con dos tags: el SHA corto del commit (trazabilidad) y `latest`. |
| **Deploy** | `deploy` | Fuerza un nuevo despliegue (`--force-new-deployment`) de los 3 servicios en el clúster ECS, usando las imágenes recién publicadas, y espera a que se estabilicen. |

## 3. Manejo de secretos

Los siguientes *secrets* deben configurarse en **GitHub → Settings → Secrets and variables → Actions**:

| Secret | Uso |
|---|---|
| `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_REGION` | Credenciales de un usuario/rol IAM (en AWS Academy: las de Learner Lab), usadas tanto para el login en ECR como para el despliegue en ECS. |
| `AWS_SESSION_TOKEN` | **Necesario en AWS Academy Learner Lab**: las credenciales ahí son temporales (STS) y requieren este token además del access/secret key. En una cuenta AWS normal con un usuario IAM permanente, este secret puede dejarse vacío/no crearse. |
| `ECS_CLUSTER_NAME` | Nombre del clúster ECS donde viven los 3 servicios (lo crea `aws/scripts/start.sh`). |

Ya **no se usa Docker Hub**: todo el pipeline (`ci-cd.yml`, `infra-up.yml`, `infra-down.yml`) publica y despliega únicamente contra **Amazon ECR**, usando los mismos 4 secrets de AWS. Así el pipeline automático (build + push) y el despliegue real en AWS (`start.sh` / `infra-up.yml`) siempre apuntan al mismo registro — no hay riesgo de que la imagen que corre en producción sea distinta a la que publicó el pipeline.

> **Nota para AWS Academy:** las credenciales de Learner Lab expiran cada pocas horas. Si el job `deploy` de `ci-cd.yml` falla por credenciales vencidas, no afecta el `build-and-push` (que sí alcanza a dejar la imagen en ECR): solo hay que refrescar los 4 secrets y volver a correr el job, o hacer el despliegue manual disparando `infra-up.yml`.

Y las siguientes **variables** (no secretas, `vars.*`):

| Variable | Uso |
|---|---|
| `VITE_API_VENTAS_URL` / `VITE_API_DESPACHO_URL` | URLs públicas de cada API, embebidas en el build del frontend. |

En **runtime**, los backends no reciben las credenciales de base de datos como variables de entorno planas en el código: en ECS se inyectan desde **AWS Secrets Manager** (ver `secrets` en `aws/ecs/*-task-def.json`), y en Kubernetes desde un `Secret` (ver `k8s/01-secrets.yaml`). Localmente se usa un archivo `.env` (excluido del repositorio vía `.gitignore`).

## 4. Registro de imágenes y trazabilidad

Cada imagen se publica con dos tags:

- `**:<sha-corto>**` → permite identificar exactamente qué commit generó esa imagen y hacer rollback a una versión específica.
- `**:latest**` → apunta siempre a la última versión construida desde `main`.

El login se hace con `aws-actions/amazon-ecr-login`, y el `tags` de cada imagen usa la URI que ese action devuelve (`<account>.dkr.ecr.<region>.amazonaws.com/<repo>:<tag>`), así el pipeline nunca depende de un registro externo a AWS.

## 5. Alternativa de despliegue con EKS (Kubernetes)

Si el equipo despliega sobre **EKS** en vez de ECS, el job `deploy` se reemplaza por algo como:

```yaml
  deploy-eks:
    needs: build-and-push
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: aws-actions/configure-aws-credentials@v4
        with:
          aws-access-key-id: ${{ secrets.AWS_ACCESS_KEY_ID }}
          aws-secret-access-key: ${{ secrets.AWS_SECRET_ACCESS_KEY }}
          aws-region: ${{ secrets.AWS_REGION }}
      - run: aws eks update-kubeconfig --name <cluster-name>
      - run: kubectl apply -f k8s/
      - run: kubectl set image deployment/ventas-backend ventas-backend=<account>.dkr.ecr.<region>.amazonaws.com/ventas-backend:${{ needs.build-and-push.outputs.image_tag }} -n proyecto-devops
      - run: kubectl rollout status deployment/ventas-backend -n proyecto-devops
```

Los manifiestos base ya están en [`k8s/`](../k8s/).
