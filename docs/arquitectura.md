# Arquitectura y decisiones

La aplicación tiene tres piezas: una SPA en Angular servida por nginx, una API en Spring Boot y
PostgreSQL. La entrega no cambia la lógica de negocio. Añade lo necesario para construirla,
desplegarla y operarla de forma segura, observable y reproducible.

## Local (Docker Compose)

```mermaid
flowchart LR
  user([Navegador]) -->|127.0.0.1:4200| nginx
  smoke([smoke-test.sh]) -->|127.0.0.1:8080| api
  subgraph web [red web]
    nginx[frontend<br/>nginx no root, read_only] -->|/neo/ con X-Request-Id| api[backend<br/>Spring Boot, UID 10001]
  end
  subgraph data [red data, internal]
    api -->|JDBC| db[(database<br/>PostgreSQL 16)]
  end
  db --- vol[(volumen<br/>parking_postgres_data)]
```

- **Puertos:** solo escuchan en `127.0.0.1`. La red `data` es interna: PostgreSQL no tiene salida
  ni puerto publicado.
- **Contenedores:** imágenes fijadas por digest, `read_only`, `cap_drop: ALL`,
  `no-new-privileges` y límites de CPU y memoria.
- **Arranque y parada:** healthchecks encadenados con `depends_on: service_healthy` y apagado
  ordenado (`stop_grace_period` de 30 s).
- **Secretos:** el único es la contraseña de PostgreSQL. Llega por `.env` (ignorado por git) y es
  obligatoria. Ver [`seguridad.md`](seguridad.md#inyección-de-secretos).

## AWS (Terraform, validado y no aplicado)

```mermaid
flowchart TB
  internet([Internet]) -->|HTTP 80| alb
  subgraph vpc [VPC, 2 zonas de disponibilidad]
    subgraph pub [subredes públicas]
      alb[ALB]
      nat[NAT Gateway]
    end
    subgraph priv [subredes privadas]
      fe[ECS Fargate<br/>frontend nginx]
      be[ECS Fargate<br/>backend Spring]
    end
    subgraph iso [subredes aisladas]
      rds[(RDS PostgreSQL 16<br/>cifrado, TLS, PITR)]
    end
    alb --> fe
    fe -->|Service Connect<br/>backend:8080| be
    be -->|5432| rds
  end
  be -.->|al arrancar| sm[Secrets Manager<br/>contraseña gestionada por RDS]
  fe -.-> ecr[ECR inmutable]
  be -.-> ecr
  fe -.-> cw[CloudWatch Logs<br/>y alarmas]
  be -.-> cw
  priv -.->|imágenes, logs| nat
```

- **Red:** security groups encadenados (ALB → frontend → backend → RDS). RDS no es público y
  exige TLS. Las tareas no tienen IP pública.
- **Ambientes:** `envs/dev` y `envs/prod`, cada uno con estado remoto propio en S3 con bloqueo.
  prod añade Multi-AZ, protección contra borrado, Container Insights y 2 tareas por servicio.
- **Despliegue:** circuit breaker y alarmas de 5xx y latencia con rollback automático.
- **Detalle:** el diagrama ASCII, los módulos y lo pendiente están en
  [`infra/README.md`](../infra/README.md).

## Entrega (CI implementado, CD propuesto)

```mermaid
flowchart LR
  push([push / PR / tag]) --> b[backend: build y tests] & f[frontend: npm ci y build] & s[security: Gitleaks y Trivy fs]
  b & f --> i[images: build, Trivy y smoke test con Compose]
  b & f & s & i --> p[publish: GHCR sha-7 / X.Y.Z]
  p -.->|CD propuesto| c[copia por digest a ECR]
  c -.-> tf[Terraform plan y apply con image_tag]
  tf -.-> ecs[ECS: despliegue con rollback por alarmas]
```

Las líneas discontinuas son la propuesta de [`cd.md`](cd.md), que no está implementada.

## Decisiones

| Decisión | Alternativa descartada | Por qué | Spec |
|---|---|---|---|
| Construir una vez y promover el mismo digest (tar → Trivy → GHCR → ECR) | Reconstruir en cada etapa | Lo que se despliega es exactamente lo que se probó y escaneó | [001](../spec/features/001-ci/spec.md) |
| Gate de Trivy: CRITICAL con fix; las excepciones van en `.trivyignore` con fecha `exp:` | Bloquear también HIGH, o no bloquear | Bloquea lo corregible sin parar el pipeline por avisos sin parche. Las HIGH se reportan | [001](../spec/features/001-ci/spec.md) |
| Imágenes y actions fijadas por digest o SHA, con Dependabot | Tags flotantes | Reproducibilidad y defensa frente a cambios en la cadena de suministro | [001](../spec/features/001-ci/spec.md) |
| ECS Fargate con ALB | EKS, EC2 o App Runner | Sin nodos que mantener; Kubernetes está fuera del alcance | [002](../spec/features/002-iac-aws/spec.md) |
| nginx en ECS y Service Connect hacia el backend | Servir la SPA desde S3 y CloudFront | Mantiene la misma imagen y el mismo proxy que en local | [002](../spec/features/002-iac-aws/spec.md) |
| RDS con la contraseña gestionada en Secrets Manager | Secreto propio con Lambda de rotación | Rotación nativa sin código; ECS la inyecta al arrancar | [002](../spec/features/002-iac-aws/spec.md) |
| Raíz `plan-check` con credenciales ficticias | Validar solo con `validate` | Permite `terraform plan` sin cuenta AWS | [002](../spec/features/002-iac-aws/spec.md) |
| Actuator solo con `health` y `prometheus`, y 404 en nginx | Puerto de gestión aparte | No rompe healthchecks ni smoke test, y nada queda expuesto hacia fuera | [003](../spec/features/003-seguridad/spec.md) |
| `X-Request-Id` validado de nginx al backend | Trazas distribuidas (OpenTelemetry o X-Ray) | Cubre la correlación sin colector ni dependencias nuevas | [004](../spec/features/004-observabilidad/spec.md) |
| SLO con burn rate multiventana y alertas de causa | Umbrales fijos de error | Avisa pronto ante caídas rápidas sin ruido por picos breves | [004](../spec/features/004-observabilidad/spec.md) |
| `pg_dump` con manifiesto y sha256, restaurado en una base aparte | Copia del volumen | Verificable, sin parar la base y sin riesgo para los datos | [005](../spec/features/005-recuperacion/spec.md) |
| Alarmas de despliegue con rollback en ECS | Solo el circuit breaker | El circuit breaker no detecta tareas sanas que devuelven errores | [005](../spec/features/005-recuperacion/spec.md) |
| CD documentado con OIDC, sin claves estáticas | Claves de IAM en secretos de GitHub | Credenciales temporales limitadas por repositorio y entorno | [006](../spec/features/006-documentacion/spec.md) |

## Antes de producción

En orden de prioridad:

1. **HTTPS en el ALB:** certificado ACM, listener 443 y redirección desde el 80. Hoy el tráfico
   viaja en claro. Ver [`infra/README.md`](../infra/README.md#pendiente-antes-de-producción).
2. **Autenticación y WAF:** la API no tiene autenticación y cualquiera puede registrar vehículos.
3. **Usuario de aplicación en RDS y redespliegue tras la rotación:** la aplicación usa el usuario
   maestro, y una rotación rompe las conexiones nuevas hasta redesplegar (R4 de
   [`seguridad.md`](seguridad.md#riesgos-detectados-y-tratamiento)).
4. **Migraciones con Flyway** en lugar de `ddl-auto: update`: hoy no hay rollback de esquema. Ver
   [`runbook.md`](runbook.md#esquema-y-datos).
5. **Notificación de alarmas por SNS:** `alarm_actions` está vacío, así que las alarmas no avisan a
   nadie.
6. **CD implementado y job de Terraform y `promtool` en CI**, como se propone en [`cd.md`](cd.md).
7. **Actualizar Spring Boot 3.3 y Angular 18**, que están fuera de soporte. Esto retira también la
   excepción R3 de `.trivyignore`.
8. **Endpoints de VPC** para ECR, Logs y Secrets Manager, y egress acotado.
9. **Copia de backups a otra región:** hoy la pérdida de una región no está cubierta. Ver
   [`runbook.md`](runbook.md#2-rpo-y-rto).

La deuda completa está en [`spec/roadmap.md`](../spec/roadmap.md).
