# Seguridad

Controles aplicados, inyección de secretos, escaneo y riesgos detectados con su tratamiento.
Decisiones y evidencia en `spec/features/001-ci/`, `002-iac-aws/` y `003-seguridad/`.

## Privilegio mínimo

| Capa | Control |
|---|---|
| Imágenes | Usuario no root con UID numérico (backend 10001, nginx 101); JAR propiedad de root, solo lectura para el proceso; bases fijadas por `tag@sha256` |
| Compose | `read_only` con `tmpfs` solo en `/tmp`; `cap_drop: ALL` y `no-new-privileges`; red `data` interna entre backend y PostgreSQL; puertos publicados solo en `127.0.0.1`; límites de CPU y memoria |
| Aplicación | Actuator expone solo `health` (liveness y readiness) y `prometheus` (métricas sin datos personales, solo accesible en la red interna) y nginx responde 404 en `/actuator`; consola H2 solo en el perfil local por defecto; la imagen fija el perfil `postgres` y falla sin base de datos configurada |
| nginx | `server_tokens off`, `client_max_body_size 16k`, CSP, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, `Permissions-Policy` |
| CI | `permissions: contents: read` en el workflow; `packages: write` solo en el job `publish`; actions fijadas por SHA; `persist-credentials: false` |
| AWS | ECS en subredes privadas sin IP pública; RDS en subredes aisladas, cifrado y con TLS obligatorio; security groups encadenados ALB → frontend → backend → RDS; rol de ejecución limitado a sus repositorios ECR, sus log groups y el ARN del secreto; roles de tarea sin permisos |

## Inyección de secretos

| Entorno | Origen | Llega a la aplicación como |
|---|---|---|
| Local | `.env`, ignorado por git y creado con `umask 077` a partir de `.env.example`. `POSTGRES_PASSWORD` es obligatoria (`:?`) y no tiene valor por defecto | Variables de entorno interpoladas por Compose (`DB_PASSWORD`, `POSTGRES_PASSWORD`) |
| CI | Contraseña aleatoria por ejecución (`openssl rand`), enmascarada con `::add-mask::` y escrita en un `.env` efímero que nunca se imprime | Igual que en local; `docker compose config` solo se usa con `--quiet` |
| AWS | Secreto creado y rotado por RDS en Secrets Manager (`manage_master_user_password`). No pasa por Terraform, el estado ni el repositorio | `secrets` de ECS (`DB_USERNAME` y `DB_PASSWORD` desde las claves del secreto); `DB_URL` va como variable normal con `sslmode=require` |

Ningún secreto se incluye en las imágenes ni en el repositorio: Gitleaks revisa todo el historial en
cada push, y los `.dockerignore` excluyen `.env`.

## Rotar un secreto sin reconstruir

**AWS.** RDS rota la contraseña en Secrets Manager (cada 7 días por defecto). Las tareas leen el
secreto al arrancar, así que basta con redesplegar el backend; las imágenes no cambian:

```bash
aws secretsmanager rotate-secret --secret-id <db_secret_arn>        # rotación inmediata (opcional)
aws ecs update-service --cluster <cluster> --service backend --force-new-deployment
```

Propuesta para automatizarlo: una regla de EventBridge sobre el evento `RotationSucceeded` de
Secrets Manager que dispare el redespliegue. Mientras tanto, entre la rotación y el redespliegue las
conexiones nuevas fallan (riesgo R4).

**Local.** `POSTGRES_PASSWORD` solo se aplica al inicializar el volumen; después hay que cambiarla
en PostgreSQL:

```bash
docker compose exec database psql -U parking -d parking   # dentro de psql: \password parking
# Actualizar POSTGRES_PASSWORD en .env y recrear el backend con el nuevo valor:
docker compose up -d backend
docker compose restart frontend   # nginx resuelve "backend" al arrancar (riesgo R10)
```

`\password` pide la clave de forma interactiva, sin dejarla en el historial del shell ni en la
lista de procesos.

## Escaneo

| Qué | Herramienta | Dónde | Gate |
|---|---|---|---|
| Secretos en el historial | Gitleaks v8.30.1 | CI job `security`, skill `security-scan` | Cualquier hallazgo falla |
| Dependencias Maven y npm, misconfig de Dockerfiles y Terraform | Trivy 0.77.0 `fs` (`--offline-scan`) | CI job `security`, skill `security-scan` | CRITICAL con fix |
| Imágenes (el mismo tar que se publica) | Trivy 0.77.0 `image --input` | CI job `images`, skill `security-scan` | CRITICAL con fix |
| Imágenes en AWS | ECR `scan_on_push` | Registro | Informativo |
| Actualizaciones | Dependabot semanal (6 ecosistemas; mayores excluidas) | GitHub | PRs revisadas por el CI |

Las vulnerabilidades HIGH se reportan sin bloquear. Las excepciones van en `.trivyignore` con
justificación y fecha `exp:`, o en línea (`#trivy:ignore:<ID>`) sobre el recurso Terraform concreto.

## Riesgos detectados y tratamiento

| # | Riesgo | Evidencia | Tratamiento | Estado |
|---|---|---|---|---|
| R1 | API sin autenticación | La app no tiene Spring Security; `/neo/*` es público a través del ALB | Aceptado para la prueba. Antes de prod: autenticación en el ALB (OIDC/Cognito) o en la app, y WAF con rate limiting | Aceptado |
| R2 | Tráfico HTTP sin TLS | El ALB solo tiene listener 80 | ACM, listener 443 con TLS 1.2+, redirección 80 → 443 y cabecera HSTS | Pendiente antes de prod |
| R3 | CVE-2026-47884 en `spring-webmvc` 6.1.14 | Trivy fs; el fix solo existe en Spring Framework 7 (Spring Boot 4) | Excepción en `.trivyignore` con `exp:2027-03-31`; actualización mayor planificada | Aceptado con fecha |
| R4 | La app usa el usuario maestro de RDS; tras rotar, fallan conexiones nuevas hasta redesplegar | `manage_master_user_password` + `secrets` de ECS | Usuario de aplicación con privilegios mínimos y redespliegue automático tras `RotationSucceeded` | Pendiente antes de prod |
| R5 | `/actuator` (`info`) y consola H2 accesibles desde fuera | nginx hacía proxy de `/actuator/`; H2 en el perfil por defecto | Solo `health` y `prometheus`, 404 en nginx, perfil `postgres` en la imagen | Mitigado |
| R6 | Vulnerabilidades HIGH con fix que no bloquean el pipeline | Trivy: 38 en la imagen del backend, 32 en la del frontend | Reporte en cada ejecución y PRs de Dependabot | Aceptado |
| R7 | CSP con `style-src 'unsafe-inline'` | Angular Material inyecta estilos en tiempo de ejecución | `script-src 'self'` sin excepciones; `inlineCritical: false`. Mejora posible: CSP con nonce | Aceptado |
| R8 | Secreto visible en local con `docker compose config` o `docker inspect` | Variables de entorno de Compose | Solo usar `config --quiet`. Mejora: `secrets:` de Compose y `*_FILE` | Aceptado (solo local) |
| R9 | Parche temporal de `brotli-libs` sobre la imagen de nginx | CVE-2026-111497 sin corregir en la imagen base | `apk add` acotado; se retira con el siguiente digest de Dependabot | Temporal |
| R10 | nginx resuelve `backend` solo al arrancar | Resolución estática en `nginx.conf` | Compatible con Service Connect (`/etc/hosts`). En Compose, reiniciar el frontend si se recrea el backend | Aceptado |
| R11 | La placa aparece en el campo `uri` del log de nginx (`/neo/vehiculos/{placa}`) | `log_format json` registra la URI completa | Las métricas y el log del backend usan la plantilla de ruta; retención de 7 o 30 días. Mejora: registrar `$uri` enmascarado con un `map` | Aceptado |

## Pendiente

- HSTS al habilitar HTTPS (R2).
- Verificar en Fargate la escritura en `/tmp` (`VOLUME`) y la resolución por Service Connect.
- Revisar la CSP en un navegador; no está automatizado.
