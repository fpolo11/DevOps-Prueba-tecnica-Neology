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
| Seguridad | Tomcat 10.1.63 y CVE-2026-47884 aceptada con expiración en `.trivyignore` | `a40c05a`, `8976f3d` |
| Contenedores | Imágenes de Compose parametrizables; escaneo local desde tar | `eabee41` |
| Contenedores | nginx 1.31.7 con parche acotado de `brotli-libs` | `9d59b7e` |
| CI | Jobs backend, frontend y seguridad (Gitleaks + Trivy fs) | `92992da` |
| CI | Imágenes: build, escaneo Trivy y smoke test con Compose | `a91e1a0` |
| CI | Publicación en GHCR sin reconstruir (build once, promote) | `e5ef494` |
| CI | Dependabot semanal (6 ecosistemas) | `70517c8` |
| CI | Ajustes de la revisión: Gitleaks `:ro`, caché Maven propia, `--pull never`, `ignore` de mayores | `8a66ff5` |
| IaC | Módulos `network`, `database` y `app` (ECS Fargate, ALB, RDS, ECR, IAM mínimo) | `e5a4c59` |
| IaC | Raíces `dev`, `prod` y `plan-check` con estado remoto S3 y lockfiles | `260e386` |
| IaC | `infra/README.md` y validación de Terraform en la skill `validate` | `eb6f2bc` |
| Seguridad | Imágenes, nginx y actuator endurecidos (spec 003) | `5b3a5df` |
| Observabilidad | Métricas Prometheus, `X-Request-Id` nginx → backend, log JSON en nginx, reglas de SLO y alarmas de CloudWatch | `d66d0c3` |
| Recuperación | Backup y restauración verificables de PostgreSQL, rollback de ECS por alarmas y backups de RDS conservados en prod | `6a08446` |
| Documentación | `docs/README.md` como puerta de entrada, arquitectura, CD propuesto con OIDC y evidencias; aviso en el README de la raíz | `6e4c457` |

## Features

| # | Feature | Estado | Alcance principal |
|---|---|---|---|
| 000 | Base SDD | Implementada | `CLAUDE.md`, agentes, skills, permisos y estructura `spec/` |
| 001 | CI | Implementada | Build y pruebas, Gitleaks y Trivy (fs e imágenes) con gate CRITICAL, smoke test con Compose, publicación en GHCR sin reconstruir, Dependabot. Pendiente de primera ejecución en GitHub |
| 002 | IaC AWS | Implementada | Terraform validable sin cuenta: VPC en 3 niveles, ECS Fargate + ALB (HTTP) con Service Connect, RDS PostgreSQL 16 con secreto gestionado, ECR, CloudWatch, `dev`/`prod` con estado remoto S3 y raíz `plan-check` |
| 003 | Seguridad | Implementada | `VOLUME ["/tmp"]`, perfil `postgres` en la imagen, actuator solo `health` y 404 en nginx, CSP y cabeceras, límite de cuerpo; resolución estática de `backend` justificada por Service Connect; `docs/seguridad.md` con secretos, rotación, escaneo y riesgos R1-R10 |
| 004 | Observabilidad | Implementada | Métricas Prometheus con histogramas y pool Hikari, `X-Request-Id` validado de nginx al backend, log JSON en nginx, SLI/SLO con burn rate validados con `promtool`, alarmas de ALB y RDS, logs de Service Connect; `docs/observabilidad.md` |
| 005 | Recuperación | Implementada | `backup-db.sh`/`restore-db.sh` con manifiesto y sha256, probados con 11 negativos; RPO/RTO por ambiente con tiempos medidos; rollback local medido (58 s); alarmas de despliegue con rollback en ECS; `docs/runbook.md` con el incidente y la plantilla de postmortem |
| 006 | Documentación | Implementada | `docs/README.md` (arranque reproducible, guía con diferencias, preguntas de revisión), `docs/arquitectura.md` con Mermaid, `docs/cd.md` con workflow de ejemplo validado, `docs/evidencias.md`; guía § 1-5 ejecutada en un clon limpio |

## Deuda técnica (fuera de alcance actual)

- IaC: condición `aws:SourceAccount` en la trust policy de los roles de ECS.
- IaC: `name_prefix` + `create_before_destroy` en el parameter group de RDS y el target group del ALB.
- IaC: descripción ASCII en la regla de lifecycle de ECR.
- IaC: `validation` que rechace el marcador `image_tag = "sha-0000000"` en `apply`.
- IaC: job `terraform` en CI y Dependabot `terraform` (propuestos en `infra/README.md`).
- Observabilidad: paso `promtool` en CI y seguimiento del digest de `prom/prometheus` por Dependabot.
- Observabilidad: trazas distribuidas (OpenTelemetry o X-Ray), logs JSON en el backend y paneles de Grafana.
- Observabilidad: SNS en `alarm_actions` y prueba sintética periódica (CloudWatch Synthetics).
- Observabilidad: enmascarar la placa en el campo `uri` del log de nginx (R11).
- Recuperación: copia de backups de RDS a otra región y backup lógico programado en AWS (tarea ECS con `pg_dump` a S3).
- Recuperación: cron y rotación de dumps locales, y restauración *in situ* automatizada.
- Recuperación: `statement_timeout`, `idle_in_transaction_session_timeout`, detección de fugas en Hikari y RDS Proxy.
- Documentación: `smoke-test.sh` con health configurable y modo de solo lectura para usarlo contra un ambiente.
- CD: workflow de despliegue de `docs/cd.md` y roles OIDC en Terraform (módulo aparte).
- CI: comprobación de enlaces (lychee) y del arranque de `docs/README.md`.
- Caché de Maven con BuildKit y JAR por capas; Maven Wrapper para fijar Maven en CI.
- `verify-local-stack.sh` puede dejar procesos huérfanos (guarda el PID del subshell).
- Detalle de vehículo: `finalize` sobre `paramMap` deja la carga activa y no marca OnPush.
- Condición de carrera en registro de entrada y `ObjectOptimisticLockingFailureException` sin manejar (500).
- `ddl-auto: update` en lugar de migraciones versionadas (Flyway).
- Spring Boot 3.3 y Angular 18 fuera de soporte: plan de actualización.
- Bundle inicial de 765 kB supera el budget de advertencia (750 kB).
- No existe el tag `app-base-v1.0.0` que usa `GUIA_EVALUACION.md`; base de referencia: `253aaf4`.
