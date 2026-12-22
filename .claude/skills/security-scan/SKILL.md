---
name: security-scan
description: Ejecuta en local los mismos escaneos de seguridad que el CI (Gitleaks sobre el historial y Trivy sobre dependencias y configuración). Úsala al tocar dependencias, Dockerfiles, imágenes o workflows.
---

Usa las mismas versiones que el workflow de CI para que el resultado local sea equivalente.
Si cambian en `.github/workflows/ci.yml`, actualízalas aquí.

1. **Secretos en todo el historial**
   ```bash
   docker run --rm -v "$PWD:/repo:Z" zricethezav/gitleaks:v8.30.1 git --redact -v /repo
   ```
2. **Dependencias y configuración** (gate: CRITICAL con fix disponible)
   ```bash
   docker run --rm -v "$PWD:/repo:Z" -v "$HOME/.m2:/root/.m2:ro,z" -v trivy-cache:/root/.cache \
     aquasec/trivy:0.77.0 fs --offline-scan --scanners vuln,misconfig \
     --severity CRITICAL --ignore-unfixed --exit-code 1 --ignorefile /repo/.trivyignore \
     --skip-dirs /repo/frontend/node_modules --skip-dirs /repo/backend/target /repo
   ```
   `--offline-scan` evita el rate limiting de Maven Central; requiere que `~/.m2` esté poblado
   (ejecutar antes `./scripts/verify.sh`).
3. **Imágenes** (si se construyeron con Compose)
   ```bash
   for img in backend frontend; do
     docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache \
       aquasec/trivy:0.77.0 image --severity CRITICAL --ignore-unfixed --exit-code 1 \
       "devops-prueba-tecnica-neology-$img"
   done
   ```

Reporta por paso: exit code, hallazgos (paquete, versión, versión con fix, CVE) y propuesta:
corregir si el fix es un parche, o aceptar el riesgo en `.trivyignore` con justificación y `exp:`
si el fix exige una versión mayor. Nunca agregues excepciones sin aprobación.
