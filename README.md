# Enterprise Homelab Infrastructure (`homelab-corp-infra`)

🇬🇧 **English** | 🇷🇺 **[Русский](README.ru.md)**

Hands-on corporate IT infrastructure built on **3 bare-metal Proxmox VE servers** (`144` CPU threads, `~470 GiB` DDR4 ECC RAM), simulating a real company network from scratch: isolated L2/L3 network segmentation, **Active Directory (`corp.local`)**, **DNS/DHCP/GPO**, hidden MSI software deployment, **WireGuard split-tunnel VPN**, automated **3-2-1 off-host backups with verified DR restore**, and **Zabbix 7.0 LTS** monitoring with agentless Proxmox API discovery, HTTP health checks, and **Telegram alerting**.

> Built hands-on (no black-box automation) to mirror day-to-day **System Administrator**, **NOC / Monitoring Engineer**, **L1–L2 Support**, and **Datacenter (DC) Engineer** workflows.  
> Companion self-hosted trainer app: [**OpsDojo**](https://github.com/AnetinDR/NECHIL)

---

## Architecture & Network Topology

```mermaid
flowchart TD
    subgraph ADMIN["Admin Workstation (Remote / Home LAN)"]
        PC["Windows Admin PC<br/>WireGuard Client: 10.10.30.2/32"]
        TG["Telegram Alerts<br/>(Problem / Resolved)"]
    end

    subgraph FLEET["Bare-Metal Proxmox VE 8.1.3 Fleet (vmbr0: 192.168.0.0/24)"]
        N1["pve-node01 (192.168.0.86)<br/>72 threads / 251 GiB ECC"]
        N2["pve-node02 (192.168.0.90)<br/>36 threads / 94 GiB ECC"]
        N3["pve-node03 (192.168.0.6)<br/>36 threads / 125 GiB ECC"]
    end

    subgraph MON["Monitoring & Apps (vmbr0 + vmbr50)"]
        ZBX["lab-mod (LXC 214)<br/>Zabbix 7.0.33 + PostgreSQL + Nginx<br/>192.168.0.206 / 10.10.20.30"]
        OPS["OpsDojo Web App (VM 201)<br/>HTTP :8080/api/health"]
    end

    subgraph LAB["Isolated Corporate LAN (vmbr50: 10.10.20.0/24 — No Host IP, No Host NAT)"]
        GW["lab-gw (VM 210 — Debian 12)<br/>NAT (nftables) + WireGuard :51820<br/>Off-Host Backup Vault<br/>WAN 192.168.0.20 / LAN 10.10.20.1"]
        DC["lab-dc01 (VM 211 — Win Server 2025)<br/>AD DS (corp.local) + DNS + DHCP<br/>10.10.20.10"]
        APP["lab-app01 (VM 202 — Win Server 2025)<br/>File Server (Public / Buh / Soft$)<br/>Scheduled 3-2-1 Backup Agent<br/>10.10.20.20"]
        PC1["lab-pc01 (VM 212 — Win 11 Ent LTSC)<br/>Domain-joined, DHCP .100-.200"]
        PC2["lab-pc02 (VM 213 — Win 11 Ent LTSC)<br/>Domain-joined, DHCP .100-.200"]
    end

    PC -- "UDP 51820 (Split-Tunnel VPN)" --> GW
    GW -- "Pure L3 Routing (10.10.30.0/24 <-> 10.10.20.0/24)" --> DC
    GW -- "Pure L3 Routing" --> APP
    APP -. "Nightly SCP Backup (SYSTEM SSH key)" .-> GW
    DC --> PC1
    DC --> PC2
    ZBX -- "Zabbix Agent 2 (:10050)" --> GW
    ZBX -- "Zabbix Agent 2 (:10050)" --> DC
    ZBX -- "Zabbix Agent 2 (:10050)" --> APP
    ZBX -- "Read-Only HTTP API (:8006) + ICMP" --> N1
    ZBX -- "Read-Only HTTP API (:8006) + ICMP" --> N2
    ZBX -- "Read-Only HTTP API (:8006) + ICMP" --> N3
    ZBX -- "Web Scenario (HTTP 200)" --> OPS
    ZBX -- "Webhook (via http_proxy)" --> TG
```

---

## Bare-Metal Hardware Fleet

| Zabbix Host | Management IP | Hypervisor | Threads | Memory | Monitored Metrics (LLD) |
|---|---|---|---:|---:|---:|
| `pve-node01` | `192.168.0.86` | Proxmox VE 8.1.3 | 72 | 251 GiB DDR4 ECC | 173 items (`API 200`, `ICMP OK`) |
| `pve-node02` | `192.168.0.90` | Proxmox VE 8.1.3 | 36 | 94 GiB DDR4 ECC | 63 items (`API 200`, `ICMP OK`) |
| `pve-node03` | `192.168.0.6` | Proxmox VE 8.1.3 | 36 | 125 GiB DDR4 ECC | 63 items (`API 200`, `ICMP OK`) |

*All 3 standalone hypervisors are monitored agentlessly using dedicated read-only `PVEAuditor` API tokens (`zabbix@pve!zabbix-token`) stored as masked Secret text macros in Zabbix.*

---

## Virtual Lab Inventory (`pve-node01`)

| VMID | Hostname | Type | OS | Role / Services | Network / IP |
|---:|---|---|---|---|---|
| `210` | `lab-gw` | VM | Debian 12 | `nftables` NAT gateway, WireGuard VPN server, SSH backup vault | `vmbr0`: `192.168.0.20` / `vmbr50`: `10.10.20.1` / `wg0`: `10.10.30.1` |
| `211` | `lab-dc01` | VM | Windows Server 2025 Eval | AD DS (`corp.local`), internal DNS (+ reverse zone), DHCP (`100–200`), GPO | `vmbr50`: `10.10.20.10` |
| `202` | `lab-app01` | VM | Windows Server 2025 Eval | File Server (`Public`, `Buh`, hidden `Soft$`), Task Scheduler 3-2-1 backup | `vmbr50`: `10.10.20.20` |
| `212` | `lab-pc01` | VM | Windows 11 Ent LTSC 2024 | Domain workstation (distinct Machine SID), DHCP client | `vmbr50`: DHCP (`10.10.20.100–200`) |
| `213` | `lab-pc02` | VM | Windows 11 Ent LTSC 2024 | Domain workstation (distinct Machine SID), DHCP client | `vmbr50`: DHCP (`10.10.20.100–200`) |
| `214` | `lab-mod` | LXC | Debian 12 | Zabbix 7.0.33 LTS, PostgreSQL, Nginx, PHP-FPM, Telegram Webhook | `vmbr0`: `192.168.0.206` / `vmbr50`: `10.10.20.30` |

> **Isolation guarantee:** `vmbr50` has no physical uplink, no host IP, and no DHCP server on the gateway or home network (`vmbr0`). DHCP runs exclusively on `lab-dc01` inside `vmbr50`.

---

## Key Capabilities Implemented

### 1. Active Directory, DNS, DHCP & Group Policy (`corp.local`)
- Clean OU hierarchy: `Company → Users (IT, Buhgalteria), Workstations, Servers, Groups`
- Security Groups (`G_IT_Admins`, `G_Buhgalteria`) and role-based **Share + NTFS** ACLs (inheritance disabled on `C:\Shares\Buh`, restricted to `G_Buhgalteria`)
- **4 Production GPOs:**
  - Mapped network drives (`P:` for all users, `B:` strictly for `Buhgalteria`)
  - Control Panel restriction for `Buhgalteria`
  - Delegated local `Administrators` membership on `Workstations` for `G_IT_Admins`
  - **Software deployment (`GPO_Soft_7Zip`):** hidden SMB share `\\lab-app01\Soft$` with `CORP\Domain Computers` read access deploying `7z2409-x64.msi` silently at boot

### 2. Networking, Security & Split-Tunnel VPN
- Linux NAT masquerade via `nftables` (`configs/gateway/nftables.conf`) with DHCP disabled on `lab-gw`
- Key-only SSH hardening (`configs/ssh/01-hardening.conf`, password auth disabled)
- **WireGuard VPN (`10.10.30.0/24`)** with split-tunneling (`AllowedIPs = 10.10.20.0/24, 10.10.30.0/24`) and clean L3 routing to AD/RDP/SMB (`configs/gateway/wg0.conf.example`)

### 3. Automated 3-2-1 Backup & Verified DR Restore
- PowerShell script (`scripts/backup-shares.ps1`) scheduled nightly at `03:00` under `NT AUTHORITY\SYSTEM`
- Archives `C:\Shares`, keeps 7-day local retention, transfers an off-host copy to `lab-gw:/var/backups/shares` via dedicated `SYSTEM`-owned SSH key and explicit `UserKnownHostsFile`, and writes audit logs (`exit=0`)
- Verified end-to-end **DR test**: deleted `Balance_2026.txt` from `C:\Shares\Buh`, pulled archive from `lab-gw` over `scp` at `31.3 MB/s`, unpacked, and restored original contents intact

### 4. Monitoring, Web Health Checks & Telegram Alerting (Zabbix 7.0 LTS)
- Built from scratch on Debian 12 LXC (`lab-mod`): PostgreSQL + Zabbix Server 7.0.33 + Nginx + PHP-FPM + `fping`
- **7 active hosts** (`4` via `Zabbix Agent 2`, `3` Proxmox bare-metal nodes via HTTP API + ICMP), `747` active items, **`0` active problems**
- **Web Scenario (`OpsDojo Web App`):** polls `http://<APP_HOST>:8080/api/health` every 30s expecting HTTP `200`, alerting on downtime / `502` / `504`
- **Telegram Webhook alerting** routed via `http_proxy` (Zabbix 7.0 snake_case parameter), verified with real `Problem` → `Resolved in 2m 0s` alerts

### 5. Bare-Metal Datacenter Diagnostics
- Repeatable audit script (`scripts/hardware-audit.sh`) verifying `smartctl` NVMe wear & thermals, `dmidecode` DIMM slots, `dmesg` ECC/EDAC/MCE events, `lscpu` NUMA topology, `ethtool` link speed/duplex, and optional `ipmitool` BMC/IPMI sensors

### 6. Automated VM Provisioning (Proxmox CLI)
- **`scripts/pve-create-template.sh`:** builds a reusable Debian 12 Cloud-Init Golden Template (`debian-12-generic-amd64.qcow2`, configurable `scsi0`/`sata0` and `virtio`/`e1000`, optional SSH `.pub` key, `--dry-run`)
- **`scripts/pve-clone-fleet.sh`:** batch-clones `N` VMs from any Proxmox template (linked or `--full` clone) with sequential static IPs or DHCP, DNS/gateway Cloud-Init parameters, optional disk resize, tags, auto-start, and pre-flight VMID collision checks
- Windows template reminder: always run `sysprep /generalize /oobe /shutdown` before `qm template` so cloned machines receive unique SIDs for Active Directory

```bash
# Preview cloning 3 VMs with sequential static IPs (no changes made)
./scripts/pve-clone-fleet.sh --template 9000 --start-id 300 --count 3 --prefix app \
  --ip-mode static --ip-base 10.10.20 --ip-start 50 --gateway 10.10.20.1 \
  --dns 10.10.20.10 --dry-run
```

---

## Screenshots

### Zabbix 7.0 — All 7 Monitored Hosts (AD Lab + Gateway + 3 Proxmox Hypervisors)
![Zabbix Hosts](docs/screenshots/zabbix-hosts.png)

### Zabbix 7.0 — Web Scenario HTTP Healthcheck (`OpsDojo Web App` — `OK`)
![Zabbix Web Monitoring](docs/screenshots/zabbix-web-monitoring.png)

### Live Telegram Alerting (`Problem` on Stopped Agent)
![Telegram Alert](docs/screenshots/telegram-alert.png)

### Verified 3-2-1 Backup & Disaster Recovery Restore (`exit=0` → `scp` → Restored)
![Backup and DR Restore](docs/screenshots/backup-restore-dr.png)

### Bare-Metal Hardware Diagnostics (`smartctl` NVMe & `ethtool` 1000Mb/s Full Duplex)
| NVMe SMART Health (`KINGSTON SNV3S2000G`) | Physical NIC Link (`ethtool`) |
|---|---|
| ![NVMe SMART](docs/screenshots/hardware-smart-nvme.png) | ![NIC Link](docs/screenshots/hardware-ethtool-nic.png) |

---

## Repository Structure

```text
homelab-corp-infra/
├── configs/
│   ├── gateway/
│   │   ├── nftables.conf                 # Isolated LAN NAT masquerade rules
│   │   └── wg0.conf.example              # Sanitized WireGuard server + split-tunnel client template
│   ├── ssh/
│   │   └── 01-hardening.conf             # Key-only SSH hardening drop-in
│   └── zabbix/
│       ├── zabbix_agent2.conf.example    # Sanitized Zabbix Agent 2 template
│       └── telegram-webhook-notes.md     # Zabbix 7.0 http_proxy & Proxmox API token notes
├── scripts/
│   ├── backup-shares.ps1                 # Nightly 3-2-1 backup script (SYSTEM + SCP + retention)
│   ├── setup-gpo-soft-share.ps1          # Hidden Soft$ SMB share for GPO MSI deployment
│   ├── hardware-audit.sh                 # Bare-metal SMART / ECC / NUMA / ethtool / IPMI audit
│   ├── pve-create-template.sh            # Debian 12 Cloud-Init golden template builder
│   └── pve-clone-fleet.sh                # Batch Proxmox VM cloning & Cloud-Init provisioning
└── docs/
    ├── troubleshooting.md                # 7 real engineering post-mortems solved hands-on
    └── screenshots/                      # Sanitized UI, alert, DR, and hardware screenshots
```

## Troubleshooting Post-Mortems

See [**docs/troubleshooting.md**](docs/troubleshooting.md) for 7 documented incidents encountered and resolved during deployment — including Windows OpenSSH key permissions under `NT AUTHORITY\SYSTEM`, Zabbix 7.0 `http_proxy` webhook changes, Proxmox `.raw` TPM snapshot limitations, AD DNS SRV resolution, and selective LLD trigger tuning via the Zabbix JSON-RPC API.

---

## Security Notice

All secrets, API tokens, WireGuard/SSH keys, passwords, proxy credentials, and external IPs are strictly excluded from this repository. Templates use placeholder values (`<SERVER_PRIVATE_KEY>`, `YOUR_BOT_TOKEN_HERE`, `<BACKUP_USER>`).
