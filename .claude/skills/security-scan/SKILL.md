---
name: security-scan
description: Ejecuta en local los mismos escaneos de seguridad que el CI (Gitleaks sobre el historial y Trivy sobre dependencias, configuración e imágenes). Úsala al tocar dependencias, Dockerfiles, imágenes o workflows.
---

Usa las mismas imágenes que el workflow de CI para que el resultado local sea equivalente.
Si cambian en `.github/workflows/ci.yml`, actualízalas aquí.

```bash
GITLEAKS_IMAGE="zricethezav/gitleaks:v8.30.1@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f"
TRIVY_IMAGE="aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36"
```

1. **Secretos en todo el historial**
   ```bash
   docker run --rm -v "$PWD:/repo:Z" "$GITLEAKS_IMAGE" git --redact -v /repo
   ```
2. **Dependencias y configuración** (gate: CRITICAL con fix disponible)
   ```bash
   docker run --rm -v "$PWD:/repo:Z" -v "$HOME/.m2:/root/.m2:ro,z" -v trivy-cache:/root/.cache \
     "$TRIVY_IMAGE" fs --offline-scan --scanners vuln,misconfig \
     --severity CRITICAL --ignore-unfixed --exit-code 1 --ignorefile /repo/.trivyignore \
     --skip-dirs /repo/frontend/node_modules --skip-dirs /repo/backend/target /repo
   ```
   `--offline-scan` evita el rate limiting de Maven Central; requiere que `~/.m2` esté poblado
   (ejecutar antes `./scripts/verify.sh`).
3. **Imágenes** (después de `docker compose build`; se escanea un tar, sin montar el socket de Docker)
   ```bash
   tmp="$(mktemp -d)"
   for img in parking-backend:local parking-frontend:local; do
     docker save "$img" -o "$tmp/image.tar"
     docker run --rm -v "$tmp:/scan:Z" -v "$PWD/.trivyignore:/repo/.trivyignore:ro,Z" \
       -v trivy-cache:/root/.cache "$TRIVY_IMAGE" image --input /scan/image.tar --offline-scan \
       --severity CRITICAL --ignore-unfixed --exit-code 1 --ignorefile /repo/.trivyignore
   done
   rm -rf "$tmp"
   ```

Reporta por paso: exit code, hallazgos (paquete, versión, versión con fix, CVE) y propuesta:
corregir si el fix es un parche, o aceptar el riesgo en `.trivyignore` con justificación y `exp:`
si el fix exige una versión mayor. Nunca agregues excepciones sin aprobación.
