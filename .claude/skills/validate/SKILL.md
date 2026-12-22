---
name: validate
description: Valida el proyecto de punta a punta (pruebas, build, stack Docker, smoke test y workflows). Úsala antes de cerrar cualquier tarea o de proponer un commit.
---

Ejecuta los pasos en orden y detente en el primero que falle. Reporta cada paso como
`OK`, `FALLA` (con las últimas líneas relevantes del error) u `OMITIDO` (con el motivo).

1. **Pruebas y build**
   ```bash
   ./scripts/verify.sh
   ```
2. **Compose** (requiere `.env`; si no existe, márcalo como OMITIDO y no lo crees)
   ```bash
   docker compose config --quiet
   docker compose up -d --build --wait
   ./scripts/smoke-test.sh
   docker compose down
   ```
   Si `--wait` falla: `docker compose ps -a` y `docker compose logs --tail=50 <servicio>`.
3. **Workflows** (si existe `.github/workflows/`)
   ```bash
   docker run --rm -v "$PWD:/repo:Z" -w /repo rhysd/actionlint:latest -color
   ```
4. **Terraform** (si existe `infra/`)
   ```bash
   terraform -chdir=infra fmt -check -recursive
   terraform -chdir=infra init -backend=false
   terraform -chdir=infra validate
   ```

Reglas:
- Nunca uses `docker compose down -v`: borra los datos de PostgreSQL.
- No imprimas el contenido de `.env` ni la salida de `docker compose config` sin `--quiet`.
- Si un paso no aplica al cambio, márcalo OMITIDO en lugar de saltarlo en silencio.
