# 006 - Documentación, arquitectura, CD propuesto y evidencias

- **Estado:** Implementada
- **Requisito:** PRUEBA_TECNICA.md § Entregables ("`README.md` actualizado con instrucciones
  reproducibles", "Documentación de arquitectura y decisiones", "Evidencia breve de las validaciones
  ejecutadas") y § 2 ("Documentar cómo se versionarían y publicarían las imágenes"); criterio
  "Documentación, claridad y calidad general" (5 pts) y la parte de "estrategia de entrega" de CI/CD
  (20 pts); GUIA_EVALUACION.md § 2-7 (comandos y preguntas de revisión)

## Contexto y problema

Verificado en el código:

- **`README.md` es el de la base:** describe la aplicación y cómo publicarla en GitHub. No menciona
  nada de lo entregado en 001-005 (CI, Terraform, seguridad, observabilidad, runbook), ni enlaza a
  `docs/` o `infra/README.md`. Contiene además material para quien prepara la prueba (crear el
  repositorio, `git push`, crear el tag, "modalidad de evaluación").
- **Las instrucciones del README fallan tal cual:**
  - `cp .env.example .env && docker compose up --build` aborta, porque `.env.example` deja
    `POSTGRES_PASSWORD=` vacía y Compose la exige (`:?`, evidencia de la 001: `required variable
    POSTGRES_PASSWORD is missing a value`). Lo mismo ocurre con `docker compose config` y `build`
    de la guía § 3.
  - La "Opción 2" pide Node 20 y npm 10; el proyecto fija Node 22 (`frontend/.nvmrc`) y npm 11.21.3
    porque npm 10 rechaza el lockfile en `npm ci` (`CLAUDE.md`).
- **Guía frente a la rama:**
  - No existe el tag `app-base-v1.0.0` (`.git/packed-refs` solo tiene `origin/main` = `253aaf4`),
    así que `git switch --detach app-base-v1.0.0`, `git diff --stat app-base-v1.0.0...HEAD` y
    `git log app-base-v1.0.0..HEAD` fallan. Ya figura en la deuda del roadmap.
  - § 3 usa `docker compose up --detach` sin `--wait`. Por los `depends_on: service_healthy`, al
    volver el backend ya está sano, pero `docker compose ps` puede mostrar el frontend en
    `health: starting`.
  - `docker compose config` (§ 3) imprime `POSTGRES_PASSWORD` del `.env` local (riesgo R8 de
    `docs/seguridad.md`).
  - § 5 no indica directorio: en esta rama es `infra/envs/plan-check` (`infra/README.md`).
- **CD:** solo hay fragmentos. `infra/README.md` describe `crane copy` + `apply -var image_tag` y
  dice que el CD "se describe en la spec 006"; la 001 aplaza el detalle del versionado a la 006;
  `docs/runbook.md` cita "canary o blue/green (CD documentado)". No hay rol OIDC ni flujo por
  ambientes descrito.
- **Prueba funcional contra AWS imposible tal cual:** `smoke-test.sh` empieza por
  `$API_URL/actuator/health`, y a través del ALB nginx devuelve 404 en `/actuator` (003); además el
  script da de alta vehículos (no apto para prod). `docs/runbook.md` ("`scripts/smoke-test.sh` pasa
  contra el ambiente") y `docs/observabilidad.md` (prueba sintética) lo dan por posible.
- **Evidencias:** repartidas en `spec/features/00N-*/tasks.md`; no hay una vista breve.
- **Arquitectura y decisiones:** el diagrama ASCII de AWS está en `infra/README.md` y las decisiones
  en las tablas "Decisiones del gate" de cada spec; no hay vista de conjunto (local, CI, AWS).
- `ci.yml` ignora `**.md` y `docs/**`: los commits de esta spec no disparan CI.
- **El README de la raíz no se reescribe:** conserva el contenido de la base. Solo se le añade un
  aviso al inicio que enlaza a `docs/README.md`, la puerta de entrada de lo entregado, y advierte
  que las instrucciones de la raíz son las de la base.

## Objetivo

Que un evaluador, partiendo del aviso del `README.md` de la raíz y de `docs/README.md`, levante y pruebe el stack, ejecute los comandos de
la guía (o sepa su equivalente exacto), encuentre la arquitectura, las decisiones, el CD propuesto y
la evidencia, y responda las preguntas de revisión con enlaces al detalle, sin duplicar `docs/`.

## Alcance

- **Incluye:**
  - `docs/README.md` como puerta de entrada (diseño 1) y un aviso de pocas líneas al inicio del
    `README.md` de la raíz que enlaza a él (D6).
  - `docs/arquitectura.md` (D1), `docs/cd.md` (D2, D3) y `docs/evidencias.md` (D5).
  - Ajustes de enlaces y coherencia en `docs/runbook.md`, `docs/observabilidad.md` e
    `infra/README.md` (diseño 5).
  - `spec/roadmap.md`: 006 `Implementada`, deuda nueva y corrección de "Node 20 (local)" si procede.
- **No incluye:**
  - El resto del contenido del `README.md` de la raíz (se conserva tal cual, salvo el aviso).
  - Cambios de código, scripts, `docker-compose.yml`, `.env.example`, Dockerfiles o Terraform.
  - Workflows nuevos o cambios en `ci.yml` (el workflow de CD solo aparece como bloque de ejemplo
    en `docs/cd.md`, fuera de `.github/workflows/`).
  - Rol OIDC en Terraform (salvo D3=b), `terraform apply`, Kubernetes, crear el tag
    `app-base-v1.0.0`, `git push` y cambios en `GUIA_EVALUACION.md`, `PRUEBA_TECNICA.md` o
    `VALIDACION_BASE.md`.

## Diseño

1. **`docs/README.md`** (orden y contenido; el detalle vive en el resto de `docs/` y en
   `infra/README.md`). Enlaces relativos desde `docs/` (`../infra/README.md`, `../spec/`). El
   `README.md` de la raíz solo recibe tras el título un aviso de 4 líneas, sin tocar lo demás,
   que remite a `docs/README.md` para las instrucciones reproducibles, la arquitectura, el CD, la
   evidencia y las respuestas de la guía, y advierte que la contraseña de `.env` es obligatoria y
   que las versiones son Node 22 y npm 11.21.3.

   Secciones de `docs/README.md`:
   1. Qué es y qué se entregó: tabla área → resumen en una línea → documento.
   2. Requisitos: Docker Engine con Compose v2, `openssl`, `curl`, puertos 4200/8080 libres; para `verify.sh`, Java 17,
      Maven 3.9, Node 22 (`.nvmrc`) y npm 11.21.3 exacto (con el porqué); Terraform 1.17.3 o la
      imagen fijada. Windows: WSL (scripts bash y enlaces simbólicos de `plan-check`).
   3. Arranque reproducible: `.env` desde `.env.example`, en un subshell con `umask 077` (para no
      cambiar la del evaluador) y solo si no existe (`[ -e .env ] ||`; regenerarlo con un volumen
      ya creado rompe la autenticación), con contraseña aleatoria (`openssl rand -hex 24`) y
      comandos portables Linux/macOS (sin `sed -i`); después
      `docker compose up -d --build --wait`, URLs, `smoke-test.sh`, logs, `down` sin `-v` y aviso
      de que `down -v` borra los datos.
   4. Validación: `verify.sh`, `smoke-test.sh`, `verify-local-stack.sh`, Terraform en
      `infra/envs/plan-check` (resultado esperado `63 to add`), `promtool`, backup y restauración, y
      las skills `validate` y `security-scan` como forma equivalente.
   5. Para la evaluación: tabla "Guía § → esta rama" con todas las secciones (§ 1-7) y sus
      diferencias: tag → `253aaf4`; scripts sin permiso de ejecución en la base; rama
      `candidato/fernando-polo`; `.env` antes de `config`; `config --quiet`; `up --detach` frente a
      `--wait`; directorio de Terraform; § 4, § 6 y § 7 enlazados a su sección o documento.
   6. CI: eventos (push a cualquier rama, tags `v*.*.*`, PR, manual; ignora `**.md` y `docs/**`,
      salvo en los tags, donde `paths-ignore` no aplica),
      jobs y gates, caché sin romper la reproducibilidad, publicación en GHCR (`sha-<7>`, `X.Y.Z`,
      `X.Y`, sin `latest`) y enlace a `docs/cd.md`.
   7. Preguntas de revisión (D4) y mapa de documentos.
   8. Desarrollo con H2, funcionalidad y API: enlace a las secciones del `README.md` de la raíz,
      sin duplicarlas (D6).
   9. Flujo de ingeniería: `spec/` (constitución, roadmap, una spec por área), `CLAUDE.md` y los
      agentes y skills de Claude Code en `.claude/`.
   10. Límites: resumen de lo no ejecutado (cuenta AWS, primera ejecución de CI en GitHub) con
       enlace a `docs/evidencias.md`.
2. **`docs/arquitectura.md`:**
   - Diagramas en Mermaid: local (Compose: redes `web`/`data`, puertos en `127.0.0.1`), AWS (ALB →
     nginx → Service Connect → backend → RDS en subredes aisladas, Secrets Manager, CloudWatch) y
     entrega (CI → GHCR → ECR → ECS). El ASCII de `infra/README.md` se mantiene.
   - Tabla de decisiones transversales (una línea cada una: decisión, alternativa descartada, spec
     de origen), p. ej. build once/promote, ECR inmutable, RDS con secreto gestionado, Service
     Connect, `plan-check`, gate CRITICAL con `.trivyignore` con fecha, request id en lugar de
     trazas, `pg_dump` con manifiesto, alarmas de despliegue.
   - "Antes de producción": lista priorizada con el porqué (HTTPS, autenticación y WAF, usuario de
     aplicación en RDS y redespliegue tras rotación, Flyway, job `terraform` y `promtool` en CI,
     SNS, endpoints de VPC, actualización de Spring Boot/Angular, copia de backups a otra región),
     cada punto enlazado a su detalle sin repetirlo.
3. **`docs/cd.md`** (documentado, no implementado):
   - **Versionado:** Conventional Commits → SemVer → tag anotado `vX.Y.Z` → imágenes `X.Y.Z`,
     `X.Y` y `sha-<7>`; sin `latest`; ECR inmutable.
   - **Flujo:** disparo por `workflow_run` del CI con `conclusion == success` (el tag llega en
     `head_branch`). `main` verde → dev con `sha-<7>`; tag `vX.Y.Z` verde → prod con `X.Y.Z` tras
     aprobación en el entorno `prod` de GitHub (revisores obligatorios y regla de despliegue
     limitada a tags `v*`). El `plan` usa los entornos `dev-plan`/`prod-plan`, sin revisores, para
     que su `sub` no necesite comodines y prod se apruebe una sola vez. `concurrency` por ambiente
     sin cancelar.
   - **Promoción sin reconstruir:** `crane digest` en GHCR, `crane copy` por digest a ECR, comprobar
     que el digest en ECR es el mismo, y omitir la copia si el tag ya existe con ese digest.
   - **Terraform:** job `plan` (rol de lectura más el bloqueo del estado, porque `plan` lo toma;
     artefacto con 1 día de retención y sin secretos) que guarda el plan y job `apply` con el entorno
     protegido que aplica ese plan con `-var image_tag`; después `aws ecs wait services-stable` y el
     estado del despliegue (`rolloutState`).
   - **Verificación posterior:** solo lectura contra el ALB (`/` con `<app-root` y
     `GET /neo/residentes/pagos` → 200, solo el código HTTP, sin registrar el cuerpo, que tiene
     placas), porque `smoke-test.sh` no puede pasar por nginx
     (`/actuator` → 404) y escribe datos.
   - **Rollback:** automático (circuit breaker y alarmas de despliegue); manual relanzando el
     workflow con `image_tag` anterior (ya en ECR) o `update-service`; tiempos de `docs/runbook.md`.
   - **OIDC (D3):** proveedor `token.actions.githubusercontent.com`; trust policy con
     `aud = sts.amazonaws.com` y `sub = repo:<owner>/<repo>:environment:<env>` (sin comodines de
     rama); un rol por ambiente y por función (plan, deploy); permisos: ECR push solo a los dos
     repositorios (`parking-<env>/backend` y `/frontend`; `ecr:GetAuthorizationToken` solo admite
     `*`), `s3` sobre la `key` del estado y su `.tflock`, y el apply con *permissions boundary*,
     recursos `parking-<env>*` (servicios `service/parking-<env>/backend` y `/frontend`) e
     `iam:PassRole` limitado a `execution_role_arn` y `task_role_arns`; ninguna clave estática ni secreto de GitHub (ARN y región como `vars` del
     entorno).
   - **Ejemplo de workflow:** bloque YAML completo con `permissions` mínimos (`contents: read`,
     `id-token: write`, `packages: read`), actions fijadas por SHA con `# vX.Y.Z` y
     `persist-credentials: false`. Vive en el documento, nunca en `.github/workflows/`.
   - **Evolución:** canary o blue/green en ECS, firma (cosign) y SBOM verificados antes de
     promover, job `terraform` en CI, verificación sintética programada.
4. **`docs/evidencias.md`:** una tabla por área (contenedores, CI, IaC, seguridad, observabilidad,
   recuperación, documentación) con la comprobación clave, el resultado y el enlace al `tasks.md`
   donde está el detalle; más la ejecución de la guía de esta spec, lo no ejecutado y el riesgo
   residual consolidados. No copia las tablas de evidencia de las specs.
5. **Coherencia del resto:**
   - `infra/README.md`: "se describe en la spec 006" → enlace a `docs/cd.md`.
   - `docs/runbook.md` y `docs/observabilidad.md`: la verificación contra un ambiente es la de solo
     lectura de `docs/cd.md`; `smoke-test.sh` queda para local y CI. "CD documentado" enlaza a
     `docs/cd.md`.
   - Deuda nueva en el roadmap: `smoke-test.sh` con health configurable y modo de solo lectura,
     workflow de CD y roles OIDC (si D3=a), comprobación de enlaces en CI.

Descartado: crear el tag `app-base-v1.0.0` (local no llega al evaluador y publicarlo exige
`push`); un único documento gigante con todo; cambiar `smoke-test.sh` en esta spec (es un comando
de la guía y del CI).

## Decisiones del gate de change

Versión recortada elegida: D1a, D2a, D3a, D4a, D5a y **D6b** (README de la raíz intacto salvo un
aviso inicial; la puerta de entrada es `docs/README.md`). Para las comprobaciones se usan
`git ls-remote` y las imágenes de `lychee` y `mermaid-cli` fijadas por digest; si alguna no está
disponible, se usa el script local de enlaces o diagramas ASCII y se registra.

Interpretación del entregable "`README.md` actualizado con instrucciones reproducibles": se cumple
con el aviso inicial del `README.md` de la raíz, que remite a `docs/README.md`, más el propio
`docs/README.md`. El resto del README de la raíz conserva las instrucciones de la base, y eso queda
como riesgo residual.

| # | Decisión | Opciones | Recomendación |
|---|---|---|---|
| D1 | Arquitectura y decisiones | a) `docs/arquitectura.md` con Mermaid (GitHub lo renderiza), tabla de decisiones y "Antes de producción"; b) secciones en `docs/README.md`; c) ADR por decisión (`docs/adr/NNNN-*.md`) | **a**: entregable propio sin inflar la puerta de entrada; las ADR duplicarían las tablas de las specs |
| D2 | CD propuesto | a) `docs/cd.md` con el flujo, OIDC y un workflow de ejemplo embebido; b) sección en `infra/README.md`; c) a + archivo `docs/examples/deploy.yml` | **a**: un sitio para la estrategia de entrega; c se confundiría con un workflow real |
| D3 | Rol IAM de OIDC | a) solo documentado en `docs/cd.md` (trust y permisos en JSON); b) módulo `ci_oidc` opcional (`count`) validado en `plan-check`, sin aplicar | **a**: mantiene la spec solo de documentación y el plan en 63; b queda como deuda |
| D4 | Preguntas de la guía § 6 | a) tabla en `docs/README.md` (pregunta, respuesta de 1-2 líneas, enlace); b) `docs/preguntas-revision.md`; c) nada | **a**: el evaluador las encuentra en la puerta de entrada; el detalle sigue en `docs/` |
| D5 | Evidencias | a) `docs/evidencias.md` consolidado con enlaces a cada `tasks.md`; b) solo enlaces desde `docs/README.md` | **a**: es un entregable explícito ("evidencia breve") y agrupa lo no ejecutado |
| D6 | README de la raíz | a) reescribirlo como puerta de entrada; b) conservar su contenido de la base y añadir solo un aviso inicial que enlaza a `docs/README.md`; c) no tocarlo en absoluto | **b** (elegida): respeta el README de la base y deja el entregable localizable desde la raíz. `VALIDACION_BASE.md` intacto y enlazado |

## Criterios de aceptación

Antes del commit de contenido. `CLONE` es un clon desde la ruta local (nunca la URL de GitHub ni
`git push` desde él) en `scratchpad/clone-006`, con nombre único para no compartir el proyecto ni el
volumen de Compose con el repositorio, con los cambios del árbol de trabajo aplicados, sin `.env` previo y
con los puertos 4200/8080 libres.

- [x] CA1: arranque reproducible desde `docs/README.md`. En `CLONE`, los comandos de "Arranque" copiados
  tal cual → `.env` con permisos `600` y `POSTGRES_PASSWORD` no vacía (comprobado con
  `grep -c '^POSTGRES_PASSWORD=.\+' .env` → 1, sin imprimir el valor); `docker compose up -d --build --wait`
  → 3 servicios `healthy`; `./scripts/smoke-test.sh` → `SMOKE TEST CORRECTO`.
- [x] CA2: guía § 3 literal en `CLONE`: `./scripts/verify.sh` → exit 0 (tests y bundle);
  `docker compose config` → exit 0 (salida a `/dev/null`); `build --no-cache`, `up --detach`, `ps`,
  `smoke-test.sh` → `SMOKE TEST CORRECTO`; `ps` repetido → 3 `healthy` en ≤ 60 s; `logs --tail=150`
  sin `POSTGRES_PASSWORD` ni la contraseña (`grep -c` → 0); `down` → exit 0.
- [x] CA3: guía § 2 y § 1 (`git fetch` y `git pull` contra el clon local, nunca contra GitHub; § 1
  sobre `253aaf4` en un segundo clon limpio).
  - `git diff --stat app-base-v1.0.0...HEAD` → falla con `unknown revision` (si el tag existiera,
    se actualiza `docs/README.md`); `git diff --stat 253aaf4...HEAD` y
    `git log --oneline 253aaf4..HEAD` → exit 0, coherentes con `docs/README.md`.
  - El `grep` de secretos de § 2 → `REVISAR POSIBLE SECRETO` no aparece.
  - `./scripts/verify-local-stack.sh` en la rama → `STACK LOCAL CORRECTO`; después
    `ss -ltnp 'sport = :8080 or sport = :4200'` → vacío (si quedan, se registra y se
    citan en `docs/README.md` con la deuda).
- [x] CA4: guía § 5 en `infra/envs/plan-check` con la imagen fijada: `fmt -check -recursive`,
  `init -backend=false`, `validate` → exit 0; `plan` → `63 to add`, igual que `docs/README.md`.
- [x] CA5: enlaces. `lychee --offline --include-fragments` (imagen fijada por digest) sobre
  `README.md docs/*.md infra/README.md` → 0 errores. Alternativa si no hay imagen: script local en
  el scratchpad que comprueba con `test -e` cada destino relativo y cada ancla contra los títulos
  → 0 rotos. Negativo: un enlace roto añadido en una copia → detectado.
- [x] CA6: puerta de entrada y README de la raíz.
  - `docs/README.md` enlaza `arquitectura.md`, `cd.md`, `evidencias.md`, `seguridad.md`,
    `observabilidad.md`, `runbook.md`, `../infra/README.md` y `../spec/` (`grep -c` de cada ruta
    ≥ 1); no contiene `npm 10`, `Node.js 20`, `git push`, `git tag` ni `docker compose up --build`
    sin `.env` válido (`grep` → 0).
  - `git diff --numstat 1916df2 -- README.md` → 0 líneas borradas; las líneas añadidas son solo el
    aviso inicial, que enlaza a `docs/README.md`.
- [x] CA7: preguntas de revisión. Las 6 de la guía § 6 aparecen literalmente en `docs/README.md`
  (`grep -cF` de cada una ≥ 1), cada una con respuesta y al menos un enlace que resuelve (CA5).
- [x] CA8: `docs/arquitectura.md` tiene los 3 diagramas, la tabla de decisiones con spec de origen
  y "Antes de producción". Con D1a en Mermaid: `mmdc` (imagen fijada) renderiza cada bloque → exit 0.
- [x] CA9: `docs/cd.md`.
  - Contiene versionado, flujo dev/prod con aprobación, promoción por digest, plan/apply, verificación
    de solo lectura, rollback con tiempos, OIDC (trust policy con `aud` y `sub` por entorno, sin
    `*` en `sub`) y evolución.
  - El único bloque ```` ```yaml ```` del documento, extraído con `awk` a
    `.github/workflows/cd.yml` de un directorio del scratchpad, pasa actionlint (imagen por digest)
    → exit 0.
  - Cada `uses:` del ejemplo está fijado por SHA de 40 hex con `# vX.Y.Z`, y el SHA coincide con
    `git ls-remote https://github.com/<action> refs/tags/vX.Y.Z` (o el tag anotado `^{}`).
  - `grep -nE 'aws_access_key_id|AWS_SECRET_ACCESS_KEY|secrets\.AWS' docs/cd.md` → 0.
  - `test ! -e .github/workflows/deploy.yml` y `git diff --stat 1916df2..HEAD -- .github/` vacío.
- [x] CA10: coherencia. `grep -n 'spec 006' infra/README.md` → 0 (sustituido por el enlace);
  `grep -nE 'smoke[- ]test' docs/*.md` → cada coincidencia es local o de CI; `docs/evidencias.md` enlaza los 6 `tasks.md` de 000-005 y separa validado, no
  ejecutado y riesgo residual.
- [x] CA11: sin secretos ni cambios fuera de documentación. Gitleaks (imagen de `ci.yml`) con
  `git --redact` → `no leaks found`; `git diff --name-only 1916df2..HEAD` → solo `README.md` (aviso),
  `docs/*.md`, `infra/README.md` y `spec/**`.
- [x] CA12: sin regresión: `validate` en verde (en particular `verify.sh`, Compose y
  `SMOKE TEST CORRECTO`, actionlint, Terraform y `promtool`).

## Riesgos

| Riesgo | Mitigación |
|---|---|
| El README de la raíz conserva instrucciones de la base que fallan (contraseña vacía, Node 20 y npm 10) | El aviso inicial lo dice explícitamente y remite a `docs/README.md`; registrado como riesgo residual |
| `docs/README.md` describe comandos que dejan de funcionar con cambios futuros | CA1-CA4 los ejecutan en un clon limpio; deuda: comprobación de enlaces y del arranque en CI |
| El workflow de ejemplo se toma por implementado | Marcado como propuesta, fuera de `.github/workflows/`, y "No ejecutado" explícito |
| SHAs de actions del ejemplo desactualizados | Verificados con `git ls-remote` (CA9); al implementarlo, Dependabot los mantiene |
| Rol de apply de Terraform con permisos amplios | Documentado con *permissions boundary*, nombres acotados y un rol por ambiente; residual |
| Duplicar contenido entre `docs/README.md` y el resto de `docs/` | `docs/README.md` resume en 1-2 líneas y enlaza; las tablas viven en un solo sitio |
| El evaluador ejecuta `docker compose config` y ve la contraseña local | Contraseña aleatoria solo local; `docs/README.md` recomienda `--quiet` (R8) |
| Mermaid no renderiza fuera de GitHub | `mmdc` en CA8; el ASCII de `infra/README.md` se mantiene |

**No ejecutado (sin cuenta AWS ni remoto):**
- El workflow de CD, la federación OIDC, `crane copy` a ECR, `apply` y la verificación contra el ALB.
- `git pull` y `git fetch --all --tags` de la guía (dependen del remoto).
- Primera ejecución del CI en GitHub (los commits de esta spec no la disparan por `paths-ignore`).
