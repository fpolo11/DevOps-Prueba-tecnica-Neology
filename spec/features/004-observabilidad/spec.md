# 004 - Observabilidad y SLO

- **Estado:** Implementada
- **Requisito:** PRUEBA_TECNICA.md § 5 Observabilidad (15 pts); GUIA_EVALUACION.md § 6 ("¿Cómo
  detectaría una degradación antes que el usuario?") y § 7 (uso de métricas, logs y trazas)

## Contexto y problema

Verificado en el código:

- **Métricas:** Actuator está presente, pero solo expone `health` (003). No hay registro de
  Prometheus en `pom.xml`, ni histogramas de latencia, ni nombre de pool de Hikari (por defecto
  `HikariPool-1`, con 10 conexiones por tarea).
- **Logs:** el backend no registra nada por petición. No hay `Logger` ni MDC en el código, y
  `GlobalExceptionHandler` responde sin dejar log. nginx usa el `access_log` `main` de la imagen,
  en texto, sin request id ni tiempos de upstream.
- **Correlación:** no existe `X-Request-Id`. `nginx.conf` solo propaga `X-Real-IP` y
  `X-Forwarded-*`, y el ALB añade `X-Amzn-Trace-Id`, que nadie registra.
- **AWS:** hay log groups `/ecs/<name>/<svc>` con retención de 7 o 30 días y Container Insights
  solo en prod. No hay alarmas (la 002 las dejó para la 004) y los logs del proxy de Service
  Connect no se envían a CloudWatch (deuda técnica del roadmap).
- No hay SLI, SLO ni reglas de alerta definidos.

## Objetivo

Que la API se pueda medir (latencia, errores, pool), que una petición se pueda seguir desde nginx
hasta el backend con un mismo id, y que exista un SLO con alertas que avisen de una degradación
antes que el usuario, sin cambiar la lógica de negocio.

## Alcance

- **Incluye:**
  - `backend/pom.xml`: `micrometer-registry-prometheus`, con la versión del BOM de Spring Boot.
  - `application.yml`: exposición, histogramas, etiqueta `application`, `pool-name` y patrón de log.
  - Filtro `RequestIdFilter` con su test.
  - `frontend/nginx.conf`.
  - `observability/prometheus/`: configuración, reglas y tests de reglas.
  - Alarmas de Terraform y logs de Service Connect (D4), `promtool` en la skill `validate` (D6),
    `docs/observabilidad.md` (D5).
  - Actualizar la fila de actuator en `docs/seguridad.md` y la sección de alarmas en
    `infra/README.md`.
- **No incluye:**
  - Cambios en controladores, servicios o `GlobalExceptionHandler`.
  - Spring Boot 3.4 (structured logging nativo).
  - Trazas distribuidas (Micrometer Tracing, OpenTelemetry, X-Ray): se documentan como evolución.
  - Grafana y paneles. Se entrega una consulta PromQL y otra de Logs Insights, no un dashboard.
  - postgres_exporter y métricas de nginx (`stub_status`).
  - Suscripciones SNS o correo.
  - Servicio Prometheus en Compose (D2=b), paso de `promtool` en `ci.yml` (D6=b) y cambios en
    `scripts/smoke-test.sh` (comando de la guía y del CI; las comprobaciones nuevas van en los CA).
  - Runbook del incidente, RPO/RTO y rollback (005). README general y CD (006).

## Diseño

1. **Métricas.** Se añade el registro Prometheus con `exposure.include: health,prometheus` en el
   puerto 8080 (D1). Configuración de `http.server.requests`:
   - `percentiles-histogram: true`, para poder usar `histogram_quantile`.
   - `slo: 100ms,300ms,500ms,1s`, que garantiza un bucket exacto `le="0.3"` para el SLO.
   - `minimum-expected-value: 5ms` y `maximum-expected-value: 5s`, que acotan el número de buckets.

   `management.metrics.tags.application: ${spring.application.name}`. Hikari usa
   `pool-name: parking` y su tamaño por defecto (10). El SLO usa las métricas
   `hikaricp_connections_{active,pending,max}` y `hikaricp_connections_timeout_total`. Las
   etiquetas `uri` son plantillas (`/neo/vehiculos/{placa}`), así que no aparecen placas.
2. **Correlación.** nginx, en contexto `http` (inicio de `default.conf`):
   - `map $http_x_request_id $req_id`: se acepta el valor del cliente si cumple
     `"~^[A-Za-z0-9._-]{8,64}$"` (entre comillas, porque las llaves de la regex se confundirían con
     las del bloque); si no, se usa `$request_id` (32 hex).
   - `proxy_set_header X-Request-Id $req_id` y `proxy_hide_header X-Request-Id` en `/neo/` (el
     backend también la devuelve; sin ocultarla, el cliente la recibiría duplicada).
   - `add_header X-Request-Id $req_id always` a nivel `server`, junto a las cabeceras de la 003.

   En el backend, `RequestIdFilter` (`OncePerRequestFilter`, orden más alto):
   - Valida la cabecera con la misma regex o genera un UUID, para cubrir las llamadas directas a
     `:8080` (smoke test).
   - Lo guarda en el MDC `requestId` y lo devuelve en la respuesta.
   - Escribe una línea INFO por petición a `/neo/**` (método, ruta, estado, duración). La ruta es la
     plantilla de Spring (`HandlerMapping.BEST_MATCHING_PATTERN_ATTRIBUTE`, p. ej.
     `/neo/vehiculos/{placa}`), así que el log del backend no contiene placas.
     Si hay una excepción no manejada, escribe ERROR antes de relanzarla, porque Tomcat la registra
     después de que el filtro limpie el MDC.
   - Limpia el MDC en `finally`.

   En AWS la cadena completa es ALB (`X-Amzn-Trace-Id`, que se registra en nginx) → nginx
   (`request_id`) → backend (`requestId`).
3. **Logs.** nginx escribe JSON en una línea con `log_format ... escape=json` y estos campos:
   `time`, `request_id`, `amzn_trace_id`, `method`, `uri`, `status`, `request_time`,
   `upstream_status`, `upstream_response_time`, `upstream_connect_time`, `body_bytes_sent`. El
   formato del backend se decide en D3; la recomendación es texto con
   `logging.pattern.level: "%5p [%X{requestId:-}]"`. Se envía a stdout, que en ECS recoge
   `awslogs`.
4. **SLI/SLO** (ventana móvil de 30 días; objetivos iniciales, a revisar con tráfico real):

   | SLI | Definición | SLO | Error budget |
   |---|---|---|---|
   | Disponibilidad | Peticiones `/neo/**` sin 5xx ÷ total (los 4xx cuentan como buenas) | 99,5 % | 0,5 % de las peticiones (≈ 3,6 h de caída total) |
   | Latencia | Peticiones `/neo/**` exitosas con duración ≤ 300 ms ÷ exitosas | 95 % | 5 % lentas |

   Las fuentes son dos:
   - **Diagnóstico:** el backend (`http_server_requests_seconds`).
   - **Medición oficial en AWS:** el borde. Si el backend está caído, sus propias métricas no
     existen. La fuente oficial es el ALB (5xx del target y del ELB, y `TargetResponseTime`), que
     incluye estáticos. Las métricas de Service Connect quedan como mejora porque no se han podido
     verificar sin cuenta.
5. **Alertas** (`observability/prometheus/rules.yml`):
   - Recording rules de la tasa de error y la tasa de peticiones lentas en 5m, 30m, 1h y 6h.
   - Burn rate multiventana: *page* si el burn rate es > 14,4 en 1h y en 5m (error > 7,2 %);
     *ticket* si es > 6 en 6h y en 30m (error > 3 %).
   - `LatenciaP95Alta` si p95 > 300 ms durante 10m.
   - Alertas de causa: `BackendCaido` (`up == 0` durante 1m), `HikariPendientes`
     (`pending > 0` durante 2m), `HikariSaturado` (`active/max > 0,9` durante 5m) y
     `HikariTimeouts` (`increase(...timeout_total[5m]) > 0`).

   Los tests de `promtool` cubren casos positivos y negativos. Si se aprueba D4=a, en CloudWatch se
   añaden:
   - Tasa de 5xx del ALB por metric math.
   - `UnHealthyHostCount > 0`.
   - `TargetResponseTime` p95.
   - RDS: `DatabaseConnections` por encima de un umbral por ambiente, calculado en un `local` de
     cada ambiente como `desired_count × 10 × 2` (tareas × tamaño del pool, con margen para
     despliegues), `CPUUtilization > 80 %` y `FreeStorageSpace < 2 GiB`.

   `alarm_actions` sería una variable (por defecto `[]`, sin crear SNS) y las alarmas de conteo
   usarían `treat_missing_data = "notBreaching"`.
6. **Detectar la degradación antes que el usuario:** el burn rate rápido avisa en minutos con
   pocas peticiones fallidas. Las alertas de causa (pool, `up`, readiness y circuit breaker de ECS)
   saltan antes del primer 5xx. Como prueba sintética, el smoke test se puede ejecutar periódicamente
   contra el entorno; se documenta como propuesta (CloudWatch Synthetics o un job programado).

Descartado:
- Puerto de gestión separado: rompe `smoke-test.sh` y los healthchecks (003).
- Micrometer Tracing / OTel: añade dependencias, colector y backend de trazas. El request id cubre
  el requisito de correlación.
- Aceptar `X-Request-Id` sin validar: permite inyección en los logs.

## Decisiones del gate de change

Versión recortada propuesta por el orquestador: D1a, **D2b** (solo archivos validados con
`promtool`, sin servicio en Compose), D3a, D4a, D5a, **D6b** (solo skill `validate`) y
`smoke-test.sh` sin cambios.

| # | Decisión | Opciones | Recomendación |
|---|---|---|---|
| D1 | Exposición de `/actuator/prometheus` | a) mismo puerto 8080; nginx sigue devolviendo 404; Compose solo en `127.0.0.1`; en ECS solo el SG del frontend llega al 8080; b) `management.server.port` aparte | **a**: b rompe los healthchecks y el smoke test (ya descartado en la 003). El riesgo residual (el contenedor de nginx puede leer las métricas) es bajo porque no contienen datos personales |
| D2 | Prometheus local | a) servicio `prometheus` en el perfil `observability` de Compose (imagen por digest, `read_only`, no root, `cap_drop`, `tmpfs` para la TSDB, `127.0.0.1:9090`, red `web`) + `promtool check`/`test`; b) solo archivos validados con `promtool`; c) nada | **a**: demuestra en vivo el target `up` y las reglas cargadas sin cambiar el `up` por defecto ni la CI. b si se quiere el mínimo |
| D3 | Formato de logs del backend | a) texto con `requestId` en el patrón (sin dependencias, legible con `docker compose logs`, Logs Insights usa `parse`); b) JSON con `JsonEncoder` de Logback 1.5 (sin dependencias nuevas, `logback-spring.xml`, salida verbosa); c) JSON con `logstash-logback-encoder` (dependencia fuera del BOM, fijada) | **a**: lo más simple, y nginx ya produce JSON. b sería la siguiente mejora |
| D4 | Alarmas en AWS | a) `alarms.tf` en `modules/app` (ALB) y `modules/database` (RDS), más `log_configuration` del proxy de Service Connect, validado en `plan-check`; b) solo documentar | **a**: la guía revisa la IaC y cierra la deuda de los logs de Service Connect. Sin SNS ni correo |
| D5 | Documento | a) `docs/observabilidad.md` (la 006 lo enlaza); b) sección en `infra/README.md` | **a**: mismo patrón que `docs/seguridad.md` |
| D6 | `promtool` en CI | a) paso en el job `security` con imagen fijada; b) solo en la skill `validate` | **a**: evita que una regla rota llegue a `main`. Coste de unos segundos |

## Criterios de aceptación

Con el stack levantado (`docker compose up -d --build --wait`) y el smoke test ejecutado.
`F=http://127.0.0.1:4200`, `B=http://127.0.0.1:8080`, `PROM_IMAGE` es la imagen fijada.

- [x] CA1: métricas.
  - `curl -s $B/actuator/prometheus` contiene `http_server_requests_seconds_bucket{...uri="/neo/...`
    con `le="0.3"`, `hikaricp_connections_active{...pool="parking"`, `hikaricp_connections_pending`,
    `hikaricp_connections_max`, `jvm_memory_used_bytes` y `application="parking-api"`.
  - `curl -s $B/actuator/prometheus | grep -c 'DEV-'` → 0 (sin placas en las etiquetas).
- [x] CA2: exposición mínima.
  - `curl -s -o /dev/null -w '%{http_code}' $F/actuator/prometheus` → 404.
  - El discovery `$B/actuator` lista solo `self`, `health`, `health-path` y `prometheus`;
    `$B/actuator/env` → 404.
  - `docker compose port backend 8080` → `127.0.0.1:8080`.
- [x] CA3: correlación de extremo a extremo.
  - `id=$(curl -s -D - -o /dev/null $F/neo/residentes/pagos | awk 'tolower($1)=="x-request-id:"{print $2}' | tr -d '\r')`
    → 32 hex.
  - `docker compose logs frontend | grep -c "$id"` ≥ 1 y `docker compose logs backend | grep -c "$id"` ≥ 1.
- [x] CA4: id del cliente y validación.
  - Con `-H 'X-Request-Id: prueba-correlacion-0001'`, la respuesta devuelve ese mismo valor y
    aparece en ambos logs.
  - Negativo: un valor con espacios o comillas, o de más de 64 caracteres, se sustituye por uno
    generado y no aparece en ningún log.
- [x] CA5: backend directo y test.
  - `curl -sI $B/neo/residentes/pagos` → `X-Request-Id` con un UUID.
  - `RequestIdFilterTest` cubre: propagar, generar, rechazar un valor inválido y dejar el MDC
    vacío al terminar. `./scripts/verify.sh` → exit 0.
- [x] CA6: log de nginx en JSON.
  - `docker compose logs --no-log-prefix frontend | grep '"request_id"' | tail -1 | jq -e '.request_id and .status and .request_time and .upstream_response_time'`
    → `true`.
  - `docker compose exec frontend nginx -t` → OK.
- [x] CA7: degradación observable.
  - Con `docker compose stop database`, una petición a `$F/neo/residentes/pagos` → 5xx (tras el
    timeout de Hikari, unos 30 s).
  - En el log del backend aparece una línea ERROR con su `requestId`.
  - `http_server_requests_seconds_count{...outcome="SERVER_ERROR"...uri="/neo/residentes/pagos"}`
    incrementa.
  - Al terminar, `docker compose start database` y el smoke test vuelve a pasar.
- [x] CA8: reglas validadas.
  - `docker run --rm -v "$PWD/observability/prometheus:/etc/prometheus:ro,Z" --entrypoint promtool $PROM_IMAGE check config /etc/prometheus/prometheus.yml`
    → `SUCCESS`.
  - `check rules` → `SUCCESS`.
  - `test rules /etc/prometheus/rules.test.yml` → `SUCCESS`. Debe incluir: el burn rate rápido
    salta con un 10 % de errores y no salta con un 0,1 % (negativo); `HikariPendientes` y
    `BackendCaido` saltan.
- [x] CA9 (D2=b): configuración de Prometheus válida — `promtool check config`, `check rules` y
  `test rules` (imagen `prom/prometheus:v3.17.0` fijada por digest) → exit 0, con casos positivos y
  negativos.
- [x] CA10 (D4=a): Terraform.
  - `fmt -check -recursive` y `validate` pasan en `dev`, `prod` y `plan-check`.
  - El `plan` de `plan-check` incluye `aws_cloudwatch_metric_alarm` y la `log_configuration` de
    Service Connect, y su recuento supera los 57 recursos actuales.
  - Trivy `config`, con el gate CRITICAL → exit 0.
- [x] CA11: sin regresión.
  - `validate` en verde: `verify.sh`, Compose, `smoke-test.sh` (sin cambios) → `SMOKE TEST CORRECTO`, actionlint y Terraform.
  - `security-scan` con la imagen del backend reconstruida (cambia `pom.xml`) → Gitleaks sin
    hallazgos; Trivy `fs` e `image` con el gate CRITICAL → exit 0.
  - Las cabeceras y los 404 de la 003 (CA3 y CA6) se mantienen.
- [x] CA12: documentación.
  - `docs/observabilidad.md` contiene:
    - Logs, métricas y alertas mínimas (tabla).
    - SLI/SLO con ventana y error budget.
    - La correlación paso a paso con un ejemplo real de id.
    - Una consulta PromQL del SLI y otra de CloudWatch Logs Insights por `request_id`.
    - Cómo se detecta una degradación antes que el usuario.
    - Las señales para el escenario de incidente, enlazando a la 005 sin escribir el runbook.
  - `docs/seguridad.md` refleja `health,prometheus`.

## Riesgos

| Riesgo | Mitigación |
|---|---|
| `/actuator/prometheus` es legible desde la red `web` o el SG del frontend | Sin datos personales, nginx devuelve 404 y los puertos solo escuchan en `127.0.0.1`. El puerto de gestión queda como evolución |
| Cardinalidad de los histogramas | Solo para `http.server.requests`, con unas 9 plantillas de URI y `maximum-expected-value` |
| Spoofing o inyección en los logs vía `X-Request-Id` | Regex en nginx y en el backend (CA4) |
| SLI del backend ciego cuando el backend está caído | Medición en el borde (ALB), `BackendCaido` y la prueba sintética |
| Objetivos de SLO sin tráfico de referencia | Marcados como iniciales; revisión a los 30 días |
| Volumen de logs en CloudWatch (dos líneas por petición) | Retención de 7 o 30 días; JSON compacto |
| Alarmas sin acciones (`alarm_actions = []`) | Documentado: no notifican hasta configurar SNS |

**No ejecutado (sin cuenta AWS):**
- Las alarmas en CloudWatch.
- Los nombres de las métricas y los logs de Service Connect.
- La consulta de Logs Insights.
- El disparo en vivo de la alerta de burn rate (solo se comprueba con `promtool test`).
