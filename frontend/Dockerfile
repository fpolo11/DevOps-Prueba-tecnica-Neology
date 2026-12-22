FROM node:22-alpine@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400 AS build

RUN npm install -g npm@11.21.3 --no-audit --no-fund

WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . ./
RUN npm run build

FROM nginxinc/nginx-unprivileged:1.31.7-alpine@sha256:b5047b9b76845eac124358373c6852377c52e4b05834a47647e955dd91cb8f1e

USER root
# Parche temporal: brotli-libs 1.2.1-r0 (CVE-2026-111497) aún no está en la imagen base.
# Quitar cuando Dependabot proponga un digest de nginx que lo incluya.
RUN apk add --no-cache 'brotli-libs>=1.2.1-r0'
USER 101

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build --chown=101:101 /app/dist/parking-frontend/browser /usr/share/nginx/html

EXPOSE 8080

# Con raíz de solo lectura: Fargate copia a este volumen los permisos 1777 de la imagen.
VOLUME ["/tmp"]

