# Zabbix 7.0 LTS — Telegram Alerting & Proxmox API Notes

## 1. Telegram Webhook Media Type (with HTTP Proxy)

Zabbix 7.0 ships with an updated Telegram Webhook script where the HTTP proxy parameter uses lowercase `snake_case`:

- **`http_proxy`** (NOT legacy `HTTPProxy` from Zabbix 6.x)

Recommended parameter values in **Alerts → Media types → Telegram**:

| Parameter | Value |
|---|---|
| `api_token` | `YOUR_BOT_TOKEN_HERE` |
| `api_chat_id` | `{ALERT.SENDTO}` (or `YOUR_CHAT_ID` for single-recipient testing) |
| `http_proxy` | `http://<PROXY_USER>:<PROXY_PASS>@<PROXY_HOST>:<PORT>` (optional; used when `api.telegram.org` is blocked directly) |
| `tls_verify` | `{$HTTP.TLS.VERIFY:"Telegram"}` |

Activation checklist:
1. **Users → Users → Admin → Media → Add**: Type `Telegram`, Send to `YOUR_CHAT_ID`, severity `Warning`–`Disaster`.
2. **Alerts → Actions → Trigger actions**: Enable `Report problems to Zabbix administrators`.
3. Validate both `Problem` and `Resolved` alerts via a controlled service stop (`systemctl stop zabbix-agent2`).

## 2. Agentless Proxmox VE Monitoring (`Proxmox VE by HTTP`)

On each standalone Proxmox VE node, create a dedicated read-only user and API token:

```bash
pveum user add zabbix@pve --comment "Zabbix read-only monitor"
pveum aclmod / -user zabbix@pve -role PVEAuditor
pveum user token add zabbix@pve zabbix-token --privsep 0 --output-format json
```

Configure these host macros in Zabbix (storing the token secret as **Secret text**):

| Macro | Value | Type |
|---|---|---|
| `{$PVE.URL.HOST}` | `<PROXMOX_NODE_IP>` | Text |
| `{$PVE.URL.PORT}` | `8006` | Text |
| `{$PVE.TOKEN.ID}` | `zabbix@pve!zabbix-token` | Text |
| `{$PVE.TOKEN.SECRET}` | `YOUR_PVE_TOKEN_SECRET_HERE` | Secret text |
| `{$HTTP.TLS.VERIFY}` | `none` | Text (required for default self-signed Proxmox certs) |
| `{$HTTP.TLS.VERIFY:"Proxmox VE"}` | `none` | Text |

Link both **`Proxmox VE by HTTP`** and **`ICMP Ping`** templates to each hypervisor host inside the **`Hypervisors`** host group.

> **Tip:** Intentionally stopped lab/cold-standby VMs trigger both `Not running` (`Average`) and `has been restarted (uptime < 10m)` (`Information`, because stopped VMs report `uptime = 0`). Disable those specific LLD-generated triggers on intentionally powered-off VMs to keep alerting noise-free.
