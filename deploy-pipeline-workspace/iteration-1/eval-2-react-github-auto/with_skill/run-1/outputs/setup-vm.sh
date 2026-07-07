#!/usr/bin/env bash
# One-time bootstrap for 198.51.100.5 (Ubuntu). Run as root:  bash setup-vm.sh
# Installs: docker, nginx, certbot, ufw (exactly what was requested) + baseline ssh hardening.
set -euo pipefail

DEPLOY_USER=ubuntu
DEPLOY_PATH=/opt/webapp
SSH_PORT=22
DOMAIN=app.example.com
APP_NAME=webapp

# --- deploy path + ssh dir ---
# "ubuntu" is the SSH user given for CI deploys and already exists on this VM,
# so we just make sure its .ssh dir and the deploy path exist with correct ownership.
mkdir -p /home/${DEPLOY_USER}/.ssh && chmod 700 /home/${DEPLOY_USER}/.ssh
# paste the CI deploy public key here (see checklist.md step 2):
# echo "ssh-ed25519 AAAA... ci-deploy" >> /home/${DEPLOY_USER}/.ssh/authorized_keys
chown -R ${DEPLOY_USER}:${DEPLOY_USER} /home/${DEPLOY_USER}/.ssh
mkdir -p ${DEPLOY_PATH} && chown ${DEPLOY_USER}:${DEPLOY_USER} ${DEPLOY_PATH}

# --- docker ---
curl -fsSL https://get.docker.com | sh
usermod -aG docker ${DEPLOY_USER}

# --- nginx ---
apt-get update && apt-get install -y nginx
# copy deploy/nginx-webapp.conf from the repo to /etc/nginx/sites-available/${APP_NAME}, then:
# ln -sf /etc/nginx/sites-available/${APP_NAME} /etc/nginx/sites-enabled/ && nginx -t && systemctl reload nginx

# --- certbot ---
apt-get install -y certbot python3-certbot-nginx
# after DNS for ${DOMAIN} points at this VM:
# certbot --nginx -d ${DOMAIN}

# --- ufw ---
apt-get install -y ufw
ufw default deny incoming
ufw allow ${SSH_PORT}/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable
# Nothing else is opened: the backend on :8080 and the app container on :8081 are
# reached only via this VM's nginx (loopback binds), never directly from the internet.

# --- ssh hardening (recommended regardless of which components were chosen) ---
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config
systemctl restart ssh

echo "bootstrap done"
