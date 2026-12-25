# Корпоративный стенд на базе домашней лаборатории (`homelab-corp-infra`)

🇬🇧 **[English](README.md)** | 🇷🇺 **Русский**

Практическая корпоративная IT-инфраструктура, развёрнутая вручную на **3 физических серверах Proxmox VE** (`144` потока CPU, `~470 GiB` DDR4 ECC RAM). Стенд полностью моделирует реальную сеть компании: изолированную L2/L3-сегментацию, **Active Directory (`corp.local`)**, **DNS / DHCP / GPO**, тихую установку софта (`.msi`) через скрытую шару, **WireGuard split-tunnel VPN**, автоматические **бэкапы 3-2-1 с проверенным восстановлением (DR)** и **Zabbix 7.0 LTS** с безагентным мониторингом Proxmox по API, HTTP-проверками и **алертами в Telegram**.

> Всё настроено вручную (без «чёрных ящиков» и автоскриптов), чтобы отработать ежедневные задачи **системного администратора**, **NOC-инженера (мониторинг)**, **специалиста поддержки L1–L2** и **инженера ЦОД**.  
> Сопутствующий self-hosted тренажёр: [**OpsDojo**](https://github.com/AnetinDR/NECHIL)

---

## Архитектура и топология сети

```mermaid
flowchart TD
    subgraph ADMIN["Рабочее место администратора (удалёнка / домашняя сеть)"]
        PC["Windows Admin PC<br/>WireGuard Client: 10.10.30.2/32"]
        TG["Алерты в Telegram<br/>(Problem / Resolved)"]
    end

    subgraph FLEET["3 физических сервера Proxmox VE 8.1.3 (vmbr0: 192.168.0.0/24)"]
        N1["pve-node01 (192.168.0.86)<br/>72 потока / 251 GiB ECC"]
        N2["pve-node02 (192.168.0.90)<br/>36 потоков / 94 GiB ECC"]
        N3["pve-node03 (192.168.0.6)<br/>36 потоков / 125 GiB ECC"]
    end

    subgraph MON["Мониторинг и сервисы (vmbr0 + vmbr50)"]
        ZBX["lab-mod (LXC 214)<br/>Zabbix 7.0.33 + PostgreSQL + Nginx<br/>192.168.0.206 / 10.10.20.30"]
        OPS["OpsDojo Web App (VM 201)<br/>HTTP :8080/api/health"]
    end

    subgraph LAB["Изолированная корпоративная сеть (vmbr50: 10.10.20.0/24 — без IP и NAT на хосте)"]
        GW["lab-gw (VM 210 — Debian 12)<br/>NAT (nftables) + WireGuard :51820<br/>Хранилище бэкапов<br/>WAN 192.168.0.20 / LAN 10.10.20.1"]
        DC["lab-dc01 (VM 211 — Win Server 2025)<br/>AD DS (corp.local) + DNS + DHCP<br/>10.10.20.10"]
        APP["lab-app01 (VM 202 — Win Server 2025)<br/>Файловый сервер (Public / Buh / Soft$)<br/>Ночной бэкап 3-2-1<br/>10.10.20.20"]
        PC1["lab-pc01 (VM 212 — Win 11 Ent LTSC)<br/>В домене, DHCP .100-.200"]
        PC2["lab-pc02 (VM 213 — Win 11 Ent LTSC)<br/>В домене, DHCP .100-.200"]
    end

    PC -- "UDP 51820 (Split-Tunnel VPN)" --> GW
    GW -- "Чистая L3-маршрутизация (10.10.30.0/24 <-> 10.10.20.0/24)" --> DC
    GW -- "Чистая L3-маршрутизация" --> APP
    APP -. "Ночной SCP-бэкап (SSH-ключ SYSTEM)" .-> GW
    DC --> PC1
    DC --> PC2
    ZBX -- "Zabbix Agent 2 (:10050)" --> GW
    ZBX -- "Zabbix Agent 2 (:10050)" --> DC
    ZBX -- "Zabbix Agent 2 (:10050)" --> APP
    ZBX -- "Read-Only HTTP API (:8006) + ICMP" --> N1
    ZBX -- "Read-Only HTTP API (:8006) + ICMP" --> N2
    ZBX -- "Read-Only HTTP API (:8006) + ICMP" --> N3
    ZBX -- "Web Scenario (HTTP 200)" --> OPS
    ZBX -- "Webhook (через http_proxy)" --> TG
```

---

## Парк физических серверов

| Хост в Zabbix | IP управления | Гипервизор | Потоки | Память | Метрики (LLD) |
|---|---|---|---:|---:|---:|
| `pve-node01` | `192.168.0.86` | Proxmox VE 8.1.3 | 72 | 251 GiB DDR4 ECC | 173 элемента (`API 200`, `ICMP OK`) |
| `pve-node02` | `192.168.0.90` | Proxmox VE 8.1.3 | 36 | 94 GiB DDR4 ECC | 63 элемента (`API 200`, `ICMP OK`) |
| `pve-node03` | `192.168.0.6` | Proxmox VE 8.1.3 | 36 | 125 GiB DDR4 ECC | 63 элемента (`API 200`, `ICMP OK`) |

*Все 3 физических гипервизора подключены безагентно по официальному шаблону `Proxmox VE by HTTP` через отдельные read-only API-токены `PVEAuditor` (`zabbix@pve!zabbix-token`), сохранённые в Zabbix как скрытый тип Secret text.*

---

## Реестр виртуальных машин и LXC (`pve-node01`)

| VMID | Имя хоста | Тип | ОС | Роль / сервисы | Сеть / IP |
|---:|---|---|---|---|---|
| `210` | `lab-gw` | VM | Debian 12 | NAT-шлюз (`nftables`), сервер WireGuard VPN, хранилище бэкапов | `vmbr0`: `192.168.0.20` / `vmbr50`: `10.10.20.1` / `wg0`: `10.10.30.1` |
| `211` | `lab-dc01` | VM | Windows Server 2025 Eval | AD DS (`corp.local`), внутренний DNS (+ обратная зона), DHCP (`100–200`), GPO | `vmbr50`: `10.10.20.10` |
| `202` | `lab-app01` | VM | Windows Server 2025 Eval | Файловый сервер (`Public`, `Buh`, скрытая `Soft$`), Task Scheduler бэкап 3-2-1 | `vmbr50`: `10.10.20.20` |
| `212` | `lab-pc01` | VM | Windows 11 Ent LTSC 2024 | Рабочая станция в домене (уникальный Machine SID), DHCP | `vmbr50`: DHCP (`10.10.20.100–200`) |
| `213` | `lab-pc02` | VM | Windows 11 Ent LTSC 2024 | Рабочая станция в домене (уникальный Machine SID), DHCP | `vmbr50`: DHCP (`10.10.20.100–200`) |
| `214` | `lab-mod` | LXC | Debian 12 | Zabbix 7.0.33 LTS, PostgreSQL, Nginx, PHP-FPM, Telegram Webhook | `vmbr0`: `192.168.0.206` / `vmbr50`: `10.10.20.30` |

> **Гарантия изоляции:** мост `vmbr50` не привязан к физическому порту, не имеет IP на хосте и не раздаёт DHCP в домашней сети (`vmbr0`). DHCP работает исключительно на `lab-dc01` внутри `vmbr50`.

---

## Что реализовано руками

### 1. Active Directory, DNS, DHCP и групповые политики (`corp.local`)
- Иерархия подразделений: `Company → Users (IT, Buhgalteria), Workstations, Servers, Groups`
- Группы безопасности (`G_IT_Admins`, `G_Buhgalteria`) и разграничение прав **Share + NTFS** (на `C:\Shares\Buh` отключено наследование, доступ только у `G_Buhgalteria`)
- **4 боевые GPO:**
  - Автоподключение сетевых дисков (`P:` — всем, `B:` — только бухгалтерии)
  - Запрет доступа к Панели управления для `Buhgalteria`
  - Делегирование прав локального администратора на `Workstations` для `G_IT_Admins`
  - **Массовая раскатка ПО (`GPO_Soft_7Zip`):** скрытая SMB-шара `\\lab-app01\Soft$` с правом чтения для `CORP\Domain Computers` и тихая установка `7z2409-x64.msi` при загрузке ПК

### 2. Сеть, безопасность и WireGuard VPN
- Linux NAT (masquerade) на `nftables` (`configs/gateway/nftables.conf`), DHCP на шлюзе отключён
- Усиление SSH (`configs/ssh/01-hardening.conf`): вход по паролю выключен, только по ключам
- **WireGuard VPN (`10.10.30.0/24`)** со split-tunneling (`AllowedIPs = 10.10.20.0/24, 10.10.30.0/24`) и чистой L3-маршрутизацией к AD, RDP и SMB (`configs/gateway/wg0.conf.example`)

### 3. Автоматический бэкап 3-2-1 и проверенное восстановление (DR)
- PowerShell-скрипт (`scripts/backup-shares.ps1`) в Планировщике задач ежедневно в `03:00` от имени `NT AUTHORITY\SYSTEM`
- Архивирует `C:\Shares`, хранит локальные копии 7 дней, отправляет копию на `lab-gw:/var/backups/shares` по отдельному SSH-ключу, принадлежащему `SYSTEM`, с явным `UserKnownHostsFile`, и пишет лог (`exit=0`)
- Проведён реальный **DR-тест**: файл `Balance_2026.txt` удалён из `C:\Shares\Buh`, архив вытянут с `lab-gw` по `scp` на скорости `31.3 MB/s`, распакован и восстановлен целиком

### 4. Мониторинг, Web-проверки и алерты в Telegram (Zabbix 7.0 LTS)
- Развёрнут с нуля в LXC Debian 12 (`lab-mod`): PostgreSQL + Zabbix Server 7.0.33 + Nginx + PHP-FPM + `fping`
- **7 активных хостов** (`4` через `Zabbix Agent 2`, `3` физических сервера Proxmox через HTTP API + ICMP), `747` активных метрик, **`0` активных проблем**
- **Web Scenario (`OpsDojo Web App`):** проверяет `http://<APP_HOST>:8080/api/health` каждые 30 секунд (ожидает HTTP `200`, алертит при падении / `502` / `504`)
- **Telegram Webhook** через `http_proxy` (переименованный параметр в Zabbix 7.0), проверены реальные уведомления `Problem` → `Resolved in 2m 0s`

### 5. Аппаратная диагностика железа (уровень инженера ЦОД)
- Скрипт аудита (`scripts/hardware-audit.sh`): проверка SMART/износа NVMe (`smartctl`), слотов ECC-памяти (`dmidecode`), ошибок EDAC/ECC/MCE в `dmesg`, топологии NUMA (`lscpu`), скорости/дуплекса сетевой карты (`ethtool`) и доступности BMC/IPMI (`ipmitool`)

### 6. Автоматическое размножение ВМ (Proxmox CLI)
- **`scripts/pve-create-template.sh`:** собирает переиспользуемый «золотой образ» Debian 12 с Cloud-Init (`debian-12-generic-amd64.qcow2`, выбор `scsi0`/`sata0` и `virtio`/`e1000`, опциональный публичный SSH-ключ, режим `--dry-run`)
- **`scripts/pve-clone-fleet.sh`:** массово клонирует `N` ВМ из шаблона (быстрый linked clone или `--full`), задаёт статические IP по порядку или DHCP через Cloud-Init, шлюз/DNS, увеличение диска, теги, автозапуск и проверяет конфликты VMID до старта
- Для Windows-шаблонов перед `qm template` обязательно запускается `sysprep /generalize /oobe /shutdown`, чтобы у клонов были уникальные Machine SID в Active Directory

```bash
# Предпросмотр создания 3 ВМ со статическими IP (ничего не меняет)
./scripts/pve-clone-fleet.sh --template 9000 --start-id 300 --count 3 --prefix app \
  --ip-mode static --ip-base 10.10.20 --ip-start 50 --gateway 10.10.20.1 \
  --dns 10.10.20.10 --dry-run
```

---

## Скриншоты

### Zabbix 7.0 — все 7 хостов (AD-стенд + шлюз + 3 сервера Proxmox)
![Zabbix Hosts](docs/screenshots/zabbix-hosts.png)

### Zabbix 7.0 — Web-мониторинг HTTP (`OpsDojo Web App` — `OK`)
![Zabbix Web Monitoring](docs/screenshots/zabbix-web-monitoring.png)

### Боевой алерт в Telegram при остановке агента
![Telegram Alert](docs/screenshots/telegram-alert.png)

### Проверенный бэкап 3-2-1 и восстановление файла (`exit=0` → `scp` → восстановлено)
![Backup and DR Restore](docs/screenshots/backup-restore-dr.png)

### Диагностика железа (`smartctl` NVMe и `ethtool` 1000Mb/s Full Duplex)
| Состояние NVMe (`KINGSTON SNV3S2000G`) | Физический линк (`ethtool`) |
|---|---|
| ![NVMe SMART](docs/screenshots/hardware-smart-nvme.png) | ![NIC Link](docs/screenshots/hardware-ethtool-nic.png) |

---

## Структура репозитория

```text
homelab-corp-infra/
├── configs/
│   ├── gateway/
│   │   ├── nftables.conf                 # Правила NAT (masquerade) для изолированной сети
│   │   └── wg0.conf.example              # Шаблон WireGuard сервера и split-tunnel клиента
│   ├── ssh/
│   │   └── 01-hardening.conf             # Усиление SSH (вход только по ключам)
│   └── zabbix/
│       ├── zabbix_agent2.conf.example    # Шаблон конфигурации Zabbix Agent 2
│       └── telegram-webhook-notes.md     # Заметки по http_proxy и Proxmox API в Zabbix 7.0
├── scripts/
│   ├── backup-shares.ps1                 # Ночной скрипт бэкапа 3-2-1 (SYSTEM + SCP + ротация)
│   ├── setup-gpo-soft-share.ps1          # Скрытая шара Soft$ для раскатки MSI через GPO
│   ├── hardware-audit.sh                 # Аудит железа: SMART / ECC / NUMA / ethtool / IPMI
│   ├── pve-create-template.sh            # Сборка Cloud-Init шаблона Debian 12
│   └── pve-clone-fleet.sh                # Массовое клонирование ВМ и Cloud-Init настройка
└── docs/
    ├── troubleshooting.md                # 7 реальных разборов багов (на английском)
    └── screenshots/                      # Очищенные скриншоты UI, алертов, DR и железа
```

## Разбор реальных инцидентов (Troubleshooting)

Подробные разборы 7 реальных проблем, пойманных и исправленных при сборке стенда, находятся в [**docs/troubleshooting.md**](docs/troubleshooting.md): права приватного ключа Windows OpenSSH под `NT AUTHORITY\SYSTEM`, параметр `http_proxy` в Zabbix 7.0, блокировка снапшотов Proxmox из-за `.raw` TPM-диска, DNS SRV при вводе в домен, настройка локали/конфига Zabbix и отключение ложных LLD-триггеров через API.

---

## Политика безопасности

В репозитории **нет** реальных паролей, токенов, приватных ключей WireGuard/SSH, данных прокси и внешних IP-адресов — во всех шаблонах используются безопасные заглушки (`<SERVER_PRIVATE_KEY>`, `YOUR_BOT_TOKEN_HERE`, `<BACKUP_USER>`).
