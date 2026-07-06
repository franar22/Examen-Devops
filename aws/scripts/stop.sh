#!/usr/bin/env bash
# =========================================================
# stop.sh - Elimina TODA la infraestructura creada por start.sh
# =========================================================
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-config.sh"

if [ ! -f "$SCRIPT_DIR/.state" ]; then
  echo "❌ No se encontró $SCRIPT_DIR/.state"
  echo "   (¿ya se hizo teardown, o nunca corriste start.sh?)"
  exit 1
fi
source "$SCRIPT_DIR/.state"

echo "==> Eliminando recursos del proyecto $PROJECT"

# 1. Servicios ECS
echo "==> Escalando servicios ECS a 0 y eliminándolos"
for svc in mysql-db-service ventas-backend-service despacho-backend-service frontend-service; do
  aws ecs update-service --cluster "${PROJECT}-cluster" --service "$svc" --desired-count 0 >/dev/null 2>&1 && echo "  - $svc escalado a 0"
done
sleep 20
for svc in mysql-db-service ventas-backend-service despacho-backend-service frontend-service; do
  aws ecs delete-service --cluster "${PROJECT}-cluster" --service "$svc" --force >/dev/null 2>&1 && echo "  - $svc eliminado"
done
sleep 10

# 2. Cluster ECS
echo "==> Eliminando clúster ECS"
aws ecs delete-cluster --cluster "${PROJECT}-cluster" >/dev/null 2>&1 && echo "  - Clúster eliminado"

# 3. NLB interno
echo "==> Eliminando NLB interno de mysql-db"
if [ -n "${NLB_MYSQL_ARN:-}" ]; then
  aws elbv2 delete-load-balancer --load-balancer-arn "$NLB_MYSQL_ARN" >/dev/null 2>&1 && echo "  - NLB eliminado"
  sleep 30
  aws elbv2 delete-target-group --target-group-arn "$TG_MYSQL" >/dev/null 2>&1 && echo "  - Target group mysql eliminado"
fi

# 4. ALB y Listener
echo "==> Eliminando ALB"
if [ -n "${LISTENER_ARN:-}" ]; then
  for rule in $(aws elbv2 describe-rules --listener-arn "$LISTENER_ARN" --query 'Rules[?!IsDefault].RuleArn' --output text 2>/dev/null); do
    aws elbv2 delete-rule --rule-arn "$rule" >/dev/null 2>&1 && echo "  - Regla eliminada: $rule"
  done
  aws elbv2 delete-listener --listener-arn "$LISTENER_ARN" >/dev/null 2>&1 && echo "  - Listener eliminado"
fi
if [ -n "${ALB_ARN:-}" ]; then
  aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN" >/dev/null 2>&1 && echo "  - ALB eliminado"
  sleep 30
fi

# 5. Target Groups
echo "==> Eliminando Target Groups"
for tg in "$TG_FRONTEND" "$TG_VENTAS" "$TG_DESPACHO"; do
  aws elbv2 delete-target-group --target-group-arn "$tg" >/dev/null 2>&1 && echo "  - Target group eliminado: $tg"
done

# 6. SSM Parameters
echo "==> Eliminando parámetros SSM"
aws ssm delete-parameter --name "/${PROJECT}/db-username" >/dev/null 2>&1 && echo "  - db-username eliminado"
aws ssm delete-parameter --name "/${PROJECT}/db-password" >/dev/null 2>&1 && echo "  - db-password eliminado"

# 7. Security Groups
echo "==> Eliminando Security Groups"
for sg in "$SG_DB" "$SG_APP" "$SG_ALB"; do
  aws ec2 delete-security-group --group-id "$sg" >/dev/null 2>&1 && echo "  - SG $sg eliminado"
done

# 8. Subredes
echo "==> Eliminando subredes"
aws ec2 delete-subnet --subnet-id "$SUBNET_A" >/dev/null 2>&1 && echo "  - Subnet A eliminada"
aws ec2 delete-subnet --subnet-id "$SUBNET_B" >/dev/null 2>&1 && echo "  - Subnet B eliminada"

# 9. Route Table
echo "==> Eliminando tabla de rutas"
RTB_ASSOC=$(aws ec2 describe-route-tables --route-table-ids "$RTB_ID" --query 'RouteTables[0].Associations[0].RouteTableAssociationId' --output text 2>/dev/null)
if [ -n "$RTB_ASSOC" ] && [ "$RTB_ASSOC" != "None" ]; then
  aws ec2 disassociate-route-table --association-id "$RTB_ASSOC" >/dev/null 2>&1 && echo "  - Desasociación de route table realizada"
fi
aws ec2 delete-route-table --route-table-id "$RTB_ID" >/dev/null 2>&1 && echo "  - Route table eliminada"

# 10. Internet Gateway
echo "==> Eliminando Internet Gateway"
aws ec2 detach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID" >/dev/null 2>&1 && echo "  - IGW desasociado"
aws ec2 delete-internet-gateway --internet-gateway-id "$IGW_ID" >/dev/null 2>&1 && echo "  - IGW eliminado"

# 11. VPC
echo "==> Eliminando VPC"
aws ec2 delete-vpc --vpc-id "$VPC_ID" >/dev/null 2>&1 && echo "  - VPC eliminada"

# 12. (Opcional) ECR
echo "==> (Opcional) Eliminando repositorios ECR"
if [ -n "${DELETE_ECR:-}" ]; then
  REPLY=$([ "$DELETE_ECR" = "true" ] && echo "Y" || echo "N")
  echo "DELETE_ECR=${DELETE_ECR} -> respuesta automática: $REPLY"
else
  read -p "¿Eliminar también los repositorios ECR con las imágenes? (y/N) " -n 1 -r
  echo
fi
if [[ $REPLY =~ ^[Yy]$ ]]; then
  for repo in "$VENTAS_IMAGE_NAME" "$DESPACHO_IMAGE_NAME" "$FRONTEND_IMAGE_NAME"; do
    aws ecr delete-repository --repository-name "$repo" --force >/dev/null 2>&1 && echo "  - Repositorio $repo eliminado"
  done
else
  echo "  - Repositorios ECR conservados"
fi

rm -f "$SCRIPT_DIR/.state"
echo ""
echo "=========================================================="
echo "✅ Infraestructura eliminada. Revisa AWS Billing para confirmar."
echo "=========================================================="