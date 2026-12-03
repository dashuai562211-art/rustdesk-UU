#!/usr/bin/env bash
# Installs or updates uu-cloud on Ubuntu (systemd). Run from this directory:
#   sudo bash install.sh <server public IP>
# Re-running it updates uu_cloud.py and keeps the existing token, certificate and data.
# At the end it prints the connection string to paste into rustdesk-UU.
set -euo pipefail

PUBLIC_IP="${1:-}"
PORT=21120
STATE_DIR=/var/lib/uu-cloud
LIB_DIR=/usr/local/lib/uu-cloud
UNIT=/etc/systemd/system/uu-cloud.service
HERE="$(cd "$(dirname "$0")" && pwd)"

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root: sudo bash install.sh <server public IP>" >&2
  exit 1
fi
if ! [[ "$PUBLIC_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Usage: sudo bash install.sh <server public IP>   (e.g. 1.2.3.4)" >&2
  exit 1
fi
for cmd in python3 openssl systemctl; do
  command -v "$cmd" >/dev/null || { echo "missing: $cmd" >&2; exit 1; }
done

id uu-cloud >/dev/null 2>&1 ||
  useradd --system --no-create-home --shell /usr/sbin/nologin uu-cloud
install -d -o uu-cloud -g uu-cloud -m 700 "$STATE_DIR"
install -d -m 755 "$LIB_DIR"
install -m 644 "$HERE/uu_cloud.py" "$LIB_DIR/uu_cloud.py"

if [ ! -f "$STATE_DIR/cert.pem" ]; then
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
    -days 3650 -subj "/CN=uu-cloud" -addext "subjectAltName=IP:$PUBLIC_IP" \
    -keyout "$STATE_DIR/key.pem" -out "$STATE_DIR/cert.pem" 2>/dev/null
  chown uu-cloud:uu-cloud "$STATE_DIR/key.pem" "$STATE_DIR/cert.pem"
  chmod 600 "$STATE_DIR/key.pem"
fi

if [ ! -f "$STATE_DIR/config.json" ]; then
  TOKEN="$(openssl rand -hex 32)"
  umask 077
  cat > "$STATE_DIR/config.json" <<EOF
{"port": $PORT, "token": "$TOKEN", "cert": "$STATE_DIR/cert.pem", "key": "$STATE_DIR/key.pem"}
EOF
  chown uu-cloud:uu-cloud "$STATE_DIR/config.json"
fi

cat > "$UNIT" <<EOF
[Unit]
Description=uu-cloud (rustdesk-UU sync service)
After=network-online.target
Wants=network-online.target

[Service]
User=uu-cloud
Group=uu-cloud
Environment=UU_CLOUD_DIR=$STATE_DIR
ExecStart=/usr/bin/python3 $LIB_DIR/uu_cloud.py
Restart=on-failure
RestartSec=3
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ReadWritePaths=$STATE_DIR

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable uu-cloud >/dev/null
systemctl restart uu-cloud
sleep 1
systemctl --no-pager --lines=3 status uu-cloud || true

TOKEN="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["token"])' "$STATE_DIR/config.json")"
CFG_PORT="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("port", 21120))' "$STATE_DIR/config.json")"
FP="$(openssl x509 -in "$STATE_DIR/cert.pem" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d : | tr 'A-F' 'a-f')"

echo
echo "Open TCP port $CFG_PORT in the cloud firewall, then paste this line into"
echo "rustdesk-UU (Quick commands -> cloud icon). Keep it private: it is the password."
echo
echo "uucloud://$PUBLIC_IP:$CFG_PORT/?token=$TOKEN&fp=$FP"
