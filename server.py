"""
MikroTik MCP Server
Connects Claude to MikroTik RouterOS 7.x via the REST API.
"""

import os
import httpx
from dotenv import load_dotenv
from fastmcp import FastMCP

load_dotenv()

# -- Configuration -------------------------------------------------------------
MIKROTIK_HOST     = os.getenv("MIKROTIK_HOST", "192.168.88.1")
MIKROTIK_USER     = os.getenv("MIKROTIK_USER", "admin")
MIKROTIK_PASSWORD = os.getenv("MIKROTIK_PASSWORD", "")
MIKROTIK_PORT     = int(os.getenv("MIKROTIK_PORT", "443"))
MIKROTIK_USE_TLS  = os.getenv("MIKROTIK_USE_TLS", "true").lower() == "true"
VERIFY_SSL        = os.getenv("VERIFY_SSL", "false").lower() == "true"
MCP_HOST          = os.getenv("MCP_HOST", "0.0.0.0")
MCP_PORT          = int(os.getenv("MCP_PORT", "8000"))

SCHEME   = "https" if MIKROTIK_USE_TLS else "http"
BASE_URL = f"{SCHEME}://{MIKROTIK_HOST}:{MIKROTIK_PORT}/rest"

# -- HTTP client factory -------------------------------------------------------
def get_client() -> httpx.Client:
    return httpx.Client(
        auth=(MIKROTIK_USER, MIKROTIK_PASSWORD),
        verify=VERIFY_SSL,
        timeout=10.0,
    )

def api_get(path: str) -> dict | list:
    with get_client() as client:
        r = client.get(f"{BASE_URL}{path}")
        r.raise_for_status()
        return r.json()

def api_post(path: str, payload: dict) -> dict | list:
    with get_client() as client:
        r = client.post(f"{BASE_URL}{path}", json=payload)
        r.raise_for_status()
        return r.json()

def api_patch(path: str, payload: dict) -> dict | list:
    with get_client() as client:
        r = client.patch(f"{BASE_URL}{path}", json=payload)
        r.raise_for_status()
        return r.json()

def api_delete(path: str) -> int:
    with get_client() as client:
        r = client.delete(f"{BASE_URL}{path}")
        r.raise_for_status()
        return r.status_code


# -- MCP Server ----------------------------------------------------------------
mcp = FastMCP(
    name="mikrotik",
    description="MikroTik RouterOS MCP server - monitor and manage your router via Claude.",
)


# MONITORING & DIAGNOSTICS

@mcp.tool()
def get_system_resource() -> dict:
    """Return current system resource usage: CPU load, memory, uptime, RouterOS version, board name, and architecture."""
    return api_get("/system/resource")

@mcp.tool()
def get_system_identity() -> dict:
    """Return the router's configured hostname/identity."""
    return api_get("/system/identity")

@mcp.tool()
def get_interfaces() -> list:
    """List all network interfaces with their type, MAC address, MTU, TX/RX byte counters, and current link status."""
    return api_get("/interface")

@mcp.tool()
def get_interface_traffic(interface_name: str) -> dict:
    """Return real-time TX/RX rates for a specific interface. Args: interface_name: e.g. 'ether1' or 'wlan1'."""
    return api_post("/interface/monitor-traffic", {"interface": interface_name, "once": True})

@mcp.tool()
def get_ip_addresses() -> list:
    """List all IP addresses assigned to interfaces."""
    return api_get("/ip/address")

@mcp.tool()
def get_routes() -> list:
    """Return the full IP routing table."""
    return api_get("/ip/route")

@mcp.tool()
def get_arp_table() -> list:
    """Return the ARP cache (IP to MAC mappings)."""
    return api_get("/ip/arp")

@mcp.tool()
def get_dhcp_leases() -> list:
    """List active DHCP leases including hostname, IP, MAC, and expiry."""
    return api_get("/ip/dhcp-server/lease")

@mcp.tool()
def get_dns_cache() -> list:
    """Return the current DNS cache entries."""
    return api_get("/ip/dns/cache")

@mcp.tool()
def get_log(topics: str = "", limit: int = 50) -> list:
    """Fetch router log entries. Args: topics: comma-separated filter e.g. 'firewall,dhcp'. limit: max entries."""
    path = f"/log?limit={limit}"
    if topics:
        path += f"&topics={topics}"
    return api_get(path)

@mcp.tool()
def get_health() -> dict:
    """Return hardware health metrics: voltage, temperature, fan speed."""
    return api_get("/system/health")

@mcp.tool()
def ping(address: str, count: int = 4) -> dict:
    """Ping a host from the router. Args: address: IP or hostname. count: number of requests (default 4)."""
    return api_post("/ping", {"address": address, "count": count})

@mcp.tool()
def get_active_connections() -> list:
    """Return the IP connection tracking table (established/related sessions)."""
    return api_get("/ip/firewall/connection")

@mcp.tool()
def get_wireless_clients() -> list:
    """List currently associated wireless clients (registration table)."""
    return api_get("/interface/wireless/registration-table")


# FIREWALL & SECURITY

@mcp.tool()
def get_firewall_filter_rules() -> list:
    """Return all IP firewall filter rules in order."""
    return api_get("/ip/firewall/filter")

@mcp.tool()
def get_firewall_nat_rules() -> list:
    """Return all IP firewall NAT rules (srcnat / dstnat)."""
    return api_get("/ip/firewall/nat")

@mcp.tool()
def get_firewall_mangle_rules() -> list:
    """Return all IP firewall mangle rules."""
    return api_get("/ip/firewall/mangle")

@mcp.tool()
def get_address_lists() -> list:
    """Return all firewall address list entries."""
    return api_get("/ip/firewall/address-list")

@mcp.tool()
def add_address_to_list(address: str, list_name: str, comment: str = "") -> dict:
    """Add an IP address or subnet to a firewall address list."""
    payload: dict = {"address": address, "list": list_name}
    if comment:
        payload["comment"] = comment
    return api_post("/ip/firewall/address-list", payload)

@mcp.tool()
def remove_address_from_list(entry_id: str) -> str:
    """Remove an entry from a firewall address list by its ID."""
    api_delete(f"/ip/firewall/address-list/{entry_id}")
    return f"Address list entry {entry_id} removed."

@mcp.tool()
def get_ip_services() -> list:
    """List enabled/disabled IP services (ssh, www, api, winbox, etc.) and their ports."""
    return api_get("/ip/service")

@mcp.tool()
def disable_ip_service(service_name: str) -> dict:
    """Disable an IP service by name (e.g. 'telnet', 'ftp', 'www')."""
    return api_patch(f"/ip/service/{service_name}", {"disabled": True})


# CONFIGURATION & MANAGEMENT

@mcp.tool()
def get_users() -> list:
    """List all local router user accounts and their groups/permissions."""
    return api_get("/user")

@mcp.tool()
def get_scheduler() -> list:
    """Return all scheduled scripts (System -> Scheduler)."""
    return api_get("/system/scheduler")

@mcp.tool()
def get_scripts() -> list:
    """List all stored RouterOS scripts."""
    return api_get("/system/script")

@mcp.tool()
def get_backup_list() -> list:
    """List backup files stored on the router's filesystem."""
    return api_get("/file?type=backup")

@mcp.tool()
def create_backup(name: str = "") -> dict:
    """Trigger a system backup on the router. Args: name: optional filename without extension."""
    payload: dict = {"dont-encrypt": True}
    if name:
        payload["name"] = name
    return api_post("/system/backup/save", payload)

@mcp.tool()
def get_packages() -> list:
    """List installed RouterOS packages and their versions."""
    return api_get("/system/package")

@mcp.tool()
def get_update_info() -> dict:
    """Check for available RouterOS updates."""
    return api_post("/system/package/update/check-for-updates", {})

@mcp.tool()
def set_interface_comment(interface_name: str, comment: str) -> dict:
    """Set or update the comment/description on a network interface."""
    return api_patch(f"/interface/{interface_name}", {"comment": comment})

@mcp.tool()
def enable_interface(interface_name: str) -> dict:
    """Enable (bring up) a network interface."""
    return api_patch(f"/interface/{interface_name}", {"disabled": False})

@mcp.tool()
def disable_interface(interface_name: str) -> dict:
    """Disable (bring down) a network interface."""
    return api_patch(f"/interface/{interface_name}", {"disabled": True})

@mcp.tool()
def get_dhcp_servers() -> list:
    """List all configured DHCP server instances."""
    return api_get("/ip/dhcp-server")

@mcp.tool()
def get_dhcp_networks() -> list:
    """List DHCP network configurations (gateway, DNS, domain per subnet)."""
    return api_get("/ip/dhcp-server/network")

@mcp.tool()
def get_ntp_config() -> dict:
    """Return the NTP client configuration."""
    return api_get("/system/ntp/client")

@mcp.tool()
def get_snmp_config() -> dict:
    """Return the SNMP configuration."""
    return api_get("/snmp")


# -- Entry point ---------------------------------------------------------------
if __name__ == "__main__":
    print(f"Starting MikroTik MCP server on {MCP_HOST}:{MCP_PORT}")
    print(f"Connecting to RouterOS at {BASE_URL}")
    mcp.run(transport="sse", host=MCP_HOST, port=MCP_PORT)
