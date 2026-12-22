# 003 - Seguridad

- **Estado:** Implementada
- **Requisito:** PRUEBA_TECNICA.md § 4 Seguridad (15 pts); GUIA_EVALUACION.md § 2 (secretos
  versionados) y § 6 ("¿Cómo rota un secreto sin reconstruir todo el sistema?")

## Contexto y problema

Ya implementado: contraseña de BD obligatoria, UID no root, `read_only`, `cap_drop`, redes
segmentadas, puertos en `127.0.0.1`, Gitleaks + Trivy (fs, imágenes, IaC) con gate CRITICAL,
Dependabot, IAM mínimo y secreto de RDS en Secrets Manager (001, 002). Faltan, verificado en el código:

- **`/tmp` en Fargate:** ECS crea el volumen efímero como root 0755; los UID 10001 y 101 no pueden
  escribir (hallazgo de la revisión de la 002). Ningún Dockerfile declara `VOLUME`.
- **`/actuator` público:** `nginx.conf` proxya `location /actuator/` al backend; con D2a de la 002
  queda expuesto en el ALB. Exposición actual: `health,info`, `show-details: never`, probes activas.
  Ningún componente necesita `/actuator` vía nginx: healthchecks de Compose y ECS usan
  `127.0.0.1:8080` dentro del contenedor, el ALB comprueba `/` del frontend y `smoke-test.sh`
  llama a `:8080` directo. Rutas no proxyadas (p. ej. `/actuator`, `/h2-console`) caen en
  `try_files` y devuelven `index.html` con 200.
- **H2:** dependencia `runtime` dentro del JAR; consola activa en el perfil por defecto y desactivada
  en `postgres`. La imagen no fija perfil: sin `SPRING_PROFILES_ACTIVE` arranca con H2 en memoria y
  consola. Los tests (`ParkingServiceTest`) usan Mockito, no H2; `verify-local-stack.sh` sí usa H2.
- **nginx:** solo `X-Content-Type-Options`, `X-Frame-Options` y `Referrer-Policy`; sin CSP,
  `Permissions-Policy`, `server_tokens off` ni límite de cuerpo. `proxy_pass http://backend:8080`
  resuelve al arrancar.
- **Secretos y riesgos:** el flujo de inyección y la rotación solo están en `infra/README.md`; no hay
  documento de riesgos con tratamiento.

## Objetivo

Cerrar las exposiciones detectadas sin cambiar la lógica de negocio y documentar inyección de
secretos, rotación, escaneo y riesgos con su tratamiento.

## Alcance

- Incluye: `backend/Dockerfile` y `frontend/Dockerfile` (`VOLUME ["/tmp"]`, perfil por defecto
  según D4), `application.yml` (exposición de actuator según D5), `frontend/nginx.conf`,
  `frontend/angular.json` solo si D2=a, documento de seguridad (D1), actualización de "Pendiente
  antes de producción" en `infra/README.md`.
- No incluye: Spring Security ni autenticación de la API (D6, cambio de negocio); TLS/ACM, WAF,
  rate limiting (documentados); usuario de aplicación no maestro en PostgreSQL (documentado);
  cambios en `ci.yml`, `.trivyignore` o Terraform; métricas Prometheus, `X-Request-Id`, logs (004);
  backup y runbook (005); README general y CD (006).

## Diseño

1. **`VOLUME ["/tmp"]`** al final de ambas etapas finales (tras `USER`). Fargate copia a un volumen
   montado en una ruta declarada como `VOLUME` el contenido y los permisos de la imagen (1777 en
   Alpine). En Compose, `tmpfs: /tmp` tiene prioridad y no se crea volumen anónimo (se comprueba en CA2).
2. **Perfil y H2 (D4):** `ENV SPRING_PROFILES_ACTIVE=postgres` en la imagen: sin configuración de BD
   falla al arrancar, en vez de usar H2 en memoria. Consola H2 solo en el perfil por defecto
   (desarrollo local, `web-allow-others=false` por defecto); se mantiene `verify-local-stack.sh`.
3. **Actuator (D5):** `exposure.include: health` (probes `liveness`/`readiness` siguen activas,
   `show-details: never`). En nginx, `location ^~ /actuator { return 404; }`, que sustituye al
   proxy. La 004 añadirá `prometheus` al `include` y lo servirá solo en la red interna.
4. **nginx:** `server_tokens off`; `client_max_body_size 16k` (la API solo recibe JSON de una placa);
   cabeceras con `always`, solo a nivel `server` (un `add_header` en un `location` anula la herencia):
   `Content-Security-Policy` (D2), `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`,
   `Referrer-Policy: strict-origin-when-cross-origin`,
   `Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=(), usb=()`. HSTS
   documentado para cuando haya HTTPS (sin TLS el navegador lo ignora). `X-Request-Id` queda para la 004.
   CSP propuesta: `default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline';
   img-src 'self' data:; font-src 'self' data:; connect-src 'self'; object-src 'none';
   base-uri 'self'; form-action 'self'; frame-ancestors 'none'`.
5. **DNS de `backend` (D3):** el roadmap preveía `resolver` + variable en `proxy_pass`. Hay un
   conflicto: Service Connect (D2a de la 002) publica el alias `backend` en `/etc/hosts` de la
   tarea, no en DNS, y el `resolver` de nginx no lee `/etc/hosts`. Con resolución dinámica, nginx no
   encontraría `backend` en ECS. Se recomienda mantener la resolución estática.
6. **Secretos (documento):** local `.env` (ignorado, `umask 077`) → interpolación de Compose
   (`:?` obligatoria) → variable de entorno; CI: `.env` efímero con contraseña aleatoria
   enmascarada; nube: secreto gestionado por RDS → `secrets` de ECS (rol de ejecución limitado al
   ARN). Rotación sin reconstruir: nube = rotación de RDS + `update-service --force-new-deployment`
   (propuesta: regla de EventBridge `RotationSucceeded` que lo dispare); local = `ALTER ROLE` en
   PostgreSQL (`POSTGRES_PASSWORD` solo aplica al inicializar el volumen) + `.env` +
   `docker compose up -d backend`.
7. **Escaneo (resumen, sin cambios):** Gitleaks (historial), Trivy `fs` (Maven, npm, misconfig de
   Dockerfiles y Terraform), Trivy `image` sobre el tar publicado, ECR `scan_on_push`, Dependabot (6
   ecosistemas); gate CRITICAL con fix, HIGH en reporte; excepciones con `exp:`.
8. **Riesgos documentados** (tabla con evidencia, impacto, tratamiento y estado), como mínimo:
   R1 API sin autenticación (aceptado para la prueba, pendiente antes de prod: ALB + OIDC/Cognito o
   WAF); R2 HTTP sin TLS (pendiente: ACM + HSTS); R3 CVE-2026-47884 aceptada hasta 2027-03-31
   (actualización mayor de Spring); R4 usuario maestro de RDS y fallos tras rotar hasta el
   redespliegue (pendiente: usuario de app); R5 `/actuator` y consola H2 expuestos (mitigado aquí);
   R6 HIGH con fix no bloquean (Dependabot + reporte); R7 `style-src 'unsafe-inline'`; R8 secreto
   visible en `docker compose config`/`docker inspect` en local; R9 parche temporal de `brotli-libs`.

Descartado: Spring Security (D6); puerto de gestión separado (rompe `smoke-test.sh`, los
healthchecks de Compose y ECS y el README); CSP con nonce (`ngCspNonce` + `sub_filter` por petición).

## Decisiones del gate de change

Aprobadas: D1a, D2a, D3a, D4a, D5a, D6a y D7a.

| # | Decisión | Opciones | Recomendación |
|---|---|---|---|
| D1 | Documento de riesgos | a) `docs/seguridad.md` (la 006 lo enlaza desde el README); b) sección en `infra/README.md`; c) `SECURITY.md` en la raíz | **a**: cubre app e infra sin duplicar la 006; `SECURITY.md` es por convención la política de divulgación |
| D2 | CSP | a) compatible (diseño 4) + `"inlineCritical": false` en `angular.json` (producción); b) igual sin tocar `angular.json`, con `'unsafe-hashes' 'sha256-…'` para el `onload="this.media='all'"` que genera Angular; c) estricta con nonce; d) `Content-Security-Policy-Report-Only` | **a**: con `script-src 'self'` el `onload` del CSS crítico se bloquea y los estilos quedan en `media="print"` (la página se ve sin estilos y el smoke test no lo detecta). b depende del texto exacto que genera Angular |
| D3 | DNS de `backend` | a) resolución estática (sin cambios) y riesgo documentado; b) `resolver` + variable, con Cloud Map DNS en ECS (cambio de IaC y plantilla de nginx compatible con `read_only`); c) `resolver` solo en Compose con config montada | **a**: compatible con Service Connect y con Compose (`depends_on: service_healthy`). Riesgo: si el backend cambia de IP en Compose, nginx devuelve 502 hasta reiniciar el frontend |
| D4 | H2 | a) `ENV SPRING_PROFILES_ACTIVE=postgres` en la imagen; consola solo en el perfil por defecto; b) a + excluir H2 del JAR con un perfil Maven (`pom.xml` y build del Dockerfile); c) consola desactivada también por defecto (cambia README "Opción 2") | **a**: falla cerrado sin tocar `pom.xml` ni el flujo local de la guía; b como endurecimiento posterior |
| D5 | Actuator | a) `include: health` + 404 en nginx; b) `health,info` (actual) + 404 en nginx | **a**: `info` no aporta a la operación; la versión ya está en las etiquetas OCI |
| D6 | Spring Security | a) no; riesgo R1 documentado; b) autenticación básica | **a**: cambia el comportamiento de todos los endpoints y rompe el smoke test |
| D7 | Secretos en local | a) documentar el flujo `.env` → entorno; b) `secrets:` de Compose + `POSTGRES_PASSWORD_FILE` + `configtree:` en Spring | **a**: b cambia la configuración del backend; queda como mejora en R8 |

## Criterios de aceptación

Con el stack levantado (`docker compose up -d --build --wait`); `F=http://127.0.0.1:4200`, `B=http://127.0.0.1:8080`.

- [x] CA1: `VOLUME` — `docker image inspect -f '{{json .Config.Volumes}}' parking-backend:local parking-frontend:local` → `{"/tmp":{}}` en ambas.
- [x] CA2: Compose sin regresión ni volúmenes anónimos — `docker volume ls -q | wc -l` igual antes y después de `up`; `docker inspect -f '{{json .Mounts}}'` de backend y frontend → `[]`; `/tmp` escribible: `docker compose exec backend sh -c 'touch /tmp/x && rm /tmp/x'` (igual en frontend) → exit 0. Si aparece un volumen anónimo, se detiene la implementación y se reporta (no se cambia Compose sin aprobación).
- [x] CA3: actuator no publicado — `for p in /actuator /actuator/ /actuator/health /actuator/info /actuator/env; do curl -s -o /dev/null -w "%{http_code} $p\n" "$F$p"; done` → todos `404`.
- [x] CA4: actuator mínimo en el backend — `curl -s $B/actuator/health` → `{"status":"UP","groups":["liveness","readiness"]}` (sin `components` ni `details`); `/actuator/health/liveness` y `/readiness` → 200; `/actuator/info`, `/actuator/env`, `/actuator/beans` → 404. `/actuator` (discovery) responde en `:8080`, que es interno, listando solo `health`; nginx lo bloquea hacia fuera (CA3).
- [x] CA5: H2 fuera de producción — `curl -s -o /dev/null -w '%{http_code}' $B/h2-console` → 404; `docker image inspect -f '{{json .Config.Env}}' parking-backend:local` contiene `SPRING_PROFILES_ACTIVE=postgres`; negativo: `timeout 90 docker run --rm --network none parking-backend:local` sin variables de BD → termina con exit ≠ 0 y distinto de 124 (falla por configuración de BD, no arranca con H2 ni queda colgado).
- [x] CA6: cabeceras — `curl -sI $F/` y `curl -sI $F/neo/residentes/pagos` → contienen `Content-Security-Policy` (D2), `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `Permissions-Policy`; `Server: nginx` sin versión.
- [x] CA7: límite de cuerpo — POST de 20 kB a `$F/neo/vehiculos/residentes` → `413`; el smoke test sigue pasando.
- [x] CA8: CSP compatible — `docker compose exec frontend grep -cE 'onload=|media="print"|<script>[^<]' /usr/share/nginx/html/index.html` → 0 (sin handlers, carga diferida ni scripts en línea); revisión manual en el navegador sin violaciones de CSP en la consola (o registrada como no ejecutada).
- [x] CA9: sin regresión — `validate` (`verify.sh`, Compose, `smoke-test.sh` → `SMOKE TEST CORRECTO`, actionlint, Terraform); `docker compose config --quiet` → exit 0.
- [x] CA10: escaneo — `security-scan`: Gitleaks `no leaks found`; Trivy `fs` y `image` (ambas imágenes reconstruidas) con gate CRITICAL → exit 0; `git ls-files | grep -E '(^|/)(\.env|id_rsa|.*\.pem)$'` → vacío.
- [x] CA11: documento — el documento de D1 contiene el flujo de secretos local/CI/nube, la rotación sin reconstruir (comandos), el resumen de escaneo y al menos tres riesgos con tratamiento y estado; `infra/README.md` ya no presenta `/tmp` como pendiente de la 003.

## Riesgos

- CSP rompe la SPA sin que el smoke test lo detecte (solo busca `<app-root`). Mitigación: CA8,
  revisión manual en el navegador y D2=a.
- Bloquear `/actuator` en nginx: si algo externo lo usaba (no se ha encontrado nada), dejará de
  funcionar. El smoke test y los healthchecks no pasan por nginx.
- `ENV SPRING_PROFILES_ACTIVE=postgres` cambia el arranque de la imagen sin variables (deja de usar H2
  en memoria). Compose, CI y ECS ya fijan el perfil.
- `VOLUME` en Fargate no es verificable sin cuenta: queda como no ejecutado. Al hacer `docker run` sin
  `tmpfs` se crean volúmenes anónimos (se limpian con `--rm`).
- `client_max_body_size 16k` puede rechazar peticiones legítimas si la API crece. Hoy los cuerpos son
  menores de 100 B.
- Con resolución estática (D3=a), en Compose un backend recreado con otra IP produce 502 hasta
  reiniciar el frontend. En ECS depende de Service Connect (no verificado).
