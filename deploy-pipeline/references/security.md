# Security — VM with a public IP (read this for every generation)

A public-IP VM gets scanned within minutes of boot. Everything generated must assume hostile traffic.

## SSH
- Key-only auth: `PasswordAuthentication no`, `PermitRootLogin no` in `sshd_config`.
- Dedicated deploy user, not root; sudo limited to the specific restart command via a sudoers drop-in.
- Non-default SSH port (from the interview) reduces log noise; it is not a security boundary on its own — combine with fail2ban.
- CI side: pin the VM host key (`ssh-keyscan` output → secret → `known_hosts`). `StrictHostKeyChecking=no` invites MITM of the deploy credential — never emit it.

## Firewall (ufw)
```bash
ufw default deny incoming
ufw allow {{SSH_PORT}}/tcp
ufw allow 80/tcp && ufw allow 443/tcp
ufw enable
```
Nothing else. Spring, DB, and any internal port must NOT be in the allow list — they're reached via nginx or the compose network. Docker bypasses ufw for published ports (it writes its own iptables rules), which is exactly why compose must bind `127.0.0.1:` for anything internal.

## Secrets
- CI: GitHub Secrets / GitLab masked+protected variables. Protected = only available on protected branches → protect the deploy branch.
- VM: single `.env` at the deploy path, `chmod 600`, owned by the deploy user. `.env` and `application-*.yml` with real credentials never enter git — check `.gitignore`.
- Registry pull credential on the VM is read-only scope (`read:packages` / `read_registry`).

## TLS
certbot with the nginx plugin; auto-renew is installed by default (systemd timer) — verify with `certbot renew --dry-run`. Redirect 80 → 443 once the cert exists.

## Pipeline hygiene
- Pin action versions to the latest stable major (`actions/checkout@v6` — verify what's current when generating) and base image tags (`temurin-17-jre`, not `latest`) — `latest` makes deploys non-reproducible and rollback meaningless.
- Deploy only from protected branches; manual environments get required reviewers.
- Self-hosted runner: see the hard rules in `deploy-runner.md` — fork PRs must never reach it.

## fail2ban (if chosen in bootstrap)
Default sshd jail is enough: `apt install fail2ban` — it reads sshd logs out of the box; set the custom SSH port in the jail if changed.
