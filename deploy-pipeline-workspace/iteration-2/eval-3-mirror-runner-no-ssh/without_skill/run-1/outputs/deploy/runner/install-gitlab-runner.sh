#!/usr/bin/env bash
#
# Run ONCE as root on the target Ubuntu VM (api.mycorp.co.th) to prepare it
# as a self-hosted GitLab Runner host.
#
# Security note: this installs a runner that only makes OUTBOUND HTTPS
# connections to GitLab to poll/pull jobs. Nothing here opens an inbound
# port, and no SSH server access from GitLab/CI is required at any point.
# The only inbound ports this VM needs open (in your firewall/security
# group) are 80 and 443 for the reverse-proxied API traffic; management
# SSH, if you use it at all, stays as your own separately-secured admin
# access path and is NOT part of the deploy pipeline.

set -euo pipefail

apt-get update
apt-get install -y ca-certificates curl gnupg openjdk-17-jdk maven

# --- Docker Engine + compose plugin ---
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
  $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
  | tee /etc/apt/sources.list.d/docker.list > /dev/null
apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin

systemctl enable --now docker

# --- GitLab Runner ---
curl -L "https://packages.gitlab.com/install/repositories/runner/gitlab-runner/script.deb.sh" | bash
apt-get install -y gitlab-runner

usermod -aG docker gitlab-runner

# --- App deploy path ---
mkdir -p /opt/api/releases /opt/api/logs
chown -R gitlab-runner:gitlab-runner /opt/api

echo
echo "Docker, JDK17/Maven and GitLab Runner are installed."
echo "Next steps:"
echo "  1) Copy deploy/.env.runtime.example to /opt/api/.env.runtime and fill in real secrets."
echo "  2) Run register-runner.sh <gitlab-url> <token> to attach this VM to your GitLab project."
echo "  3) Install deploy/nginx/api.mycorp.co.th.conf and obtain a TLS cert (certbot)."
