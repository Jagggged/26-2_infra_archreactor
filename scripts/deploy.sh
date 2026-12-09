#!/usr/bin/env bash
set -euo pipefail

# One-click deployment over OpenVPN after `terraform apply`.
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SSH_OPTS=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=5)

for env_file in config/data/.env config/app/.env config/monitoring/.env; do
  if [ ! -f "$ROOT_DIR/$env_file" ]; then
    echo "ERROR: Missing $env_file (copy from ${env_file}.example first)" >&2
    exit 1
  fi
done

"$ROOT_DIR/scripts/render-configs.sh"

TF_OUT="$(terraform -chdir="$ROOT_DIR/terraform" output -json)"
LB_IP="$(echo "$TF_OUT" | jq -r '.lb_fe_ip.value')"
APP01_IP="$(echo "$TF_OUT" | jq -r '.app_ips.value[0]')"
APP02_IP="$(echo "$TF_OUT" | jq -r '.app_ips.value[1]')"
DATA_IP="$(echo "$TF_OUT" | jq -r '.data_ip.value')"
APP_IPS=("$APP01_IP" "$APP02_IP")

echo "=== 0. Refreshing known_hosts for recreated IPs & waiting for Docker readiness on all 4 VMs ==="
for ip in "$DATA_IP" "$APP01_IP" "$APP02_IP" "$LB_IP"; do
  ssh-keygen -R "$ip" >/dev/null 2>&1 || true
  ready=0
  for _ in $(seq 1 36); do
    if ssh "${SSH_OPTS[@]}" "ubuntu@$ip" "docker info >/dev/null 2>&1"; then
      ready=1
      break
    fi
    sleep 5
  done
  if [ "$ready" -ne 1 ]; then
    echo "ERROR: VM $ip did not become Docker-ready within 180s" >&2
    exit 1
  fi
  echo "Ready: $ip"
done

echo "=== 1. Deploying Data tier ($DATA_IP) & Firewall ==="
ssh "${SSH_OPTS[@]}" "ubuntu@$DATA_IP" "mkdir -p ~/data"
scp "${SSH_OPTS[@]}" "$ROOT_DIR/config/data/docker-compose.yml" "ubuntu@$DATA_IP:~/data/docker-compose.yml"
scp "${SSH_OPTS[@]}" "$ROOT_DIR/config/data/.env" "ubuntu@$DATA_IP:~/data/.env"
ssh "${SSH_OPTS[@]}" "ubuntu@$DATA_IP" "cd ~/data && docker compose up -d"
scp "${SSH_OPTS[@]}" "$ROOT_DIR/scripts/harden-data-fw.sh" "ubuntu@$DATA_IP:/tmp/harden-data-fw.sh"
ssh "${SSH_OPTS[@]}" "ubuntu@$DATA_IP" "bash /tmp/harden-data-fw.sh '$APP01_IP' '$APP02_IP' '$LB_IP' && rm -f /tmp/harden-data-fw.sh"

echo "=== 2. Deploying App tier (BE + CORE + TUTOR + Node Exporter) ==="
TMP_APP_ENV="$(mktemp)"
chmod 600 "$TMP_APP_ENV"
trap 'rm -f "$TMP_APP_ENV"' EXIT

PG_USER="$(grep -E '^POSTGRES_USER=' "$ROOT_DIR/config/app/.env" | tail -n1 | cut -d= -f2- || true)"
PG_DB="$(grep -E '^POSTGRES_DB=' "$ROOT_DIR/config/app/.env" | tail -n1 | cut -d= -f2- || true)"
PG_PASS="$(grep -E '^POSTGRES_PASSWORD=' "$ROOT_DIR/config/app/.env" | tail -n1 | cut -d= -f2- || true)"
PG_USER="${PG_USER:-archreactor}"
PG_DB="${PG_DB:-archreactor}"
if [ -z "$PG_PASS" ]; then
  echo "ERROR: POSTGRES_PASSWORD must be set in config/app/.env" >&2
  exit 1
fi

grep -vE '^(DATABASE_URL|REDIS_URL|CORS_ORIGINS)=' "$ROOT_DIR/config/app/.env" > "$TMP_APP_ENV"
cat >> "$TMP_APP_ENV" <<EOF
DATABASE_URL=postgresql://${PG_USER}:${PG_PASS}@${DATA_IP}:5432/${PG_DB}
REDIS_URL=redis://${DATA_IP}:6379/0
CORS_ORIGINS=["https://${LB_IP}"]
EOF

for ip in "${APP_IPS[@]}"; do
  echo "--- Deploying App VM $ip ---"
  ssh "${SSH_OPTS[@]}" "ubuntu@$ip" "mkdir -p ~/app/BE ~/app/CORE ~/app/TUTOR"
  rsync -az --delete --exclude '.venv' --exclude '.git' --exclude '__pycache__' --exclude '.pytest_cache' -e "ssh ${SSH_OPTS[*]}" "$ROOT_DIR/app/BE/" "ubuntu@$ip:~/app/BE/"
  rsync -az --delete --exclude '.git' --exclude '__pycache__' --exclude '.pytest_cache' -e "ssh ${SSH_OPTS[*]}" "$ROOT_DIR/app/CORE/" "ubuntu@$ip:~/app/CORE/"
  rsync -az --delete --exclude '.git' --exclude '__pycache__' --exclude '.pytest_cache' -e "ssh ${SSH_OPTS[*]}" "$ROOT_DIR/app/TUTOR/" "ubuntu@$ip:~/app/TUTOR/"
  scp "${SSH_OPTS[@]}" "$ROOT_DIR/config/app/docker-compose.yml" "ubuntu@$ip:~/app/docker-compose.yml"
  scp "${SSH_OPTS[@]}" "$TMP_APP_ENV" "ubuntu@$ip:~/app/.env"
  ssh "${SSH_OPTS[@]}" "ubuntu@$ip" "chmod 600 ~/app/.env && cd ~/app && docker compose up -d --build"
done

echo "=== 3. Building FE & Deploying Nginx HTTPS LB ($LB_IP) ==="
if [ ! -d "$ROOT_DIR/app/FE/node_modules" ]; then
  npm --prefix "$ROOT_DIR/app/FE" ci
fi
VITE_API_URL="" npm --prefix "$ROOT_DIR/app/FE" run build

ssh "${SSH_OPTS[@]}" "ubuntu@$LB_IP" "mkdir -p ~/lb/dist ~/lb/ssl ~/monitoring"
ssh "${SSH_OPTS[@]}" "ubuntu@$LB_IP" "
  if [ ! -f ~/lb/ssl/selfsigned.crt ] || ! openssl x509 -in ~/lb/ssl/selfsigned.crt -noout -text | grep -q \"IP Address:${LB_IP}\"; then
    openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
      -keyout ~/lb/ssl/selfsigned.key -out ~/lb/ssl/selfsigned.crt \
      -subj '/CN=${LB_IP}' -addext 'subjectAltName=IP:${LB_IP}'
    chmod 600 ~/lb/ssl/selfsigned.key
  fi
"
rsync -az --delete -e "ssh ${SSH_OPTS[*]}" "$ROOT_DIR/app/FE/dist/" "ubuntu@$LB_IP:~/lb/dist/"
scp "${SSH_OPTS[@]}" "$ROOT_DIR/config/lb/nginx.conf" "ubuntu@$LB_IP:~/lb/nginx.conf"
ssh "${SSH_OPTS[@]}" "ubuntu@$LB_IP" "docker rm -f archreactor-nginx 2>/dev/null || true; docker run -d --name archreactor-nginx --restart unless-stopped -p 80:80 -p 443:443 -v ~/lb/nginx.conf:/etc/nginx/conf.d/default.conf:ro -v ~/lb/dist:/usr/share/nginx/html:ro -v ~/lb/ssl:/etc/nginx/ssl:ro nginx:1.31.10-alpine"

echo "=== 4. Deploying Monitoring Stack (Prometheus + Grafana + Exporters) ==="
rsync -az --delete -e "ssh ${SSH_OPTS[*]}" "$ROOT_DIR/config/monitoring/grafana/" "ubuntu@$LB_IP:~/monitoring/grafana/"
scp "${SSH_OPTS[@]}" "$ROOT_DIR/config/monitoring/docker-compose.yml" "ubuntu@$LB_IP:~/monitoring/docker-compose.yml"
scp "${SSH_OPTS[@]}" "$ROOT_DIR/config/monitoring/prometheus.yml" "ubuntu@$LB_IP:~/monitoring/prometheus.yml"
scp "${SSH_OPTS[@]}" "$ROOT_DIR/config/monitoring/.env" "ubuntu@$LB_IP:~/monitoring/.env"
ssh "${SSH_OPTS[@]}" "ubuntu@$LB_IP" "chmod 600 ~/monitoring/.env && cd ~/monitoring && docker compose up -d"

echo "=== 5. Verifying HTTPS & Internal Monitoring Health ==="
for _ in $(seq 1 15); do
  if curl -kfsS "https://$LB_IP/api/v1/health" && echo "" && ssh "${SSH_OPTS[@]}" "ubuntu@$LB_IP" "curl -fsS http://127.0.0.1/nginx_status"; then
    exit 0
  fi
  sleep 2
done
echo "ERROR: HTTPS health check failed after 30s" >&2
exit 1
