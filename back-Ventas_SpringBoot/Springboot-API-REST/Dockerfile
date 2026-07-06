# =========================================================
# Etapa 1: Build - compila el proyecto con Maven
# =========================================================
FROM maven:3.9-eclipse-temurin-17-alpine AS build
WORKDIR /app

# Copiamos primero el pom.xml para aprovechar la cache de capas de Docker
COPY pom.xml .
RUN mvn -B dependency:go-offline

# Copiamos el resto del código fuente y compilamos
COPY src ./src
RUN mvn -B clean package -DskipTests

# =========================================================
# Etapa 2: Runtime - imagen minimalista solo con el JRE
# =========================================================
FROM eclipse-temurin:17-jre-alpine AS runtime

# Buenas prácticas de seguridad: usuario no-root
RUN addgroup -S spring && adduser -S spring -G spring
WORKDIR /app

# Copiamos únicamente el artefacto ya construido (multi-stage)
COPY --from=build /app/target/*.jar app.jar

# Variables de entorno por defecto (se sobrescriben en runtime)
ENV SERVER_PORT=8080 \
    JAVA_OPTS=""

EXPOSE 8080

USER spring:spring

# Healthcheck usando el endpoint de Actuator
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
  CMD wget -q --spider http://localhost:${SERVER_PORT}/actuator/health || exit 1

ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -Dserver.port=${SERVER_PORT} -jar app.jar"]
