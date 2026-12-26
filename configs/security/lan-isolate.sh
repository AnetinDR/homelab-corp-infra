#!/bin/sh
# Stateful egress firewall for LAN-isolated compute/LLM workloads.
# Blocks outbound lateral movement to RFC1918 and link-local subnets,
# permitting only loopback, established flows, and SMB (:445) to the staging server.
#
# Systemd unit (/etc/systemd/system/lan-isolate.service):
#   [Unit]
#   Description=Isolate compute VM from LAN (allow only SMB :445)
#   After=network-online.target
#   Wants=network-online.target
#   [Service]
#   Type=oneshot
#   RemainAfterExit=yes
#   ExecStart=/usr/local/sbin/lan-isolate.sh
#   [Install]
#   WantedBy=multi-user.target
set -eu

ALLOWED_SMB_HOST="${ALLOWED_SMB_HOST:-192.168.0.106}"

iptables -N LAN-ISOLATE 2>/dev/null || iptables -F LAN-ISOLATE
iptables -A LAN-ISOLATE -o lo -j RETURN
iptables -A LAN-ISOLATE -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
iptables -A LAN-ISOLATE -d "$ALLOWED_SMB_HOST" -p tcp --dport 445 -j RETURN
iptables -A LAN-ISOLATE -d 192.168.0.0/16 -j REJECT --reject-with icmp-admin-prohibited
iptables -A LAN-ISOLATE -d 10.0.0.0/8 -j REJECT --reject-with icmp-admin-prohibited
iptables -A LAN-ISOLATE -d 172.16.0.0/12 -j REJECT --reject-with icmp-admin-prohibited
iptables -A LAN-ISOLATE -d 169.254.0.0/16 -j REJECT --reject-with icmp-admin-prohibited
iptables -C OUTPUT -j LAN-ISOLATE 2>/dev/null || iptables -I OUTPUT 1 -j LAN-ISOLATE
