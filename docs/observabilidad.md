# Observabilidad y SLO

Métricas, correlación de peticiones, logs, SLI/SLO, alertas y cómo detectar una degradación antes
que el usuario. Decisiones y evidencia: `spec/features/004-observabilidad/`.

## Señales

| Señal | Dónde | Detalle |
|---|---|---|
| Métricas de la app | `GET /actuator/prometheus` en el puerto 8080 del backend (solo interno; nginx responde 404) | `http_server_requests_seconds` con histograma y bucket exacto de 300 ms; `hikaricp_connections_*` (`pool="parking"`); JVM. Todas llevan `application="parking-api"`. Las rutas se etiquetan por plantilla (`/neo/vehiculos/{placa}`), sin placas |
| Logs del backend | stdout → `docker compose logs backend` / CloudWatch `/ecs/<name>/backend` | Texto con `[requestId]` en cada línea, más una línea por petición a `/neo/*`: método, plantilla, estado y duración. Si hay una excepción no manejada, se registra una línea ERROR con el mismo id |
| Logs de nginx | stdout → CloudWatch `/ecs/<name>/frontend` | JSON: `request_id`, `amzn_trace_id` (ALB), `method`, `uri`, `status`, `request_time`, `upstream_status`, `upstream_response_time`, `upstream_connect_time` |
| Borde en AWS | CloudWatch `AWS/ApplicationELB` | `RequestCount`, `HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count`, `TargetResponseTime`, `UnHealthyHostCount` |
| Base de datos | CloudWatch `AWS/RDS` | `CPUUtilization`, `DatabaseConnections`, `FreeStorageSpace` |
| Proxy de Service Connect | CloudWatch, prefijo `service-connect` en los log groups de cada servicio | Diagnóstico de la conexión frontend → backend |

## Correlación de una petición

1. El ALB agrega `X-Amzn-Trace-Id`, que nginx registra como `amzn_trace_id`.
2. nginx acepta el `X-Request-Id` del cliente si cumple `^[A-Za-z0-9._-]{8,64}$`; si no, genera uno
   (`$request_id`). Lo envía al backend y lo devuelve en la respuesta.
3. El backend (`RequestIdFilter`) valida el id (o genera un UUID en llamadas directas al 8080), lo
   pone en el MDC y lo devuelve en la respuesta.

Seguir una petición en local, con un caso real de la validación:

```bash
curl -sD - -o /dev/null http://127.0.0.1:4200/neo/residentes/pagos | grep -i x-request-id
# X-Request-Id: b39b93d24f08a7d55f09a6fc0fa0886a
docker compose logs backend  | grep b39b93d24f08a7d55f09a6fc0fa0886a
#  INFO [b39b93d24f08a7d55f09a6fc0fa0886a] ... RequestIdFilter : GET /neo/residentes/pagos 200 5ms
docker compose logs frontend | grep b39b93d24f08a7d55f09a6fc0fa0886a
# {"request_id":"b39b93d24f08a7d55f09a6fc0fa0886a","uri":"/neo/residentes/pagos","status":"200","upstream_response_time":"0.006",...}
```

En AWS, con CloudWatch Logs Insights sobre los dos log groups:

```text
fields @timestamp, @logStream, @message
| filter @message like /b39b93d24f08a7d55f09a6fc0fa0886a/
| sort @timestamp asc
```

## SLI y SLO

Ventana móvil de 30 días. Son objetivos iniciales: se revisan cuando haya tráfico real.

| SLI | Definición | SLO | Error budget |
|---|---|---|---|
| Disponibilidad | Peticiones a `/neo/*` sin 5xx ÷ total (los 4xx cuentan como buenas) | 99,5 % | 0,5 % de las peticiones (≈ 3,6 h de caída total al mes) |
| Latencia | Peticiones exitosas a `/neo/*` con duración ≤ 300 ms ÷ exitosas | 95 % | 5 % de peticiones lentas |

Fuentes:

- **Medición oficial en AWS: el ALB.** `(HTTPCode_Target_5XX_Count + HTTPCode_ELB_5XX_Count) / RequestCount`
  y `TargetResponseTime`. Si el backend cae, sus propias métricas desaparecen, pero el ALB sigue
  contando los 502/504. Incluye los estáticos del frontend, así que es una medición algo optimista.
- **Diagnóstico: el backend** (`http_server_requests_seconds`), que se filtra por `uri=~"/neo/.*"`.
  Las métricas de Service Connect (`AWS/ECS`) también sirven de diagnóstico; sus nombres y
  dimensiones están por verificar con una cuenta.

Consultas PromQL:

```promql
# Disponibilidad (30 días)
1 - sum(rate(http_server_requests_seconds_count{uri=~"/neo/.*",status=~"5.."}[30d]))
  / sum(rate(http_server_requests_seconds_count{uri=~"/neo/.*"}[30d]))

# Latencia: fracción de peticiones exitosas <= 300 ms (30 días)
sum(rate(http_server_requests_seconds_bucket{uri=~"/neo/.*",status!~"5..",le="0.3"}[30d]))
  / sum(rate(http_server_requests_seconds_count{uri=~"/neo/.*",status!~"5.."}[30d]))

# p95 de la API (5 minutos)
histogram_quantile(0.95, sum by (le) (rate(http_server_requests_seconds_bucket{uri=~"/neo/.*"}[5m])))
```

## Alertas

Reglas en `observability/prometheus/rules.yml`, probadas con `promtool test rules` (paso 5 de la
skill `validate`). `prometheus.yml` es una configuración de referencia: Prometheus no se despliega
en Compose.

| Alerta | Condición | Severidad |
|---|---|---|
| `DisponibilidadBurnRateRapido` | Tasa de error > 7,2 % (14,4 × budget) en 1h y en 5m | page |
| `DisponibilidadBurnRateLento` | Tasa de error > 3 % (6 × budget) en 6h y en 30m | ticket |
| `LatenciaBurnRateRapido` / `Lento` | Peticiones lentas > 72 % / > 30 %, mismas ventanas | page / ticket |
| `LatenciaP95Alta` | p95 > 300 ms durante 10m | ticket |
| `BackendCaido` | `up == 0` durante 1m | page |
| `HikariPendientes` | Peticiones esperando conexión durante 2m | ticket |
| `HikariSaturado` | Pool por encima del 90 % durante 5m | ticket |
| `HikariTimeouts` | Algún timeout al obtener conexión en 5m | page |

Con un burn rate de 14,4, un error sostenido agota el 2 % del budget mensual en una hora. Con 6,
agota el 5 % en seis horas.

En AWS (Terraform, sin SNS: `alarm_actions` vacío por defecto):

| Alarma | Condición |
|---|---|
| `<name>-alb-5xx-rate` | 5xx del ALB (target + ELB) > 1 % en 2 de 3 periodos de 5 min |
| `<name>-alb-unhealthy-hosts` | `UnHealthyHostCount > 0` durante 2 min |
| `<name>-alb-latency-p95` | p95 de `TargetResponseTime` > 300 ms durante 10 min |
| `<name>-rds-cpu` | CPU > 80 % durante 15 min |
| `<name>-rds-connections` | Conexiones > tareas × 10 × 2 (pool de Hikari y despliegue al 200 %) |
| `<name>-rds-free-storage` | Menos de 2 GiB libres |

Para recibir avisos, pasar `-var 'alarm_actions=["<arn-del-tema-sns>"]'`.

## Detectar una degradación antes que el usuario

- **Alertas de causa:** `HikariPendientes`, `HikariSaturado` y la alarma de conexiones de RDS saltan
  cuando el pool se satura, antes de que aparezcan los 5xx.
- **Burn rate rápido:** avisa en minutos ante un aumento de errores, sin esperar a que se agote el
  budget. El lento detecta degradaciones sostenidas pequeñas.
- **Healthchecks:** la readiness (Compose y ECS) y el health check del ALB sacan de servicio una
  tarea enferma, y el circuit breaker de ECS revierte un despliegue que no queda sano. Las alarmas
  de 5xx y p95 del ALB revierten además un despliegue con tareas sanas que da errores.
- **Prueba sintética:** la verificación de solo lectura de [`cd.md`](cd.md#pasos) (página y
  `GET /neo/residentes/pagos`) se puede programar periódicamente contra cada ambiente, por ejemplo
  con CloudWatch Synthetics (propuesta, no implementada). `scripts/smoke-test.sh` no sirve para eso:
  escribe datos y usa `/actuator`, que nginx no expone.

Prueba real en local: con PostgreSQL detenido (`docker compose stop database`), una petición
devolvió 500 a los 30 s (timeout del pool). El mismo `requestId` apareció en dos líneas ERROR del
backend, el contador `outcome="SERVER_ERROR"` subió de 0 a 1 y `hikaricp_connections_timeout_total`
llegó a 1, lo que dispararía `HikariTimeouts` y, con tráfico sostenido, `DisponibilidadBurnRateRapido`.

## Escenario de incidente

Para el incidente de la prueba (tras un despliegue, errores parciales, más latencia y un crecimiento
repentino de conexiones en PostgreSQL), estas son las señales en el orden en que deberían aparecer:

1. `HikariPendientes` y `<name>-rds-connections`: el pool se agota y las conexiones crecen, antes
   de los errores.
2. `HikariTimeouts`, `LatenciaP95Alta` y `<name>-alb-latency-p95`: las peticiones esperan conexión
   hasta el timeout de 30 s.
3. `DisponibilidadBurnRateRapido` y `<name>-alb-5xx-rate`: los timeouts se convierten en 5xx.
   La alarma de 5xx dispara el rollback automático del despliegue en ECS.

Para correlacionar: `upstream_status` y `upstream_response_time` en el log de nginx, y las líneas
ERROR del backend con el mismo `request_id`. El triage, la contención, la comunicación y el
postmortem están en [`runbook.md`](runbook.md#4-incidente-errores-parciales-y-conexiones-en-aumento-tras-un-despliegue).

## Límites conocidos

- Sin trazas distribuidas (Micrometer Tracing, OpenTelemetry o X-Ray): la correlación se hace por
  `X-Request-Id`.
- Sin Grafana ni dashboards; solo consultas PromQL y de Logs Insights.
- Sin `promtool` en CI: una regla rota se detecta con la skill `validate`, no en el pipeline.
- El digest de `prom/prometheus` de la skill no lo actualiza Dependabot.
- El log de nginx registra la `uri` real, que en `/neo/vehiculos/{placa}` incluye la placa.
- Los objetivos del SLO son iniciales. Las alarmas y los logs de Service Connect no se han probado
  en una cuenta real.
