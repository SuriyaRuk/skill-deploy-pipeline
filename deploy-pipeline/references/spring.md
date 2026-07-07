# Spring Boot specifics

## Detect before generating

- Build tool: `pom.xml` → Maven (`mvn -B package`), `build.gradle(.kts)` → Gradle (`./gradlew build`). Use the wrapper if present.
- Java version: `<java.version>` / `<maven.compiler.release>` in pom, `java.toolchain` in Gradle → choose matching `eclipse-temurin` images. Don't guess a newer version than the project declares.
- Jar name: prefer copying `target/*.jar` / `build/libs/*.jar` with a glob and `-DskipTests` in the image build (tests already ran in the test stage).

## Per-environment config (`application-<env>.yml|properties`)

The interview establishes which environments exist. For each one, check the file exists:

- **Missing** → ask the user which existing file to copy as the base (`application.yml`? `application-dev.yml`?), create `application-<env>.yml` from it, then list exactly what to change: DB URL/credentials, external service URLs, `server.port`. Push the user toward env-var placeholders (`${DB_URL}`) instead of hardcoded values — then `.env` on the VM is the single place secrets live.
- Activate with `SPRING_PROFILES_ACTIVE=<env>` in compose/`.env` or the systemd unit — not baked into the image. One image, any environment.

## Health check

Use `/actuator/health` if `spring-boot-starter-actuator` is a dependency. If not, offer to add it (one dependency, expose only `health`):
```yaml
management.endpoints.web.exposure.include: health
```
If the user declines, fall back to `curl -f http://localhost:{{PORT}}/` or a known public endpoint for the deploy health check.

## Database

- External DB → connection values in `.env`, referenced from `application-<env>.yml` as `${...}` placeholders.
- New DB in compose → see `deploy-docker.md`; JDBC URL uses the compose service name (`jdbc:postgresql://db:5432/...`).
- Migration: if Flyway/Liquibase is in the dependencies it runs at startup — deploy health check must allow time for it (longer retry window on first deploy).

## Non-docker (SSH method)

systemd unit from `assets/spring.service.template`: `ExecStart=/usr/bin/java -jar {{DEPLOY_PATH}}/current/app.jar`, `EnvironmentFile={{DEPLOY_PATH}}/shared/.env`, `Restart=on-failure`. Requires a JRE on the VM matching the project's Java version (add to `setup-vm.sh` if bootstrap chosen).
