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

- [ ] T1 Herramienta: comprobar binario local de Terraform; si no hay, fijar
  `hashicorp/terraform:<1.x.y>@sha256:<digest>` (última 1.x estable) y registrar la versión.
- [ ] T2 `.gitignore`: `.terraform/`, `*.tfstate`, `*.tfstate.*`, `*.tfplan`, `crash.log`,
  `override.tf`, `*_override.tf`, `.terraform.tfstate.lock.info`, `infra/**/backend.hcl` (se versionan `.terraform.lock.hcl`,
  `terraform.tfvars` y `backend.hcl.example`; comprobar con `git check-ignore -v`).
- [ ] T3 `infra/modules/network`: VPC, 3 niveles de subred en 2 AZ, IGW, NAT (`single_nat_gateway`),
  tablas de rutas (aisladas sin salida), endpoint gateway S3, `aws_default_security_group` vacío.
- [ ] T4 `infra/modules/database`: subnet group aislado, parameter group `rds.force_ssl=1`, SG 5432
  desde el SG del backend, RDS PostgreSQL 16 cifrado, no público, `manage_master_user_password`,
  backups, Multi-AZ, protección y snapshot final por variable.
- [ ] T5 `infra/modules/app`: ECR (inmutable, scan, lifecycle), cluster, log groups, IAM (ejecución
  acotada + roles de tarea vacíos), SG encadenados, ALB/target group/listener 80,
  task definitions y servicios con circuit breaker; topología según D2: namespace
  `aws_service_discovery_http_namespace`, `portMappings[].name` y `service_connect_configuration`
  (backend servidor con alias `backend:8080`, frontend cliente); target group tipo `ip`, health
  check `/` en 8080, `deregistration_delay = 30`; `DB_URL` con `aws_db_instance.address`;
  `secrets` con `<arn>:username::` y `<arn>:password::`; `map_public_ip_on_launch = false`.
- [ ] T6 `infra/envs/dev` y `infra/envs/prod`: `versions.tf`, `providers.tf` (`default_tags`),
  `backend.tf` (S3 + `use_lockfile`), `backend.hcl.example`, `main.tf`,
  `variables.tf`, `outputs.tf`, `terraform.tfvars` sin secretos.
- [ ] T6b `infra/envs/plan-check` (D7): sin backend, provider con `skip_*` y credenciales ficticias,
  módulos con valores de `dev`.
- [ ] T7 `.terraform.lock.hcl` por raíz (`dev`, `prod`, `plan-check`) con hashes `linux_amd64`.
- [ ] T8 `infra/README.md`: comandos (local y Docker), bootstrap del bucket de estado, plan sin
  credenciales, cómo rotar el secreto de BD (redespliegue forzado), costes orientativos, HTTPS como requisito de prod,
  job `terraform` de CI propuesto (D6) y lo no aplicado.
- [ ] T9 `.claude/skills/validate/SKILL.md`: paso 4 recorre `infra/envs/*` (fmt recursivo desde `infra`).
- [ ] T10 D6=a: sin cambios en `ci.yml` ni en `dependabot.yml`; job `terraform` documentado en T8.
- [ ] T11 Trivy `config` sobre `infra/`: corregir por diseño o añadir excepciones en línea
  (`#trivy:ignore:<ID>`) sobre el recurso concreto, con justificación; nunca por ID en `.trivyignore`.

## Validación

- [ ] T12 CA1-CA4 en `dev` y `prod`; CA5-CA8 y CA11-CA12 por `grep`/`terraform show -json`.
- [ ] T13 CA9 (gate IaC y gate `fs` del job `security`) y CA10 (negativo en copia temporal).
- [ ] T14 `validate` (incluye CA14) y `security-scan` (se tocan workflows y dependencias).
- [ ] T15 Registrar como no ejecutado: `apply`, `plan` con credenciales reales, `init` con backend
  S3, pull desde ECR, Service Connect, health checks del ALB, rotación del secreto y costes reales.

## Evidencia

| Comando | Resultado |
|---|---|
