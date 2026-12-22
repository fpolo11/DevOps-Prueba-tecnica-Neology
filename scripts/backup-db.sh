#!/usr/bin/env bash
# Backup lógico de la base de datos del stack local (docker compose).
#
# Uso: ./scripts/backup-db.sh            (BACKUP_DIR=backups por defecto)
#
# Genera en BACKUP_DIR:
#   parking-<UTC>.dump      pg_dump en formato custom (comprimido)
#   parking-<UTC>.manifest  filas y md5 por tabla; primera línea "# verificable" o "# no verificable"
#   parking-<UTC>.sha256    sumas del dump y del manifiesto (sha256sum -c)
#
# El dump se escribe en un .tmp y solo se renombra si todo termina bien. Los archivos quedan
# con permisos 600 porque contienen placas.
set -euo pipefail
umask 077

cd "$(dirname "$0")/.."
# shellcheck source=scripts/lib/db.sh
source scripts/lib/db.sh

backup_dir="${BACKUP_DIR:-backups}"
mkdir -p -m 700 "$backup_dir"
if [[ ! -w "$backup_dir" ]]; then
  echo "ERROR: $backup_dir no es escribible." >&2
  exit 1
fi

name="parking-$(date -u +%Y%m%dT%H%M%SZ)"
dump="$backup_dir/$name.dump"
manifest="$backup_dir/$name.manifest"
sums="$backup_dir/$name.sha256"
tmp_files=("$dump.tmp" "$manifest.before.tmp" "$manifest.after.tmp")
done_ok=0

cleanup() {
  if [[ "$done_ok" -ne 1 ]]; then
    rm -f "${tmp_files[@]}" "$dump" "$manifest" "$sums"
    echo "ERROR: el backup no terminó; no se ha dejado ningún archivo parcial." >&2
  fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

if [[ -e "$dump" ]]; then
  echo "ERROR: $dump ya existe." >&2
  exit 1
fi

start=$(date +%s.%N)
db_manifest > "$manifest.before.tmp"

docker compose exec -T database \
  sh -c 'exec pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' > "$dump.tmp"

db_manifest > "$manifest.after.tmp"

if cmp -s "$manifest.before.tmp" "$manifest.after.tmp"; then
  state="verificable"
else
  state="no verificable"
  echo "AVISO: hubo escrituras durante el backup; el manifiesto no es verificable." >&2
fi
{ echo "# $state"; cat "$manifest.after.tmp"; } > "$manifest"
rm -f "$manifest.before.tmp" "$manifest.after.tmp"
mv "$dump.tmp" "$dump"
(cd "$backup_dir" && sha256sum "$name.dump" "$name.manifest" > "$name.sha256")
end=$(date +%s.%N)
done_ok=1

size=$(du -h "$dump" | cut -f1)
tables=$(grep -vc '^#' "$manifest" || true)
awk -v d="$dump" -v sz="$size" -v t="$tables" -v st="$state" -v a="$start" -v b="$end" \
  'BEGIN { printf "Backup: %s (%s, %s tablas, manifiesto %s) en %.2f s\n", d, sz, t, st, b - a }'
