# Funciones comunes de backup-db.sh y restore-db.sh. Se carga con `source`, no se ejecuta.
#
# Todo se ejecuta dentro del contenedor `database` por su socket local, con las variables
# POSTGRES_USER y POSTGRES_DB del propio contenedor: el host no lee el archivo de entorno ni
# maneja contraseñas.

# Ejecuta psql dentro del contenedor contra la base $1 (por defecto, la de la aplicación)
# y lee el SQL de stdin. Salida sin cabeceras ni alineación.
db_psql() {
  docker compose exec -T -e TARGET_DB="${1:-}" database \
    sh -c 'exec psql -X -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "${TARGET_DB:-$POSTGRES_DB}" -tA -F "	"'
}

# Nombre de la base de la aplicación, leído del contenedor.
db_app_name() {
  docker compose exec -T database sh -c 'printf "%s" "$POSTGRES_DB"'
}

# Manifiesto de la base $1: una línea por tabla de `public` con tabla, filas y md5 del contenido
# ordenado. Dos bases con el mismo manifiesto tienen los mismos datos.
db_manifest() {
  local db="${1:-}" tables table sql=""
  tables="$(printf '%s\n' "SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY 1;" | db_psql "$db")"
  for table in $tables; do
    if [[ ! "$table" =~ ^[a-z_][a-z0-9_]*$ ]]; then
      echo "ERROR: nombre de tabla inesperado: $table" >&2
      return 1
    fi
    sql+="SELECT '$table', count(*), coalesce(md5(string_agg(t::text, '|' ORDER BY t::text)), '-') FROM public.$table t;"$'\n'
  done
  if [[ -n "$sql" ]]; then
    printf '%s' "$sql" | db_psql "$db"
  fi
}
