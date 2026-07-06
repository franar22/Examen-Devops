#!/usr/bin/env bash
# =========================================================
# stop.sh - Elimina TODA la infraestructura creada por start.sh
# Ejecutar SIEMPRE al terminar de usar/demostrar el proyecto.
#
# Uso:
#   source ../aws-demo-scripts/00-config.sh
#   bash ../aws-demo-scripts/stop.sh
# =========================================================
set -uo pipefail   # sin -e: si algo ya no existe, seguimos igual
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-config.sh"

if [ ! -f "$SCRIPT_DIR/.state" ]; then
  echo "No se encontró $SCRIPT_DIR/.state (¿ya se hizo teardown, o nunca corriste start.sh?)"
  exit 1
fi
source "$SCRIPT_DIR/.state"

echo "==> Escalando servicios ECS a 0 y eliminándolos"
for svc in mysql-db-service ventas-backend-service despacho-backend-service frontend-service; do
  aws ecs update-service --cluster "${PROJECT}-cluster" --service "$svc" --desired-count 0 >/dev/null 2>&1
done
sleep 20
for svc in mysql-db-service ventas-backend-service despacho-backend-service frontend-service; do
  aws ecs delete-service --cluster "${PROJECT}-cluster" --service "$svc" --force >/dev/null 2>&1
done

echo "==> Esperando a que las tareas terminen..."
sleep 20

echo "==> Eliminando NLB interno de mysql-db"
aws elbv2 delete-load-balancer --load-balancer-arn "$NLB_MYSQL_ARN" >/dev/null 2>&1
echo "    esperando a que el NLB termine de eliminarse..."
sleep 30
aws elbv2 delete-target-group --target-group-arn "$TG_MYSQL" >/dev/null 2>&1

echo "==> Eliminando clúster ECS"
aws ecs delete-cluster --cluster "${PROJECT}-cluster" >/dev/null 2>&1

echo "==> Eliminando Listener y reglas del ALB"
for rule in $(aws elbv2 describe-rules --listener-arn "$LISTENER_ARN" --query 'Rules[?!IsDefault].RuleArn' --output text 2>/dev/null); do
  aws elbv2 delete-rule --rule-arn "$rule" >/dev/null 2>&1
done
aws elbv2 delete-listener --listener-arn "$LISTENER_ARN" >/dev/null 2>&1

echo "==> Eliminando ALB"
aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN" >/dev/null 2>&1
echo "    esperando a que el ALB termine de eliminarse..."
sleep 30

echo "==> Eliminando Target Groups"
for tg in "$TG_FRONTEND" "$TG_VENTAS" "$TG_DESPACHO"; do
  aws elbv2 delete-target-group --target-group-arn "$tg" >/dev/null 2>&1
done

echo "==> Eliminando parámetros de SSM"
aws ssm delete-parameter --name "/${PROJECT}/db-username" >/dev/null 2>&1
aws ssm delete-parameter --name "/${PROJECT}/db-password" >/dev/null 2>&1

echo "==> Eliminando Security Groups"
aws ec2 delete-security-group --group-id "$SG_DB" >/dev/null 2>&1
aws ec2 delete-security-group --group-id "$SG_APP" >/dev/null 2>&1
aws ec2 delete-security-group --group-id "$SG_ALB" >/dev/null 2>&1

echo "==> Eliminando subredes"
aws ec2 delete-subnet --subnet-id "$SUBNET_A" >/dev/null 2>&1
aws ec2 delete-subnet --subnet-id "$SUBNET_B" >/dev/null 2>&1

echo "==> Eliminando tabla de rutas"
aws ec2 disassociate-route-table --association-id $(aws ec2 describe-route-tables --route-table-ids "$RTB_ID" --query 'RouteTables[0].Associations[0].RouteTableAssociationId' --output text 2>/dev/null) >/dev/null 2>&1
aws ec2 delete-route-table --route-table-id "$RTB_ID" >/dev/null 2>&1

echo "==> Eliminando Internet Gateway"
aws ec2 detach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID" >/dev/null 2>&1
aws ec2 delete-internet-gateway --internet-gateway-id "$IGW_ID" >/dev/null 2>&1

echo "==> Eliminando VPC"
aws ec2 delete-vpc --vpc-id "$VPC_ID" >/dev/null 2>&1

echo "==> (Opcional) Eliminando repositorios ECR e imágenes"
if [ -n "${DELETE_ECR:-}" ]; then
  # Modo no-interactivo (ej. GitHub Actions): se controla con la variable DELETE_ECR=true/false
  REPLY=$([ "$DELETE_ECR" = "true" ] && echo "Y" || echo "N")
  echo "DELETE_ECR=${DELETE_ECR} -> respuesta automática: $REPLY"
else
  read -p "¿Eliminar también los repositorios ECR con las imágenes? (y/N) " -n 1 -r
  echo
fi
if [[ $REPLY =~ ^[Yy]$ ]]; then
  for repo in "$VENTAS_IMAGE_NAME" "$DESPACHO_IMAGE_NAME" "$FRONTEND_IMAGE_NAME"; do
    aws ecr delete-repository --repository-name "$repo" --force >/dev/null 2>&1
  done
  echo "    repositorios ECR eliminados."
else
  echo "    repositorios ECR conservados (costo mínimo, útil para la evidencia del informe)."
fi

rm -f "$SCRIPT_DIR/.state"
echo ""
echo "=========================================================="
echo " Infraestructura eliminada. Revisa la consola de AWS Billing"
echo " para confirmar que no quedan recursos activos."
echo "=========================================================="
