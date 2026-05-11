# MikroTik MCP Server

Connect Claude to your MikroTik RouterOS 7.x router via the REST API.

## What Claude can do once connected

| Category | Capabilities |
|---|---|
| **Monitoring** | System resources, interface traffic, routing table, ARP, DHCP leases, DNS cache, logs, ping |
| **Wireless** | Associated client list |
| **Firewall** | View/manage filter rules, NAT, mangle, address lists, connection tracking |
| **Security** | View/disable IP services, list users |
| **Configuration** | Interface management, DHCP config, NTP, SNMP, scripts, scheduler |
| **Maintenance** | Create backups, check for updates, list packages |

---

## Quick Install (Debian 12)

```bash
curl -fsSL https://raw.githubusercontent.com/kingb2019/mikrotik-mcp/main/install.sh | sudo bash
```

The installer will prompt you for your MikroTik credentials and set everything up automatically.

---

## Prerequisites

- Debian 12 VM (or any modern Debian/Ubuntu)
- Python 3.11+
- nginx
- MikroTik router running RouterOS 7.1+ with REST API enabled

---

## 1 — Enable the REST API on your MikroTik

```
/ip service enable www-ssl
/user add name=mcp-user password=STRONG_PASSWORD_HERE group=full comment="Claude MCP"
```

---

## 2 — Manual Install

```bash
# Clone the repo
git clone https://github.com/kingb2019/mikrotik-mcp.git
cd mikrotik-mcp

# Run the installer
sudo bash install.sh
```

---

## 3 — Connect to Claude

In Claude.ai -> Settings -> Integrations:

```
URL: https://your.domain.com/sse
```

---

## Files

| File | Purpose |
|---|---|
| `server.py` | MCP server — 30 tools across monitoring, firewall & config |
| `requirements.txt` | Python dependencies |
| `.env.example` | Copy to `.env` and fill in your router credentials |
| `install.sh` | One-shot Debian 12 installer |
| `mikrotik-mcp.service` | Systemd unit file |
| `nginx-mikrotik-mcp.conf` | Nginx reverse proxy config with SSE support |

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `Connection refused` to router | Check `MIKROTIK_HOST` and that `www-ssl` service is enabled |
| `SSL verification failed` | Set `VERIFY_SSL=false` (self-signed RouterOS cert) |
| `401 Unauthorized` | Check `MIKROTIK_USER` and `MIKROTIK_PASSWORD` in `.env` |
| SSE drops after 60s | Ensure nginx `proxy_read_timeout` is set (already in provided config) |
| MCP not reachable from Claude | Check firewall, nginx is running, port 443 is open |
