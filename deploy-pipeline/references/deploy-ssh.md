# Deploy method: SSH + script (no Docker)

CI builds the artifact, copies it to the VM, and runs a script that swaps it in atomically. Good when the VM is simple and the user doesn't want Docker.

## Layout on the VM (release-dir pattern)

```
{{DEPLOY_PATH}}/
├── releases/
│   ├── 20260708-abc1234/       # one dir per deploy: date-shortsha
│   └── 20260707-def5678/
├── current -> releases/20260708-abc1234   # symlink the service points at
├── shared/                     # .env, uploads — survives deploys
└── deploy.sh
```

## Flow

1. **CI build**: Spring `mvn -B package -DskipTests` → `target/app.jar`; React `npm ci && npm run build` → `dist/`.
2. **Copy**: `rsync -e "ssh -p {{SSH_PORT}}" -az target/app.jar user@vm:{{DEPLOY_PATH}}/releases/<new>/`.
3. **Activate** (`deploy.sh` on the VM):
   - link shared files into the new release dir
   - `ln -sfn` the `current` symlink to the new release
   - Spring: `sudo systemctl restart {{APP_NAME}}` (systemd unit from `assets/spring.service.template`, `ExecStart` points at `current/app.jar`)
   - React: releases dir *is* the nginx root — point nginx `root` at `{{DEPLOY_PATH}}/current`; no restart needed, `nginx -s reload` only if config changed
4. **Health check**: curl the health URL (Spring: `/actuator/health`; React: `/`) with retries; **on failure** flip the symlink back to the previous release and restart again → that's the rollback.
5. **Prune**: keep the newest {{KEEP_RELEASES}} release dirs, delete the rest.

## Notes

- The deploy user needs passwordless `sudo` for exactly one command (`systemctl restart {{APP_NAME}}`) — use a sudoers drop-in, not blanket sudo.
- `.env`/secrets live in `shared/`, loaded by the systemd unit via `EnvironmentFile`.
- Keep `deploy.sh` idempotent: safe to re-run the same release.
