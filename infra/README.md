# Infraestructura en AWS (Terraform)

Propuesta mínima para desplegar la aplicación en AWS. El código es validable sin cuenta: no se ha
aplicado en ninguna cuenta real. Diseño, decisiones y evidencia: `spec/features/002-iac-aws/`.

```text
Internet ──► ALB :80 (subredes públicas)
               │
               ▼
        frontend nginx :8080 ──Service Connect──► backend Spring :8080   (subredes privadas, ECS Fargate)
                                                        │
                                                        ▼
                                              RDS PostgreSQL 16 :5432    (subredes aisladas, sin ruta a internet)
```

## Estructura

| Ruta | Contenido |
|---|---|
| `modules/network` | VPC en 2 AZ con subredes públicas, privadas y aisladas, NAT (`single_nat_gateway`), endpoint S3 |
| `modules/database` | RDS PostgreSQL 16 cifrado, no público, TLS obligatorio, contraseña gestionada por RDS en Secrets Manager, alarmas de CPU, conexiones y almacenamiento |
| `modules/app` | ECR inmutable, ECS Fargate, ALB, Service Connect, IAM mínimo, security groups encadenados, logs (también del proxy de Service Connect) y alarmas del ALB |
| `envs/dev`, `envs/prod` | Raíces por ambiente: estado remoto S3 propio y `terraform.tfvars` sin secretos |
| `envs/plan-check` | Raíz sin backend y con credenciales ficticias para validar y planificar sin cuenta. Reutiliza `dev` por enlaces simbólicos. **Nunca aplicar desde aquí** |

Diferencias por ambiente (`terraform.tfvars`):

| Parámetro | dev | prod |
|---|---|---|
| VPC | `10.10.0.0/16` | `10.20.0.0/16` |
| NAT | uno compartido | uno por AZ |
| RDS | `db.t4g.micro`, sin Multi-AZ, backups 7 días, sin protección | `db.t4g.small`, Multi-AZ, backups 14 días, protección y snapshot final |
| ECS | 1 tarea por servicio | 2 tareas por servicio, Container Insights |
| Logs | 7 días | 30 días |

## Validar sin cuenta AWS

Versiones fijadas: Terraform `>= 1.11, < 2.0` (probado con 1.17.3) y provider `hashicorp/aws ~> 6.75`
(lockfile con 6.75.0). La secuencia de la guía de evaluación funciona tal cual en `envs/plan-check`:

```bash
cd infra/envs/plan-check
terraform fmt -check -recursive   # todo infra/: terraform -chdir=../.. fmt -check -recursive
terraform init -backend=false
terraform validate
terraform plan        # Plan: 63 to add, 0 to change, 0 to destroy.
```

En `envs/dev` y `envs/prod` se validan `init -backend=false` y `validate`; su `plan` requiere el
backend S3 y credenciales reales.

Sin binario local, con la imagen oficial fijada por digest:

```bash
TF_IMAGE="hashicorp/terraform:1.17.3@sha256:6d6999dfef9c3b8c2e2b34bd13cd8c5f856b17565933d505c62add4893891a0f"
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -e CHECKPOINT_DISABLE=1 \
  -v "$PWD:/repo:Z" -w /repo/infra/envs/plan-check "$TF_IMAGE" init -backend=false
# Repetir con validate y plan.
```

Notas:

- `plan-check` usa enlaces simbólicos. En Windows, clonar con `git config core.symlinks true`
  (requiere permisos de enlace) o usar WSL.
- El lockfile solo tiene hashes `h1:` de `linux_amd64`. En otra plataforma `init` valida con los
  hashes `zh:` y agrega el suyo. Para fijarlo: `terraform providers lock -platform=darwin_arm64`.
- Escaneo de IaC: Trivy `config` (job `security` de CI y skill `security-scan`) con gate CRITICAL.
  Excepciones solo en línea (`#trivy:ignore:<ID>`) sobre el recurso, con su justificación:
  listener HTTP del ALB, ALB público y egress 443 de las tareas.

## Secretos y variables

- La contraseña de RDS la genera y rota RDS en Secrets Manager (`manage_master_user_password`).
  No pasa por Terraform, el estado ni el repositorio.
- ECS la inyecta al backend como `DB_USERNAME` y `DB_PASSWORD` (`secrets` con
  `<arn>:username::` y `<arn>:password::`). De los roles de la aplicación, solo el de ejecución puede leerlo.
- `DB_URL` (con `sslmode=require`), `SPRING_PROFILES_ACTIVE` y `FRONTEND_URL` son variables normales.
- `terraform.tfvars` está versionado y **no debe contener secretos**. Gitleaks lo revisa en CI.

## Estado remoto (bootstrap, no implementado)

El bucket de estado se crea una vez por cuenta, fuera de este código:

```bash
BUCKET="<id-cuenta>-parking-tfstate"
aws s3api create-bucket --bucket "$BUCKET" --region us-east-1
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$BUCKET" \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

Cada ambiente usa su propia `key` y bloqueo nativo de S3 (`use_lockfile`, sin DynamoDB):

```bash
cd infra/envs/dev
cp backend.hcl.example backend.hcl   # ignorado por git
terraform init -backend-config=backend.hcl
```

## Despliegue (documentado, no ejecutado)

CI publica las imágenes en GHCR y la infraestructura las toma de ECR. En el primer despliegue:

1. Crear los repositorios ECR: `terraform apply -target=module.app.aws_ecr_repository.this`.
2. Copiar a ECR las imágenes ya escaneadas, sin reconstruir:
   `crane copy ghcr.io/<owner>/parking-backend:sha-<7> <ecr_backend>:sha-<7>` (igual con el frontend).
3. Aplicar con ese tag: `terraform apply -var image_tag=sha-<7>`.

Versiones siguientes: copiar el nuevo tag y aplicar con `-var image_tag`. ECS revierte
automáticamente un despliegue en dos casos: si sus tareas no quedan sanas (circuit breaker) y si
saltan las alarmas de 5xx o de p95 del ALB durante el despliegue (bloque `alarms`). El rollback
manual consiste en aplicar el tag anterior, porque los tags de ECR son inmutables. Criterios,
tiempos, restauración con PITR y respuesta a incidentes: [`docs/runbook.md`](../docs/runbook.md). El CD automatizado (GitHub Actions con OIDC,
ECR y ECS) se describe en [`docs/cd.md`](../docs/cd.md).

**Rotación del secreto de BD:** RDS rota la contraseña en Secrets Manager. Las tareas leen el
secreto al arrancar, así que después de rotar hay que redesplegar sin reconstruir:
`aws ecs update-service --cluster <cluster> --service backend --force-new-deployment`.

## Pendiente antes de producción

- **`/tmp` escribible en Fargate:** resuelto en las imágenes con `VOLUME ["/tmp"]` (spec 003),
  para que Fargate copie los permisos 1777 de Alpine al volumen efímero. Falta verificarlo en una
  cuenta real.
- **HTTPS:** certificado ACM, listener 443 con `ELBSecurityPolicy-TLS13-1-2-2021-06` y
  redirección 80 → 443. Hoy solo hay HTTP.
- **Usuario de aplicación:** crear en PostgreSQL un usuario con privilegios mínimos en lugar del
  usuario maestro.
- **Endpoints de VPC:** interface endpoints para ECR, CloudWatch Logs y Secrets Manager, y egress
  acotado a sus prefijos en lugar de `0.0.0.0/0:443`.
- **Otros:** VPC Flow Logs, WAF en el ALB y autenticación IAM en RDS. Las alarmas de CloudWatch ya están
  definidas (`alarm_actions` vacío hasta configurar SNS; ver `docs/observabilidad.md`). `/actuator` y las cabeceras de nginx ya están resueltos; riesgos y secretos en
  `docs/seguridad.md`.
- **Job `terraform` en CI (propuesto):** por cada raíz de `envs/*`, ejecutar `fmt -check`,
  `init -backend=false` y `validate`, más `plan` en `plan-check`, con la imagen fijada y
  `permissions: contents: read`. Agregarlo también a los `needs` de `publish` y una entrada
  `terraform` en Dependabot. Hoy Trivy ya escanea `infra/` en el job `security`.

## No verificado (requiere una cuenta AWS)

- `apply`, `init` con backend S3 y un `plan` con credenciales reales.
- Que Service Connect resuelva `backend` antes de que nginx arranque.
- Que el volumen efímero `/tmp` de Fargate admita escritura con los UID 10001 y 101.
- Los health checks del ALB, la descarga desde ECR y la rotación del secreto.
- Que las alarmas de CloudWatch y los logs de Service Connect se comporten como se espera.
- El rollback de ECS por alarmas, la restauración con PITR y el failover Multi-AZ.
- Los costos. Estimación orientativa para dev: unos USD 80 al mes (NAT, ALB, RDS micro y 2 tareas).
