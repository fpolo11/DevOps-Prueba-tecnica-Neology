# 002 - Infraestructura como código en AWS con Terraform

- **Estado:** Implementada
- **Requisito:** PRUEBA_TECNICA.md § 3 Infraestructura como código (15 pts) y § 4 (privilegio mínimo,
  inyección de secretos, escaneo de infraestructura); GUIA_EVALUACION.md § 5 Infraestructura

## Contexto y problema

No existe código de infraestructura (`infra/` no existe; la skill `validate` omite el paso
Terraform). No hay cuenta AWS disponible: la entrega es una base Terraform validable sin cuenta más
la documentación de lo que solo se comprueba al aplicar (PRUEBA_TECNICA.md § 3 no exige aplicar). El evaluador ejecutará `terraform fmt -check -recursive`, `init -backend=false`,
`validate` y `plan` en el directorio que indiquemos, y revisará aislamiento de red, secretos,
estado remoto, variables por ambiente, permisos y estrategia de despliegue. Datos del código actual
que condicionan el diseño:

- Backend: puerto 8080, perfil `postgres`, variables `DB_URL`, `DB_USERNAME`, `DB_PASSWORD`
  (obligatoria), `FRONTEND_URL`; readiness en `/actuator/health/readiness`; apagado de 20 s.
- Frontend: la SPA llama a rutas relativas `/neo/*`; `nginx.conf` hace `proxy_pass http://backend:8080`
  con nombre estático, así que nginx **no arranca** si `backend` no resuelve.
- CI publica en GHCR (`sha-<7>`, `X.Y.Z`); el job `security` ya ejecuta Trivy `fs --scanners
  vuln,misconfig` con gate CRITICAL sobre todo el repo, por lo que también evaluará `infra/`.
- `.gitignore` no cubre artefactos de Terraform.

## Objetivo

Propuesta mínima, coherente y validable sin cuenta AWS que despliegue el stack actual en ECS Fargate
con RDS PostgreSQL 16, red segmentada, secretos gestionados por AWS y variables `dev`/`prod`.

## Alcance

- Incluye: `infra/` (módulos propios `network`, `database`, `app`; raíces `envs/dev` y `envs/prod`),
  `infra/README.md` breve (uso, bootstrap del estado, plan sin credenciales), entradas Terraform en
  `.gitignore`, excepciones en línea justificadas si Trivy las exige, paso Terraform de la
  skill `validate` adaptado a `envs/*`.
- No incluye: `terraform apply`/`destroy` ni `plan` contra una cuenta real; creación del bucket de
  estado (se documenta); dominio, Route 53, certificados ACM y listener HTTPS (se documentan como requisito de prod);
  job `terraform` en CI y Dependabot `terraform` (se documentan, D6);
  WAF, CloudFront, VPC Flow Logs, KMS CMK, ECS Exec; usuario de aplicación no maestro en PostgreSQL
  (se documenta); cambios en nginx o `/actuator` (003); alarmas, métricas y dashboards (004);
  procedimiento de restauración, RPO/RTO (005); pipeline de CD y rol OIDC (006); Kubernetes y
  módulos de terceros.

## Diseño

1. **Versiones:** `required_version = ">= 1.11, < 2.0"` (necesario para `use_lockfile`), provider
   `hashicorp/aws ~> 6.x` (menor exacta al implementar), `.terraform.lock.hcl` versionado con hashes
   `linux_amd64` (otras plataformas: `terraform providers lock`, documentado). Si no hay binario local, Terraform se ejecuta con
   `hashicorp/terraform:<1.x.y>@sha256:<digest>` (mismo valor en README, skill y CI):
   `docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/repo:Z" -w /repo/infra/envs/dev <img> validate`.
2. **Red (`network`):** VPC por ambiente (dev `10.10.0.0/16`, prod `10.20.0.0/16`), 2 AZ declaradas
   en variables (sin data sources, para poder planificar sin credenciales). Tres niveles: públicas
   (solo ALB y NAT, IGW), privadas (tareas ECS, salida por NAT, sin IP pública) y aisladas (RDS,
   tabla de rutas sin `0.0.0.0/0`). Endpoint gateway S3 (gratuito, capas de ECR).
   `aws_default_security_group` sin reglas. NAT según D3.
3. **Base de datos (`database`):** RDS PostgreSQL 16, `publicly_accessible = false`,
   `storage_encrypted = true` (clave gestionada por AWS), subnet group en las aisladas, parameter
   group con `rds.force_ssl = 1`, `manage_master_user_password = true` (secreto creado y rotado por
   RDS en Secrets Manager; la contraseña no pasa por Terraform ni por el estado). Por variable:
   clase (`db.t4g.micro` dev / `db.t4g.small` prod), `multi_az` (false/true),
   `backup_retention_period` (7/14), `deletion_protection` y snapshot final (false/true),
   `copy_tags_to_snapshot`. La 005 define RPO/RTO y la restauración sobre estos valores.
4. **Aplicación (`app`):**
   - ECR `<proyecto>-<ambiente>/backend` y `<proyecto>-<ambiente>/frontend` (p. ej. `parking-dev/backend`): `image_tag_mutability = "IMMUTABLE"`,
     `scan_on_push`, cifrado AES256 y lifecycle (últimas N imágenes). Imagen =
     `<repo_url>:<var.image_tag>` (D1).
   - ECS cluster Fargate (`containerInsights` por variable), CloudWatch Log Groups por servicio con
     retención por ambiente (7/30 días). Alarmas en 004.
   - Task definitions (`X86_64`, como el runner de CI): `readonlyRootFilesystem = true` con volumen
     efímero en `/tmp` (Fargate no admite `tmpfs`), `stopTimeout = 30` (> 20 s de Spring),
     healthcheck con `wget` igual que Compose, logs `awslogs`. Backend: `SPRING_PROFILES_ACTIVE=postgres`,
     `DB_URL=jdbc:postgresql://<endpoint>:5432/parking?sslmode=require`, `FRONTEND_URL` del ALB y
     `secrets` `DB_USERNAME`/`DB_PASSWORD` desde las claves JSON del secreto de RDS (D5).
   - Servicios con `assign_public_ip = false`, `deployment_circuit_breaker { rollback = true }`,
     `desired_count` por ambiente (1 dev / 2 prod). Topología según D2.
   - ALB público, `drop_invalid_header_fields = true`, `deletion_protection` en prod. Solo listener 80
     en esta base; HTTPS (ACM, `ELBSecurityPolicy-TLS13-1-2-2021-06`, 80 → redirect) se documenta
     como requisito antes de prod.
   - Security groups encadenados por referencia a SG (sin CIDR salvo el ALB): ALB (80 desde
     internet) → frontend 8080 → backend 8080 → RDS 5432. Egress acotado por puerto/destino.
   - IAM: rol de ejecución con política propia (ECR pull de los dos repos, `ecr:GetAuthorizationToken`,
     `logs:CreateLogStream`/`PutLogEvents` en sus grupos, `secretsmanager:GetSecretValue` solo en el
     ARN del secreto de RDS); roles de tarea separados por servicio y sin permisos (la app no llama a
     AWS). Sin `AdministratorAccess` ni políticas con `Resource: "*"` salvo `GetAuthorizationToken`.
5. **Ambientes y estado:** `envs/<env>/` con `versions.tf`, `providers.tf` (`default_tags`
   Project/Environment/ManagedBy), `backend.tf` (`backend "s3"` con `key` por ambiente,
   `encrypt = true`, `use_lockfile = true`: bloqueo nativo en S3 sin DynamoDB; `bucket` y `region`
   por `-backend-config=backend.hcl`, solo se versiona `backend.hcl.example`), `main.tf`,
   `variables.tf`, `outputs.tf` y `terraform.tfvars` versionado **sin secretos** para que
   `terraform plan` no pida variables. Bucket de estado (versionado, cifrado, acceso público
   bloqueado): bootstrap documentado, no implementado.
6. **Plan sin credenciales (D7):** con `backend "s3"` declarado, `init -backend=false` seguido de
   `plan` falla ("Backend initialization required"). Raíz `infra/envs/plan-check/` sin bloque
   backend que llama a los mismos módulos con valores de `dev`; provider con
   `skip_credentials_validation`, `skip_requesting_account_id`, `skip_metadata_api_check`,
   `skip_region_validation` y credenciales ficticias literales no secretas. Los cuatro comandos de
   la guía (`fmt -check -recursive`, `init -backend=false`, `validate`, `plan`) se ejecutan tal cual
   en ese directorio. `dev` y `prod` conservan el estado remoto real. Si el provider exige llamadas
   a la API, se registra como no ejecutado con el error.
7. **Salidas:** URL/DNS del ALB, URLs de ECR, cluster y servicios ECS, ARNs de roles de ejecución y
   tarea (para `iam:PassRole` del CD), endpoint de RDS, ARN del secreto (no su valor), log groups y
   VPC/subredes.
8. **Escaneo de IaC:** Trivy `config` con la imagen fijada en `ci.yml`; gate CRITICAL igual que en
   001. Hallazgos inherentes (ingress público del ALB, listener HTTP sin certificado, egress 443 vía
   NAT) se tratan con diseño o con excepción **en línea** (`#trivy:ignore:<ID>` sobre el recurso
   concreto, con comentario de justificación). No se agregan esos IDs a `.trivyignore`: ignorarían
   la regla en todo `infra/` y anularían el gate negativo de CA10. Las reglas de SG viven en el
   módulo dueño del SG (Trivy no evalúa reglas cuyo `security_group_id` es una variable).

Descartado: módulos `terraform-aws-modules/*` (opacidad y versión extra que auditar); workspaces;
DynamoDB para el bloqueo (sustituido por `use_lockfile`); `random_password` (contraseña en el estado);
tareas en subredes públicas para ahorrar NAT (rompe la segmentación).

## Decisiones del gate de change

Aprobadas: D1b, D2a, D3a, D4a, D5a, D6a y D7b.

| # | Decisión | Opciones | Recomendación |
|---|---|---|---|
| D1 | Registro | a) GHCR (ECS necesita `repositoryCredentials` con PAT en Secrets Manager o paquetes públicos); b) ECR en la IaC; CI sigue en GHCR y la 006 documenta la promoción/push a ECR por OIDC | **b**: sin credenciales de larga duración, escaneo e inmutabilidad nativos; `ci.yml` no cambia en 002 |
| D2 | Frontend | a) nginx en ECS detrás del ALB y `backend` resuelto con ECS Service Connect (alias `backend:8080`); b) ALB con ruta `/neo/*` → backend (exige que nginx arranque sin resolver `backend`: depende de 003); c) S3 + CloudFront (otro artefacto, rompe build once) | **a**: misma topología y config que Compose, sin tocar nginx; backend no expuesto en el ALB. `/actuator/` vía nginx queda público hasta la 003 |
| D3 | Salida de las privadas | a) NAT único en dev y uno por AZ en prod; b) interface endpoints (ECR api/dkr, logs, secretsmanager: 4 x 2 AZ ≈ USD 58/mes) en ambos; c) NAT en dev, endpoints en prod | **a** con variable `single_nat_gateway` (NAT ≈ USD 33/mes + datos, orientativo); endpoints documentados como endurecimiento de prod |
| D4 | Estructura | a) `infra/modules/*` + `infra/envs/{dev,prod}` (estado y backend separados); b) una raíz + workspaces | **a**: aislamiento de estado y credenciales por ambiente, `plan` directo en `envs/dev`; requiere adaptar la skill `validate` |
| D5 | Credenciales de BD | a) secreto maestro gestionado por RDS inyectado por `secrets` de ECS; `DB_URL` como variable normal; b) `random_password` + secreto propio (contraseña en el estado); c) argumentos write-only (`password_wo`) con secreto propio | **a**: nada sensible en estado ni repo. Riesgos: la app usa el usuario maestro y la rotación exige `update-service --force-new-deployment` (sin reconstruir imágenes) |
| D7 | `plan` sin cuenta | a) `backend_override.tf` local + credenciales ficticias documentados en el README; b) raíz `infra/envs/plan-check/` sin backend | **b**: la secuencia literal de la guía funciona sin pasos extra |
| D6 | Terraform en CI | a) skill `validate` local + Trivy misconfig ya existente en el job `security`; job `terraform` y Dependabot `terraform` documentados en `infra/README.md`; b) implementar el job `terraform` y Dependabot `terraform` | **a** (versión recortada): Trivy ya escanea `infra/` en CI; el job queda como siguiente paso |

## Criterios de aceptación

Comandos con el binario o la imagen fijada del punto 1 del diseño (`<tf>`: `docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -e CHECKPOINT_DISABLE=1 -v "$PWD:/repo:Z" -w /repo/infra/envs/<env> <imagen>`): CA1 desde la raíz del repo; CA2 y CA4 desde `infra/envs/<env>`.

- [x] CA1: formato — `<tf> -chdir=infra fmt -check -recursive` → exit 0, sin salida.
- [x] CA2: válido sin backend — en `dev`, `prod` y `plan-check`: `<tf> init -backend=false && <tf> validate` → `Success! The configuration is valid.`
- [x] CA3: versiones fijas — `grep -rn 'required_version' infra/envs` y `grep -rn 'hashicorp/aws' infra/envs` con restricción acotada; `.terraform.lock.hcl` versionado por ambiente con hashes `linux_amd64`; `grep -rnE 'hashicorp/terraform:[^@ ]+( |$)' infra .claude .github` → vacío.
- [x] CA4: plan sin cuenta real — en `plan-check`: `<tf> init -backend=false && <tf> plan -refresh=false -lock=false -out=/tmp/p` → `Plan: N to add, 0 to change, 0 to destroy.`; si no es viable, queda como no ejecutado con el error registrado.
- [x] CA5: aislamiento — en `terraform show -json` del plan (o en el código si CA4 no es viable): RDS `publicly_accessible=false` y `storage_encrypted=true`; servicios ECS `assign_public_ip=false` en subredes privadas; tabla de rutas aislada sin `0.0.0.0/0`.
- [x] CA6: SG encadenados — `grep -rn '0.0.0.0/0' infra/modules` → solo ingress del ALB y egress justificado; ingress de RDS, backend y frontend solo con `security_groups`/`referenced_security_group_id`.
- [x] CA7: sin secretos — `grep -rniE '(password|secret)\s*=\s*"' infra` → vacío; `grep -rn 'random_password' infra` → vacío; `git ls-files | grep -E '\.tfstate|\.terraform/|backend\.hcl$|\.tfplan'` → vacío; Gitleaks (`security-scan`) → `no leaks found`.
- [x] CA8: privilegio mínimo IAM — rol de ejecución sin políticas gestionadas amplias; `Resource "*"` solo en `ecr:GetAuthorizationToken`; `GetSecretValue` limitado al ARN del secreto de RDS; roles de tarea distintos del de ejecución y sin políticas.
- [x] CA9: gate IaC — `docker run --rm -v "$PWD:/repo:ro,Z" "$TRIVY_IMAGE" config --severity CRITICAL --exit-code 1 --ignorefile /repo/.trivyignore /repo/infra` → exit 0; gate `fs` del job `security` sigue en exit 0; reporte HIGH registrado; excepciones solo en línea sobre el recurso, con justificación.
- [x] CA10: gate negativo — en copias temporales: (A) egress `0.0.0.0/0` en el SG de RDS → exit 1 (`AWS-0104`; la excepción del egress 443 de las tareas no lo cubre); (C) sin las excepciones en línea → exit 1. Trivy 0.77 no marca CRITICAL un ingress `0.0.0.0/0` a 5432 ni RDS público (`AWS-0107` es HIGH y solo puertos sensibles): eso lo cubre CA5.
- [x] CA11: variables por ambiente — `diff infra/envs/dev/terraform.tfvars infra/envs/prod/terraform.tfvars` → difieren CIDR, `multi_az`, `deletion_protection`, NAT, `desired_count`, retención de logs y backups.
- [x] CA12: contrato de la tarea — task definitions con `readonlyRootFilesystem=true`, `stopTimeout=30`, `SPRING_PROFILES_ACTIVE=postgres`, `DB_URL` con `sslmode=require`, `DB_PASSWORD` en `secrets` (no en `environment`) y log driver `awslogs`.
- [x] CA13: herramientas — skill `validate` ejecuta Terraform en cada `infra/envs/*`; `infra/README.md` documenta el job `terraform` de CI, HTTPS y el bootstrap del estado.
- [x] CA14: sin regresión local — `validate` (`verify.sh`, Compose y smoke test) → `SMOKE TEST CORRECTO`.

## Riesgos

- Nada se aplica en AWS: errores solo detectables en `apply` (cuotas, nombres únicos, Service Connect
  escribiendo `/etc/hosts` con raíz de solo lectura, orden de arranque frontend/backend). Mitigación:
  `depends_on` del servicio frontend sobre el backend; riesgo residual declarado.
- Usuario maestro de RDS en la app y rotación del secreto (por defecto 7 días): conexiones nuevas
  fallan tras rotar hasta redesplegar. Mitigación: documentar redespliegue forzado y usuario de app
  dedicado antes de producción (003/005).
- `/actuator/` expuesto vía nginx hasta la 003 y HTTP sin TLS en ambos ambientes hasta configurar
  ACM (documentado como requisito antes de prod).
- Trivy misconfig sobre `infra/` puede romper el job `security` actual (CRITICAL de SG públicos).
  Mitigación: CA9 antes del commit y excepciones en línea acotadas al recurso.
- `terraform.tfvars` versionado: riesgo de que alguien añada un secreto; mitigación: Gitleaks y
  regla en `infra/README.md`.
- Volumen efímero `/tmp` en Fargate: ECS lo crea con dueño root y modo 0755, así que los UID
  10001 y 101 no pueden escribir. Lo más probable es que las tareas fallen en el primer `apply`.
  Solución prevista para la 003: `VOLUME ["/tmp"]` en ambos Dockerfiles.
- ECR vacío en el primer `apply` (CI publica en GHCR): los servicios no arrancan hasta copiar las
  imágenes (`crane`/`skopeo`) y fijar `image_tag`; orden documentado en el README (006 lo automatiza).
- Lockfile solo con hashes `h1:` de `linux_amd64`: `init` en otra plataforma valida por `zh:` y
  agrega su `h1:` (ensucia el árbol, no falla).
- Costes orientativos sin calculadora (dev ≈ USD 80/mes con NAT, ALB, RDS micro y 2 tareas).
- Imagen `hashicorp/terraform` (licencia BUSL) y su digest no los actualiza Dependabot: revisión manual.
