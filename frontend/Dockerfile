FROM node:22-alpine AS build

RUN npm install -g npm@11.21.3 --no-audit --no-fund

WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . ./
RUN npm run build

FROM nginxinc/nginx-unprivileged:1.27-alpine

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build --chown=101:101 /app/dist/parking-frontend/browser /usr/share/nginx/html

EXPOSE 8080

