# Tasks - 002

## Gate y roadmap

- [x] T0 D1b, D2a, D3a, D4a, D5a, D6a y D7b aprobadas en el gate de `change`; `spec/roadmap.md`: 002
  en `Aprobada`, luego `Implementada` al cerrar.

## Plan de commits

1. `docs(spec)`: aprobar la spec (spec, tasks, roadmap).
2. `feat(infra)`: módulos `network`, `database` y `app` + `.gitignore` (T2-T5, T11).
3. `feat(infra)`: raíces `dev`, `prod` y `plan-check` con lockfiles (T6, T6b, T7).
4. `docs(infra)`: `infra/README.md` y paso 4 de la skill `validate` (T8, T9).
5. `docs(spec)`: cierre con evidencia (T12-T15).

Cada commit con `.tf` pasa CA1, CA2 y CA9 por sí solo (el job `security` escanea `infra/` en cada push).

## Implementación

- [x] T1 Herramienta: comprobar binario local de Terraform; si no hay, fijar
  `hashicorp/terraform:<1.x.y>@sha256:<digest>` (última 1.x estable) y registrar la versión.
- [x] T2 `.gitignore`: `.terraform/`, `*.tfstate`, `*.tfstate.*`, `*.tfplan`, `crash.log`,
  `override.tf`, `*_override.tf`, `.terraform.tfstate.lock.info`, `infra/**/backend.hcl` (se versionan `.terraform.lock.hcl`,
  `terraform.tfvars` y `backend.hcl.example`; comprobar con `git check-ignore -v`).
- [x] T3 `infra/modules/network`: VPC, 3 niveles de subred en 2 AZ, IGW, NAT (`single_nat_gateway`),
  tablas de rutas (aisladas sin salida), endpoint gateway S3, `aws_default_security_group` vacío.
- [x] T4 `infra/modules/database`: subnet group aislado, parameter group `rds.force_ssl=1`, SG 5432
  desde el SG del backend, RDS PostgreSQL 16 cifrado, no público, `manage_master_user_password`,
  backups, Multi-AZ, protección y snapshot final por variable.
- [x] T5 `infra/modules/app`: ECR (inmutable, scan, lifecycle), cluster, log groups, IAM (ejecución
  acotada + roles de tarea vacíos), SG encadenados, ALB/target group/listener 80,
  task definitions y servicios con circuit breaker; topología según D2: namespace
  `aws_service_discovery_http_namespace`, `portMappings[].name` y `service_connect_configuration`
  (backend servidor con alias `backend:8080`, frontend cliente); target group tipo `ip`, health
  check `/` en 8080, `deregistration_delay = 30`; `DB_URL` con `aws_db_instance.address`;
  `secrets` con `<arn>:username::` y `<arn>:password::`; `map_public_ip_on_launch = false`.
- [x] T6 `infra/envs/dev` y `infra/envs/prod`: `versions.tf`, `providers.tf` (`default_tags`),
  `backend.tf` (S3 + `use_lockfile`), `backend.hcl.example`, `main.tf`,
  `variables.tf`, `outputs.tf`, `terraform.tfvars` sin secretos.
- [x] T6b `infra/envs/plan-check` (D7): sin backend, provider con `skip_*` y credenciales ficticias,
  módulos con valores de `dev`.
- [x] T7 `.terraform.lock.hcl` por raíz (`dev`, `prod`, `plan-check`) con hashes `linux_amd64`.
- [x] T8 `infra/README.md`: comandos (local y Docker), bootstrap del bucket de estado, plan sin
  credenciales, cómo rotar el secreto de BD (redespliegue forzado), costes orientativos, HTTPS como requisito de prod,
  job `terraform` de CI propuesto (D6) y lo no aplicado.
- [x] T9 `.claude/skills/validate/SKILL.md`: paso 4 recorre `infra/envs/*` (fmt recursivo desde `infra`).
- [x] T10 D6=a: sin cambios en `ci.yml` ni en `dependabot.yml`; job `terraform` documentado en T8.
- [x] T11 Trivy `config` sobre `infra/`: corregir por diseño o añadir excepciones en línea
  (`#trivy:ignore:<ID>`) sobre el recurso concreto, con justificación; nunca por ID en `.trivyignore`.

## Validación

- [x] T12 CA1-CA4 en `dev` y `prod`; CA5-CA8 y CA11-CA12 por `grep`/`terraform show -json`.
- [x] T13 CA9 (gate IaC y gate `fs` del job `security`) y CA10 (negativo en copia temporal).
- [x] T14 `validate` (incluye CA14) y `security-scan` (se tocan workflows y dependencias).
- [x] T15 Registrar como no ejecutado: `apply`, `plan` con credenciales reales, `init` con backend
  S3, pull desde ECR, Service Connect, health checks del ALB, rotación del secreto y costes reales.

## Evidencia

| Comando | Resultado |
|---|---|
| T1: herramienta | sin binario local; `hashicorp/terraform:1.17.3@sha256:6d6999df…`; provider `hashicorp/aws ~> 6.75` (6.75.0) |
| T2: `git check-ignore -v` | ignora `*.tfstate` e `infra/**/backend.hcl`; no ignora `terraform.tfvars`, `.terraform.lock.hcl` ni `backend.hcl.example` |
| `fmt -check -recursive` (CA1) | exit 0 |
| `init -backend=false` + `validate` en `network`, `database`, `app` | `Success! The configuration is valid.` x3 |
| Trivy `config` CRITICAL sobre `infra/` (CA9) | exit 0; MEDIUM restantes: `AWS-0176` (IAM auth RDS), `AWS-0177` (deletion protection, por variable), `AWS-0178` (Flow Logs, fuera de alcance) |
| CA10 (A) egress `0.0.0.0/0` en SG de RDS | exit 1 (`AWS-0104` en `modules/database`) |
| CA10 (C) sin excepciones en línea | exit 1: `AWS-0054` (listener HTTP) y `AWS-0104` x2 (egress 443 de tareas) |
| Hallazgo: Trivy 0.77 y `AWS-0107` | HIGH y solo puertos sensibles (22 sí, 5432 no); ingress a 5432 y RDS público no son CRITICAL → cubiertos por CA5 |
| Hallazgo: reglas con `security_group_id` por variable | Trivy no las evalúa → la regla 5432 se movió al módulo `database` |
| Gate `fs` como el job `security` de CI (repo + `infra/`) | exit 0 |
| `init -backend=false` + `validate` en `dev`, `prod` y `plan-check` (CA2) | `Success! The configuration is valid.` x3; provider `hashicorp/aws` 6.75.0 |
| `plan` en `plan-check` tras `init -backend=false`, sin cuenta (CA4) | `Plan: 57 to add, 0 to change, 0 to destroy.` (sin `-refresh=false`) |
| CA5 sobre `show -json` del plan | RDS `publicly_accessible=false`, `storage_encrypted=true`, `manage_master_user_password=true`, sin `password`; ECS `assign_public_ip=false` x2; subredes públicas `map_public_ip_on_launch=false`; tabla aislada sin rutas |
| CA6 `grep 0.0.0.0/0 infra/modules` | SG: solo ingress 80 del ALB y egress 443 de tareas (con excepción en línea); el resto son rutas IGW/NAT |
| CA7 `grep` de secretos y `random_password`; Gitleaks `dir infra` | vacío; `no leaks found` (credenciales `mock-*` de `plan-check` no se detectan como secreto) |
| CA8 `grep '"*"'` y políticas gestionadas | solo `ecr:GetAuthorizationToken`; ninguna política gestionada |
| CA11 `diff` de `terraform.tfvars` dev/prod | 28 líneas difieren (CIDR, NAT, clase, Multi-AZ, backups, protección, réplicas, logs, Insights) |
| CA12 en código (`container_definitions` es desconocido en el plan) | `readonlyRootFilesystem`, `stopTimeout=30`, perfil `postgres`, `sslmode=require`, `DB_PASSWORD` por `valueFrom`, `awslogs` |
| `dev` vs `prod` | `versions`, `providers`, `variables`, `main`, `outputs` idénticos; `backend.tf` difiere solo en `key` |
| Lockfiles | 3 raíces: `hashicorp/aws` 6.75.0, 1 `h1:` (linux_amd64) y 16 `zh:` |
| Trivy `config` y gate `fs` como CI, con las raíces | exit 0 y exit 0; 0 HIGH/CRITICAL sin excepción |
| Skill `validate` paso 4 ejecutado tal como está escrito (T9) | `fmt` exit 0; `validate` OK en `dev`, `prod` y `plan-check`; `Plan: 57 to add` |
| `fmt -check -recursive` literal desde `plan-check` | exit 0 |
| T10 (D6=a) | `ci.yml` y `dependabot.yml` sin cambios; job `terraform` propuesto en `infra/README.md` |
| `validate` paso 1: `verify.sh` (CA14) | exit 0; 4 tests, 0 fallas |
| `validate` paso 2: `compose up --build --wait` + smoke + `down` (CA14) | `SMOKE TEST CORRECTO` |
| `validate` paso 3: actionlint | exit 0 |
| `validate` paso 4 al cierre (T14) | `fmt` exit 0; `validate` OK x3; `Plan: 57 to add, 0 to change, 0 to destroy.` |
| `security-scan`: Gitleaks (historial) / Trivy fs con `infra/` | `no leaks found` (29 commits) / exit 0; imágenes omitidas (sin cambios en Dockerfiles) |

## Revisión (code-reviewer)

Veredicto: listo para commit, sin bloqueantes. Recomendado: el volumen `/tmp` de Fargate no es
escribible por los UID de la app. Queda documentado en el README, con la solución
(`VOLUME ["/tmp"]`) asignada a la 003. Menores corregidos en documentación: nombre de los repos ECR
en la spec y alcance de la lectura del secreto en el README. Al backlog del roadmap: condición
`aws:SourceAccount` en la trust policy, `name_prefix` + `create_before_destroy` en el parameter
group y el target group, descripción ASCII del lifecycle de ECR, logs del proxy de Service Connect
y validación del marcador `image_tag`.

## No ejecutado (T15)

- `apply` / `destroy`, `init` con backend S3 y `plan` con credenciales reales (no hay cuenta AWS).
- Descarga de imágenes desde ECR (vacío hasta copiarlas desde GHCR), Service Connect, health checks del ALB.
- Escritura en `/tmp` de Fargate con UID 10001 y 101, rotación del secreto de RDS y costes reales.
