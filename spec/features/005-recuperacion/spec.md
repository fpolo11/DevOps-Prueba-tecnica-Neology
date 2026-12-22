# 005 - Recuperación, rollback e incidente

- **Estado:** Implementada
- **Requisito:** PRUEBA_TECNICA.md § 6 Recuperación y § 7 Incidente (10 pts), entregable "Runbook de
  despliegue, rollback, respaldo, restauración e incidente"; GUIA_EVALUACION.md § 6 ("¿Cuál es el
  rollback y cuánto tarda?", "¿Qué RPO y RTO propone y cómo los comprobó?") y § 7 (incidente simulado)

## Contexto y problema

Verificado en el código:

- **Local:** PostgreSQL 16 (`postgres:16-alpine` por digest) con el volumen `parking_postgres_data`
  en la red interna `data`. No existe ningún script de backup ni de restauración, ni directorio
  ignorado por git para guardar dumps. El esquema son dos tablas (`vehicles`, `parking_stays`).
- **RDS** (`modules/database`): backups automáticos con retención de 7 (dev) o 14 días (prod), lo que
  habilita PITR; ventana `03:00-04:00`; Multi-AZ, `deletion_protection` y snapshot final solo en
  prod. `delete_automated_backups` no está definido (por defecto `true`): si se borra la instancia,
  se pierden los backups automáticos y el PITR. No hay copia a otra región.
- **Aplicación** (`modules/app`): ECR con tags `IMMUTABLE` y retención de 20 imágenes; ECS con
  `deployment_circuit_breaker { rollback = true }` en los dos servicios. El circuit breaker solo
  revierte si las tareas no quedan sanas; **no** cubre el escenario del § 7 (tareas sanas que
  devuelven errores parciales). Las alarmas del ALB de la 004 existen, pero no están conectadas al
  despliegue.
- **CI:** publica en GHCR `sha-<7>` (y `X.Y.Z` en tags), sin `latest`; Compose acepta
  `BACKEND_IMAGE`/`FRONTEND_IMAGE`. `infra/README.md` describe el rollback como "aplicar el tag
  anterior", sin procedimiento ni tiempos.
- **Esquema:** `ddl-auto: update` sin migraciones (deuda del roadmap): Hibernate añade columnas y
  tablas, nunca las borra, y no hay forma de revertir un cambio de esquema.
- No hay RPO/RTO, runbook de incidente ni procedimiento de restauración. `docs/observabilidad.md`
  no tiene todavía la sección del escenario de incidente que prometía el CA12 de la 004.

## Objetivo

Que la restauración de PostgreSQL esté probada en local con tiempos medidos, que RPO/RTO por
ambiente se apoyen en esa medición y en la configuración de RDS, y que exista un runbook único de
respaldo, restauración, rollback e incidente que use las señales de la 004.

## Alcance

- **Incluye:**
  - `scripts/backup-db.sh` y `scripts/restore-db.sh` (diseño 1-2), con las funciones comunes en
    `scripts/lib/db.sh` para que los dos calculen el manifiesto igual; `backups/` en `.gitignore`.
  - Terraform (D4): `delete_automated_backups` en RDS y alarmas de despliegue con rollback en ECS.
  - `docs/runbook.md` (D5): respaldo, restauración, RPO/RTO, rollback (aplicación, configuración,
    esquema e infraestructura) e incidente del § 7 con plantilla de postmortem.
  - Enlaces desde `docs/observabilidad.md` (D7) e `infra/README.md` (sección de despliegue).
- **No incluye:**
  - Cambios en `docker-compose.yml`, en las imágenes, en `smoke-test.sh` o en `ci.yml`.
  - Migraciones versionadas (Flyway): siguen como deuda; solo se documenta el riesgo.
  - Backup lógico programado en AWS (tarea ECS con `pg_dump` a S3), AWS Backup, copia de backups
    a otra región: se documentan como evolución.
  - Programación local (cron) y rotación de dumps (D6), salvo como propuesta en el runbook.
  - Restauración *in situ* automatizada (D3): se documenta con comandos.
  - Simulacro del incidente en local, herramientas de backup de terceros (pgBackRest, Barman),
    Kubernetes, CD implementado (006) y cambios de lógica de negocio.

## Diseño

1. **Backup** (`scripts/backup-db.sh`, D1):
   - `docker compose exec -T database sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc'`:
     usa el socket local del contenedor y sus propias variables, así que el script no lee `.env` ni
     maneja contraseñas. El `initdb` de la imagen oficial deja `local all all trust`; si un volumen
     tuviera otra configuración, el script falla con el error de `psql` y nunca pide la contraseña.
     Siempre `exec -T`: con TTY el dump binario se corrompe. `database` no tiene `read_only`, y
     `pg_dump` escribe por stdout. El `pg_dump` es el del mismo digest que el servidor (16).
   - Escribe en `${BACKUP_DIR:-backups}/parking-<UTC>.dump.tmp` con `umask 077`, y solo si termina
     bien lo renombra a `.dump`; un `trap` borra el `.tmp` si falla (nunca queda un dump parcial).
   - Manifiesto `.manifest`: por tabla, `count(*)` y `md5(string_agg(t::text, '|' ORDER BY t::text))`,
     calculado antes y después del dump. Si coinciden, el dump refleja ese estado; si no (hubo
     escrituras), se marca `no verificable` y se avisa, sin fallar.
   - `parking-<UTC>.sha256` (formato `sha256sum -c`, rutas relativas) del dump y del manifiesto.
   - `trap` en `EXIT` y `exit` en `INT`/`TERM`: una interrupción tampoco deja archivos.
   - Imprime ruta, tamaño y duración. `set -euo pipefail`, sin `set -x`; exit ≠ 0 ante cualquier fallo.
2. **Restauración** (`scripts/restore-db.sh <dump>`, D2):
   - Primero, y en el host, valida el destino `${RESTORE_DB:-parking_restore}` con la lista blanca
     `^parking_restore[a-z0-9_]{0,40}$` (rechaza `parking`, `postgres`, `template*` e inyección).
     Después comprueba que existen el dump, el `.manifest` y el `.sha256`, que el destino no
     coincide con `$POSTGRES_DB` del contenedor, `sha256sum -c` y `pg_restore --list`. El nombre se
     pasa con `exec -e`, nunca interpolado en `sh -c`.
   - `dropdb --if-exists --force` + `createdb` del destino, y `pg_restore --exit-on-error --no-owner
     --single-transaction` por stdin. Un dump leído por stdin solo se restaura completo y en orden
     (sin selección ni `-j`). `--list` no detecta un dump truncado: ese fallo llega en la
     restauración, y entonces el script borra el destino.
   - Calcula el manifiesto del destino y lo compara con el `.manifest` (si es verificable). Si
     difiere, exit ≠ 0. Imprime la duración. Con `KEEP_RESTORE=0` (por defecto `1`) borra el destino
     al terminar.
3. **RPO/RTO** (objetivos; el RTO local se respalda con la medición del CA4):

   | Ambiente | Escenario | RPO | RTO | Mecanismo |
   |---|---|---|---|---|
   | Local | Pérdida o corrupción del volumen | Intervalo entre backups (24 h con cron diario propuesto) | Minutos: restauración medida + arranque del stack | `backup-db.sh` / `restore-db.sh` |
   | dev | Corrupción o borrado de datos | ≤ 24 h (PITR técnico ≈ 5 min) | ≤ 4 h | PITR (7 días), sin Multi-AZ |
   | prod | Fallo de la instancia o de la AZ | 0 | ≤ 5 min | Failover Multi-AZ |
   | prod | Corrupción o borrado de datos | ≤ 5 min | ≤ 1 h | PITR (14 días) a una instancia nueva |
   | prod | Despliegue defectuoso | 0 | ≤ 15 min | Alarmas de despliegue con rollback / tag `sha-*` anterior |
   | prod | Pérdida de la región | No cubierto | No cubierto | Evolución: copia de backups a otra región |

4. **Rollback:**
   - **Aplicación:** volver al tag `sha-*` anterior (inmutable en GHCR y ECR). Local:
     `docker image inspect <tag>` y después
     `BACKEND_IMAGE=<tag> docker compose up -d --no-build --no-deps --wait backend` y
     `docker compose restart frontend` (nginx resuelve `backend` al arrancar, R10). La variable debe
     seguir definida hasta la corrección: un `up` posterior sin ella vuelve a la versión defectuosa.
     AWS:
     `terraform apply -var image_tag=sha-<anterior>` (sin drift) o, si urge,
     `aws ecs update-service --task-definition <family>:<rev-anterior>` y reconciliar después.
   - **Automático en ECS (D4):** bloque `alarms` en `aws_ecs_service` con `<name>-alb-5xx-rate` y
     `<name>-alb-latency-p95`, `enable` y `rollback = true`, para cubrir el caso que el circuit breaker
     no detecta. El runbook documenta que tarda al menos 10 min (2 periodos de 5 min) y que, al ser
     alarmas del ALB entero, pueden revertir el frontend o un hotfix desplegado durante un incidente.
   - **Configuración:** variables de la task definition y de Terraform → `git revert` + `plan` +
     `apply`, o revisión anterior de la task definition; secretos según `docs/seguridad.md`;
     `nginx.conf` viaja en la imagen y se revierte con ella. Local: `.env` + recrear el servicio.
   - **Esquema y datos:** con `ddl-auto: update`, un despliegue solo puede añadir; el rollback de la
     aplicación es seguro si el cambio fue aditivo y nullable. Regla: cambios *expand/contract* y un
     backup (local) o snapshot manual de RDS antes de cualquier despliegue que toque entidades. Los
     datos se recuperan con PITR a una instancia nueva; el corte (renombrado, secreto gestionado y
     reconciliación del estado de Terraform) se documenta como no ejecutado.
   - **Infraestructura:** `git revert` del cambio + `plan` revisado (ningún `destroy` inesperado) +
     `apply`; protecciones existentes: `deletion_protection` de RDS y ALB en prod, snapshot final y
     estado en S3 con bloqueo.
5. **Runbook del incidente** (escenario literal del § 7: "Después de un despliegue, el frontend
   responde, pero una parte de las solicitudes al backend devuelve error y la latencia aumenta.
   PostgreSQL reporta un crecimiento repentino de conexiones."). Secciones:
   - **Detección:** `DisponibilidadBurnRateRapido`, `LatenciaP95Alta`, `HikariPendientes`,
     `HikariTimeouts`, `<name>-alb-5xx-rate`, `<name>-alb-latency-p95`, `<name>-rds-connections`
     (enlazadas a `docs/observabilidad.md`, sin duplicar umbrales).
   - **Señales y triage:** eventos del despliegue ECS (tareas viejas y nuevas a la vez: hasta
     2 × pool), `DatabaseConnections` frente a `max_connections`, `pg_stat_activity` por `state`
     (`idle in transaction` sugiere fuga), `upstream_status`/`upstream_response_time` en el log de
     nginx, líneas ERROR del backend por `requestId`.
   - **Hipótesis:** fuga de conexiones o pool mayor en la versión nueva; consulta lenta o bloqueo
     tras un cambio de esquema de `ddl-auto`; solapamiento del despliegue al 200 % cerca del límite;
     reintentos que amplifican la carga; conflicto de bloqueo optimista conocido (500).
   - **Contención:** criterio de rollback: si el inicio coincide con el despliegue y salta el burn
     rate rápido o la alarma de 5xx, se revierte primero y se diagnostica después. No escalar el
     backend (cada tarea suma un pool). Terminar sesiones `idle in transaction` solo con evidencia.
   - **Comunicación:** aviso inicial (impacto, alcance, siguiente actualización), actualizaciones a
     cadencia fija, cierre; registro cronológico de decisiones.
   - **Recuperación y verificación:** conexiones y SLI vuelven a la línea base, `smoke-test.sh` contra
     el ambiente, sin alertas activas.
   - **Postmortem sin culpables:** plantilla (resumen, impacto, cronología, causa raíz, qué
     funcionó, acciones con responsable y fecha). **Preventivas:** alarmas de despliegue (D4), canary
     o blue/green (006), Flyway, `statement_timeout`/`idle_in_transaction_session_timeout`, RDS Proxy.

Descartado:
- Copia del volumen (`tar` de `parking_postgres_data`): exige parar PostgreSQL y no es portable entre
  versiones.
- `pg_dumpall`: el único rol lo crea la imagen desde el entorno; no aporta nada.
- Restaurar sobre `parking` en la prueba: destruiría los datos del usuario.

## Decisiones del gate de change

Versión recortada elegida: D1a, D2a, D3b, D4a, D5a, D6b, D7b. Con D7b, la 005 cierra el hueco del
CA12 de la 004: `docs/observabilidad.md` gana la sección "Escenario de incidente" con las señales
y el enlace al runbook. Los objetivos de RPO/RTO del runbook son iniciales y se revisan con tráfico
real.

| # | Decisión | Opciones | Recomendación |
|---|---|---|---|
| D1 | Formato del backup local | a) `pg_dump -Fc` vía `docker compose exec` a `backups/` (ignorado, 0600) con manifiesto y `.sha256`; b) SQL plano; c) copia del volumen | **a**: comprimido, restaurable selectivamente, verificable con `pg_restore --list` y sin parar la base |
| D2 | Destino de la restauración de prueba | a) base `parking_restore` en el mismo contenedor; b) contenedor efímero del mismo digest con `--network none` y `tmpfs` | **a**: lo más simple y nunca toca `parking`. b simula mejor la pérdida de la instancia, a cambio de más código |
| D3 | Restauración *in situ* (recuperación real local) | a) opción `--in-place` que exige el backend detenido y `CONFIRM=<db>`; b) solo comandos documentados en el runbook | **b**: es destructiva y no se puede probar sin arriesgar los datos; usa el mismo `pg_restore` ya probado |
| D4 | Terraform | a) `delete_automated_backups = !var.deletion_protection` en RDS y bloque `alarms` (5xx y p95 del ALB, `rollback = true`) en los dos servicios ECS; b) solo documentar | **a**: dos cambios pequeños, sin recursos nuevos, que cubren el hueco del circuit breaker en el escenario del § 7 y conservan el PITR en prod |
| D5 | Documento | a) `docs/runbook.md` único; b) `docs/recuperacion.md` + `docs/incidente.md` | **a**: coincide con el entregable "runbook"; el despliegue enlaza a `infra/README.md` |
| D6 | Rotación de dumps locales | a) `BACKUP_KEEP` (por defecto 7) tras un backup correcto; b) sin rotación, propuesta de cron + rotación en el runbook | **b**: mantiene el script mínimo |
| D7 | Enlace desde las alertas | a) cambiar la anotación `runbook` de `rules.yml` al runbook (requiere `promtool` de nuevo); b) solo una sección "Escenario de incidente" en `docs/observabilidad.md` que enlaza al runbook | **b**: cierra el hueco del CA12 de la 004 sin tocar reglas |

## Criterios de aceptación

Con el stack levantado (`docker compose up -d --build --wait`). `psql_q <db> "<sql>"` abrevia
`docker compose exec -T database sh -c 'psql -U "$POSTGRES_USER" -d <db> -tAc "<sql>"'` (socket local,
sin contraseña en el host). Ningún paso usa `down -v` ni modifica `parking` salvo a través de la API.

- [x] CA1: backup.
  - `./scripts/smoke-test.sh` (placa P1) y `./scripts/backup-db.sh` → exit 0; imprime ruta, tamaño
    y duración; el manifiesto es verificable.
  - `stat -c %a backups backups/*` → `700` y `600`; `(cd backups && sha256sum -c *.sha256)` → OK.
  - `git check-ignore -q backups/<dump>` → 0 y
    `git status --porcelain --untracked-files=all | grep -c '^?? backups/'` → 0.
- [x] CA2: restauración y punto en el tiempo.
  - `./scripts/smoke-test.sh` otra vez tras `sleep 1` (placa P2, tomada de su última línea), después `./scripts/restore-db.sh backups/<dump>`
    → exit 0, "manifiesto OK" y duración.
  - `psql_q parking_restore "select count(*) from vehicles where plate='<P1>'"` → 1; con `<P2>` → 0.
- [x] CA3: integridad sin escrituras: tras un nuevo backup sin tráfico, el manifiesto de
  `parking_restore` y el de `parking` (misma consulta) son idénticos (`diff` vacío).
- [x] CA4: tiempos medidos: duración de backup y restauración y tamaño del dump registrados en la
  evidencia y usados en la fila "Local" de RPO/RTO del runbook.
- [x] CA5: negativos de restauración (cada uno exit ≠ 0, `parking` intacto: mismo manifiesto antes
  y después, y `parking_restore` sin datos parciales). Las copias alteradas van a un directorio
  aparte con los mismos nombres.
  - Sin argumento, archivo inexistente y `.manifest` ausente.
  - Dump corrupto (bytes alterados con `dd conv=notrunc` sobre una copia) con su `.sha256` original
    → falla en la suma.
  - Dump truncado con `.sha256` regenerado → falla en `pg_restore --list` (truncado grande) o en la
    restauración (truncado leve), y el destino queda borrado.
  - Manifiesto alterado → falla la comparación.
  - `RESTORE_DB=parking`, `RESTORE_DB=postgres` y `RESTORE_DB='parking_restore;rm'` → rechazados
    antes de ejecutar nada.
  - Manifiesto `no verificable` → exit 0 con aviso, sin comparar.
- [x] CA6: negativos de backup, sin ningún `.dump` ni `.tmp` nuevo en `backups/`:
  - Con `docker compose stop database`, `./scripts/backup-db.sh` → exit ≠ 0. Después,
    `docker compose up -d --wait database` y el smoke test pasa.
  - `BACKUP_DIR` no escribible → exit ≠ 0.
  - Interrupción con `INT` durante el backup → sin archivos parciales.
- [x] CA7: rollback de aplicación en local.
  - `docker tag parking-backend:local parking-backend:rollback`; con `time`,
    `BACKEND_IMAGE=parking-backend:rollback docker compose up -d --no-build --no-deps --wait backend` +
    `docker compose restart frontend` → `SMOKE TEST CORRECTO`; duración registrada.
  - Negativo: `BACKEND_IMAGE=parking-backend:noexiste docker compose up -d --no-build --no-deps --pull never backend`
    → exit ≠ 0 y el backend anterior sigue `healthy`.
  - Se vuelve a `parking-backend:local` y el smoke test pasa.
- [x] CA8: secretos: `grep -nE 'POSTGRES_PASSWORD|\.env\b|set -x|compose config'` sobre los dos
  scripts y `scripts/lib/db.sh` → sin coincidencias (comentarios incluidos); `bash -n` → exit 0.
- [x] CA9 (D4=a): Terraform.
  - `fmt -check -recursive` y `validate` en `dev`, `prod` y `plan-check`.
  - El `plan` de `plan-check` sigue en `63 to add` y muestra el bloque `alarms` con
    `rollback = true` en `aws_ecs_service.backend` y `.frontend`.
  - `plan -var db_deletion_protection=true` en `plan-check` → `delete_automated_backups = false`
    (sin la variable, `true`).
  - Trivy `config` con el gate CRITICAL → exit 0.
- [x] CA10: documentación.
  - `docs/runbook.md` contiene: respaldo, restauración (local probada y PITR de RDS documentado),
    tabla RPO/RTO con lo medido, rollback de aplicación, configuración, esquema e infraestructura con
    tiempos, y el incidente del § 7 con detección, triage, hipótesis, contención con criterio de
    rollback, comunicación, recuperación, verificación, preventivas y plantilla de postmortem.
  - `docs/observabilidad.md` (sección de incidente) e `infra/README.md` enlazan al runbook.
- [x] CA11: sin regresión: `validate` en verde (`verify.sh`, Compose, `SMOKE TEST CORRECTO`,
  actionlint, Terraform y `promtool`); Gitleaks sin hallazgos.

## Riesgos

| Riesgo | Mitigación |
|---|---|
| Los dumps contienen placas (dato personal) | `umask 077`, `backups/` ignorado por git; en AWS, backups cifrados de RDS |
| Manifiesto no verificable con escrituras durante el dump | Se marca y se avisa; la verificación estricta se hace sin tráfico (CA3) |
| Tiempos locales con pocos datos no extrapolan a prod | El RTO de prod se basa en PITR y Multi-AZ; la medición local solo respalda el procedimiento |
| Rollback de aplicación tras un cambio de esquema no aditivo | Regla expand/contract y snapshot previo; Flyway sigue en la deuda |
| Las alarmas de despliegue pueden revertir por un pico ajeno al despliegue, o revertir el frontend por un fallo del backend | Usan las mismas alarmas ya calibradas (2 de 3 periodos); el runbook explica cómo desplegar un hotfix durante un incidente; se revisa el umbral con tráfico real |
| Rollback local que no persiste | El runbook indica mantener `BACKEND_IMAGE` definida hasta la corrección |
| El backend recreado deja al frontend con la IP antigua | `docker compose restart frontend` en el procedimiento (R10) |
| Sin copia en otra región | Documentado como no cubierto y como evolución |

**No ejecutado (sin cuenta AWS):**
- PITR, snapshot manual, failover Multi-AZ y el corte a una instancia restaurada.
- Rollback en ECS (circuit breaker y alarmas de despliegue) y `update-service`.
- El efecto real de `delete_automated_backups` al borrar una instancia.
