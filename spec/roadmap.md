# Roadmap

## Implementado

| Área | Cambios | Commits |
|---|---|---|
| Base del repositorio | `.gitignore`, `.dockerignore`, `.env.example`, scripts ejecutables | `edd5f72` |
| Contenedores | Node 22 + npm 11 en el build del frontend | `9b18a61` |
| Seguridad | Contraseña de base de datos obligatoria, sin valor por defecto | `91859f0` |
| Contenedores | Backend con UID 10001 y JAR de solo lectura | `2a50c52` |
| Contenedores | JRE Alpine, healthcheck de readiness sin `curl` (475 MB → 366 MB) | `0809c51` |
| Contenedores | Imágenes base fijadas por digest | `6dce328` |
| Contenedores | Redes segmentadas, límites, `read_only`, `cap_drop`, puertos en `127.0.0.1` | `77ca8d4` |
| Contenedores | `stop_grace_period` alineado con el apagado ordenado de Spring | `b457363` |
| Contenedores | Healthcheck del frontend sobre `127.0.0.1` (regresión de `read_only` con IPv6) | `267de95` |

## Features

| # | Feature | Estado | Alcance principal |
|---|---|---|---|
| 000 | Base SDD | Implementada | `CLAUDE.md`, agentes, skills, permisos y estructura `spec/` |
| 001 | CI | En implementación | Jobs backend, frontend y seguridad iniciados; Tomcat 10.1.63 y `.trivyignore`; nginx 1.31.7 con parche de `brotli-libs`; imágenes con escaneo y smoke test; publicación con gate en GHCR; Dependabot |
| 002 | IaC AWS | Pendiente | Terraform: VPC segmentada, ECS Fargate + ALB, RDS PostgreSQL, Secrets Manager, ECR, CloudWatch, variables `dev`/`prod`, estado remoto S3 |
| 003 | Seguridad | Pendiente | H2 y su consola fuera de producción, `/actuator` no público, nginx (cabeceras y DNS dinámico), inyección de secretos, tres riesgos documentados |
| 004 | Observabilidad | Pendiente | Métricas Prometheus, `X-Request-Id` nginx → backend, logs, pool Hikari, SLI/SLO y regla de alerta |
| 005 | Recuperación | Pendiente | Backup y restauración de PostgreSQL comprobable, RPO/RTO, rollback, runbook del incidente |
| 006 | Documentación | Pendiente | README, arquitectura, decisiones, CD propuesto (GitHub Actions + OIDC → ECR → ECS), evidencias |

## Deuda técnica (fuera de alcance actual)

- Caché de Maven con BuildKit y JAR por capas; Maven Wrapper para fijar Maven en CI.
- `verify-local-stack.sh` puede dejar procesos huérfanos (guarda el PID del subshell).
- Detalle de vehículo: `finalize` sobre `paramMap` deja la carga activa y no marca OnPush.
- Condición de carrera en registro de entrada y `ObjectOptimisticLockingFailureException` sin manejar (500).
- `ddl-auto: update` en lugar de migraciones versionadas (Flyway).
- Spring Boot 3.3, Angular 18 y Node 20 (local) fuera de soporte: plan de actualización.
- Bundle inicial de 765 kB supera el budget de advertencia (750 kB).
- No existe el tag `app-base-v1.0.0` que usa `GUIA_EVALUACION.md`; base de referencia: `253aaf4`.
