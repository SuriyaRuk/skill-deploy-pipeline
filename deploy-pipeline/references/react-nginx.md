# React → static build → nginx

## Detect before generating

- Toolchain: `vite` in devDependencies → output `dist/`, env prefix `VITE_`; `react-scripts` → output `build/`, prefix `REACT_APP_`.
- **Next.js**: not static by default. If the user wants the static-HTML + nginx pipeline, edit `next.config.js`/`next.config.mjs` for them — add `output: 'export'` (create the file if missing), which makes `next build` emit static HTML to `out/`; use `out/` as the copy dir in the Dockerfile/pipeline. Warn about what static export cannot do (SSR/ISR, API routes, default image optimization — add `images: { unoptimized: true }` if `next/image` is used). Env prefix is `NEXT_PUBLIC_`. If the app relies on SSR features, stop and tell the user this needs a node-server deploy instead.
- Node version: `engines.node` / `.nvmrc` → matching `node:<ver>-alpine` build image.
- Package manager: lockfile decides — `package-lock.json` → `npm ci`, `pnpm-lock.yaml` → pnpm, `yarn.lock` → yarn.

## API URL is a build-time value — handle it explicitly

`import.meta.env.VITE_API_URL` / `process.env.REACT_APP_API_URL` are **baked in during `npm run build`**. Consequences you must design around:

- The pipeline passes it as a docker build arg per environment (see the Dockerfile template — `ARG VITE_API_URL` → `ENV` before the build step).
- Different environments need different builds (or a same-origin `/api` path — see below).
- **Recommend same-origin**: set `VITE_API_URL=/api` and let nginx proxy `/api` → Spring. Then one build works everywhere and there are no CORS problems at all. Mention this to the user before defaulting to absolute URLs.

## nginx (template: `assets/nginx-spa-proxy.conf.template`)

Only generate the VM-level nginx config if the user chose it in the interview (Q3b) — they may run their own proxy or a gateway like Kong. In that case just tell them the host port to route to and skip this section (the container-internal nginx for serving the SPA is still needed in docker mode).

Key blocks: static root with `try_files $uri /index.html` (SPA fallback — deep links 404 without it), `/api/` proxied to Spring on `127.0.0.1:{{SPRING_PORT}}`, long-cache for hashed assets, no-cache for `index.html`.

Two serving modes:
- **Docker**: the React image itself is nginx (multi-stage build) — the VM's outer nginx (or none) just proxies to it. Don't double-proxy `/api` in both layers; put the proxy rule in whichever nginx terminates the domain.
- **SSH method**: CI rsyncs `dist/` to the VM, system nginx `root` points at `{{DEPLOY_PATH}}/current`.

## CORS

Only relevant when the API URL is absolute (different origin): Spring needs `@CrossOrigin`/CORS config for the frontend origin. With the same-origin `/api` pattern, skip CORS entirely — say so in the checklist.
