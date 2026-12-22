# CLAUDE.md

Instrucciones de proyecto para Claude Code. Fuente de verdad del alcance: `PRUEBA_TECNICA.md`.
Criterios de revisión: `GUIA_EVALUACION.md`. Principios y backlog: `spec/`.

## Contexto

Aplicación de estacionamiento (Angular + Spring Boot + PostgreSQL). El objetivo **no** es cambiar
la funcionalidad de negocio, sino prepararla para entregarse y operarse de forma segura,
observable, reproducible y mantenible: contenedores, CI, IaC en AWS, seguridad, observabilidad,
recuperación y respuesta a incidentes.

## Stack vigente (no cambiar sin una spec aprobada)

| Capa | Tecnología y versión fijada |
|---|---|
| Backend | Java 17 (Temurin), Spring Boot 3.3.5, Maven 3.9.9 |
| Frontend | Angular 18.2, Node 22 (`frontend/.nvmrc`), npm 11.21.3 |
| Runtime | `eclipse-temurin:17-jre-alpine`, `nginxinc/nginx-unprivileged:1.31.7-alpine` |
| Base de datos | PostgreSQL 16 (H2 solo para desarrollo local) |
| Local | Docker Compose v2 |
| CI | GitHub Actions |
| IaC | Terraform sobre AWS |

Fuera de alcance: Kubernetes, Helm, service mesh, GitOps, cambios de lógica de negocio y
actualizaciones mayores de frameworks. El CD se documenta, no se implementa.

## Flujo de trabajo (SDD)

```text
trd ──► change ──[aprobación]──► engineer ──► code-reviewer ──[aprobación]──► commit
```

1. **trd** (`.claude/agents/trd.md`): redacta `spec/features/NNN-nombre/spec.md` y `tasks.md`.
2. **change** (`.claude/agents/change.md`): matriz de impacto, riesgos y mensaje de commit.
   Es un gate: no se implementa sin aprobación explícita del alcance.
3. **engineer** (`.claude/agents/engineer.md`): implementa solo lo aprobado y ejecuta la validación.
4. **code-reviewer** (`.claude/agents/code-reviewer.md`): revisa el diff contra los criterios de aceptación.
5. **commit**: solo con aprobación explícita. Al cerrar, actualizar `tasks.md` y `spec/roadmap.md`.

Para cambios triviales (typo, formato) basta con `change` + commit aprobado.

## Reglas

- Nunca `git push`, nunca modificar el remoto `origin`, nunca enviar correos ni publicar artefactos.
- Nunca `terraform apply`/`destroy` contra una cuenta real. Solo `fmt`, `validate` y `plan` sin credenciales.
- Sin secretos en el repo, en imágenes ni en logs. `.env` está ignorado; los valores se inyectan
  por variables de entorno (local) o AWS Secrets Manager (nube).
- Versiones fijas: imágenes por `tag@sha256`, actions por SHA con `# vX.Y.Z`, npm exacto.
- Privilegio mínimo: usuarios no root con UID numérico, `permissions` mínimos en workflows,
  `cap_drop`, `read_only` y redes segmentadas en Compose.
- Un commit por intención. Conventional Commits en español, en imperativo, con el porqué en el cuerpo.
  Sin trailers de atribución.
- Antes de cerrar una tarea ejecutar la skill `validate`. Si se tocan dependencias, imágenes o
  workflows, ejecutar también `security-scan`.
- Reportar siempre distinguiendo: validado (comando + resultado), no ejecutado y riesgo residual.
- Si una instrucción contradice `PRUEBA_TECNICA.md` o una spec aprobada, detenerse y preguntar.

## Comandos

| Objetivo | Comando |
|---|---|
| Compilar y probar | `./scripts/verify.sh` |
| Stack local (requiere `.env`) | `docker compose up -d --build --wait` |
| Prueba funcional | `./scripts/smoke-test.sh` |
| Detener stack | `docker compose down` (sin `-v`, salvo petición explícita) |
| Validar workflows | `docker run --rm -v "$PWD:/repo:Z" -w /repo rhysd/actionlint:latest -color` |
| Escaneo de seguridad | skill `security-scan` |

## Estructura relevante

```text
backend/            API Spring Boot + Dockerfile
frontend/           SPA Angular + nginx.conf + Dockerfile
scripts/            verify.sh, verify-local-stack.sh, smoke-test.sh
.github/workflows/  CI
spec/               constitución, roadmap y specs por feature
```

## Decisiones vigentes

- Node 22 con npm 11.21.3: npm 10 rechaza el lockfile en `npm ci` por la peer dependency
  opcional `chokidar` de `@angular-devkit/core`.
- Backend con UID/GID 10001 y JAR propiedad de root (solo lectura para el proceso).
- Healthcheck del backend con `wget` sobre `/actuator/health/readiness` (sin `curl` en la imagen).
- Puertos publicados solo en `127.0.0.1`; red `data` interna entre backend y PostgreSQL.
- `stop_grace_period: 30s` mayor que `timeout-per-shutdown-phase: 20s` de Spring.
- Gate de seguridad en CI: falla con vulnerabilidades CRITICAL que tengan fix. Las excepciones
  van en `.trivyignore` con justificación y fecha `exp:`.
