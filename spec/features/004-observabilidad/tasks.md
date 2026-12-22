# Tasks - 004

## Gate y roadmap

- [x] T0 Aprobar las decisiones D1-D6 en el gate de `change`. En `spec/roadmap.md`, pasar la 004
  a `Implementada` y retirar de la deuda los logs de Service Connect si D4=a. El plan es de 2
  commits: la spec entra junto con su evidencia.

## Plan de commits

1. `feat(observabilidad)`: métricas Prometheus, `X-Request-Id`, logs y reglas de alerta (T1-T9). Commit `d66d0c3`.
2. `docs(observabilidad)`: SLO, correlación y alertas; cerrar la spec 004 (T0, T10-T14).

## Implementación

- [x] T1 `backend/pom.xml`: añadir `io.micrometer:micrometer-registry-prometheus` con
  `<scope>runtime</scope>` y sin versión (la fija el BOM de Spring Boot 3.3.5).
- [x] T2 `application.yml`:
  - `exposure.include: health,prometheus`.
  - `management.metrics.distribution` para `http.server.requests` (`percentiles-histogram`,
    `slo: 100ms,300ms,500ms,1s`, `minimum-expected-value: 5ms` y `maximum-expected-value: 5s`).
  - `management.metrics.tags.application`.
  - `spring.datasource.hikari.pool-name: parking`.
  - `logging.pattern.level` con `%X{requestId:-}` (D3=a).
- [x] T3 `mx.neology.parking.observability.RequestIdFilter`:
  - Validar con la regex o generar un UUID.
  - Guardar el id en el MDC y devolverlo en la cabecera de respuesta.
  - Escribir una línea INFO por petición a `/neo/**`, y ERROR si hay una excepción no manejada
    (relanzándola).
  - Limpiar el MDC en `finally`.

  Añadir `RequestIdFilterTest` con `MockHttpServletRequest`, cubriendo cuatro casos: propagar,
  generar, valor inválido y MDC limpio.
- [x] T4 `frontend/nginx.conf`:
  - Al inicio, `map` de `$req_id` y `log_format` JSON con `escape=json` (campos del diseño 3).
  - `access_log /var/log/nginx/access.log json` en `server` (en la imagen es un enlace a stdout).
  - `proxy_set_header X-Request-Id $req_id` y `proxy_hide_header X-Request-Id` en `/neo/`.
  - `add_header X-Request-Id $req_id always` junto a las cabeceras de la 003.
  - Comprobar con `nginx -t`.
- [x] T5 `observability/prometheus/`:
  - `prometheus.yml`: scrape de `backend:8080/actuator/prometheus` cada 15s.
  - `rules.yml`: recording rules del SLI, burn rate de page y ticket, `LatenciaP95Alta`,
    `BackendCaido`, `HikariPendientes`, `HikariSaturado` y `HikariTimeouts`, con `summary` y
    `runbook` apuntando a `docs/observabilidad.md`.
  - `rules.test.yml`: casos positivos y negativos.
- [x] T6 (D2=b) Sin servicio Prometheus en Compose: solo `observability/prometheus/` validado con `promtool`.
- [x] T7 `scripts/smoke-test.sh` sin cambios; las comprobaciones de métricas y `X-Request-Id` van en los CA.
- [x] T8 (D4=a) Terraform:
  - `modules/app/alarms.tf`: tasa de 5xx del ALB (metric math), `UnHealthyHostCount` y
    `TargetResponseTime` p95.
  - `modules/database/alarms.tf`: `DatabaseConnections` con umbral por variable, `CPUUtilization`
    y `FreeStorageSpace`.
  - Variable `alarm_actions` (`list(string)`, por defecto `[]`) y conexión desde `envs/dev` y
    `envs/prod`.
  - `log_configuration` `awslogs` del proxy de Service Connect en los dos servicios (stream prefix
    `service-connect`).
  - Ejecutar `fmt`.
- [x] T9 (D6=b) Paso `promtool check config` / `check rules` / `test rules` solo en la skill
  `validate`, con la imagen por digest; `ci.yml` sin cambios.

## Documentación

- [x] T10 `docs/observabilidad.md` (D5) con el contenido de CA12, incluida la propuesta de prueba
  sintética y la evolución a trazas (OTel o X-Ray).
- [x] T11 Actualizar `docs/seguridad.md` (fila de actuator: `health,prometheus`, solo interno) y
  `infra/README.md` (alarmas implementadas o documentadas y recuento del plan).

## Validación

- [x] T12 Ejecutar CA1-CA10 con los comandos de la spec y registrar la salida.
- [x] T13 Ejecutar `validate` (CA11) y `security-scan` con la imagen del backend reconstruida
  (cambia `pom.xml`).
- [x] T14 Registrar lo no ejecutado: alarmas en CloudWatch, métricas y logs de Service Connect,
  consulta de Logs Insights y disparo en vivo del burn rate.

## Evidencia

| Comando | Resultado |
|---|---|
| `./scripts/verify.sh` | Exit 0; 8 tests del backend (4 nuevos de `RequestIdFilterTest`) y build del frontend |
| CA1 `curl -s $B/actuator/prometheus` | Bucket `le="0.3"` en `uri="/neo/..."`, `hikaricp_connections_{active,pending,max}{pool="parking"}`, `jvm_memory_used_bytes`, `application="parking-api"`; `grep -c 'DEV-'` → 0 |
| CA2 exposición | `$F/actuator/prometheus` → 404; discovery `[health, health-path, prometheus, self]`; `$B/actuator/env` → 404; `docker compose port backend 8080` → `127.0.0.1:8080` |
| CA3 correlación | Un único `X-Request-Id` de 32 hex en la respuesta; el mismo id en el log JSON de nginx y en la línea INFO del backend |
| CA4 id del cliente | `prueba-correlacion-0001` se devuelve y aparece en ambos logs; un valor con espacios o de más de 64 caracteres se sustituye y no aparece en ningún log |
| CA5 backend directo | `curl -sI $B/neo/residentes/pagos` → `X-Request-Id` con UUID de 36 caracteres |
| CA6 nginx | `nginx -t` → OK; última línea del log válida con `jq -e` → `true`; las 6 cabeceras de la 003 presentes |
| CA7 degradación | `docker compose stop database` → 500 tras ~30 s; 2 líneas ERROR con el `requestId`; `SERVER_ERROR` 0 → 1; `hikaricp_connections_timeout_total` → 1; tras `start`, smoke test correcto |
| CA8/CA9 `promtool` (`prom/prometheus:v3.17.0` por digest) | `check config` SUCCESS; `check rules` SUCCESS (17 reglas); `test rules` SUCCESS con casos positivos y negativos |
| CA10 Terraform 1.17.3 | `fmt -check` OK; `validate` OK en `dev`, `prod` y `plan-check`; plan `63 to add` (antes 57) con 6 `aws_cloudwatch_metric_alarm` y `log_configuration` de Service Connect; umbral de conexiones en `dev` = 20 |
| CA10 Trivy `config` | 0 HIGH/CRITICAL; gate CRITICAL → exit 0 |
| CA11 `validate` | `verify.sh`, Compose `--wait` sano, `SMOKE TEST CORRECTO`, actionlint sin errores, Terraform y `promtool` OK |
| CA11 `security-scan` | Gitleaks sin hallazgos; Trivy `fs` exit 0; Trivy `image` del backend reconstruido y del frontend exit 0 |
| CA12 documentación | `docs/observabilidad.md` creado; `docs/seguridad.md` e `infra/README.md` actualizados |

## No ejecutado

- Alarmas de CloudWatch en una cuenta real: solo se comprueban en el `plan`.
- Métricas y logs del proxy de Service Connect en CloudWatch.
- La consulta de CloudWatch Logs Insights por `request_id`.
- El disparo en vivo de las alertas de burn rate: solo se comprueba con `promtool test rules`.

## Riesgo residual

- Las alarmas no notifican hasta configurar `alarm_actions` (SNS).
- El campo `uri` del log de nginx incluye la placa en `/neo/vehiculos/{placa}`.
- Los objetivos del SLO son iniciales y deben revisarse con tráfico real.
