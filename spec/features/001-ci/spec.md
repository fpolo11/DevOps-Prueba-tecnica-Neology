# 001 - Integración continua y estrategia de publicación

- **Estado:** Implementada
- **Requisito:** PRUEBA_TECNICA.md § 2 Integración y entrega continua (20 pts); GUIA_EVALUACION.md § 4 Pipeline

## Contexto y problema

Al iniciar la spec, `.github/workflows/ci.yml` (sin commit) compilaba y probaba backend y
frontend, pero el job `security` usaba imágenes placeholder (`vX.Y.Z`) que sobrescribían
`env.TRIVY_IMAGE`, Trivy fs recibía 429 de Maven Central, no se construían ni escaneaban imágenes y
no había smoke test ni publicación con gate. Trivy 0.77.0 local: 9 CRITICAL con fix en
`backend/pom.xml` (8 en `tomcat-embed-core` 10.1.31, incluida CVE-2025-24813; 1 en `spring-webmvc`
6.1.14, CVE-2026-47884, fix solo en 7.0.9). Al cierre, con una base de vulnerabilidades más
reciente, el mismo pom da 9 CRITICAL en `tomcat-embed-core` además de la de `spring-webmvc` (CA5).

## Objetivo

Pipeline que valide código, dependencias, secretos e imágenes, y publique imágenes identificables
por commit y versión solo si todo lo anterior pasa.

## Alcance

- Incluye: `ci.yml` (jobs `backend`, `frontend`, `security`, `images`, `publish`),
  `frontend/.nvmrc`, `<tomcat.version>` en `backend/pom.xml`, `.trivyignore`,
  `.github/dependabot.yml`, `image:` parametrizable en `docker-compose.yml`, versionado.
- No incluye: CD/despliegue a AWS (spec 006), cambios de nginx (spec 003), firma/SBOM de imágenes,
  Spring Boot 4, alinear `<version>` del pom con los tags git.

## Diseño

1. **Dependencias:** `<tomcat.version>10.1.63</tomcat.version>` (10.1.58 no se publicó en Maven Central; última de 10.1.x; propiedad del parent, sin salto
   mayor). CVE-2026-47884 en `.trivyignore` (raíz) con justificación y `exp:2027-03-31`.
   Base del frontend: `nginx-unprivileged:1.31.7-alpine` (1.27 sin soporte y con 3 CRITICAL de
   Alpine 3.21; 1.30 stable con 5) y parche acotado `brotli-libs>=1.2.1-r0` (CVE-2026-111497)
   hasta que la imagen base lo incluya. Sin `apk upgrade` completo.
2. **Gate:** `--severity CRITICAL --ignore-unfixed --exit-code 1`; reporte HIGH,CRITICAL con
   `--exit-code 0` aparte. Mismo gate en fs e imágenes.
3. **Herramientas por imagen oficial** (sin actions de terceros), fijadas `tag@sha256`:
   `zricethezav/gitleaks:v8.30.1` (`git --redact`, `fetch-depth: 0`) y `aquasec/trivy:0.77.0`.
   Se elimina el `env` placeholder del job `security`.
4. **Trivy sin 429:** en `security`, `setup-java` con `cache: maven` + `mvn -B dependency:go-offline`
   en `backend`; Trivy monta `$HOME/.m2:/root/.m2:ro` y usa `--offline-scan`. En todos los
   escaneos se pasa `--ignorefile /repo/.trivyignore` (el directorio de trabajo del contenedor no es `/repo`).
5. **Job `images`** (`needs: [backend, frontend]`, `timeout-minutes: 25`): `docker/setup-buildx-action` +
   `docker/build-push-action` con `cache-from/to: type=gha,scope=<servicio>`, `load: true`, tags
   `parking-backend:ci` / `parking-frontend:ci` y labels OCI de `docker/metadata-action`
   (`source`, `revision`, `version`, `created`). `docker save` a tar en `$RUNNER_TEMP` y
   `trivy image --input` (sin montar el socket) con `--offline-scan`. Los tar se suben como
   artifact (`retention-days: 1`) para publicarlos sin reconstruir. Compose reutiliza las imágenes: los servicios
   declaran `image: ${BACKEND_IMAGE:-parking-backend:local}` y `${FRONTEND_IMAGE:-parking-frontend:local}`
   junto a `build:`; en CI se exportan las variables `:ci` y se ejecuta
   `docker compose up -d --no-build --wait --wait-timeout 180`. El `.env` se genera con
   `umask 077` y `openssl rand -hex 24`, enmascarado con `::add-mask::` antes de cualquier uso y
   escrito con `printf` (nunca se imprime; `compose config` solo con `--quiet`), luego `scripts/smoke-test.sh`, `docker compose logs` si
   falla y `docker compose down -v` con `if: always()` (solo en CI: el runner es efímero; en local
   sigue prohibido `-v`). `--wait` valida el frontend vía su healthcheck.
6. **Job `publish` (build once, promote):** `if: github.event_name == 'push' && (github.ref ==
   'refs/heads/main' || startsWith(github.ref, 'refs/tags/v'))` (un `workflow_dispatch` no publica);
   `needs: [backend, frontend, security, images]`; `permissions: contents: read, packages: write`
   solo aquí (workflow: `contents: read`). Descarga los tar del job `images`, `docker load`, re-tag
   con los tags de `docker/metadata-action` (`sha-<7>` siempre; `{{version}}` y
   `{{major}}.{{minor}}` en tags git; nombre en minúsculas) y `docker push`. Se publica
   exactamente la imagen escaneada y probada. Login con `docker/login-action` y `GITHUB_TOKEN`.
7. **Dependabot** semanal: `github-actions` (`/`), `docker` (`/backend`, `/frontend`),
   `docker-compose` (`/`, imagen de PostgreSQL), `maven` (`/backend`), `npm` (`/frontend`).
   Las imágenes de Gitleaks y Trivy usadas con `docker run` no las cubre Dependabot: revisión manual.
8. **Versionado:** Conventional Commits → SemVer (`fix` = patch, `feat` = minor, `!`/`BREAKING
   CHANGE` = major) → tag anotado `vX.Y.Z` → imágenes `X.Y.Z`, `X.Y` y `sha-<commit>`. Sin
   `latest` (mutable). Detalle extenso en spec 006.
9. **Validación local:** sin push; actionlint + `validate` + `security-scan`. Ejecución en GitHub: no ejecutada.

Descartado: `aquasecurity/trivy-action` y `gitleaks-action` (terceros, licencia/actualizaciones);
`docker compose up --build` en CI (doble build y sin caché `gha`); reconstruir en `publish`
(el digest publicado podría no ser el escaneado). Timeout de `security`: 15 min.

## Criterios de aceptación

- [x] CA1: workflow válido — `docker run --rm -v "$PWD:/repo:Z" -w /repo rhysd/actionlint:latest -color` → sin salida, exit 0.
- [x] CA2: actions por SHA e imágenes por digest — `grep -nE 'uses: [^@]+@[0-9a-f]{40} # v' .github/workflows/ci.yml` cubre todos los `uses:`; `grep -n 'X.Y.Z' .github/workflows/ci.yml` → vacío; `grep -nE '(gitleaks|trivy):[^@"]+$' .github/workflows/ci.yml` → vacío.
- [x] CA3: backend compila y prueba — `./scripts/verify.sh` → exit 0; `grep -n 'tomcat.version' backend/pom.xml` → `10.1.63`; `mvn -B -f backend/pom.xml dependency:tree -Dincludes=org.apache.tomcat.embed` → solo 10.1.63; log del backend en Compose → `Apache Tomcat/10.1.63`.
- [x] CA4: gate fs en verde — paso 2 de la skill `security-scan` (Trivy 0.77.0, `--offline-scan`, `--ignorefile /repo/.trivyignore`, `--skip-dirs` de `node_modules` y `target`, `~/.m2` montado `ro,z`) → exit 0.
- [x] CA5: gate negativo — mismo comando sobre una copia temporal con el pom anterior (`git show HEAD~1:backend/pom.xml` o `git stash` antes del commit) → exit 1 (9 CRITICAL de Tomcat).
- [x] CA6: excepción trazable — `cat .trivyignore` → `CVE-2026-47884` con justificación y `exp:2027-03-31`.
- [x] CA7: sin secretos — `docker run --rm -v "$PWD:/repo:Z" zricethezav/gitleaks:v8.30.1 git --redact -v /repo` → `no leaks found`; negativo en repo temporal con una clave falsa → exit 1.
- [x] CA8: imágenes sin CRITICAL con fix — `trivy image --input <tar> --severity CRITICAL --ignore-unfixed --exit-code 1` para backend y frontend → exit 0.
- [x] CA9: Compose sin reconstruir — con `BACKEND_IMAGE`/`FRONTEND_IMAGE` exportadas, `docker compose up -d --no-build --wait && ./scripts/smoke-test.sh` → `SMOKE TEST CORRECTO`; `docker compose config` sin `.env` sigue fallando por `POSTGRES_PASSWORD`.
- [x] CA10: publicación con gate — el job `publish` tiene `needs` de los 4 jobs, `if` con `github.event_name == 'push'` y main/tags, no contiene `build-push-action` (publica el tar escaneado) y `grep -c 'packages: write' .github/workflows/ci.yml` → 1.
- [x] CA11: Dependabot válido — `pipx run check-jsonschema --builtin-schema vendor.dependabot .github/dependabot.yml` → `ok`, 6 entradas.
- [x] CA12: no se imprimen secretos — `grep -nE 'echo .*PASSWORD|cat .env' .github/workflows/ci.yml` → vacío; `grep -n 'compose config' .github/workflows/ci.yml` → solo con `--quiet`.

## Riesgos

- CVE-2026-47884 aceptada: riesgo residual hasta Spring Boot 4; mitigación: `exp:` fuerza revisión.
- Override de Tomcat fuera del BOM de Boot 3.3.5: posible incompatibilidad; mitigación: CA3 + CA9.
- Workflow nunca ejecutado en GitHub (caché `gha`, artifact, GHCR, permisos de `GITHUB_TOKEN`,
  Dependabot): validado solo en local; riesgo residual declarado.
- HIGH con fix no bloquean (backend 38 y frontend 32 en imágenes; pom 20 y lock 18 en fs):
  se reducen con los PRs de Dependabot.
- Label OCI `version` de la imagen publicada es `ci` (se fija en el build); los tags del registry
  son la referencia de versión.
- Digest de Gitleaks/Trivy en `docker run` no lo actualiza Dependabot: revisión manual.
- Parche de `brotli-libs` sobre la base de nginx: capa extra que puede quedar obsoleta;
  mitigación: comentario en el Dockerfile y retiro al aceptar el siguiente digest de Dependabot.
