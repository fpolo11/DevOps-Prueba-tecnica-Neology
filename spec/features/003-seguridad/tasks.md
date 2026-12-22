# Tasks - 003

## Gate y roadmap

- [x] T0 Decisiones D1a-D7a aprobadas en el gate de `change`; `spec/roadmap.md`: 003 en
  `Implementada` (plan de 2 commits: la spec entra junto con su evidencia).

## Plan de commits

1. `fix(seguridad)`: endurecer imágenes, nginx y actuator (T1-T5).
2. `docs(seguridad)`: documento de seguridad, README de infra, spec con evidencia y roadmap (T0, T6-T11).

## Implementación

- [x] T1 `backend/Dockerfile`: `ENV SPRING_PROFILES_ACTIVE=postgres` (D4) y `VOLUME ["/tmp"]` al
  final de la etapa de runtime.
- [x] T2 `frontend/Dockerfile`: `VOLUME ["/tmp"]` al final, después de `USER 101` y de los `COPY`.
- [x] T3 `backend/src/main/resources/application.yml`: `management.endpoints.web.exposure.include: health`
  (D5); se mantienen `probes.enabled` y `show-details: never`. Sin cambios en `application-postgres.yml`
  (ya desactiva la consola H2).
- [x] T4 `frontend/nginx.conf`: quitar el proxy de `/actuator/` y añadir `location ^~ /actuator { return 404; }`;
  `server_tokens off`; `client_max_body_size 16k`; cabeceras del diseño 4 con `always`, solo a nivel
  `server`; `proxy_pass` estático (D3=a) con un comentario que explique el motivo (Service Connect y `/etc/hosts`).
- [x] T5 `frontend/angular.json` (solo si D2=a): en `configurations.production`,
  `"optimization": {"scripts": true, "styles": {"minify": true, "inlineCritical": false}, "fonts": true}`.
  Comprobar que el `index.html` generado no contiene `onload=`.
- [x] T6 Documento de D1 (`docs/seguridad.md`): controles de privilegio mínimo existentes (tabla corta),
  inyección de secretos local/CI/nube, rotación sin reconstruir con comandos, escaneo y gates, cabeceras
  y HSTS pendiente, tabla de riesgos R1-R9 (evidencia, impacto, tratamiento, estado).
- [x] T7 `infra/README.md` "Pendiente antes de producción": `/tmp` resuelto en las imágenes (pendiente
  de verificar en Fargate); `/actuator` y cabeceras resueltos en la 003; enlace al documento de D1.

## Validación

- [x] T8 CA1-CA8 con el stack local (comandos de la spec) y registro de la salida.
- [x] T9 `validate` (CA9) y `security-scan` con las imágenes reconstruidas (CA10: se tocan Dockerfiles).
- [x] T10 CA11: revisión del documento y del README de infra.
- [x] T11 Registrar como no ejecutado: escritura en `/tmp` en Fargate, resolución de `backend` por
  Service Connect, cabeceras detrás del ALB, rotación real del secreto y, si no se hace, la revisión de
  CSP en el navegador.

## Evidencia

| Comando | Resultado |
|---|---|
| `verify.sh` | exit 0; 4 tests, 0 fallas |
| CA1 `docker image inspect` `.Config.Volumes` | `{"/tmp":{}}` en `parking-backend:local` y `parking-frontend:local` |
| CA2 volúmenes antes/después de `up`; `Mounts`; escritura con `mktemp -p /tmp` | 83 / 83 (el `tmpfs` prevalece sobre `VOLUME`); `[]` en ambos; escribible en backend y frontend |
| CA3 `curl` a `/actuator*` vía nginx | 404 en `/actuator`, `/actuator/`, `/health`, `/info`, `/env` |
| CA4 actuator en `:8080` | `{"status":"UP","groups":["liveness","readiness"]}`; liveness/readiness 200; info/env/beans 404; discovery lista solo `health` |
| CA5 `/h2-console`, `Config.Env`, negativo `--network none` | 404 (`/h2-console` y `/h2-console/`); `SPRING_PROFILES_ACTIVE=postgres`; exit 1 (no 124) |
| CA6 `curl -sI` a `/`, `/neo/residentes/pagos` y `/actuator` | CSP, `nosniff`, `DENY`, `Referrer-Policy`, `Permissions-Policy` en los tres (incluido el 404); `Server: nginx` sin versión |
| CA7 POST de 20 kB a `/neo/vehiculos/residentes` | 413 (log de nginx: `client intended to send too large body`) |
| CA8 `grep` en `index.html` | 0 coincidencias; `<link rel="stylesheet" href="styles-….css">` sin `media`/`onload` |
| CA9 `compose config --quiet`, `build --no-cache`, `up --wait`, smoke, logs, `down` | OK; `SMOKE TEST CORRECTO`; único error en logs: el 413 esperado de CA7 |
| CA10 `security-scan` con imágenes reconstruidas | Gitleaks `no leaks found`; Trivy fs exit 0; image backend exit 0, frontend exit 0; sin `.env`/`.pem` versionados |
| Gitleaks `dir` sobre `docs/` y `spec/features/003-seguridad/` | `no leaks found` en ambos |
| CA11 revisión de `docs/seguridad.md` e `infra/README.md` | secretos local/CI/AWS, rotación con comandos, escaneo, R1-R10; `/tmp` ya no figura como pendiente de la 003 |

## No ejecutado (T11)

- Escritura en `/tmp` (`VOLUME`) en Fargate y resolución de `backend` por Service Connect.
- Cabeceras detrás del ALB y rotación real del secreto (sin cuenta AWS).
- Revisión de la CSP en un navegador (manual): validado solo con `curl` y el `index.html` generado.
