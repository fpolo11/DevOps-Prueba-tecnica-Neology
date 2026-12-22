# Entrega DevOps: guía de uso y evaluación

Este documento es la puerta de entrada a la entrega. Explica cómo levantar y validar el proyecto,
cómo ejecutar la guía de evaluación sobre esta rama y dónde está cada parte. El
[`README.md` de la raíz](../README.md) conserva la documentación original de la aplicación base.
Cuando sus instrucciones difieren de las de aquí, prevalecen las de este documento.

## Qué se entregó

| Área | Resumen | Detalle |
|---|---|---|
| Contenedores | Imágenes fijadas por digest, usuarios no root, `read_only`, `cap_drop`, redes segmentadas y puertos solo en `127.0.0.1` | [`seguridad.md`](seguridad.md#privilegio-mínimo) |
| CI | GitHub Actions: pruebas, build, Gitleaks y Trivy con gate, smoke test sobre las imágenes y publicación en GHCR sin reconstruir | [CI y versionado](#ci-y-versionado) |
| CD | Propuesta documentada: OIDC, promoción por digest a ECR y Terraform con aprobación para prod | [`cd.md`](cd.md) |
| IaC | Terraform para AWS: VPC en 3 niveles, ECS Fargate con ALB, RDS PostgreSQL y alarmas. Validable sin cuenta | [`infra/README.md`](../infra/README.md) |
| Seguridad | Inyección de secretos, rotación, escaneo y 11 riesgos con su tratamiento | [`seguridad.md`](seguridad.md) |
| Observabilidad | Métricas Prometheus, `X-Request-Id` de nginx al backend, SLI/SLO con burn rate y alarmas | [`observabilidad.md`](observabilidad.md) |
| Recuperación | Backup y restauración verificables, RPO/RTO, rollback e incidente | [`runbook.md`](runbook.md) |
| Arquitectura | Diagramas, decisiones y qué cambiar antes de producción | [`arquitectura.md`](arquitectura.md) |
| Evidencia | Qué se validó, qué no se pudo ejecutar y el riesgo residual | [`evidencias.md`](evidencias.md) |

## Requisitos

- **Para el stack local:** Docker Engine con Compose v2, `openssl`, `curl` y los puertos 4200 y
  8080 libres.
- **Para compilar y probar fuera de Docker** (`scripts/verify.sh`):
  - Java 17 y Maven 3.9.
  - Node 22 (`frontend/.nvmrc`) y npm 11.21.3 exacto. Las versiones anteriores de npm rechazan el
    lockfile en `npm ci` por una dependencia opcional de `@angular-devkit/core`.
- **Para Terraform:** 1.17.3, o la imagen fijada que usa [`infra/README.md`](../infra/README.md#validar-sin-cuenta-aws).
- **En Windows:** WSL, porque los scripts son bash y `plan-check` usa enlaces simbólicos.

## Arranque local

```bash
# 1. Crear .env con una contraseña aleatoria (solo si no existe; permisos 600).
[ -e .env ] || ( umask 077; { grep -v '^POSTGRES_PASSWORD=' .env.example
  printf 'POSTGRES_PASSWORD=%s\n' "$(openssl rand -hex 24)"; } > .env )

# 2. Construir y levantar; --wait espera a que los tres servicios estén sanos.
docker compose up -d --build --wait

# 3. Prueba funcional: alta, entrada, salida y reporte.
./scripts/smoke-test.sh
```

- **Frontend:** http://127.0.0.1:4200
- **API:** http://127.0.0.1:8080/neo/residentes/pagos
- **Logs:** `docker compose logs --tail=150 backend frontend database`
- **Detener:** `docker compose down`. Conserva los datos.

`docker compose down -v` borra el volumen de PostgreSQL y todos los datos.

No conviene regenerar `.env` cuando el volumen ya existe: PostgreSQL conserva la contraseña con la
que se creó y el backend dejaría de autenticarse. Para cambiarla, sigue
[`seguridad.md`](seguridad.md#rotar-un-secreto-sin-reconstruir).

## Validación

| Qué | Comando | Resultado esperado |
|---|---|---|
| Pruebas y build | `./scripts/verify.sh` | 8 tests en verde y bundle de Angular |
| Prueba funcional | `./scripts/smoke-test.sh` | `SMOKE TEST CORRECTO` |
| Stack sin Docker (H2) | `./scripts/verify-local-stack.sh` | `STACK LOCAL CORRECTO` |
| Backup y restauración | `./scripts/backup-db.sh` y `./scripts/restore-db.sh backups/<archivo>.dump` | "manifiesto OK"; ver [`runbook.md`](runbook.md#1-respaldo-y-restauración) |
| Terraform | Ver [`infra/README.md`](../infra/README.md#validar-sin-cuenta-aws) | `Plan: 63 to add` |
| Reglas de alerta | `promtool`, en la skill `validate` | `SUCCESS` |
| Todo lo anterior | Skills `validate` y `security-scan` de Claude Code (`.claude/skills/`) | Cada paso en OK |

## Ejecutar la guía de evaluación sobre esta rama

Los comandos de [`GUIA_EVALUACION.md`](../GUIA_EVALUACION.md) funcionan con estas diferencias:

| Guía | En esta rama |
|---|---|
| § 1 y § 2: la etiqueta `app-base-v1.0.0` | La etiqueta no existe en el repositorio. La base equivalente es el commit `253aaf4` (`main`): `git switch --detach 253aaf4`, `git diff --stat 253aaf4...HEAD` y `git log --oneline 253aaf4..HEAD` |
| § 1: `./scripts/verify.sh` en la base | En `253aaf4` los scripts no tienen permiso de ejecución y fallan con "Permiso denegado". Con `chmod +x scripts/*.sh` (solo en la copia de trabajo) la base pasa. En esta rama ya son ejecutables |
| § 2: `candidato/nombre-apellido` | `candidato/fernando-polo` |
| § 3: antes de `docker compose config` | Crear `.env` como en [Arranque local](#arranque-local). Sin él, Compose falla porque `POSTGRES_PASSWORD` es obligatoria |
| § 3: `docker compose config` | Imprime la contraseña local. `docker compose config --quiet` valida sin mostrarla |
| § 3: `docker compose up --detach` | Funciona. `docker compose ps` puede mostrar el frontend unos segundos en `health: starting`; con `--wait`, el comando vuelve con los tres servicios sanos |
| § 4: pipeline | [CI y versionado](#ci-y-versionado) |
| § 5: directorio de Terraform | `infra/envs/plan-check`: sin backend y con credenciales ficticias. Ver [`infra/README.md`](../infra/README.md#validar-sin-cuenta-aws). Aislamiento, secretos, estado remoto, variables por ambiente y permisos están en las secciones de ese documento |
| § 6: preguntas | [Preguntas de revisión](#preguntas-de-revisión) |
| § 7: incidente | [`runbook.md`](runbook.md#4-incidente-errores-parciales-y-conexiones-en-aumento-tras-un-despliegue) y las señales en [`observabilidad.md`](observabilidad.md#escenario-de-incidente) |

## CI y versionado

`.github/workflows/ci.yml`:

- **Eventos:**
  - push a cualquier rama, salvo los que solo cambian `**.md` o `docs/**`;
  - pull request, con el mismo filtro;
  - tags `v*.*.*`, que siempre disparan el CI porque el filtro de rutas no se aplica a los tags;
  - ejecución manual.
- **Jobs y orden:**
  - `backend` (Maven) y `frontend` (`npm ci` con npm exacto);
  - `security`: Gitleaks sobre el historial y Trivy sobre dependencias y configuración, con gate
    CRITICAL con fix;
  - `images`: build una sola vez, Trivy sobre la imagen y smoke test con Compose sobre esas mismas
    imágenes;
  - `publish`: solo en push a `main` o a un tag `v*`, y solo si los cuatro anteriores pasan. Sube a
    GHCR exactamente las imágenes escaneadas.
- **Tags de imagen:** `sha-<7>` siempre; `X.Y.Z` y `X.Y` en tags SemVer. Sin `latest`.
- **Caché:** dependencias por hash de `pom.xml` y de `package-lock.json`, y capas de Docker por
  servicio.
  `npm ci` y las versiones fijadas mantienen la reproducibilidad.
- **Privilegios:** `permissions: contents: read` por defecto, actions fijadas por SHA, Dependabot
  semanal y ningún secreto propio (solo `GITHUB_TOKEN` en `publish`).

La promoción a AWS y el versionado por releases se describen en [`cd.md`](cd.md). Los commits que
solo cambian documentación no disparan el CI.

## Preguntas de revisión

| Pregunta | Respuesta breve |
|---|---|
| ¿Qué cambiaría el candidato antes de llegar a producción y por qué? | HTTPS, autenticación y WAF; un usuario de aplicación en RDS; migraciones con Flyway; avisos por SNS; el job de Terraform y `promtool` en CI; y la actualización de Spring Boot y Angular. Lista priorizada con el porqué en [`arquitectura.md`](arquitectura.md#antes-de-producción) |
| ¿Cómo evita una imagen vulnerable o una prueba fallida en producción? | `publish` depende de pruebas, escaneo y smoke test, y Trivy bloquea las CRITICAL con fix. Se publica y se promueve el mismo digest escaneado, sin reconstruir, y ECR es inmutable. Ver [CI y versionado](#ci-y-versionado), [`cd.md`](cd.md) y [`seguridad.md`](seguridad.md#escaneo) |
| ¿Cuál es el rollback y cuánto tarda? | Volver al tag de imagen anterior: 58 s medidos en local. En AWS, automático por circuit breaker y por alarmas (10 min o más), o manual con Terraform (5-10 min). Ver [`runbook.md`](runbook.md#3-rollback) |
| ¿Cómo detectaría una degradación antes que el usuario? | Alertas de causa (pool de conexiones, conexiones de RDS) antes de los 5xx, burn rate multiventana y healthchecks. Ver [`observabilidad.md`](observabilidad.md#detectar-una-degradación-antes-que-el-usuario) |
| ¿Qué RPO y RTO propone y cómo los comprobó? | En prod, RPO ≤ 5 min y RTO ≤ 1 h con PITR, y RTO ≤ 5 min con Multi-AZ. Comprobados en local: restauración en unos 2 s con 11 casos negativos. Lo de AWS está documentado, no ejecutado. Ver [`runbook.md`](runbook.md#2-rpo-y-rto) |
| ¿Cómo rota un secreto sin reconstruir todo el sistema? | RDS rota la contraseña en Secrets Manager y ECS la inyecta al arrancar cada tarea. Basta con `update-service --force-new-deployment`, sin reconstruir imágenes. Ver [`seguridad.md`](seguridad.md#rotar-un-secreto-sin-reconstruir) |

## Mapa de documentos

| Documento | Contenido |
|---|---|
| [`arquitectura.md`](arquitectura.md) | Diagramas local, AWS y de entrega; decisiones; antes de producción |
| [`cd.md`](cd.md) | Versionado, flujo dev/prod, OIDC y workflow de ejemplo |
| [`seguridad.md`](seguridad.md) | Privilegio mínimo, secretos, rotación, escaneo y riesgos |
| [`observabilidad.md`](observabilidad.md) | Señales, correlación, SLI/SLO, alertas y escenario de incidente |
| [`runbook.md`](runbook.md) | Respaldo, restauración, RPO/RTO, rollback, incidente y postmortem |
| [`evidencias.md`](evidencias.md) | Validaciones ejecutadas, lo no ejecutado y el riesgo residual |
| [`infra/README.md`](../infra/README.md) | Estructura de Terraform, validación sin cuenta, estado remoto y despliegue |
| [`spec/`](../spec/) | Constitución, roadmap y una spec por área con su evidencia |
| [`VALIDACION_BASE.md`](../VALIDACION_BASE.md) | Validación original de la aplicación base |

## Desarrollo sin Docker (H2)

La aplicación se puede levantar con H2 en memoria siguiendo
["Opción 2" del README de la raíz](../README.md#opción-2-levantar-localmente-con-h2). La
funcionalidad y la API están en
[Funcionalidad incluida](../README.md#funcionalidad-incluida) y
[API disponible](../README.md#api-disponible). Las versiones válidas son las de
[Requisitos](#requisitos) (Node 22 y npm 11.21.3), no las que indica esa sección.

## Flujo de ingeniería

Cada área se trabajó como una spec en `spec/features/NNN-*/`:
1. `spec.md`, con el problema, el diseño, las decisiones y los criterios de aceptación;
2. `tasks.md`, con las tareas y la evidencia de cada criterio.

[`spec/roadmap.md`](../spec/roadmap.md) recoge lo implementado, por commit, y la deuda técnica.
`CLAUDE.md` y `.claude/` (agentes y las skills `validate` y `security-scan`) definen cómo trabaja
Claude Code en el repositorio: reglas, comandos de validación y escaneos locales equivalentes a los
del CI.

## Límites

- **Sin cuenta AWS:** Terraform se ha validado y planificado, pero no aplicado. El CD, OIDC, las
  alarmas, PITR y el rollback de ECS están documentados, no ejecutados.
- **CI:** está validado en local con actionlint y con los mismos comandos, pero no se ha ejecutado
  todavía en GitHub.
- **README de la raíz:** sus instrucciones de arranque son las de la base. Con `.env.example` tal
  cual, la contraseña queda vacía y Compose falla; usar [Arranque local](#arranque-local).

Detalle completo en [`evidencias.md`](evidencias.md).
