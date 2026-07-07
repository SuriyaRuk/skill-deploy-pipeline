# syntax=docker/dockerfile:1
#
# Multi-stage build for orderapi (Spring Boot / Java 17 / Maven)
# Self-contained: only requires the repo source + this Dockerfile, no
# pre-built jar needed. Unit tests are run separately in CI (test stage),
# so they are skipped here to keep the image build fast.

# ---------- Stage 1: build the jar ----------
FROM maven:3.9.9-eclipse-temurin-17 AS build
WORKDIR /build

# Cache dependencies separately from source for faster rebuilds
COPY pom.xml .
RUN mvn -B -q dependency:go-offline

COPY src ./src
RUN mvn -B -q clean package -DskipTests

# ---------- Stage 2: runtime image ----------
FROM eclipse-temurin:17-jre-jammy AS runtime
WORKDIR /app

# Run as a non-root user
RUN groupadd --system app && useradd --system --gid app --no-create-home appuser

COPY --from=build /build/target/*.jar /app/app.jar
RUN chown appuser:app /app/app.jar

USER appuser

ENV SPRING_PROFILES_ACTIVE=prod \
    JAVA_OPTS=""

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=45s --retries=3 \
  CMD bash -c 'exec 3<>/dev/tcp/127.0.0.1/8080 && exec 3<&-' || exit 1

ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -jar /app/app.jar"]
