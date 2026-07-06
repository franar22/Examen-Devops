# =========================================================
# Etapa 1: Build - compila el proyecto con Maven
# =========================================================
FROM maven:3.9-eclipse-temurin-17-alpine AS build
WORKDIR /app

COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# =========================================================
# Etapa 2: Runtime - imagen minimalista solo con el JRE
# =========================================================
FROM eclipse-temurin:17-jre-alpine AS runtime

RUN addgroup -S spring && adduser -S spring -G spring
WORKDIR /app

COPY --from=build /app/target/*.jar app.jar

ENV SERVER_PORT=8081 \
    JAVA_OPTS=""

EXPOSE 8081

USER spring:spring

HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
  CMD wget -q --spider http://localhost:${SERVER_PORT}/actuator/health || exit 1

ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -Dserver.port=${SERVER_PORT} -jar app.jar"]
