#!/usr/bin/env bash
# =========================================================
# start.sh - Levanta TODA la infraestructura en AWS
# =========================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-config.sh"

# ===== Limpiar .state anterior y empezar de cero =====
rm -f "$SCRIPT_DIR/.state"

# ===== NUEVO: timestamps para nombres únicos =====
FULL_TIMESTAMP=$(date +%s)
TIMESTAMP_6=${FULL_TIMESTAMP: -6}
TIMESTAMP_4=${FULL_TIMESTAMP: -4}

ALB_NAME="${PROJECT}-alb-${TIMESTAMP_6}"
NLB_NAME="${PROJECT}-nlb-${TIMESTAMP_6}"

TG_FRONTEND_NAME="${PROJECT}-tg-frontend${TIMESTAMP_4}"
TG_VENTAS_NAME="${PROJECT}-tg-ventas${TIMESTAMP_4}"
TG_DESPACHO_NAME="${PROJECT}-tg-despacho${TIMESTAMP_4}"
TG_MYSQL_NAME="${PROJECT}-tg-mysql${TIMESTAMP_4}"

echo "==> Nombres únicos: ALB=$ALB_NAME, NLB=$NLB_NAME, TGs con sufijo $TIMESTAMP_4"

# ===== Limpiar target groups antiguos (por si quedaron huérfanos) =====
echo "==> Limpiando target groups antiguos con prefijo ${PROJECT}-tg-"
for tg_arn in $(aws elbv2 describe-target-groups --query "TargetGroups[?starts_with(TargetGroupName, '${PROJECT}-tg-')].TargetGroupArn" --output text 2>/dev/null); do
  echo "   Eliminando target group antiguo: $tg_arn"
  aws elbv2 delete-target-group --target-group-arn "$tg_arn" 2>/dev/null || true
done

echo "==> Cuenta AWS y región"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
echo "Account: $ACCOUNT_ID | Región: $AWS_REGION"

# ---------------------------------------------------------
# 1) ROL DE EJECUCIÓN ECS
# ---------------------------------------------------------
if [ "$USE_LAB_ROLE" = "true" ]; then
  EXEC_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${LAB_ROLE_NAME}"
  TASK_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${LAB_ROLE_NAME}"
  echo "==> Usando LabRole existente: $EXEC_ROLE_ARN"
else
  echo "==> Creando rol ecsTaskExecutionRole"
  cat > /tmp/trust-policy.json <<'EOF'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {"Service": "ecs-tasks.amazonaws.com"},
    "Action": "sts:AssumeRole"
  }]
}
EOF
  aws iam create-role --role-name ecsTaskExecutionRole \
    --assume-role-policy-document file:///tmp/trust-policy.json 2>/dev/null || true
  aws iam attach-role-policy --role-name ecsTaskExecutionRole \
    --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy 2>/dev/null || true
  aws iam attach-role-policy --role-name ecsTaskExecutionRole \
    --policy-arn arn:aws:iam::aws:policy/AmazonSSMReadOnlyAccess 2>/dev/null || true
  EXEC_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/ecsTaskExecutionRole"
  TASK_ROLE_ARN="$EXEC_ROLE_ARN"
  sleep 10
fi

# ---------------------------------------------------------
# 2) ECR
# ---------------------------------------------------------
echo "==> Creando repositorios ECR"
ECR_URI="${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
for repo in "$VENTAS_IMAGE_NAME" "$DESPACHO_IMAGE_NAME" "$FRONTEND_IMAGE_NAME"; do
  aws ecr describe-repositories --repository-names "$repo" --region "$AWS_REGION" >/dev/null 2>&1 \
    || aws ecr create-repository --repository-name "$repo" --region "$AWS_REGION" >/dev/null
done

echo "==> Login en ECR"
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$ECR_URI"

echo "==> Build & push de imágenes"
docker build -t "$ECR_URI/$VENTAS_IMAGE_NAME:latest" "$VENTAS_DIR"
docker push "$ECR_URI/$VENTAS_IMAGE_NAME:latest"

docker build -t "$ECR_URI/$DESPACHO_IMAGE_NAME:latest" "$DESPACHO_DIR"
docker push "$ECR_URI/$DESPACHO_IMAGE_NAME:latest"

docker build -t "$ECR_URI/$FRONTEND_IMAGE_NAME:latest" \
  --build-arg VITE_API_VENTAS_URL="" \
  --build-arg VITE_API_DESPACHO_URL="" \
  "$FRONTEND_DIR"
docker push "$ECR_URI/$FRONTEND_IMAGE_NAME:latest"

# ---------------------------------------------------------
# 3) RED
# ---------------------------------------------------------
echo "==> Creando VPC"
VPC_ID=$(aws ec2 create-vpc --cidr-block "$VPC_CIDR" \
  --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=${PROJECT}-vpc}]" \
  --query 'Vpc.VpcId' --output text)
echo "VPC_ID=$VPC_ID" >> "$SCRIPT_DIR/.state"
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-hostnames "{\"Value\":true}"

AZ_A=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)
AZ_B=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[1].ZoneName' --output text)

SUBNET_A=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block "$SUBNET_A_CIDR" \
  --availability-zone "$AZ_A" \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT}-subnet-a}]" \
  --query 'Subnet.SubnetId' --output text)
echo "SUBNET_A=$SUBNET_A" >> "$SCRIPT_DIR/.state"

SUBNET_B=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block "$SUBNET_B_CIDR" \
  --availability-zone "$AZ_B" \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT}-subnet-b}]" \
  --query 'Subnet.SubnetId' --output text)
echo "SUBNET_B=$SUBNET_B" >> "$SCRIPT_DIR/.state"

aws ec2 modify-subnet-attribute --subnet-id "$SUBNET_A" --map-public-ip-on-launch
aws ec2 modify-subnet-attribute --subnet-id "$SUBNET_B" --map-public-ip-on-launch

IGW_ID=$(aws ec2 create-internet-gateway \
  --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=${PROJECT}-igw}]" \
  --query 'InternetGateway.InternetGatewayId' --output text)
echo "IGW_ID=$IGW_ID" >> "$SCRIPT_DIR/.state"
aws ec2 attach-internet-gateway --vpc-id "$VPC_ID" --internet-gateway-id "$IGW_ID"

RTB_ID=$(aws ec2 create-route-table --vpc-id "$VPC_ID" \
  --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=${PROJECT}-rtb}]" \
  --query 'RouteTable.RouteTableId' --output text)
echo "RTB_ID=$RTB_ID" >> "$SCRIPT_DIR/.state"
aws ec2 create-route --route-table-id "$RTB_ID" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID" >/dev/null
aws ec2 associate-route-table --route-table-id "$RTB_ID" --subnet-id "$SUBNET_A" >/dev/null
aws ec2 associate-route-table --route-table-id "$RTB_ID" --subnet-id "$SUBNET_B" >/dev/null

# ---------------------------------------------------------
# 4) SECURITY GROUPS
# ---------------------------------------------------------
echo "==> Creando Security Groups"
SG_ALB=$(aws ec2 create-security-group --group-name "${PROJECT}-sg-alb" \
  --description "ALB - trafico publico HTTP" --vpc-id "$VPC_ID" --query 'GroupId' --output text)
echo "SG_ALB=$SG_ALB" >> "$SCRIPT_DIR/.state"
aws ec2 authorize-security-group-ingress --group-id "$SG_ALB" --protocol tcp --port 80 --cidr 0.0.0.0/0 >/dev/null

SG_APP=$(aws ec2 create-security-group --group-name "${PROJECT}-sg-app" \
  --description "Frontend y backends - solo desde el ALB" --vpc-id "$VPC_ID" --query 'GroupId' --output text)
echo "SG_APP=$SG_APP" >> "$SCRIPT_DIR/.state"
aws ec2 authorize-security-group-ingress --group-id "$SG_APP" --protocol tcp --port 80 --source-group "$SG_ALB" >/dev/null
aws ec2 authorize-security-group-ingress --group-id "$SG_APP" --protocol tcp --port 8080 --source-group "$SG_ALB" >/dev/null
aws ec2 authorize-security-group-ingress --group-id "$SG_APP" --protocol tcp --port 8081 --source-group "$SG_ALB" >/dev/null

SG_DB=$(aws ec2 create-security-group --group-name "${PROJECT}-sg-db" \
  --description "MySQL - solo desde app" --vpc-id "$VPC_ID" --query 'GroupId' --output text)
echo "SG_DB=$SG_DB" >> "$SCRIPT_DIR/.state"
aws ec2 authorize-security-group-ingress --group-id "$SG_DB" --protocol tcp --port 3306 --source-group "$SG_APP" >/dev/null

# ---------------------------------------------------------
# 5) SSM PARAMETERS
# ---------------------------------------------------------
echo "==> Guardando credenciales en SSM Parameter Store"
aws ssm put-parameter --name "/${PROJECT}/db-username" --type String --value "$DB_USERNAME" --overwrite >/dev/null
aws ssm put-parameter --name "/${PROJECT}/db-password" --type SecureString --value "$DB_PASSWORD" --overwrite >/dev/null

# ---------------------------------------------------------
# 6) ECS CLUSTER
# ---------------------------------------------------------
echo "==> Creando clúster ECS"
aws ecs create-cluster --cluster-name "${PROJECT}-cluster" >/dev/null

# ---------------------------------------------------------
# 7) ALB + Target Groups + Listener
# ---------------------------------------------------------
echo "==> Creando ALB (nombre único: $ALB_NAME)"
ALB_ARN=$(aws elbv2 create-load-balancer --name "$ALB_NAME" \
  --subnets "$SUBNET_A" "$SUBNET_B" --security-groups "$SG_ALB" --scheme internet-facing \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)
echo "ALB_ARN=$ALB_ARN" >> "$SCRIPT_DIR/.state"
ALB_DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns "$ALB_ARN" \
  --query 'LoadBalancers[0].DNSName' --output text)

echo "==> Creando Target Groups (nombres únicos)"
TG_FRONTEND=$(aws elbv2 create-target-group --name "$TG_FRONTEND_NAME" \
  --protocol HTTP --port 80 --vpc-id "$VPC_ID" --target-type ip \
  --health-check-path /healthz --query 'TargetGroups[0].TargetGroupArn' --output text)
echo "TG_FRONTEND=$TG_FRONTEND" >> "$SCRIPT_DIR/.state"

TG_VENTAS=$(aws elbv2 create-target-group --name "$TG_VENTAS_NAME" \
  --protocol HTTP --port 8080 --vpc-id "$VPC_ID" --target-type ip \
  --health-check-path /actuator/health --query 'TargetGroups[0].TargetGroupArn' --output text)
echo "TG_VENTAS=$TG_VENTAS" >> "$SCRIPT_DIR/.state"

TG_DESPACHO=$(aws elbv2 create-target-group --name "$TG_DESPACHO_NAME" \
  --protocol HTTP --port 8081 --vpc-id "$VPC_ID" --target-type ip \
  --health-check-path /actuator/health --query 'TargetGroups[0].TargetGroupArn' --output text)
echo "TG_DESPACHO=$TG_DESPACHO" >> "$SCRIPT_DIR/.state"

LISTENER_ARN=$(aws elbv2 create-listener --load-balancer-arn "$ALB_ARN" \
  --protocol HTTP --port 80 \
  --default-actions Type=forward,TargetGroupArn="$TG_FRONTEND" \
  --query 'Listeners[0].ListenerArn' --output text)
echo "LISTENER_ARN=$LISTENER_ARN" >> "$SCRIPT_DIR/.state"

aws elbv2 create-rule --listener-arn "$LISTENER_ARN" --priority 10 \
  --conditions Field=path-pattern,Values='/api/v1/ventas*' \
  --actions Type=forward,TargetGroupArn="$TG_VENTAS" >/dev/null
aws elbv2 create-rule --listener-arn "$LISTENER_ARN" --priority 20 \
  --conditions Field=path-pattern,Values='/api/v1/despachos*' \
  --actions Type=forward,TargetGroupArn="$TG_DESPACHO" >/dev/null

# ---------------------------------------------------------
# 7bis) NLB interno para mysql-db
# ---------------------------------------------------------
echo "==> Creando NLB interno para mysql-db (nombre único: $NLB_NAME)"
NLB_MYSQL_ARN=$(aws elbv2 create-load-balancer --name "$NLB_NAME" \
  --type network --scheme internal \
  --subnets "$SUBNET_A" "$SUBNET_B" \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)
echo "NLB_MYSQL_ARN=$NLB_MYSQL_ARN" >> "$SCRIPT_DIR/.state"
NLB_MYSQL_DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns "$NLB_MYSQL_ARN" \
  --query 'LoadBalancers[0].DNSName' --output text)

TG_MYSQL=$(aws elbv2 create-target-group --name "$TG_MYSQL_NAME" \
  --protocol TCP --port 3306 --vpc-id "$VPC_ID" --target-type ip \
  --query 'TargetGroups[0].TargetGroupArn' --output text)
echo "TG_MYSQL=$TG_MYSQL" >> "$SCRIPT_DIR/.state"

aws elbv2 create-listener --load-balancer-arn "$NLB_MYSQL_ARN" \
  --protocol TCP --port 3306 \
  --default-actions Type=forward,TargetGroupArn="$TG_MYSQL" >/dev/null

aws ec2 authorize-security-group-ingress --group-id "$SG_DB" --protocol tcp --port 3306 --cidr "$VPC_CIDR" >/dev/null

echo "    NLB mysql-db DNS: $NLB_MYSQL_DNS"
echo "    (el NLB tarda un par de minutos en quedar 'active', por eso el sleep de más abajo)"
sleep 60

# ---------------------------------------------------------
# 8) TASK DEFINITIONS + SERVICIOS
# ---------------------------------------------------------
echo "==> Registrando task definitions"

register_task () {
  local family=$1 image=$2 port=$3 extra_env=$4 extra_secrets=$5 cpu=$6 mem=$7
  cat > /tmp/${family}.json <<EOF
{
  "family": "${family}",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "${cpu}",
  "memory": "${mem}",
  "executionRoleArn": "${EXEC_ROLE_ARN}",
  "taskRoleArn": "${TASK_ROLE_ARN}",
  "containerDefinitions": [{
    "name": "${family}",
    "image": "${image}",
    "portMappings": [{"containerPort": ${port}, "protocol": "tcp"}],
    "essential": true,
    "environment": ${extra_env},
    "secrets": ${extra_secrets},
    "logConfiguration": {
      "logDriver": "awslogs",
      "options": {
        "awslogs-group": "/ecs/${family}",
        "awslogs-region": "${AWS_REGION}",
        "awslogs-stream-prefix": "${family}",
        "awslogs-create-group": "true"
      }
    }
  }]
}
EOF
  aws ecs register-task-definition --cli-input-json file:///tmp/${family}.json >/dev/null
}

DB_SECRETS='[{"name":"DB_USERNAME","valueFrom":"arn:aws:ssm:'"$AWS_REGION"':'"$ACCOUNT_ID"':parameter/'"$PROJECT"'/db-username"},{"name":"DB_PASSWORD","valueFrom":"arn:aws:ssm:'"$AWS_REGION"':'"$ACCOUNT_ID"':parameter/'"$PROJECT"'/db-password"}]'

# -------- MODIFICACIÓN CLAVE: agregar MYSQL_USER y MYSQL_PASSWORD --------
register_task "mysql-db" "mysql:8.0" 3306 \
  '[{"name":"MYSQL_DATABASE","value":"'"$DB_NAME_VENTAS"'"},{"name":"MYSQL_ROOT_PASSWORD","value":"'"$DB_PASSWORD"'"},{"name":"MYSQL_USER","value":"'"$DB_USERNAME"'"},{"name":"MYSQL_PASSWORD","value":"'"$DB_PASSWORD"'"}]' \
  "$DB_SECRETS" "$MYSQL_TASK_CPU" "$MYSQL_TASK_MEM"
# ------------------------------------------------------------------------

register_task "$VENTAS_IMAGE_NAME" "$ECR_URI/$VENTAS_IMAGE_NAME:latest" 8080 \
  '[{"name":"DB_ENDPOINT","value":"'"$NLB_MYSQL_DNS"'"},{"name":"DB_PORT","value":"3306"},{"name":"DB_NAME","value":"'"$DB_NAME_VENTAS"'"},{"name":"SERVER_PORT","value":"8080"}]' \
  "$DB_SECRETS" "$TASK_CPU" "$TASK_MEM"

register_task "$DESPACHO_IMAGE_NAME" "$ECR_URI/$DESPACHO_IMAGE_NAME:latest" 8081 \
  '[{"name":"DB_ENDPOINT","value":"'"$NLB_MYSQL_DNS"'"},{"name":"DB_PORT","value":"3306"},{"name":"DB_NAME","value":"'"$DB_NAME_DESPACHOS"'"},{"name":"SERVER_PORT","value":"8081"}]' \
  "$DB_SECRETS" "$TASK_CPU" "$TASK_MEM"

register_task "$FRONTEND_IMAGE_NAME" "$ECR_URI/$FRONTEND_IMAGE_NAME:latest" 80 '[]' '[]' "$TASK_CPU" "$TASK_MEM"

echo "==> Creando servicios ECS"
aws ecs create-service --cluster "${PROJECT}-cluster" --service-name mysql-db-service \
  --task-definition mysql-db --desired-count 1 --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_A],securityGroups=[$SG_DB],assignPublicIp=ENABLED}" \
  --load-balancers "targetGroupArn=${TG_MYSQL},containerName=mysql-db,containerPort=3306" >/dev/null

echo "==> Esperando que MySQL este 'running' antes de levantar los backends..."
sleep 45

aws ecs create-service --cluster "${PROJECT}-cluster" --service-name ventas-backend-service \
  --task-definition "$VENTAS_IMAGE_NAME" --desired-count 1 --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_A,$SUBNET_B],securityGroups=[$SG_APP],assignPublicIp=ENABLED}" \
  --load-balancers "targetGroupArn=${TG_VENTAS},containerName=${VENTAS_IMAGE_NAME},containerPort=8080" >/dev/null

aws ecs create-service --cluster "${PROJECT}-cluster" --service-name despacho-backend-service \
  --task-definition "$DESPACHO_IMAGE_NAME" --desired-count 1 --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_A,$SUBNET_B],securityGroups=[$SG_APP],assignPublicIp=ENABLED}" \
  --load-balancers "targetGroupArn=${TG_DESPACHO},containerName=${DESPACHO_IMAGE_NAME},containerPort=8081" >/dev/null

aws ecs create-service --cluster "${PROJECT}-cluster" --service-name frontend-service \
  --task-definition "$FRONTEND_IMAGE_NAME" --desired-count 1 --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_A,$SUBNET_B],securityGroups=[$SG_APP],assignPublicIp=ENABLED}" \
  --load-balancers "targetGroupArn=${TG_FRONTEND},containerName=${FRONTEND_IMAGE_NAME},containerPort=80" >/dev/null

echo ""
echo "=========================================================="
echo " Esperando que los servicios se estabilicen (2-4 minutos)..."
aws ecs wait services-stable --cluster "${PROJECT}-cluster" \
  --services ventas-backend-service despacho-backend-service frontend-service
echo "=========================================================="
echo " LISTO. URL pública de la aplicación:"
echo " http://${ALB_DNS}"
echo ""
echo " API Ventas:    http://${ALB_DNS}/api/v1/ventas"
echo " API Despachos: http://${ALB_DNS}/api/v1/despachos"
echo "=========================================================="