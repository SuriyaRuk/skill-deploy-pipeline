# Multi-stage build: node (build) -> nginx (serve)
# Vite app -> build output dist/, env prefix VITE_

FROM node:20-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
# API URL is baked in at build time (import.meta.env.VITE_API_URL), passed from the CI
# pipeline as a build-arg. Default is same-origin "/api" so one image works everywhere
# and there is no CORS to configure (the VM's nginx proxies /api to the backend).
ARG VITE_API_URL=/api
RUN npm run build

FROM nginx:1.27-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 80
