# Tasks - 006

## Gate y roadmap

- [x] T0 Aprobar las decisiones D1-D6 (D6=b) en el gate de `change`. En `spec/roadmap.md`, pasar la 006
  a `Implementada` y añadir a la deuda: `smoke-test.sh` con health configurable y modo de solo
  lectura, workflow de CD con roles OIDC (en Terraform si D3=a), comprobación de enlaces y del
  arranque en CI. Revisar la línea "Node 20 (local)" frente a Node 22 de `.nvmrc`. El plan es de
  2 commits: la spec entra junto con su evidencia.

## Plan de commits

1. `docs(documentacion)`: `docs/README.md` como puerta de entrada y aviso en el README de la raíz, arquitectura, CD propuesto y evidencias;
   enlaces coherentes en `docs/` e `infra/README.md` (T1-T6). Commit `6e4c457`.
2. `docs(documentacion)`: cerrar la spec 006 con la evidencia y actualizar el roadmap (T0, T7-T11).

## Documentación

- [x] T1 `docs/README.md` (diseño 1, D4=a): requisitos con versiones fijadas, arranque con `.env`
  generado (`umask 077`, `openssl rand -hex 24`, sin `sed -i`), validación, guía con diferencias
  (`253aaf4`, `--wait`, `config --quiet`, `infra/envs/plan-check`), CI y versionado, preguntas de
  revisión, mapa de documentos, enlace a H2/funcionalidad/API del README de la raíz, flujo de
  ingeniería y límites.
- [x] T1b `README.md` de la raíz (D6=b): solo el aviso inicial que enlaza a `docs/README.md`; el
  resto queda intacto (`git diff --numstat` sin líneas borradas).
- [x] T2 `docs/arquitectura.md` (D1=a): diagramas Mermaid local, AWS y entrega; tabla de decisiones
  con spec de origen; "Antes de producción" priorizado con enlaces.
- [x] T3 `docs/cd.md` (D2=a, D3=a): versionado, flujo dev/prod con entorno protegido, promoción por
  digest con `crane`, plan/apply, verificación de solo lectura, rollback, OIDC (trust policy y
  permisos en JSON) y workflow de ejemplo con actions fijadas por SHA (resolver cada SHA con
  `git ls-remote`).
- [x] T4 `docs/evidencias.md` (D5=a): tabla por área con enlace a cada `tasks.md`, ejecución de la
  guía de esta spec, no ejecutado y riesgo residual consolidados.
- [x] T5 `infra/README.md`: enlace a `docs/cd.md` en lugar de "spec 006".
- [x] T6 `docs/runbook.md` y `docs/observabilidad.md`: verificación contra un ambiente según
  `docs/cd.md`; "CD documentado" enlazado.

## Validación

- [x] T7 CA1-CA3 en un clon limpio del scratchpad (arranque de `docs/README.md`, guía § 3 literal, § 2 con
  el tag y con `253aaf4`, grep de secretos, `verify-local-stack.sh` y procesos huérfanos). Al
  terminar, `docker compose down` (sin `-v`) en el clon y borrar el clon.
- [x] T8 CA4 Terraform en `plan-check` con la imagen fijada; borrar `.terraform/`.
- [x] T9 CA5-CA10: lychee (o script de enlaces) con su negativo, `grep` de contenido, `mmdc`,
  actionlint del ejemplo extraído y verificación de SHAs.
- [x] T10 CA11-CA12: Gitleaks, `git diff --name-only 1916df2..HEAD` y `validate`.
- [x] T11 Registrar lo no ejecutado: CD, OIDC, ECR, `apply`, verificación contra el ALB, `git pull`
  y `fetch` de la guía, primera ejecución del CI en GitHub.

## Evidencia

| Comando | Resultado |
|---|---|
| Clon desde la ruta local en `scratchpad/clone-006` con el diff aplicado | `origin` = repositorio local; sin `.env`; puertos 4200/8080 libres; ningún stack del repositorio levantado |
| CA1: bloque "Arranque local" de `docs/README.md` copiado tal cual | `.env` con permisos `600`; `grep -c '^POSTGRES_PASSWORD=.\+'` → 1; 3 servicios `healthy`; `SMOKE TEST CORRECTO` |
| CA2: guía § 3 literal | `verify.sh` exit 0 (8 tests, `BUILD SUCCESS`, bundle generado); `config > /dev/null` exit 0; `build --no-cache` exit 0; `up --detach` exit 0; `ps`: frontend `health: starting` y a los 15 s los 3 `healthy`; smoke correcto; 0 coincidencias de la contraseña en los logs (`grep -cFf`); `down` exit 0 |
| CA3: guía § 2 | `git fetch --all --tags` y `git switch` correctos contra el clon; `git diff --stat app-base-v1.0.0...HEAD` → exit 128; con `253aaf4`: 97 archivos (+5603/-27) y 33 commits; grep de secretos sin `REVISAR POSIBLE SECRETO` |
| CA3: guía § 1 sobre `253aaf4` (segundo clon) | `git switch main` y `git pull` correctos; `./scripts/verify.sh` → exit 126 "Permiso denegado" (modo `100644` en la base); con `bash`: 4 tests y `BUILD SUCCESS`; con `chmod +x` en la copia: `STACK LOCAL CORRECTO`. Diferencia documentada en `docs/README.md` |
| CA3: `verify-local-stack.sh` en la rama | `STACK LOCAL CORRECTO`; `ss -ltnp` en 8080/4200 vacío; sin procesos huérfanos |
| CA4: guía § 5 en `infra/envs/plan-check` (Terraform 1.17.3 por digest) | `fmt -check -recursive` exit 0; `init -backend=false` exit 0; `validate` OK; `Plan: 63 to add, 0 to change, 0 to destroy` |
| CA5: script de enlaces con slug de GitHub | 98 enlaces relativos, 0 rotos; negativo con un archivo y un ancla rotos → detectados, exit 1 |
| CA5: `lychee` 0.24.2 (`lycheeverse/lychee@sha256:eaff3e0a…`) `--offline --include-fragments` | 98 OK, 0 errores; negativo → 2 errores |
| CA6: puerta de entrada y README de la raíz | `docs/README.md` enlaza los 9 destinos (≥ 1 cada uno); `grep -cE 'npm 10\|Node\.js 20\|git push\|git tag'` → 0; `git diff --numstat` del README de la raíz → 5 añadidas, 0 borradas, un solo bloque |
| CA7: preguntas de revisión | Las 6 de la guía § 6, literales, 1 vez cada una, con respuesta y enlaces que resuelven |
| CA8: `mmdc` (`minlag/mermaid-cli@sha256:18938e53…`, `--network none`) | Los 3 diagramas de `docs/arquitectura.md` renderizados, exit 0; un diagrama roto → exit 1 |
| CA9: workflow de ejemplo | Extraído a `.github/workflows/cd.yml` del scratchpad; actionlint (`rhysd/actionlint@sha256:b1934ee5…`) exit 0 tras corregir 4 avisos de shellcheck; los 6 SHAs coinciden con `git ls-remote` de su tag; grep de claves de AWS → 0; `crane` v0.22.1 por digest |
| CA10: coherencia | `grep 'spec 006' infra/README.md` → 0; las coincidencias de `smoke[- ]test` en `docs/` son locales o de CI; `docs/evidencias.md` enlaza los 7 `tasks.md` y separa no ejecutado y riesgo residual |
| CA11: Gitleaks `git --redact` (imagen de `ci.yml`) | `no leaks found`; `git diff --name-only 1916df2..HEAD` → solo `README.md`, `docs/*.md` e `infra/README.md` (más `spec/` en este commit); `.github/` sin cambios |
| CA12: sin regresión | `verify.sh`, Compose, smoke test y Terraform en el clon (CA2-CA4); actionlint exit 0 y `promtool test rules` SUCCESS en el repositorio |
| Limpieza | Clones borrados; volumen `clone-006_parking_postgres_data` borrado con permiso; el `build --no-cache` del clon regeneró `parking-*:local` con el mismo código |

## No ejecutado

- El workflow de CD, la federación OIDC, la copia a ECR, `terraform apply` y la verificación contra
  el ALB (sin cuenta AWS).
- `git pull` y `git fetch` contra GitHub: se ejecutaron contra el clon local.
- La primera ejecución del CI en GitHub; además, los commits de esta spec no lo disparan por
  `paths-ignore`.

## Riesgo residual

- El README de la raíz conserva las instrucciones de la base, que fallan tal cual; el aviso
  inicial remite a `docs/README.md`.
- En la base `253aaf4` los scripts no son ejecutables y la guía § 1 literal falla.
- Los SHAs del ejemplo de CD envejecen hasta que el workflow exista y lo mantenga Dependabot.
