# Entrega continua (propuesta, no implementada)

El CI ([`ci.yml`](../.github/workflows/ci.yml)) termina publicando en GHCR imágenes probadas y
escaneadas. Este documento describe cómo llevarlas a AWS. No existe ningún workflow de despliegue
en `.github/workflows/`: el YAML del final es un ejemplo, y no se ha ejecutado porque no hay cuenta
AWS.

## Versionado

- **Commits:** Conventional Commits. `feat` sube la versión menor, `fix` la de parche, y un cambio
  incompatible (`!` o `BREAKING CHANGE`) la mayor.
- **Releases:** tag anotado `vX.Y.Z` sobre un commit de `main` con el CI en verde.
- **Imágenes en GHCR:** las publica el CI.
  - `sha-<7>` en cada push a `main` y en cada tag.
  - `X.Y.Z` y `X.Y` en los tags SemVer; `X.Y` no se genera en prereleases.
  - Sin `latest`: un tag que se mueve impide saber qué está desplegado.
- **ECR:** tags `IMMUTABLE`, así que un tag publicado no se puede sobrescribir. Rollback y auditoría
  apuntan siempre a la misma imagen.

## Flujo por ambiente

| Origen | Ambiente | Imagen | Aprobación |
|---|---|---|---|
| Push a `main` con el CI en verde | dev | `sha-<7>` | Ninguna |
| Tag `vX.Y.Z` con el CI en verde | prod | `X.Y.Z` | Revisores obligatorios en el entorno `prod` de GitHub |

El workflow de CD se dispara con `workflow_run` cuando el CI termina con éxito. Por diseño, nunca
despliega algo que no haya pasado pruebas, escaneo y smoke test. Tiene cuatro entornos de GitHub:

- `dev-plan` y `prod-plan`: sin revisores, solo para el `plan`.
- `dev`: sin revisores.
- `prod`: con revisores y una regla de despliegue que solo admite tags `v*`. `prod-plan` tiene la
  misma regla, sin revisores.

Así cada job recibe un `sub` de OIDC propio, sin comodines, y prod pide aprobación una sola vez.

`concurrency` se agrupa por ambiente y sin cancelar: un despliegue en curso nunca se interrumpe a
medias.

## Pasos

1. **Resolver** el ambiente y la imagen a partir del evento del CI (rama `main` o tag `v*`).
2. **Plan** (rol de lectura): `terraform plan -var image_tag=<tag> -out tfplan`. El plan se guarda
   como artefacto con 1 día de retención. No contiene secretos, porque la contraseña la gestiona
   RDS, pero cualquiera con lectura en el repositorio puede descargarlo.
3. **Promoción sin reconstruir** (rol de despliegue, tras la aprobación en prod):
   - `crane digest` de la imagen en GHCR.
   - `crane copy <ghcr>@<digest> <ecr>:<tag>`.
   - Comprobar que el digest en ECR es el mismo. Si el tag ya existe en ECR con ese digest, se
     omite la copia; ECR rechaza sobrescribirlo.
4. **Apply** del plan guardado. Lo que se aplica es lo que se revisó.
5. **Esperar** con `aws ecs wait services-stable` y comprobar `rolloutState`. Durante el
   despliegue, ECS revierte solo si salta el circuit breaker o las alarmas de 5xx o latencia del
   ALB (ver [`runbook.md`](runbook.md#aplicación)).
6. **Verificación posterior, de solo lectura** contra el ALB:
   - `/` devuelve 200 y contiene `<app-root`.
   - `GET /neo/residentes/pagos` devuelve 200. Solo se comprueba el código HTTP, sin registrar el
     cuerpo, porque contiene placas.

   `scripts/smoke-test.sh` queda para local y CI: empieza por `/actuator/health`, que nginx
   devuelve como 404, y además da de alta vehículos.

## Rollback

- **Automático:**
  - el circuit breaker revierte si las tareas no quedan sanas;
  - las alarmas `<name>-alb-5xx-rate` y `<name>-alb-latency-p95` revierten durante el despliegue,
    y tardan al menos 10 min.
- **Manual:** relanzar el workflow (`workflow_dispatch`) con el tag anterior, que ya está en ECR.
  En urgencias, `aws ecs update-service` con la revisión anterior de la task definition y
  reconciliar después con Terraform.
- **Criterios y tiempos:** [`runbook.md`](runbook.md#3-rollback).

## OIDC y permisos

GitHub emite un token OIDC por job, y AWS lo cambia por credenciales temporales de un rol. No hay
claves estáticas ni secretos de AWS en GitHub. El ARN del rol, la región y el bucket del estado son
variables (`vars`) de cada entorno.

- **Proveedor:** `token.actions.githubusercontent.com` con audiencia `sts.amazonaws.com`.
- **Roles:** uno por ambiente y por función: `parking-<env>-gha-plan` y `parking-<env>-gha-deploy`.
- **Trust policy** del rol de despliegue de prod. Sin `*` en `sub`; cada rol confía solo en su
  entorno:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Federated": "arn:aws:iam::<cuenta>:oidc-provider/token.actions.githubusercontent.com" },
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": {
        "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
        "token.actions.githubusercontent.com:sub": "repo:<owner>/<repo>:environment:prod"
      }
    }
  }]
}
```

Permisos de cada rol:

| Rol | Permisos |
|---|---|
| `gha-plan` | Lectura de los recursos del ambiente. Lectura del estado (`s3:GetObject` sobre `parking/<env>/terraform.tfstate`). `s3:PutObject` y `s3:DeleteObject` sobre `parking/<env>/terraform.tfstate.tflock`, porque `plan` toma el bloqueo (la alternativa es `-lock=false`). `secretsmanager:DescribeSecret` |
| `gha-deploy` | `ecr:GetAuthorizationToken` sobre `*`, porque no admite otro recurso. Push solo a `parking-<env>/backend` y `parking-<env>/frontend`. Estado y bloqueo como el rol de plan, más escritura del estado. Para el apply: recursos de nombre `parking-<env>*` (servicios ECS `service/parking-<env>/backend` y `/frontend`), `iam:PassRole` limitado a los ARN de las salidas `execution_role_arn` y `task_role_arns`, y un *permissions boundary* que impide crear roles sin él |

El rol de despliegue sigue siendo amplio, porque Terraform gestiona red, ECS y RDS. El boundary,
el filtro de nombres y la aprobación en prod lo acotan; es un riesgo residual aceptado.

## Workflow de ejemplo

Actions fijadas por SHA, con permisos mínimos por job y `persist-credentials: false`. `crane` se
ejecuta desde su imagen oficial fijada por digest. Los SHAs de `checkout`, `upload-artifact`,
`download-artifact` y `login-action` son los de `ci.yml`. Los de `configure-aws-credentials` y
`setup-terraform` se comprobaron con `git ls-remote` contra sus tags.

```yaml
name: CD

on:
  workflow_run:
    workflows: [CI]
    types: [completed]
  workflow_dispatch:
    inputs:
      environment:
        description: Ambiente
        type: choice
        options: [dev, prod]
      image_tag:
        description: Tag ya publicado (sha-<7> o X.Y.Z), p. ej. para un rollback
        required: true

permissions:
  contents: read

env:
  CRANE_IMAGE: gcr.io/go-containerregistry/crane:v0.22.1@sha256:1f968817b95790bed063f71175aa6b8ff879fa17064020415f3e18bb6e6a36e1
  TF_VERSION: "1.17.3"

jobs:
  resolve:
    if: >-
      github.event_name == 'workflow_dispatch' ||
      (github.event.workflow_run.conclusion == 'success' && github.event.workflow_run.event == 'push')
    runs-on: ubuntu-24.04
    outputs:
      environment: ${{ steps.r.outputs.environment }}
      image_tag: ${{ steps.r.outputs.image_tag }}
      sha: ${{ steps.r.outputs.sha }}
    steps:
      - id: r
        env:
          EVENT: ${{ github.event_name }}
          IN_ENV: ${{ inputs.environment }}
          IN_TAG: ${{ inputs.image_tag }}
          HEAD_BRANCH: ${{ github.event.workflow_run.head_branch }}
          HEAD_SHA: ${{ github.event.workflow_run.head_sha }}
        run: |
          set -euo pipefail
          if [[ "$EVENT" == "workflow_dispatch" ]]; then
            [[ "$IN_TAG" =~ ^(sha-[0-9a-f]{7}|[0-9]+\.[0-9]+\.[0-9]+)$ ]] || { echo "tag no válido"; exit 1; }
            environment="$IN_ENV" image_tag="$IN_TAG" sha="$GITHUB_SHA"
          elif [[ "$HEAD_BRANCH" == "main" ]]; then
            environment="dev" image_tag="sha-${HEAD_SHA:0:7}" sha="$HEAD_SHA"
          elif [[ "$HEAD_BRANCH" =~ ^v([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
            environment="prod" image_tag="${BASH_REMATCH[1]}" sha="$HEAD_SHA"
          else
            echo "Ni main ni tag v*: no se despliega."
            exit 1
          fi
          { echo "environment=$environment"; echo "image_tag=$image_tag"; echo "sha=$sha"; } >> "$GITHUB_OUTPUT"

  plan:
    needs: resolve
    runs-on: ubuntu-24.04
    environment: ${{ needs.resolve.outputs.environment }}-plan
    permissions:
      contents: read
      id-token: write
    defaults:
      run:
        working-directory: infra/envs/${{ needs.resolve.outputs.environment }}
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          ref: ${{ needs.resolve.outputs.sha }}
          persist-credentials: false
      - uses: aws-actions/configure-aws-credentials@789683517d297d8e6dae7a179e3ab5483a61a739 # v6.3.3
        with:
          role-to-assume: ${{ vars.AWS_PLAN_ROLE_ARN }}
          aws-region: ${{ vars.AWS_REGION }}
      - uses: hashicorp/setup-terraform@dfe3c3f87815947d99a8997f908cb6525fc44e9e # v4.0.1
        with:
          terraform_version: ${{ env.TF_VERSION }}
          terraform_wrapper: false
      - name: Plan
        env:
          TF_STATE_BUCKET: ${{ vars.TF_STATE_BUCKET }}
          IMAGE_TAG: ${{ needs.resolve.outputs.image_tag }}
        run: |
          terraform init -input=false -backend-config="bucket=$TF_STATE_BUCKET" -backend-config="region=$AWS_REGION"
          terraform plan -input=false -var "image_tag=$IMAGE_TAG" -out tfplan
      - uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
        with:
          name: tfplan-${{ needs.resolve.outputs.environment }}
          path: infra/envs/${{ needs.resolve.outputs.environment }}/tfplan
          retention-days: 1

  deploy:
    needs: [resolve, plan]
    runs-on: ubuntu-24.04
    environment: ${{ needs.resolve.outputs.environment }}
    concurrency:
      group: deploy-${{ needs.resolve.outputs.environment }}
      cancel-in-progress: false
    permissions:
      contents: read
      id-token: write
      packages: read
    defaults:
      run:
        working-directory: infra/envs/${{ needs.resolve.outputs.environment }}
    env:
      ENVIRONMENT: ${{ needs.resolve.outputs.environment }}
      IMAGE_TAG: ${{ needs.resolve.outputs.image_tag }}
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          ref: ${{ needs.resolve.outputs.sha }}
          persist-credentials: false
      - uses: aws-actions/configure-aws-credentials@789683517d297d8e6dae7a179e3ab5483a61a739 # v6.3.3
        with:
          role-to-assume: ${{ vars.AWS_DEPLOY_ROLE_ARN }}
          aws-region: ${{ vars.AWS_REGION }}
      - uses: docker/login-action@8aa5831fb8d48d8f76594c7ddde61ae58019f550 # v4.8.0
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - name: Promover a ECR por digest, sin reconstruir
        env:
          OWNER: ${{ github.repository_owner }}
        run: |
          set -euo pipefail
          registry="$(aws sts get-caller-identity --query Account --output text).dkr.ecr.${AWS_REGION}.amazonaws.com"
          aws ecr get-login-password | docker login --username AWS --password-stdin "$registry"
          crane() { docker run --rm -e DOCKER_CONFIG=/cfg -v "$HOME/.docker:/cfg:ro" "$CRANE_IMAGE" "$@"; }
          for svc in backend frontend; do
            src="ghcr.io/${OWNER,,}/parking-${svc}"
            dst="${registry}/parking-${ENVIRONMENT}/${svc}"
            digest="$(crane digest "${src}:${IMAGE_TAG}")"
            if existing="$(crane digest "${dst}:${IMAGE_TAG}" 2>/dev/null)"; then
              [[ "$existing" == "$digest" ]] || { echo "${dst}:${IMAGE_TAG} existe con otro digest"; exit 1; }
            else
              crane copy "${src}@${digest}" "${dst}:${IMAGE_TAG}"
            fi
            [[ "$(crane digest "${dst}:${IMAGE_TAG}")" == "$digest" ]]
            echo "${svc}: ${IMAGE_TAG} -> ${digest}"
          done
      - uses: actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333 # v8.0.2
        with:
          name: tfplan-${{ needs.resolve.outputs.environment }}
          path: infra/envs/${{ needs.resolve.outputs.environment }}
      - uses: hashicorp/setup-terraform@dfe3c3f87815947d99a8997f908cb6525fc44e9e # v4.0.1
        with:
          terraform_version: ${{ env.TF_VERSION }}
          terraform_wrapper: false
      - name: Apply del plan revisado
        env:
          TF_STATE_BUCKET: ${{ vars.TF_STATE_BUCKET }}
        run: |
          terraform init -input=false -backend-config="bucket=$TF_STATE_BUCKET" -backend-config="region=$AWS_REGION"
          terraform apply -input=false tfplan
      - name: Esperar a que ECS estabilice y verificar en solo lectura
        run: |
          set -euo pipefail
          cluster="$(terraform output -raw ecs_cluster_name)"
          url="$(terraform output -raw app_url)"
          aws ecs wait services-stable --cluster "$cluster" --services backend frontend
          for svc in backend frontend; do
            state="$(aws ecs describe-services --cluster "$cluster" --services "$svc" \
              --query "services[0].deployments[?status=='PRIMARY'].rolloutState | [0]" --output text)"
            [[ "$state" == "COMPLETED" ]] || { echo "$svc: rolloutState=$state"; exit 1; }
          done
          curl -fsS "$url/" | grep -q '<app-root'
          test "$(curl -s -o /dev/null -w '%{http_code}' "$url/neo/residentes/pagos")" = 200
```

Notas sobre el ejemplo:

- `workflow_run` siempre ejecuta la versión del workflow que está en la rama por defecto. Por eso el
  checkout usa el commit que probó el CI (`head_sha`).
- **Rollback manual:** se relanza con `workflow_dispatch` y el tag anterior, que ya está en ECR.
  Aun así pasa por el plan y, en prod, por la aprobación. Para prod se lanza desde el tag de esa
  versión ("Use workflow from"), porque la regla de los entornos `prod-plan` y `prod` solo admite
  tags `v*`.

## Evolución

- Despliegue canary o blue/green con CodeDeploy en ECS, para exponer la versión nueva a una parte
  del tráfico antes del 100 %.
- Firmar las imágenes (cosign) y generar un SBOM en el CI, y verificar ambos antes de promover.
- Job de Terraform (`fmt`, `validate` y `plan` en `plan-check`) y `promtool` en el CI.
- Verificación sintética programada contra cada ambiente.
- Roles OIDC definidos en Terraform, en un módulo aparte del de la aplicación.
