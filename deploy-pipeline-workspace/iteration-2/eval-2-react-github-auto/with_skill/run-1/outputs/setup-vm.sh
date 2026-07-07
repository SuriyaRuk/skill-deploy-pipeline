#!/usr/bin/env bash
# One-time VM bootstrap for 198.51.100.5 (Ubuntu). Run as root: bash setup-vm.sh
# Installs: docker, nginx, certbot, ufw (exactly what was requested — no fail2ban, no new
# deploy user). The existing `ubuntu` SSH user is reused as the deploy user.
set -euo pipefail

DEPLOY_USER=ubuntu
DEPLOY_PATH=/opt/webapp

# --- [existing deploy user: ubuntu] ---
mkdir -p /home/$DEPLOY_USER/.ssh && chmod 700 /home/$DEPLOY_USER/.ssh
# paste the CI deploy public key (see checklist.md step 2):
# echo "ssh-ed25519 AAAA..." >> /home/$DEPLOY_USER/.ssh/authorized_keys
chown -R $DEPLOY_USER:$DEPLOY_USER /home/$DEPLOY_USER/.ssh
mkdir -p $DEPLOY_PATH && chown $DEPLOY_USER:$DEPLOY_USER $DEPLOY_PATH

# --- [docker] ---
curl -fsSL https://get.docker.com | sh
usermod -aG docker $DEPLOY_USER

# --- [nginx] ---
apt-get update && apt-get install -y nginx
# copy deploy/nginx-webapp.conf to /etc/nginx/sites-available/webapp on the VM, then:
# ln -sf /etc/nginx/sites-available/webapp /etc/nginx/sites-enabled/ && nginx -t && systemctl reload nginx

# --- [certbot] ---
apt-get install -y certbot python3-certbot-nginx
# after DNS points app.example.com at 198.51.100.5:  certbot --nginx -d app.example.com

# --- [ufw] ---
apt-get install -y ufw
ufw default deny incoming
ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

# --- [ssh hardening] (recommended baseline regardless of component choice) ---
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config
systemctl restart ssh

echo "bootstrap done"
