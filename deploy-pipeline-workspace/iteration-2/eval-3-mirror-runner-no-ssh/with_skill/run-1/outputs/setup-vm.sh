#!/usr/bin/env bash
# One-time VM bootstrap (Ubuntu). Run as root, once, over out-of-band access
# (cloud console / VPN — NOT public SSH, per the "no external SSH" requirement).
# ASSUMED components (Q10 wasn't answered in the prompt): docker, nginx, certbot, ufw,
# fail2ban, deploy user. Confirm/adjust before running — see checklist.md.
set -euo pipefail

DEPLOY_USER="deploy"
DEPLOY_PATH="/opt/api"
APP_NAME="api"
DOMAIN="api.mycorp.co.th"

# --- [deploy/runner user] ---
useradd -m -s /bin/bash "$DEPLOY_USER" || true
mkdir -p "$DEPLOY_PATH" && chown "$DEPLOY_USER":"$DEPLOY_USER" "$DEPLOY_PATH"
# NOTE: no authorized_keys / SSH public key is added here on purpose — this project
# uses a self-hosted GitLab Runner for deploy, not SSH. This user only needs to run
# `gitlab-runner register` (see runner-setup.md) and be in the `docker` group below.

# --- [docker] ---
curl -fsSL https://get.docker.com | sh
usermod -aG docker "$DEPLOY_USER"
# after installing the GitLab Runner (runner-setup.md), also run:
#   usermod -aG docker gitlab-runner

# --- [nginx] ---
apt-get update && apt-get install -y nginx
# copy nginx/api.mycorp.co.th.conf to /etc/nginx/sites-available/"$APP_NAME", then:
# ln -sf /etc/nginx/sites-available/"$APP_NAME" /etc/nginx/sites-enabled/ && nginx -t && systemctl reload nginx

# --- [certbot] ---
apt-get install -y certbot python3-certbot-nginx
# after DNS points at this VM:  certbot --nginx -d "$DOMAIN"

# --- [ufw] ---
# IMPORTANT: no SSH port is opened here. The prompt explicitly says "no external SSH at
# all", so port 22 stays closed to the public internet. Manage this VM via cloud-console
# access, a VPN, or a bastion that never exposes 22 publicly. If you later need scoped
# SSH access, restrict the source explicitly, e.g.:
#   ufw allow from <management-ip>/32 to any port 22 proto tcp
apt-get install -y ufw
ufw default deny incoming
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

# --- [fail2ban] ---
# Still useful as defense-in-depth even with SSH closed publicly (covers any scoped
# SSH access added later, and other services with jails configured).
apt-get install -y fail2ban
systemctl enable --now fail2ban

# --- [ssh hardening] (applies if/when any scoped SSH access is ever added) ---
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config
systemctl restart ssh

echo "bootstrap done"
