# =========================================================
# Etapa 1: Build - compila la SPA con Vite
# =========================================================
FROM node:20-alpine AS build
WORKDIR /app

# Variables de entorno inyectadas en build-time (Vite las embebe en el bundle)
ARG VITE_API_VENTAS_URL=http://localhost:8080
ARG VITE_API_DESPACHO_URL=http://localhost:8081
ENV VITE_API_VENTAS_URL=$VITE_API_VENTAS_URL \
    VITE_API_DESPACHO_URL=$VITE_API_DESPACHO_URL

# Aprovechamos la cache de capas: instalamos dependencias antes de copiar el código
COPY package.json package-lock.json ./
RUN npm ci

COPY . .
RUN npm run build

# =========================================================
# Etapa 2: Runtime - imagen minimalista con Nginx sirviendo estáticos
# =========================================================
FROM nginx:1.27-alpine AS runtime

# Configuración propia de Nginx (SPA routing + proxy opcional)
COPY nginx.conf /etc/nginx/conf.d/default.conf

# Copiamos solo el resultado de la compilación (multi-stage)
COPY --from=build /app/dist /usr/share/nginx/html

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD wget -q --spider http://localhost:80/ || exit 1

CMD ["nginx", "-g", "daemon off;"]
