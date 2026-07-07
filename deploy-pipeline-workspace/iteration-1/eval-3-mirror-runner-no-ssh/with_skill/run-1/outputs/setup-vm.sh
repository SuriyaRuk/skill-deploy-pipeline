#!/usr/bin/env bash
# One-time VM bootstrap (Ubuntu). Run as root: bash setup-vm.sh
#
# No SSH deploy user / authorized_keys section here on purpose: this pipeline
# deploys via a self-hosted GitLab Runner installed directly on this VM
# (see runner-setup.md) — there is no inbound SSH deploy path, and the firewall
# below does not open port 22 to the internet at all.
set -euo pipefail

# --- [deploy path] ---
mkdir -p /opt/api

# --- [docker] ---
curl -fsSL https://get.docker.com | sh
# the GitLab Runner's own user needs docker group membership — do this AFTER
# registering the runner (see runner-setup.md), e.g.:
#   usermod -aG docker gitlab-runner

# --- [nginx] ---
apt-get update && apt-get install -y nginx
# copy nginx/api.mycorp.co.th.conf to /etc/nginx/sites-available/api.mycorp.co.th, then:
# ln -sf /etc/nginx/sites-available/api.mycorp.co.th /etc/nginx/sites-enabled/ && nginx -t && systemctl reload nginx

# --- [certbot] ---
apt-get install -y certbot python3-certbot-nginx
# after DNS (api.mycorp.co.th) points at this VM's IP:
#   certbot --nginx -d api.mycorp.co.th

# --- [ufw] ---
# No SSH port is opened here, intentionally: this VM should not accept SSH from
# the public internet. Manage it via your cloud provider's console/serial
# terminal, or a private VPN/bastion, if you ever need shell access.
apt-get install -y ufw
ufw default deny incoming
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable
# If you decide you DO need SSH later, prefer a narrow allow instead of opening
# it to the world, e.g.:  ufw allow from <trusted-admin-ip> to any port 22 proto tcp

echo "bootstrap done"
