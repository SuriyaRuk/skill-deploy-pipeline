#!/usr/bin/env bash
#
# setup-vm.sh
#
# One-time provisioning script for the target VM (198.51.100.5, Ubuntu,
# user "ubuntu"). Installs Docker, Nginx, Certbot and UFW, opens the
# firewall, creates the host reverse-proxy site for app.example.com with
# a Let's Encrypt certificate, and prepares /opt/webapp so the GitHub
# Actions deploy workflow can drop new image tags into it.
#
# Usage (on the VM, as a sudo-capable user, e.g. ubuntu):
#   sudo bash setup-vm.sh
#
# Re-running is safe (idempotent) except for the certbot step, which
# certbot itself already treats as safe to re-run.

set -euo pipefail

# ---- Configuration you may want to change ---------------------------------
DOMAIN="app.example.com"
CERTBOT_EMAIL="admin@example.com"   # <-- replace with a real address you monitor
APP_DIR="/opt/webapp"
DEPLOY_USER="ubuntu"
GHCR_IMAGE="ghcr.io/OWNER/webapp"    # <-- replace OWNER with the GitHub org/user
# -----------------------------------------------------------------------------

if [[ $EUID -ne 0 ]]; then
  echo "Please run as root (e.g. sudo bash setup-vm.sh)" >&2
  exit 1
fi

echo "==> Updating apt and installing base prerequisites"
apt-get update -y
apt-get install -y ca-certificates curl gnupg lsb-release ufw

echo "==> Installing Docker Engine + compose plugin"
if ! command -v docker >/dev/null 2>&1; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc

  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
    > /etc/apt/sources.list.d/docker.list

  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
else
  echo "Docker already installed, skipping."
fi

systemctl enable --now docker

echo "==> Adding ${DEPLOY_USER} to the docker group"
usermod -aG docker "${DEPLOY_USER}" || true

echo "==> Installing Nginx and Certbot"
apt-get install -y nginx certbot python3-certbot-nginx

systemctl enable --now nginx

echo "==> Configuring UFW firewall (SSH + HTTP/HTTPS only)"
ufw allow OpenSSH
ufw allow 'Nginx Full'
ufw --force enable

echo "==> Writing nginx reverse-proxy site for ${DOMAIN}"
mkdir -p /etc/nginx/sites-available /etc/nginx/sites-enabled
cat > "/etc/nginx/sites-available/${DOMAIN}" <<NGINX_EOF
upstream webapp_frontend {
    server 127.0.0.1:3000;
}

upstream webapp_backend {
    server 127.0.0.1:8080;
}

server {
    listen 80;
    listen [::]:80;
    server_name ${DOMAIN};

    client_max_body_size 20m;

    location /api/ {
        proxy_pass http://webapp_backend/;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
    }

    location / {
        proxy_pass http://webapp_frontend;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
NGINX_EOF

ln -sf "/etc/nginx/sites-available/${DOMAIN}" "/etc/nginx/sites-enabled/${DOMAIN}"
rm -f /etc/nginx/sites-enabled/default

nginx -t
systemctl reload nginx

echo "==> Requesting/renewing Let's Encrypt certificate for ${DOMAIN}"
echo "    (make sure DNS for ${DOMAIN} already points at this VM's IP before this step)"
certbot --nginx \
  -d "${DOMAIN}" \
  --non-interactive --agree-tos \
  -m "${CERTBOT_EMAIL}" \
  --redirect

echo "==> Enabling certbot auto-renew timer"
systemctl enable --now certbot.timer

echo "==> Preparing ${APP_DIR} for CI-driven deploys"
mkdir -p "${APP_DIR}"
if [[ ! -f "${APP_DIR}/docker-compose.yml" ]]; then
  cat > "${APP_DIR}/docker-compose.yml" <<COMPOSE_EOF
services:
  web:
    image: \${IMAGE:-${GHCR_IMAGE}}:\${TAG:-latest}
    container_name: webapp
    restart: unless-stopped
    ports:
      - "127.0.0.1:3000:80"
    healthcheck:
      test: ["CMD", "wget", "-qO-", "http://127.0.0.1/healthz"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 10s
    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "3"
COMPOSE_EOF
fi

if [[ ! -f "${APP_DIR}/.env" ]]; then
  cat > "${APP_DIR}/.env" <<ENV_EOF
IMAGE=${GHCR_IMAGE}
TAG=latest
ENV_EOF
fi

chown -R "${DEPLOY_USER}:${DEPLOY_USER}" "${APP_DIR}"

echo "==> Done."
echo ""
echo "Next steps:"
echo "  1. Point DNS for ${DOMAIN} at this VM's IP if you have not already."
echo "  2. Log out/in (or 'newgrp docker') so the docker group membership takes effect for ${DEPLOY_USER}."
echo "  3. Add the GitHub Actions secrets described in checklist.md (VM_HOST, VM_USER, VM_SSH_KEY)."
echo "  4. Push to main — the deploy workflow will pull the image into ${APP_DIR} and start it."
