# Tasks - 001

## Cierre de 000 y roadmap

- [x] T0a `spec/features/000-base-sdd/spec.md`: estado `Implementada`; `tasks.md`: marcar T7.
- [x] T0b `spec/roadmap.md`: hash `267de95` en la fila del healthcheck del frontend; 001 en
  `Aprobada` tras el gate de `change`, `En implementación` al empezar e `Implementada` al cerrar.

## Implementación

- [x] T1 `backend/pom.xml`: `<tomcat.version>10.1.63</tomcat.version>` en `<properties>` (10.1.58 no publicada).
- [x] T2 `.trivyignore` (raíz): `CVE-2026-47884` con justificación (fix solo en Spring 7 / Boot 4,
  fuera de alcance) y `exp:2027-03-31`.
- [x] T3 `ci.yml` job `security`: quitar `env` placeholder; Gitleaks y Trivy por `tag@sha256`;
  `setup-java` + `mvn -B dependency:go-offline`; montaje `.m2:ro` y `--offline-scan`.
- [x] T4 `docker-compose.yml`: `image: ${BACKEND_IMAGE:-parking-backend:local}` y
  `${FRONTEND_IMAGE:-parking-frontend:local}` junto a `build:`.
- [x] T4b `.claude/skills/security-scan/SKILL.md`: paso 3 con los nuevos nombres de imagen
  (`parking-backend:local`, `parking-frontend:local`).
- [x] T4c `frontend/Dockerfile`: base `nginx-unprivileged:1.31.7-alpine@sha256` y parche
  `brotli-libs>=1.2.1-r0`; versión de nginx en `CLAUDE.md` y `spec/roadmap.md`.
- [x] T5 `ci.yml` job `images`: Buildx + caché `gha`, `load: true`, labels OCI, `docker save` a
  `$RUNNER_TEMP` + `trivy image --input` (reporte + gate), tar como artifact (1 día), `.env`
  aleatorio enmascarado, `compose up --no-build --wait --wait-timeout 180`, smoke test, logs en
  fallo, `down -v` siempre; `timeout-minutes: 25`.
- [x] T6 `ci.yml` job `publish`: `needs` de 4 jobs, `if` push a main/tags `v*`, `packages: write`
  local, descarga del artifact, `docker load`, re-tag con `metadata-action` (tags `sha-`, SemVer)
  y `docker push` sin reconstruir.
- [x] T6b `ci.yml` job `security`: `timeout-minutes: 15`; digest de Trivy también en la skill `security-scan`.
- [x] T7 `.github/dependabot.yml`: 6 entradas semanales (actions, docker x2, docker-compose, maven, npm).
- [x] T8 Versionado (Conventional Commits → SemVer → tags de imagen) resumido en `spec.md`.

## Resultados esperados de escaneo

- [x] T9 Trivy fs gate: 0 CRITICAL con fix (antes de T1: 9; tras T1+T2: 0). Registrar conteo HIGH.
- [x] T10 Trivy fs negativo: sin T1 → exit 1.
- [x] T11 Gitleaks: `no leaks found` en el historial; negativo con clave falsa en repo temporal → exit 1.
- [x] T12 Trivy image backend y frontend: 0 CRITICAL con fix; listar HIGH y CRITICAL sin fix
  (paquetes Alpine) como riesgo residual.

## Validación

- [x] T13 actionlint (CA1) y comprobaciones de CA2, CA10, CA12.
- [x] T14 `validate` (`./scripts/verify.sh`, compose + smoke test con `--no-build`) y `security-scan`.
- [x] T15 Registrar como no ejecutado: ejecución en GitHub, caché `gha`, push a GHCR.

## Evidencia

| Comando | Resultado |
|---|---|
| `curl` a Maven Central `tomcat-embed-core-10.1.58.jar` | 404: versión no publicada (se usa 10.1.63) |
| `./scripts/verify.sh` | exit 0; 4 tests, 0 fallas |
| `mvn dependency:tree -Dincludes=org.apache.tomcat.embed` | core, el y websocket en 10.1.63 |
| `docker compose up -d --build --wait` + `smoke-test.sh` | 3 servicios healthy; `SMOKE TEST CORRECTO` |
| `docker compose logs backend \| grep 'Apache Tomcat'` | `Apache Tomcat/10.1.63` |
| Trivy fs gate tras T1 | 1 CRITICAL restante: `spring-webmvc` CVE-2026-47884 (se cubre en T2) |
| Trivy fs con el pom anterior (CA5) | exit 1; 9 CRITICAL de Tomcat |
| Trivy fs gate con `.trivyignore` (CA4) | exit 0; 0 CRITICAL con fix |
| Trivy fs reporte HIGH con fix (no bloquea) | `backend/pom.xml`: 20; `frontend/package-lock.json`: 18 (riesgo residual) |
| Secuencia GUIA §3 con `image:` parametrizable (T4) | 3 servicios healthy con `parking-backend:local` y `parking-frontend:local`; smoke correcto |
| `security-scan` paso 3 desde tar, sin `docker.sock` (T4b) | backend: 0 CRITICAL con fix; frontend (nginx 1.27): 3 CRITICAL con fix |
| Build frontend (T4c) + `up --wait` + smoke | 3 servicios healthy; `SMOKE TEST CORRECTO`; proceso con UID 101; `brotli-libs-1.2.1-r0`, `nginx-1.31.7-r1` |
| Trivy image frontend gate (T4c) | exit 0; 0 CRITICAL con fix (Alpine 3.24.2) |
| Trivy image frontend reporte HIGH (no bloquea) | 32 con fix en paquetes Alpine (`libxml2`, `libexpat`, `busybox`, `openssl`, `curl`, `musl`, `zlib`): riesgo residual hasta el siguiente digest |
| actionlint (CA1) | exit 0, sin salida |
| CA2: `uses:` sin SHA, `X.Y.Z`, Gitleaks/Trivy sin digest | sin coincidencias |
| Job `security` simulado en clon limpio (T3): Gitleaks | `no leaks found`, exit 0 |
| Job `security` simulado: `dependency:go-offline` + Trivy fs `--offline-scan` | reporte exit 0 (HIGH: pom 20, lock 18; misconfig Dockerfiles 0); gate exit 0 |
| Gitleaks negativo (T11): repo temporal con clave AWS falsa | `leaks found: 1`, exit 1 |
| actionlint tras el job `images` | exit 0; CA2 y CA12 sin coincidencias; `compose config` solo con `--quiet` |
| Job `images` simulado en clon limpio (T5): build `:ci`, `docker save`, gate Trivy por tar | backend exit 0, frontend exit 0 |
| `.env` efímero (`umask 077`, `openssl rand`) + `up --no-build --wait --wait-timeout 180` + smoke (CA9) | `.env` con permisos 600; 3 servicios healthy con imágenes `:ci`; `SMOKE TEST CORRECTO` |
| `docker compose config --quiet` sin `.env` (CA9) | falla: `required variable POSTGRES_PASSWORD is missing a value` |
| Trivy image riesgo residual (T12) | backend: 38 HIGH con fix; frontend: 32 HIGH con fix; 0 CRITICAL (con o sin fix) |
| actionlint tras el job `publish` | exit 0; CA2 sin coincidencias |
| CA10: `grep -c 'packages: write'` / `build-push-action` en `publish` | 1 / 0; `if` con `push` a main o tags `v`; `needs` de los 4 jobs; `flavor: latest=false` |
| Re-tag y push (T6) contra un registry local efímero en `127.0.0.1` | tags `sha-abc1234`, `1.2.3` y `1.2` publicados; ID de imagen publicada = ID escaneado |
| Versionado (T8) | definido en el punto 8 del diseño de `spec.md` |
| `check-jsonschema --builtin-schema vendor.dependabot .github/dependabot.yml` (CA11) | `ok -- validation done`; 6 entradas `package-ecosystem` |
| CA5 repetido al cierre (pom de `a40c05a~1` + `.trivyignore`) | exit 1; 9 CRITICAL en `tomcat-embed-core` |
| `validate` (T14): `verify.sh` | exit 0; 4 tests, 0 fallas; `BUILD SUCCESS` |
| `validate`: `compose config --quiet` + `up -d --build --wait` + smoke + `down` | 3 servicios healthy; `SMOKE TEST CORRECTO`; `Apache Tomcat/10.1.63` |
| `validate`: actionlint / Terraform | exit 0 / omitido (no existe `infra/`) |
| `security-scan` (T14): Gitleaks / Trivy fs / Trivy image backend y frontend | `no leaks found` (23 commits) / exit 0 / exit 0 y exit 0 |

## No ejecutado (T15)

- Ejecución del workflow en GitHub: caché `gha`, Buildx en el runner, upload/download del artifact.
- Push real a GHCR, permisos de `GITHUB_TOKEN` sobre paquetes y cálculo de tags de `metadata-action`.
- Dependabot (solo corre sobre la rama por defecto del remoto).
- Permisos del repositorio montado en el contenedor de Gitleaks dentro del runner.

## Revisión (code-reviewer)

Veredicto: aprobar con cambios, sin bloqueantes. Aplicados: Gitleaks con el repo en solo lectura,
caché Maven propia del job `security` (la de `backend` no incluye los plugins de
`dependency:go-offline`), `--pull never` en Compose, `ignore` de versiones mayores (Spring Boot,
Tomcat, Angular) en Dependabot y cifras de CA5 unificadas. No aplicados: limitar `push` a `main`
(se mantiene CI en todas las ramas; un PR desde una rama del repo ejecuta dos veces) y
`cooldown` en Dependabot.

| Comando | Resultado |
|---|---|
| actionlint + CA2 tras la revisión | exit 0; 19 `uses:` por SHA |
| `check-jsonschema` de `dependabot.yml` con `ignore` | `ok -- validation done` |
| Gitleaks con montaje `:ro` | `no leaks found`, exit 0 |
| `compose up --no-build --pull never --wait` + smoke | `SMOKE TEST CORRECTO`; con imagen inexistente falla (`No such image`) sin descargar |
