# Multi-stage: node build -> nginx serve
# Vite app -> output dist/, env prefix VITE_ (per package.json toolchain detection)

FROM node:20-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
# API URL is baked in at build time (import.meta.env.VITE_API_URL), passed from the
# pipeline as a build-arg. Default is same-origin "/api" so one image works in every
# environment and there is no CORS to configure (see checklist.md).
ARG VITE_API_URL=/api
RUN npm run build

FROM nginx:1.27-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 80
