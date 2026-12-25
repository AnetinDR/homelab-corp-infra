# Real Troubleshooting Post-Mortems

Every issue below occurred organically while building and operating this lab, and was diagnosed and fixed hands-on.

---

## 1. Windows OpenSSH Backup Failing Under `NT AUTHORITY\SYSTEM`

- **Symptom:** Scheduled task `Backup_Corp_Shares` created local ZIP archives in `C:\Backups`, but `/var/backups/shares` on `lab-gw` remained empty. Manual `ssh` tests as `Administrator` succeeded.
- **Root Cause:** Logging `scp` stderr revealed two classic Windows Task Scheduler + OpenSSH pitfalls:
  1. `SYSTEM` does not share `Administrator`'s `~/.ssh/known_hosts`.
  2. OpenSSH rejected the private key with `WARNING: UNPROTECTED PRIVATE KEY FILE!` because `Administrators` still had access on a file executed by `SYSTEM`.
- **Fix:**
  - Created a dedicated copy `C:\Scripts\backup_key_sys` owned exclusively by `SYSTEM` (`icacls /setowner "NT AUTHORITY\SYSTEM"` and `/inheritance:r /grant:r "SYSTEM:F"`).
  - Passed `-o UserKnownHostsFile=C:\Scripts\known_hosts` explicitly in `scp`.
  - Added persistent execution logging (`C:\Scripts\backup.log`) and validated end-to-end DR recovery (`exit=0`, file deleted and restored from `lab-gw`).

---

## 2. Zabbix 7.0 LTS Telegram Webhook Timed Out Despite HTTP Proxy

- **Symptom:** `api.telegram.org` was unreachable directly from `lab-mod` (`curl: (28) Connection timed out`). Adding the legacy Zabbix 6.x parameter `HTTPProxy` to the Telegram media type still timed out.
- **Root Cause:** Inspecting the Zabbix 7.0.33 PostgreSQL `media_type` JavaScript webhook script showed the parameter was renamed to lowercase snake_case: `this.httpProxy = params.http_proxy;`.
- **Fix:** Renamed the media type parameter from `HTTPProxy` to `http_proxy`, verified `Media type test successful`, enabled `Admin` media + `Report problems to Zabbix administrators`, and confirmed live `Problem` and `Resolved in 2m 0s` delivery to Telegram.

---

## 3. Proxmox VE Snapshots Blocked on `dir` Storage

- **Symptom:** Proxmox refused to take snapshots on Windows Server / Windows 11 VMs with `The current guest configuration does not support taking new snapshots`.
- **Root Cause:** The `.raw` TPM state disk (`tpmstate0`) on directory-backed storage (`nvme0n1`) does not support live snapshot metadata.
- **Fix:** Removed the `.raw` `tpmstate0` volume after OS installation (or used Proxmox Backup jobs), restoring clean pre-change snapshots before AD/GPO deployment.

---

## 4. Active Directory Domain Join & DNS Resolution Failures

- **Symptom:** Client PCs could reach the internet when using public DNS (`8.8.8.8`), but could not resolve `corp.local`, locate SRV records, or join the Active Directory domain.
- **Root Cause:** Public DNS servers know nothing about internal AD zones (`_ldap._tcp.dc._msdcs.corp.local`).
- **Fix:** Pointed DHCP Option `006` and static server DNS exclusively to the internal AD DNS server (`10.10.20.10`), and configured upstream DNS Forwarders (`1.1.1.1`, `8.8.8.8`) *on `lab-dc01`*. Also documented why WireGuard split-tunnel clients may need explicit server selection (`nslookup lab-dc01.corp.local 10.10.20.10`).

---

## 5. Zabbix Server Startup & Frontend Prerequisite Errors

- **Symptom:** `zabbix-server` failed to start after manual configuration, and the web wizard flagged missing locale `en_US.UTF-8` and database connection errors.
- **Root Cause:** Diagnosed via `journalctl -u zabbix-server` and `grep -nvE '^(#|$)' /etc/zabbix/zabbix_server.conf` — stray characters caused by Russian keyboard layout shortcuts and an uncommented comment line. Separately, the DB wizard rejected `localhost` (Unix socket mismatch) and wrong username.
- **Fix:** Cleaned config typos, generated `en_US.UTF-8` via `locale-gen`, restarted `php8.2-fpm` and `nginx`, and connected Zabbix frontend via `127.0.0.1` with the `zabbix` DB role.

---

## 6. Proxmox VE LLD False-Positive Alert Noise for Cold-Standby VMs

- **Symptom:** After connecting all 3 Proxmox nodes via `Proxmox VE by HTTP`, Zabbix fired 12 alerts (`Not running` + `has been restarted (uptime < 10m)`) for 6 intentionally stopped VMs (`FORVER`, `RETAIL`, `BAZE`, `FOREV`, `BANKERIK`).
- **Root Cause:** Proxmox API reports `uptime = 0` for powered-off VMs, which satisfies Zabbix's `uptime < 10m` restart trigger alongside the `status <> "running"` trigger.
- **Fix:** Used Zabbix 7.0 JSON-RPC API (`trigger.update`, `status: 1`) to selectively disable only those 12 LLD triggers while keeping all running VMs, LXCs, and hypervisor metrics fully monitored (`0` active problems across enabled triggers).

---

## 7. Bare-Metal NVMe Thermal Check (`smartctl`)

- **Finding:** Running `smartctl -a /dev/nvme0n1` on the primary hypervisor (`KINGSTON SNV3S2000G`, `8,185` power-on hours, `8%` wear, `100%` available spare, `0` media integrity errors) revealed NAND `Temperature: 32°C` vs controller **`Temperature Sensor 2: 72°C`** (`Warning Comp. Temperature Time: 0`).
- **Action:** Documented as healthy with no throttling history, with an M.2 heatsink recommended during the next physical maintenance window to drop controller temperature by ~15–20°C.
