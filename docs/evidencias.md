# Evidencia de las validaciones

Resumen de lo comprobado en cada área, con el resultado clave y el enlace a la evidencia completa:
el `tasks.md` de cada spec, con los comandos exactos. Todo se ejecutó en local, sin cuenta AWS ni
ejecución en GitHub.

## Por área

| Área | Comprobación clave | Resultado | Detalle |
|---|---|---|---|
| Base del flujo | Estructura de `CLAUDE.md`, agentes, skills y permisos | 4 agentes, 2 skills, JSON válido y archivos personales ignorados | [000](../spec/features/000-base-sdd/tasks.md) |
| Contenedores | Secuencia de la guía § 3 con imágenes parametrizables, usuarios no root y `read_only` | 3 servicios `healthy` y `SMOKE TEST CORRECTO` | [001](../spec/features/001-ci/tasks.md) |
| CI | actionlint; jobs simulados en un clon limpio (Gitleaks, Trivy fs, build, Trivy por tar y smoke test) | actionlint con exit 0; gates con exit 0; Gitleaks detecta una clave falsa (negativo, exit 1) | [001](../spec/features/001-ci/tasks.md) |
| Dependencias | Trivy fs con el `pom.xml` anterior frente al actual | 9 CRITICAL de Tomcat antes, 0 CRITICAL con fix después (una excepción con fecha) | [001](../spec/features/001-ci/tasks.md) |
| IaC | `fmt`, `validate` en las 3 raíces, `plan` sin cuenta, Trivy config y negativos | `Plan: 63 to add`; 0 HIGH/CRITICAL; los negativos de red salen con exit 1 | [002](../spec/features/002-iac-aws/tasks.md) |
| Seguridad | Actuator y H2 a través de nginx, cabeceras, límite de cuerpo, `/tmp` en Fargate | 404 en `/actuator*` y `/h2-console`; CSP y cabeceras también en los 404; 413 con 20 kB | [003](../spec/features/003-seguridad/tasks.md) |
| Observabilidad | Métricas, correlación con el mismo id en nginx y backend, degradación con la base parada | Bucket `le="0.3"` sin placas; el mismo `X-Request-Id` en ambos logs; 500 a los 30 s con `HikariTimeouts` | [004](../spec/features/004-observabilidad/tasks.md) |
| Alertas | `promtool check config`, `check rules` y `test rules` | `SUCCESS`, 17 reglas, con casos positivos y negativos | [004](../spec/features/004-observabilidad/tasks.md) |
| Recuperación | Backup, restauración en un punto en el tiempo, 11 negativos y rollback local | Backup 2,2 s, restauración 2,1 s, `parking` intacta en todos los negativos; rollback en 58 s | [005](../spec/features/005-recuperacion/tasks.md) |
| Documentación | Guía de evaluación § 1-5 en un clon limpio, enlaces, diagramas y workflow de ejemplo | Arranque y § 3 con 3 servicios `healthy` y smoke correcto; `Plan: 63 to add`; 0 enlaces rotos (lychee y script); 3 diagramas renderizados; actionlint exit 0 y SHAs verificados. En la base `253aaf4` los scripts no son ejecutables | [006](../spec/features/006-documentacion/tasks.md) |

En cada spec se ejecutaron además, sin regresiones, la skill `validate` (`verify.sh`, Compose con
smoke test, actionlint, Terraform y `promtool`) y, cuando cambiaban dependencias, imágenes o
workflows, `security-scan` (Gitleaks sobre el historial y Trivy sobre dependencias, configuración e
imágenes).

## No ejecutado

- **AWS:** `terraform apply`, el estado remoto en S3, Service Connect, el `/tmp` de Fargate, las
  alarmas de CloudWatch, PITR, Multi-AZ, el rollback de ECS y la rotación del secreto en Secrets
  Manager. No hay cuenta disponible.
- **GitHub:** la primera ejecución del CI, la publicación en GHCR y Dependabot. El remoto no se ha
  tocado.
- **CD:** el workflow de [`cd.md`](cd.md), OIDC y la copia a ECR; solo están documentados.
- **Recuperación real en local** (cambio de nombre de bases): documentada, no ejecutada para no
  arriesgar los datos.

## Riesgo residual

- **Vulnerabilidades:** HIGH con fix en las imágenes (unas 38 en el backend y 32 en el frontend)
  que no bloquean, y la CVE-2026-47884 aceptada hasta la actualización mayor de Spring. Ver
  [`seguridad.md`](seguridad.md#riesgos-detectados-y-tratamiento).
- **Sin HTTPS ni autenticación**, y la aplicación usa el usuario maestro de RDS. Ver
  [Antes de producción](arquitectura.md#antes-de-producción).
- **Alarmas sin notificación** hasta configurar SNS, y objetivos de SLO, RPO y RTO iniciales.
- **Esquema sin rollback** mientras se use `ddl-auto: update`.
- **README de la raíz:** sus instrucciones son las de la base; las válidas están en
  [`README.md`](README.md#arranque-local).
