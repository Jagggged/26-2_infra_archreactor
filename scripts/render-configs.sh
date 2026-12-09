#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TF_DIR="$ROOT_DIR/terraform"

if [ -z "${LB_IP:-}" ] || [ -z "${APP01_IP:-}" ] || [ -z "${APP02_IP:-}" ] || [ -z "${DATA_IP:-}" ]; then
  TF_OUT="$(terraform -chdir="$TF_DIR" output -json)"
  LB_IP="${LB_IP:-$(echo "$TF_OUT" | jq -r '.lb_fe_ip.value // empty')}"
  APP01_IP="${APP01_IP:-$(echo "$TF_OUT" | jq -r '.app_ips.value[0] // empty')}"
  APP02_IP="${APP02_IP:-$(echo "$TF_OUT" | jq -r '.app_ips.value[1] // empty')}"
  DATA_IP="${DATA_IP:-$(echo "$TF_OUT" | jq -r '.data_ip.value // empty')}"
fi

for name in LB_IP APP01_IP APP02_IP DATA_IP; do
  if [ -z "${!name:-}" ] || [ "${!name}" = "null" ]; then
    echo "ERROR: $name could not be resolved from environment or terraform output" >&2
    exit 1
  fi
done

render_tmpl() {
  local src="$1"
  local dst="$2"
  sed \
    -e "s|__LB_IP__|${LB_IP}|g" \
    -e "s|__APP01_IP__|${APP01_IP}|g" \
    -e "s|__APP02_IP__|${APP02_IP}|g" \
    -e "s|__DATA_IP__|${DATA_IP}|g" \
    "$src" > "$dst"
}

render_tmpl "$ROOT_DIR/config/lb/nginx.conf.tmpl" "$ROOT_DIR/config/lb/nginx.conf"
render_tmpl "$ROOT_DIR/config/monitoring/prometheus.yml.tmpl" "$ROOT_DIR/config/monitoring/prometheus.yml"
render_tmpl "$ROOT_DIR/config/monitoring/docker-compose.yml.tmpl" "$ROOT_DIR/config/monitoring/docker-compose.yml"

echo "Rendered configs for LB=${LB_IP}, APP01=${APP01_IP}, APP02=${APP02_IP}, DATA=${DATA_IP}"
