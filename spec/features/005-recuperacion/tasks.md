# Tasks - 005

## Gate y roadmap

- [x] T0 Aprobar las decisiones D1-D7 en el gate de `change`. En `spec/roadmap.md`, pasar la 005
  a `Implementada` y añadir a la deuda: copia de backups a otra región, backup lógico programado en
  AWS y restauración *in situ* automatizada (si D3=b). El plan es de 2 commits: la spec entra junto
  con su evidencia.

## Plan de commits

1. `feat(recuperacion)`: scripts de backup y restauración verificables, `backups/` ignorado y
   alarmas de despliegue con rollback y retención de backups en Terraform (T1-T4). Commit `6a08446`.
2. `docs(recuperacion)`: runbook de respaldo, restauración, RPO/RTO, rollback e incidente; cerrar
   la spec 005 (T0, T5-T10).

## Implementación

- [x] T1 `scripts/backup-db.sh` (diseño 1, D1=a):
  - `pg_dump -Fc` vía `docker compose exec -T database`, con las variables del contenedor.
  - `umask 077`, escritura en `.tmp` con `trap` de limpieza y renombrado final.
  - Manifiesto por tabla (antes y después del dump) y `.sha256` del dump y del manifiesto.
  - Ruta, tamaño y duración en la salida; sin `set -x`; ejecutable.
- [x] T2 `scripts/restore-db.sh <dump>` (diseño 2, D2=a):
  - Lista blanca de `RESTORE_DB` primero; después existencia del dump, `.manifest` y `.sha256`,
    destino distinto de `$POSTGRES_DB` del contenedor, `sha256sum -c` y `pg_restore --list`.
  - `dropdb --if-exists --force` + `createdb` + `pg_restore --exit-on-error --no-owner --single-transaction`.
  - Comparar con el manifiesto; duración en la salida; `KEEP_RESTORE`; borrar el destino si falla.
  - Funciones comunes (`db_psql`, `db_manifest`) en `scripts/lib/db.sh`.
- [x] T3 `.gitignore`: añadir `backups/`.
- [x] T4 (D4=a) Terraform:
  - `modules/database/main.tf`: `delete_automated_backups = !var.deletion_protection`.
  - `modules/app/ecs.tf`: bloque `alarms` (`alb_5xx_rate`, `alb_latency_p95`, `enable = true`,
    `rollback = true`) en `aws_ecs_service.backend` y `.frontend`.
  - Ejecutar `fmt`.

## Documentación

- [x] T5 `docs/runbook.md` (D5=a) con el contenido del CA10: respaldo, restauración local y PITR,
  RPO/RTO con lo medido, rollback (aplicación, configuración, esquema e infraestructura), incidente
  del § 7 y plantilla de postmortem. Propuesta de cron diario y rotación (D6=b) y comandos de
  restauración *in situ* con el backend detenido (D3=b).
- [x] T6 (D7=b) `docs/observabilidad.md`: sección "Escenario de incidente" con las señales y el
  enlace al runbook. `infra/README.md`: enlazar el runbook desde "Despliegue" y mencionar las
  alarmas de despliegue.

## Validación

- [x] T7 Ejecutar CA1-CA8 con los comandos de la spec y registrar salida y tiempos.
- [x] T8 Ejecutar CA9: Terraform (`fmt`, `validate`, `plan` en `plan-check`) y Trivy `config`.
- [x] T9 Ejecutar `validate` (CA11) y Gitleaks de `security-scan`. Al terminar, `docker compose down`
  (sin `-v`) y borrar los dumps de prueba de `backups/` y la imagen `parking-backend:rollback`.
- [x] T10 Registrar lo no ejecutado: PITR, snapshot y failover de RDS, rollback en ECS, efecto de
  `delete_automated_backups`.

## Evidencia

| Comando | Resultado |
|---|---|
| CA1 `./scripts/backup-db.sh` | exit 0: `parking-<UTC>.dump` de 8 KB, 2 tablas, manifiesto verificable, en 2,20 s; permisos `700` (`backups/`) y `600` (archivos); `sha256sum -c` correcto; `git check-ignore` → `.gitignore:13:backups/`; 0 archivos `backups/` sin seguimiento |
| CA2 punto en el tiempo | `restore-db.sh` en 2,14 s (2,8 s con `time`), "manifiesto OK"; P1 en `parking_restore` → 1; P2 (posterior) → 0 y en `parking` → 1 |
| CA3 integridad | Segundo backup sin tráfico (1,97 s) y restauración (1,77 s): `diff` de los manifiestos de `parking` y `parking_restore` vacío |
| CA4 tiempos | Backup 2,0-2,2 s, restauración 1,8-2,1 s, dump de 8 KB (unas 35 filas); registrados en la fila "Local" del runbook |
| CA5 negativos de restauración | Sin argumento → 2; inexistente → 1; corrupto → 1 (suma); truncado a 3000 B → 1 (`--list`); truncado a 4400 B → 1 (en `pg_restore`, destino borrado); manifiesto alterado → 1; sin manifiesto → 1; `RESTORE_DB=parking`, `postgres` y `parking_restore;rm` → 2; no verificable → 0 con aviso. Manifiesto de `parking` idéntico antes y después |
| CA6 negativos de backup | Base parada → 1, sin archivos nuevos; `BACKUP_DIR` no escribible → 1; `INT` durante el backup → sin archivos; `up -d --wait database` y smoke test correcto |
| CA7 rollback local | `parking-backend:rollback` con `--no-deps --wait` + `restart frontend`: 58,2 s y `SMOKE TEST CORRECTO`; vuelta a `:local` en 57,0 s y smoke correcto |
| CA7 negativo | `parking-backend:noexiste` con `--pull never` → exit 1 `No such image`; el backend anterior sigue `running (healthy)` |
| CA8 secretos | `bash -n` de los tres archivos → 0; `grep` de secretos → sin coincidencias |
| CA9 Terraform 1.17.3 | `fmt -check` OK; `validate` OK en `dev`, `prod` y `plan-check`; plan `63 to add` con `alarms { rollback = true }` en los dos servicios; `delete_automated_backups` `true`, y `false` con `-var db_deletion_protection=true` |
| CA9 Trivy `config` | 0 hallazgos HIGH/CRITICAL en `infra/`; Trivy `fs` con el gate CRITICAL → exit 0 |
| CA10 documentación | `docs/runbook.md` creado; sección "Escenario de incidente" en `docs/observabilidad.md`; `infra/README.md` enlaza el runbook |
| CA11 `validate` | `verify.sh` → 8 tests, BUILD SUCCESS; Compose `--wait` sano; `SMOKE TEST CORRECTO`; actionlint exit 0; `promtool` config, 17 reglas y tests SUCCESS |
| Gitleaks | Sin hallazgos en `scripts/`, `infra/modules/`, `docs/` y `spec/` (una ruta por ejecución) |

## No ejecutado

- PITR, snapshot manual, failover Multi-AZ y corte a una instancia restaurada.
- Rollback de ECS por circuit breaker o por alarma de despliegue, y `update-service`.
- `delete_automated_backups` al borrar una instancia real.

## Riesgo residual

- La recuperación real en local (cambio de nombre de `parking_restore` a `parking`) está
  documentada, no ejecutada, para no arriesgar los datos locales.
- Sin copia de backups en otra región.
- Rollback de esquema no garantizado mientras se use `ddl-auto: update`.
- RTO de prod no medido; se apoya en el comportamiento documentado de RDS y ECS.
