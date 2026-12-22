# Runbook: respaldo, restauración, rollback e incidente

Procedimientos operativos de la aplicación de estacionamiento. Las señales y los umbrales están en
[`observabilidad.md`](observabilidad.md), los secretos en [`seguridad.md`](seguridad.md) y el
despliegue en AWS en [`infra/README.md`](../infra/README.md#despliegue-documentado-no-ejecutado).

Cada procedimiento indica si está **probado** (en local, con el tiempo medido) o solo
**documentado** (requiere una cuenta AWS, que no ha estado disponible).

Regla general en local: nunca `docker compose down -v` ni `docker volume rm`. Borran el volumen de
PostgreSQL y todos los datos.

## 1. Respaldo y restauración

### Local (probado)

| Paso | Comando | Resultado medido |
|---|---|---|
| Backup | `./scripts/backup-db.sh` | 2,0-2,2 s con 2 tablas y unas 35 filas; dump de 8 KB |
| Comprobar el backup | `(cd backups && sha256sum -c parking-<UTC>.sha256)` | Sumas correctas |
| Restauración de prueba | `./scripts/restore-db.sh backups/parking-<UTC>.dump` | 1,8-2,1 s, "manifiesto OK" |

- **Backup.** `pg_dump -Fc` se ejecuta dentro del contenedor `database`, por su socket local, sin
  contraseñas en el host. Genera tres archivos en `backups/`, ignorado por git y con permisos 700:
  - `.dump`;
  - `.manifest`, con filas y md5 por tabla, calculado antes y después del dump;
  - `.sha256`.

  Si hubo escrituras durante el dump, el manifiesto se marca `no verificable` y el script avisa.
  Si falla o se interrumpe, no deja archivos parciales.
- **Restauración de prueba.** Va siempre a una base aparte (`parking_restore` por defecto, o
  `RESTORE_DB=parking_restore_<sufijo>`) y nunca a la de la aplicación. En orden:
  1. valida el nombre del destino;
  2. comprueba la suma sha256;
  3. comprueba que `pg_restore` puede leer el dump;
  4. restaura en una sola transacción;
  5. compara el resultado con el manifiesto.

  Si algo falla, borra el destino. Con `KEEP_RESTORE=0`, también lo borra al terminar.
- **Limitación.** El dump se lee por stdin, así que se restaura completo y en orden. No admite
  restauración selectiva ni `pg_restore -j`. Para eso, copiar el dump al contenedor y usar
  `pg_restore` sobre el archivo.
- **Programación (propuesta, no implementada).** Cron diario en el host (`0 2 * * *
  cd <repo> && ./scripts/backup-db.sh`) y rotación de los últimos 7 dumps. Una copia fuera de la
  máquina, cifrada, reduce el riesgo de perder el disco.

### Recuperación real en local (documentado)

La restauración de prueba no toca `parking`. Para recuperar de verdad, se cambia de nombre la base
en lugar de sobrescribirla, así el paso se puede revertir:

```bash
docker compose stop frontend backend                   # sin conexiones a la base
./scripts/backup-db.sh                                 # copia del estado actual, aunque esté dañado
./scripts/restore-db.sh backups/parking-<UTC>.dump     # restaura y verifica en parking_restore
docker compose exec -T database sh -c 'psql -U "$POSTGRES_USER" -d postgres -v ON_ERROR_STOP=1 -c "
  ALTER DATABASE parking RENAME TO parking_old;
  ALTER DATABASE parking_restore RENAME TO parking;"'
docker compose up -d --wait backend frontend
./scripts/smoke-test.sh
```

Para deshacer, se invierten los nombres. `parking_old` se borra solo cuando la aplicación esté
verificada. Este procedimiento asume que `POSTGRES_DB` es `parking`.

### AWS (documentado, no ejecutado)

Las protecciones que hay en RDS:
- **Backups automáticos con PITR:** retención de 7 días en dev y 14 en prod.
- **Multi-AZ:** solo en prod.
- **Protecciones de borrado en prod:** `deletion_protection`, snapshot final y
  `delete_automated_backups = false`, con lo que los backups y el PITR sobreviven al borrado de la
  instancia.
- **Cifrado en reposo** (`storage_encrypted`), también en snapshots y backups.

| Situación | Procedimiento |
|---|---|
| Antes de un despliegue que toca entidades | `aws rds create-db-snapshot --db-instance-identifier <name> --db-snapshot-identifier <name>-pre-<sha>` |
| Datos borrados o corruptos | `aws rds restore-db-instance-to-point-in-time --source-db-instance-identifier <name> --target-db-instance-identifier <name>-pitr --restore-time <UTC-antes-del-daño>` en las mismas subredes y SG; verificar con `psql` desde una tarea; después hacer el corte |
| Fallo de instancia o de AZ (prod) | Failover automático de Multi-AZ; el endpoint DNS no cambia |

El corte a la instancia restaurada tiene tres pasos:
1. Parar el backend (`desired_count = 0`).
2. Cambiar el nombre de las instancias, o apuntar el endpoint a la nueva.
3. Comprobar que la instancia restaurada tiene la contraseña gestionada en Secrets Manager y
   reconciliar el estado de Terraform (`terraform import` o `state mv`).

Ninguno de estos pasos se ha ejecutado.

## 2. RPO y RTO

Son objetivos iniciales, que se revisan con tráfico real. RPO es cuántos datos se pueden perder y
RTO cuánto tarda el servicio en volver.

| Ambiente | Escenario | RPO | RTO | Mecanismo | Comprobado |
|---|---|---|---|---|---|
| Local | Pérdida o corrupción del volumen | Intervalo entre backups (24 h con el cron propuesto) | < 5 min: restauración en 2 s más el arranque del stack (~1 min) | `backup-db.sh` / `restore-db.sh` | Sí, con tiempos medidos (sección 1) |
| Local | Despliegue defectuoso | 0 | ~1 min (58 s medidos) | Imagen anterior con `BACKEND_IMAGE` | Sí (sección 3) |
| dev | Corrupción o borrado de datos | ≤ 24 h (PITR técnico ≈ 5 min) | ≤ 4 h | PITR (7 días), sin Multi-AZ | No |
| prod | Fallo de la instancia o de la AZ | 0 | ≤ 5 min | Failover Multi-AZ | No |
| prod | Corrupción o borrado de datos | ≤ 5 min | ≤ 1 h | PITR (14 días) a una instancia nueva | No |
| prod | Despliegue defectuoso | 0 | ≤ 15 min | Rollback por alarmas de ECS o tag anterior | No |
| prod | Pérdida de la región | No cubierto | No cubierto | Evolución: copia de backups a otra región | No |

En local, la restauración sobre unas 35 filas no se puede extrapolar a prod. Lo que demuestra es
que el procedimiento funciona y es verificable. El RTO de prod se apoya en PITR y Multi-AZ, que
dependen del tamaño de la base y no se han medido.

## 3. Rollback

### Criterios

Se revierte primero y se diagnostica después cuando:
- el problema empieza durante un despliegue o poco después; y
- salta `DisponibilidadBurnRateRapido`, `<name>-alb-5xx-rate` o `<name>-alb-latency-p95`, o falla
  la verificación de solo lectura contra el ambiente ([`cd.md`](cd.md#pasos), paso 6).

No se revierte cuando el problema ya existía antes del despliegue o es externo, como una caída de
RDS. Un rollback no arregla eso y añade otro cambio.

### Aplicación

Las imágenes son inmutables: tags `sha-<7>` en GHCR y ECR, sin `latest`. Volver atrás consiste en
desplegar el tag anterior.

**Local (probado: 58,2 s hasta que el backend está sano y el smoke test pasa):**

```bash
docker image inspect parking-backend:<tag-anterior> > /dev/null  # comprobar que la imagen existe
BACKEND_IMAGE=parking-backend:<tag-anterior> docker compose up -d --no-build --no-deps --wait backend
docker compose restart frontend   # nginx resuelve "backend" al arrancar (R10 de seguridad.md)
./scripts/smoke-test.sh
```

- Con un tag inexistente, Compose falla con `No such image` y el backend anterior sigue `healthy`
  (probado).
- El rollback dura mientras `BACKEND_IMAGE` siga definida. Un `docker compose up` posterior sin la
  variable vuelve a la versión defectuosa. Hay que fijarla en el entorno hasta la corrección.
  Para el frontend se usa `FRONTEND_IMAGE`.

**AWS (documentado):**
- **Automático:**
  - El circuit breaker revierte si las tareas nuevas no quedan sanas.
  - Las alarmas de despliegue (`<name>-alb-5xx-rate` y `<name>-alb-latency-p95`, bloque `alarms`
    de los servicios ECS) revierten también un despliegue con tareas sanas que da errores o
    latencia.
  - Las alarmas necesitan 2 periodos de 5 min, así que el rollback automático tarda al menos
    10 min.
- **Manual con Terraform**, sin drift: `terraform apply -var image_tag=sha-<anterior>`. Tarda un
  plan más un despliegue de ECS, unos 5-10 min.
- **Manual urgente:** `aws ecs update-service --cluster <cluster> --service backend
  --task-definition <family>:<revisión-anterior>`. Después hay que reconciliar con Terraform.
- **Riesgos:**
  - Las alarmas son del ALB entero, así que un fallo del backend también revierte el frontend.
    Los dos usan el mismo `image_tag`.
  - Una alarma que ya está en ALARM, o un pico ajeno al despliegue, puede revertir un hotfix
    desplegado durante un incidente. En ese caso, desplegar el hotfix con `update-service` y
    seguirlo de cerca, o desactivar temporalmente el bloque `alarms` (`enable = false`).

### Configuración

- Las variables de la task definition y de Terraform se revierten con `git revert`, `plan` y
  `apply`, o con la revisión anterior de la task definition.
- Los secretos se gestionan según [`seguridad.md`](seguridad.md).
- `nginx.conf` viaja dentro de la imagen del frontend y se revierte con ella.
- En local, se corrige `.env` y se recrea el servicio con `docker compose up -d --wait <servicio>`.

### Esquema y datos

Con `ddl-auto: update`, Hibernate añade tablas y columnas pero nunca las borra. No hay migraciones
que revertir. Por eso:
- Un rollback de la aplicación es seguro si el cambio de esquema fue aditivo y nullable.
- Regla para los cambios de esquema: *expand/contract*. Se añade y se rellena en una versión, y se
  elimina en otra posterior.
- Antes de cualquier despliegue que toque entidades: backup local o snapshot manual de RDS
  (sección 1).
- Si un cambio daña datos, se recuperan con PITR o con el dump. Las migraciones versionadas
  (Flyway) siguen en el roadmap.

### Infraestructura

`git revert` del cambio, `terraform plan` revisado (ningún `destroy` inesperado) y `apply`. Hay
protecciones contra errores: `deletion_protection` de RDS y del ALB en prod, snapshot final y estado
en S3 con bloqueo.

## 4. Incidente: errores parciales y conexiones en aumento tras un despliegue

Escenario: "Después de un despliegue, el frontend responde, pero una parte de las solicitudes al
backend devuelve error y la latencia aumenta. PostgreSQL reporta un crecimiento repentino de
conexiones."

### Detección

| Señal | Qué indica |
|---|---|
| `DisponibilidadBurnRateRapido`, `<name>-alb-5xx-rate` | Errores por encima del presupuesto |
| `LatenciaP95Alta`, `<name>-alb-latency-p95` | Aumento de latencia |
| `HikariPendientes`, `HikariSaturado`, `HikariTimeouts` | El pool de conexiones del backend está agotado |
| `<name>-rds-connections` | Las conexiones a PostgreSQL superan las previstas (tareas × 10 × 2) |

Umbrales y consultas en [`observabilidad.md`](observabilidad.md#alertas). Que el frontend responda
cuadra con que `<name>-alb-unhealthy-hosts` no salte: el fallo está detrás de nginx.

### Triage (primeros 10 minutos)

1. **¿Coincide con el despliegue?** Eventos del servicio ECS (`aws ecs describe-services`) y la
   hora del último `image_tag`. Durante un despliegue conviven tareas viejas y nuevas (hasta el
   200 %), cada una con su pool de 10, así que las conexiones se duplican temporalmente.
2. **Conexiones en PostgreSQL:**
   ```sql
   SELECT state, count(*) FROM pg_stat_activity WHERE datname = 'parking' GROUP BY state;
   SHOW max_connections;
   ```
   Muchas `idle in transaction` apuntan a una fuga de conexiones o a transacciones sin cerrar.
   Muchas `active` apuntan a consultas lentas o a bloqueos (`pg_locks`).
3. **Dónde fallan las peticiones:** en el log JSON de nginx, `upstream_status` y
   `upstream_response_time`. Un 502/504 con un tiempo cercano al timeout indica un backend
   saturado.
4. **Qué falla en el backend:** líneas ERROR por `requestId` (consulta de Logs Insights en
   `observabilidad.md`). `SQLTransientConnectionException` indica timeout del pool.
5. **Métricas del pool:** `hikaricp_connections_active` frente a `hikaricp_connections_max`, y
   `hikaricp_connections_pending`, por tarea.

### Hipótesis, de más a menos probable

1. La versión nueva tiene una fuga de conexiones, una transacción más larga o un pool mayor.
2. Un cambio de esquema de `ddl-auto` hace lentas las consultas: un índice que falta, un bloqueo
   durante el `ALTER`.
3. El solapamiento al 200 % del despliegue deja el total de conexiones cerca de `max_connections`
   de la instancia.
4. Los reintentos de los clientes amplifican la carga.
5. El conflicto de bloqueo optimista ya conocido (500 sin manejar, en el roadmap) se dispara con
   concurrencia.

### Contención

- Si el inicio coincide con el despliegue, **rollback inmediato** (sección 3) sin esperar a la
  causa raíz. Si las alarmas de despliegue ya lo hicieron, confirmarlo en los eventos de ECS.
- **No escalar el backend:** cada tarea nueva añade 10 conexiones y empeora la saturación.
- Terminar sesiones `idle in transaction` (`pg_terminate_backend`) solo con evidencia de que
  bloquean, y registrándolo.
- Si el rollback no basta, como con un cambio de esquema no reversible, valorar restaurar con PITR
  (sección 1).

### Comunicación

- **Aviso inicial**, en menos de 15 min: qué está afectado (operaciones de la API con errores
  intermitentes), desde cuándo, qué se está haciendo y cuándo será la próxima actualización.
- **Actualizaciones** cada 30 min o ante cualquier cambio de estado, aunque no haya novedades.
- **Cierre:** hora de recuperación, impacto (peticiones fallidas y budget consumido) y aviso de que
  habrá postmortem.
- **Registro cronológico** de decisiones y comandos durante el incidente: es la base del
  postmortem.

### Recuperación y verificación

El incidente se da por cerrado cuando:
- las conexiones de RDS y del pool vuelven a la línea base;
- la tasa de errores y el p95 están dentro del SLO y no hay alertas activas;
- la verificación de solo lectura de [`cd.md`](cd.md#pasos) pasa contra el ambiente
  (`smoke-test.sh` es para local y CI: escribe datos y usa `/actuator`, que nginx no expone).

Después se calcula el error budget consumido.

### Acciones preventivas

- Alarmas de despliegue con rollback en ECS (ya implementadas).
- Despliegue canary o blue/green para exponer la versión nueva a una parte del tráfico
  ([`cd.md`](cd.md#evolución)).
- Migraciones versionadas con Flyway, en lugar de `ddl-auto`.
- `statement_timeout` e `idle_in_transaction_session_timeout` en PostgreSQL, y `maxLifetime` o
  `leakDetectionThreshold` en Hikari.
- RDS Proxy para aislar el número de conexiones del número de tareas.
- Una prueba de carga corta en CI antes de publicar la imagen.

## 5. Postmortem sin culpables (plantilla)

El objetivo es entender qué en el sistema permitió el fallo, no quién lo causó.

```markdown
# Postmortem: <título> (<fecha>)

- **Resumen:** qué pasó, en dos líneas.
- **Impacto:** duración, peticiones fallidas, usuarios afectados, error budget consumido.
- **Cronología (UTC):** detección, aviso, decisiones, mitigación, recuperación.
- **Causa raíz y factores contribuyentes:**
- **Qué funcionó y qué no:** detección, alertas, runbook, comunicación.
- **Acciones:** | Acción | Responsable | Fecha | Seguimiento |
```
