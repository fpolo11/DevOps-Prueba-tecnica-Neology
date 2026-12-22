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
4. **Terraform** (si existe `infra/`). Sin binario local, con la imagen fijada (misma que `infra/README.md`):
   ```bash
   TF_IMAGE="hashicorp/terraform:1.17.3@sha256:6d6999dfef9c3b8c2e2b34bd13cd8c5f856b17565933d505c62add4893891a0f"
   tf() { dir="$1"; shift; docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -e CHECKPOINT_DISABLE=1 \
     -v "$PWD:/repo:Z" -w "/repo/$dir" "$TF_IMAGE" "$@"; }
   tf infra fmt -check -recursive
   for env in dev prod plan-check; do
     tf "infra/envs/$env" init -backend=false -input=false && tf "infra/envs/$env" validate
   done
   tf infra/envs/plan-check plan -input=false   # sin cuenta AWS; nunca apply
   rm -rf infra/envs/*/.terraform               # binarios del provider (ignorados por git)
   ```
5. **Reglas de Prometheus** (si existe `observability/prometheus/`), con la imagen fijada:
   ```bash
   PROM_IMAGE="prom/prometheus:v3.17.0@sha256:a6f2ddb4d32d78318cb4b13444db5bc15121785be19b74599ae1067a9a20761c"
   promtool() { docker run --rm --network none -v "$PWD/observability/prometheus:/etc/prometheus:ro,Z" \
     --entrypoint promtool "$PROM_IMAGE" "$@"; }
   promtool check config /etc/prometheus/prometheus.yml
   promtool check rules /etc/prometheus/rules.yml
   promtool test rules /etc/prometheus/rules.test.yml
   ```

Reglas:
- Nunca uses `docker compose down -v`: borra los datos de PostgreSQL.
- Nunca ejecutes `terraform apply` ni `destroy`; `plan` solo en `infra/envs/plan-check`.
- No imprimas el contenido de `.env` ni la salida de `docker compose config` sin `--quiet`.
- Si un paso no aplica al cambio, márcalo OMITIDO en lugar de saltarlo en silencio.
