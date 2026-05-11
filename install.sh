#!/usr/bin/env bash
# =============================================================================
# install.sh - MikroTik MCP Server installer for Debian 12
# =============================================================================
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/kingb2019/mikrotik-mcp/main/install.sh | sudo bash
#   -- or --
#   sudo bash install.sh
# =============================================================================

set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; NC='\033[0m'; BOLD='\033[1m'

info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

[[ $EUID -ne 0 ]] && error "Please run as root: sudo bash install.sh"

INSTALL_DIR="/opt/mikrotik-mcp"
SERVICE_NAME="mikrotik-mcp"
MCP_USER="mcp"

echo ""
echo -e "${BOLD}+----------------------------------------------+${NC}"
echo -e "${BOLD}|     MikroTik MCP Server -- Installer         |${NC}"
echo -e "${BOLD}+----------------------------------------------+${NC}"
echo ""

# 1. System dependencies
info "Updating package lists..."
apt-get update -qq

info "Installing dependencies (python3, pip, venv, nginx, certbot, openssl)..."
apt-get install -y -qq \
    python3 python3-pip python3-venv \
    nginx \
    certbot python3-certbot-nginx \
    openssl \
    curl git
success "Dependencies installed."

# 2. Create system user
if id "$MCP_USER" &>/dev/null; then
    warn "User '$MCP_USER' already exists -- skipping creation."
else
    useradd -r -s /sbin/nologin -d "$INSTALL_DIR" -c "MikroTik MCP Service" "$MCP_USER"
    success "Created system user '$MCP_USER'."
fi

# 3. Deploy application files
info "Creating install directory: $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-/dev/stdin}")" 2>/dev/null && pwd || echo "")"

copy_file() {
    local filename="$1"
    if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/$filename" ]]; then
        cp "$SCRIPT_DIR/$filename" "$INSTALL_DIR/$filename"
        success "Copied $filename from local directory."
    else
        info "Downloading $filename from GitHub..."
        curl -fsSL "https://raw.githubusercontent.com/kingb2019/mikrotik-mcp/main/$filename" \
             -o "$INSTALL_DIR/$filename"
        success "Downloaded $filename."
    fi
}

copy_file "server.py"
copy_file "requirements.txt"

chown -R "$MCP_USER:$MCP_USER" "$INSTALL_DIR"
success "Application files deployed to $INSTALL_DIR."

# 4. Python virtual environment
info "Creating Python virtual environment..."
sudo -u "$MCP_USER" python3 -m venv "$INSTALL_DIR/venv"
success "Virtual environment created."

info "Installing Python packages (fastmcp, httpx, python-dotenv)..."
sudo -u "$MCP_USER" "$INSTALL_DIR/venv/bin/pip" install --quiet --upgrade pip
sudo -u "$MCP_USER" "$INSTALL_DIR/venv/bin/pip" install --quiet -r "$INSTALL_DIR/requirements.txt"
success "Python packages installed."

# 5. Interactive .env configuration
echo ""
echo -e "${BOLD}-- MikroTik Router Configuration ------------------${NC}"
echo ""
read -rp "  MikroTik IP or hostname  [192.168.88.1]: " MIKROTIK_HOST
MIKROTIK_HOST="${MIKROTIK_HOST:-192.168.88.1}"
read -rp "  MikroTik API username    [mcp-user]:      " MIKROTIK_USER
MIKROTIK_USER="${MIKROTIK_USER:-mcp-user}"
read -rsp "  MikroTik API password:                   " MIKROTIK_PASSWORD
echo ""
read -rp "  RouterOS API port        [443]:           " MIKROTIK_PORT
MIKROTIK_PORT="${MIKROTIK_PORT:-443}"
read -rp "  Use TLS (https)?         [yes]:           " USE_TLS_INPUT
USE_TLS_INPUT="${USE_TLS_INPUT:-yes}"
[[ "$USE_TLS_INPUT" =~ ^[Yy] ]] && MIKROTIK_USE_TLS="true" || MIKROTIK_USE_TLS="false"

echo ""
echo -e "${BOLD}-- MCP Server Network -----------------------------${NC}"
echo ""
read -rp "  MCP server port          [8000]:          " MCP_PORT
MCP_PORT="${MCP_PORT:-8000}"

cat > "$INSTALL_DIR/.env" <<EOF
MIKROTIK_HOST=${MIKROTIK_HOST}
MIKROTIK_USER=${MIKROTIK_USER}
MIKROTIK_PASSWORD=${MIKROTIK_PASSWORD}
MIKROTIK_PORT=${MIKROTIK_PORT}
MIKROTIK_USE_TLS=${MIKROTIK_USE_TLS}
VERIFY_SSL=false
MCP_HOST=0.0.0.0
MCP_PORT=${MCP_PORT}
EOF

chmod 600 "$INSTALL_DIR/.env"
chown "$MCP_USER:$MCP_USER" "$INSTALL_DIR/.env"
success ".env written with your configuration."

# 6. Systemd service
info "Installing systemd service..."
cat > "/etc/systemd/system/${SERVICE_NAME}.service" <<EOF
[Unit]
Description=MikroTik MCP Server
After=network.target
Wants=network-online.target

[Service]
Type=simple
User=${MCP_USER}
Group=${MCP_USER}
WorkingDirectory=${INSTALL_DIR}
EnvironmentFile=${INSTALL_DIR}/.env
ExecStart=${INSTALL_DIR}/venv/bin/python server.py
Restart=on-failure
RestartSec=5
StandardOutput=journal
StandardError=journal
SyslogIdentifier=${SERVICE_NAME}
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=${INSTALL_DIR}

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable "$SERVICE_NAME"
systemctl restart "$SERVICE_NAME"
success "Systemd service enabled and started."

# 7. nginx configuration
echo ""
echo -e "${BOLD}-- nginx / TLS Configuration ----------------------${NC}"
echo ""
read -rp "  Your domain or server IP (for nginx): " SERVER_NAME
SERVER_NAME="${SERVER_NAME:-localhost}"
read -rp "  Use Let's Encrypt (requires public domain)? [no]: " USE_LE
USE_LE="${USE_LE:-no}"

NGINX_CONF="/etc/nginx/sites-available/${SERVICE_NAME}"

if [[ "$USE_LE" =~ ^[Yy] ]]; then
    cat > "$NGINX_CONF" <<EOF
server {
    listen 80;
    server_name ${SERVER_NAME};
    proxy_buffering off;
    proxy_cache off;
    chunked_transfer_encoding on;
    location / {
        proxy_pass         http://127.0.0.1:${MCP_PORT};
        proxy_http_version 1.1;
        proxy_set_header   Host              \$host;
        proxy_set_header   X-Real-IP         \$remote_addr;
        proxy_set_header   Connection        '';
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
    }
}
EOF
    ln -sf "$NGINX_CONF" "/etc/nginx/sites-enabled/${SERVICE_NAME}"
    rm -f /etc/nginx/sites-enabled/default
    nginx -t && systemctl reload nginx
    certbot --nginx -d "$SERVER_NAME" --non-interactive --agree-tos --register-unsafely-without-email
    success "Let's Encrypt certificate issued."
else
    CERT_DIR="/etc/ssl/mikrotik-mcp"
    mkdir -p "$CERT_DIR"
    openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
        -keyout "$CERT_DIR/server.key" \
        -out    "$CERT_DIR/server.crt" \
        -subj   "/CN=${SERVER_NAME}/O=MikroTik MCP/C=US" 2>/dev/null
    success "Self-signed TLS certificate generated."

    cat > "$NGINX_CONF" <<EOF
server {
    listen 443 ssl;
    server_name ${SERVER_NAME};
    ssl_certificate     ${CERT_DIR}/server.crt;
    ssl_certificate_key ${CERT_DIR}/server.key;
    ssl_protocols       TLSv1.2 TLSv1.3;
    ssl_ciphers         HIGH:!aNULL:!MD5;
    add_header X-Frame-Options DENY;
    add_header X-Content-Type-Options nosniff;
    proxy_buffering off;
    proxy_cache off;
    chunked_transfer_encoding on;
    location / {
        proxy_pass         http://127.0.0.1:${MCP_PORT};
        proxy_http_version 1.1;
        proxy_set_header   Host              \$host;
        proxy_set_header   X-Real-IP         \$remote_addr;
        proxy_set_header   Connection        '';
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
    }
}
server {
    listen 80;
    server_name ${SERVER_NAME};
    return 301 https://\$host\$request_uri;
}
EOF
    ln -sf "$NGINX_CONF" "/etc/nginx/sites-enabled/${SERVICE_NAME}"
    rm -f /etc/nginx/sites-enabled/default
    nginx -t && systemctl reload nginx
    success "nginx configured with self-signed certificate."
fi

# 8. Summary
echo ""
echo -e "${BOLD}+----------------------------------------------+${NC}"
echo -e "${BOLD}|         Installation Complete!               |${NC}"
echo -e "${BOLD}+----------------------------------------------+${NC}"
echo ""
systemctl status "$SERVICE_NAME" --no-pager -l | head -8
echo ""
echo -e "  ${GREEN}MCP Server URL for Claude:${NC}"
echo -e "  ${BOLD}https://${SERVER_NAME}/sse${NC}"
echo ""
echo -e "  ${CYAN}Useful commands:${NC}"
echo -e "  sudo systemctl status ${SERVICE_NAME}"
echo -e "  sudo journalctl -u ${SERVICE_NAME} -f"
echo -e "  sudo systemctl restart ${SERVICE_NAME}"
echo -e "  sudo nano ${INSTALL_DIR}/.env"
echo ""
echo -e "  ${YELLOW}Add to Claude:${NC} Settings -> Integrations -> https://${SERVER_NAME}/sse"
echo ""
