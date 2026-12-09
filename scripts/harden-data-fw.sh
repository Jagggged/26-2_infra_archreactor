#!/usr/bin/env bash
set -euo pipefail

# Harden data-01 firewall (UFW + DOCKER-USER) and persist rules across reboots.
APP01="${1:?Usage: $0 <APP01_IP> <APP02_IP> <LB_IP> [EXT_IF]}"
APP02="${2:?Usage: $0 <APP01_IP> <APP02_IP> <LB_IP> [EXT_IF]}"
LB_IP="${3:?Usage: $0 <APP01_IP> <APP02_IP> <LB_IP> [EXT_IF]}"
EXT_IF="${4:-ens3}"

sudo ufw --force reset
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow 22/tcp
sudo ufw allow from "$APP01" to any port 5432 proto tcp
sudo ufw allow from "$APP02" to any port 5432 proto tcp
sudo ufw allow from "$APP01" to any port 6379 proto tcp
sudo ufw allow from "$APP02" to any port 6379 proto tcp
sudo ufw allow from "$LB_IP" to any port 9100 proto tcp
sudo ufw --force enable

sudo tee /usr/local/sbin/archreactor-docker-fw.sh >/dev/null <<EOF
#!/usr/bin/env bash
set -euo pipefail
iptables -F DOCKER-USER
iptables -A DOCKER-USER -i $EXT_IF -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
iptables -A DOCKER-USER -i $EXT_IF -s $APP01 -p tcp -m multiport --dports 5432,6379 -j RETURN
iptables -A DOCKER-USER -i $EXT_IF -s $APP02 -p tcp -m multiport --dports 5432,6379 -j RETURN
iptables -A DOCKER-USER -i $EXT_IF -p tcp -m multiport --dports 5432,6379 -j DROP
iptables -A DOCKER-USER -j RETURN
EOF
sudo chmod +x /usr/local/sbin/archreactor-docker-fw.sh
sudo /usr/local/sbin/archreactor-docker-fw.sh

sudo tee /etc/systemd/system/archreactor-docker-fw.service >/dev/null <<'EOF'
[Unit]
Description=Enforce DOCKER-USER allowlist for ArchReactor data tier
After=docker.service
Requires=docker.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/archreactor-docker-fw.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable archreactor-docker-fw.service

sudo ufw status verbose
sudo iptables -L DOCKER-USER -n -v
