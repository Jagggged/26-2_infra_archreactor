#!/usr/bin/env bash
set -euo pipefail

# Backup PostgreSQL database on data-01 via SSH (resolves DATA_IP dynamically from terraform output).
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DATA_IP="${1:-${DATA_IP:-$(terraform -chdir="$ROOT_DIR/terraform" output -raw data_ip)}}"
OUT_DIR="$ROOT_DIR/evidence"
TS="$(date +%Y%m%d_%H%M%S)"
BACKUP_FILE="$OUT_DIR/archreactor_pg_${TS}.sql"

ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new "ubuntu@$DATA_IP" \
  "docker exec archreactor-postgres pg_dump -U archreactor -d archreactor --clean --if-exists" \
  > "$BACKUP_FILE"

ls -lh "$BACKUP_FILE"
