#!/usr/bin/env bash
# =========================================================
# CONFIGURACIÓN - valores por defecto, sobreescribibles por
# variables de entorno (así este mismo archivo sirve tanto
# para correrlo en tu terminal como desde GitHub Actions,
# donde las credenciales llegan via Secrets).
# =========================================================

# --- General ---
export AWS_REGION="${AWS_REGION:-us-east-1}"
export PROJECT="${PROJECT:-proyecto-devops}"

# --- ¿Estás en AWS Academy Learner Lab? ---
# En Learner Lab NO puedes crear roles IAM nuevos (iam:CreateRole está bloqueado).
# Ya existe un rol llamado "LabRole" con permisos suficientes: úsalo.
# Si tienes una cuenta AWS normal (Educate credits sin restricciones de IAM),
# pon esto en "false" y el script creará su propio rol de ejecución.
export USE_LAB_ROLE="${USE_LAB_ROLE:-true}"
export LAB_ROLE_NAME="${LAB_ROLE_NAME:-LabRole}"

# --- Red (se crean desde cero, sin NAT Gateway para no generar costo fijo) ---
export VPC_CIDR="${VPC_CIDR:-10.20.0.0/16}"
export SUBNET_A_CIDR="${SUBNET_A_CIDR:-10.20.1.0/24}"
export SUBNET_B_CIDR="${SUBNET_B_CIDR:-10.20.2.0/24}"

# --- Base de datos ---
# La misma contraseña se usa para root, app_user y los backends.
# Si la cambias, actualiza también el archivo .env local.
export DB_NAME_VENTAS="${DB_NAME_VENTAS:-ventas_db}"
export DB_NAME_DESPACHOS="${DB_NAME_DESPACHOS:-despachos_db}"
export DB_USERNAME="${DB_USERNAME:-app_user}"
export DB_PASSWORD="${DB_PASSWORD:-dbpassword22}"

# Variables específicas para MySQL (se usan en start.sh)
export MYSQL_USER="${MYSQL_USER:-$DB_USERNAME}"
export MYSQL_PASSWORD="${MYSQL_PASSWORD:-$DB_PASSWORD}"

# --- Imágenes ---
# Se construyen y publican en Amazon ECR (capa gratuita: 500MB-1GB/mes).
export VENTAS_IMAGE_NAME="${VENTAS_IMAGE_NAME:-ventas-backend}"
export DESPACHO_IMAGE_NAME="${DESPACHO_IMAGE_NAME:-despacho-backend}"
export FRONTEND_IMAGE_NAME="${FRONTEND_IMAGE_NAME:-frontend}"

# --- Tamaño de tareas Fargate (los más pequeños posibles = más barato) ---
export TASK_CPU="${TASK_CPU:-256}"     # 0.25 vCPU
export TASK_MEM="${TASK_MEM:-512}"     # 512 MB
export MYSQL_TASK_CPU="${MYSQL_TASK_CPU:-512}"
export MYSQL_TASK_MEM="${MYSQL_TASK_MEM:-1024}"

# --- Rutas del proyecto (relativas a la raíz del repo clonado) ---
export VENTAS_DIR="${VENTAS_DIR:-back-Ventas_SpringBoot/Springboot-API-REST}"
export DESPACHO_DIR="${DESPACHO_DIR:-back-Despachos_SpringBoot/Springboot-API-REST-DESPACHO}"
export FRONTEND_DIR="${FRONTEND_DIR:-front_despacho}"