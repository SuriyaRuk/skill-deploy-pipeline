# syntax=docker/dockerfile:1
#
# Runtime-only image. The jar is built by the GitLab CI "build" stage
# (mvn package) BEFORE this image is built, so we don't need Maven/JDK-full
# inside the Dockerfile itself - just a slim JRE to run the artifact.
#
# Assumptions:
#   - Java 17, Spring Boot + Maven project, app name "api"
#   - `mvn package` produces exactly one runnable jar under target/*.jar
#   - Spring Boot Actuator is available on /actuator/health (used for
#     container HEALTHCHECK and the CI deploy script's health check).
#     If actuator is not on the classpath yet, add
#     spring-boot-starter-actuator to pom.xml, or adjust HEALTHCHECK below.

FROM eclipse-temurin:17-jre-jammy

# Run as non-root
RUN groupadd -r spring && useradd -r -g spring -d /app -s /usr/sbin/nologin spring

WORKDIR /app

COPY target/*.jar app.jar

RUN chown -R spring:spring /app
USER spring

ENV JAVA_OPTS="" \
    SERVER_PORT=8080

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=45s --retries=3 \
  CMD wget -qO- "http://127.0.0.1:${SERVER_PORT}/actuator/health" 2>/dev/null | grep -q '"status":"UP"' || exit 1

ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
