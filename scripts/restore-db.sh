#!/usr/bin/env bash
# Restauración de prueba de un backup de backup-db.sh en una base aparte del stack local.
#
# Uso: ./scripts/restore-db.sh backups/parking-<UTC>.dump
#   RESTORE_DB    base destino (por defecto parking_restore; debe empezar por parking_restore)
#   KEEP_RESTORE  1 (por defecto) conserva la base restaurada; 0 la borra al terminar
#
# Nunca toca la base de la aplicación. Antes de tocar nada comprueba el nombre del destino,
# la suma sha256 y la tabla de contenidos del dump. Restaura en una sola transacción y compara
# el resultado con el manifiesto. Si algo falla, borra la base destino y sale con error.
# La restauración real sobre la base de la aplicación se documenta en docs/runbook.md.
set -euo pipefail

restore_db="${RESTORE_DB:-parking_restore}"
keep_restore="${KEEP_RESTORE:-1}"

# 1. Destino: lista blanca, antes de cualquier otra comprobación.
if [[ ! "$restore_db" =~ ^parking_restore[a-z0-9_]{0,40}$ ]]; then
  echo "ERROR: RESTORE_DB debe coincidir con ^parking_restore[a-z0-9_]*\$ (recibido: '$restore_db')." >&2
  exit 2
fi

if [[ $# -ne 1 ]]; then
  echo "Uso: $0 <archivo.dump>" >&2
  exit 2
fi

dump_path="$(realpath -e -- "$1" 2>/dev/null)" || { echo "ERROR: no existe el archivo $1." >&2; exit 1; }
dir="$(dirname "$dump_path")"
base="$(basename "$dump_path" .dump)"
if [[ "$base.dump" != "$(basename "$dump_path")" ]]; then
  echo "ERROR: se esperaba un archivo .dump." >&2
  exit 2
fi
manifest="$dir/$base.manifest"
sums="$dir/$base.sha256"
for f in "$manifest" "$sums"; do
  [[ -f "$f" ]] || { echo "ERROR: falta $f." >&2; exit 1; }
done

cd "$(dirname "$0")/.."
# shellcheck source=scripts/lib/db.sh
source scripts/lib/db.sh

app_db="$(db_app_name)"
if [[ -z "$app_db" || "$restore_db" == "$app_db" ]]; then
  echo "ERROR: el destino coincide con la base de la aplicación; no se restaura." >&2
  exit 2
fi

# 2. Integridad del dump y del manifiesto.
if ! (cd "$dir" && sha256sum --quiet -c "$base.sha256"); then
  echo "ERROR: la suma sha256 no coincide; el backup está dañado." >&2
  exit 1
fi

# 3. Tabla de contenidos legible (no detecta un dump truncado; eso falla en el paso 4).
if ! docker compose exec -T database pg_restore --list < "$dump_path" > /dev/null; then
  echo "ERROR: pg_restore no puede leer el dump." >&2
  exit 1
fi

# Ejecuta un comando en el contenedor con TARGET_DB=destino y sin avisos NOTICE.
in_target() {
  docker compose exec -T -e TARGET_DB="$restore_db" \
    -e PGOPTIONS='-c client_min_messages=warning' database "$@"
}

start=$(date +%s.%N)
created=0
ok=0
cleanup() {
  if [[ "$created" -eq 1 && ( "$ok" -ne 1 || "$keep_restore" == "0" ) ]]; then
    in_target sh -c 'dropdb -U "$POSTGRES_USER" --if-exists --force "$TARGET_DB"' || true
  fi
  if [[ "$ok" -ne 1 ]]; then
    echo "ERROR: la restauración falló; $restore_db no queda con datos parciales." >&2
  fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# 4. Base destino nueva y restauración en una sola transacción.
in_target sh -c '
  dropdb -U "$POSTGRES_USER" --if-exists --force "$TARGET_DB" &&
  createdb -U "$POSTGRES_USER" "$TARGET_DB"'
created=1
in_target sh -c 'exec pg_restore -U "$POSTGRES_USER" -d "$TARGET_DB" \
  --exit-on-error --no-owner --single-transaction' < "$dump_path"

# 5. Comparación con el manifiesto.
if [[ "$(head -1 "$manifest")" == "# verificable" ]]; then
  if ! diff <(grep -v '^#' "$manifest") <(db_manifest "$restore_db") > /dev/null; then
    echo "ERROR: el contenido restaurado no coincide con el manifiesto." >&2
    exit 1
  fi
  check="manifiesto OK"
else
  check="manifiesto no verificable (hubo escrituras durante el backup); sin comparar"
  echo "AVISO: $check." >&2
fi
end=$(date +%s.%N)
ok=1

awk -v d="$restore_db" -v c="$check" -v a="$start" -v b="$end" \
  'BEGIN { printf "Restaurado en %s: %s, en %.2f s\n", d, c, b - a }'
if [[ "$keep_restore" == "0" ]]; then
  echo "KEEP_RESTORE=0: se borra $restore_db."
fi
