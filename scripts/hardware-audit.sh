#!/usr/bin/env bash
# Bare-Metal Datacenter Hardware Audit Script
# Checks storage SMART/NVMe wear, ECC DIMM slots & errors, NUMA/PCIe, NIC link, and BMC/IPMI
set -euo pipefail

echo "=== 1. BLOCK DEVICES ==="
lsblk -d -o NAME,MODEL,SIZE,ROTA,TRAN

echo ""
echo "=== 2. NVME / DISK SMART HEALTH ==="
for dev in /dev/nvme0n1 /dev/sda; do
  if [[ -b "$dev" ]] && command -v smartctl >/dev/null 2>&1; then
    echo "--- $dev ---"
    smartctl -H "$dev" || true
    smartctl -a "$dev" | grep -iE "Model|Temperature|Percentage Used|Available Spare|Media and Data|Power On Hours|Reallocated|Pending|Offline_Uncorrectable" || true
  fi
done

echo ""
echo "=== 3. ECC MEMORY SLOTS (DMIDECODE) ==="
if command -v dmidecode >/dev/null 2>&1; then
  dmidecode -t memory | grep -E "Locator:|Size:|Type:|Speed:|Manufacturer:" | grep -v "No Module Installed" | head -n 40 || true
fi

echo ""
echo "=== 4. KERNEL HARDWARE / ECC / MCE EVENTS ==="
dmesg -T | grep -iE "edac|ecc|mce|hardware error" | tail -n 20 || echo "No EDAC/ECC/MCE errors in dmesg"

echo ""
echo "=== 5. CPU, SOCKETS & NUMA TOPOLOGY ==="
lscpu | grep -iE "Model name|Socket|Thread|NUMA"

echo ""
echo "=== 6. PCIe DEVICES (GPU / NIC / NVME / RAID) ==="
lspci -nn | grep -iE "vga|3d|ethernet|nvme|sata|raid" || true

echo ""
echo "=== 7. PHYSICAL NIC LINK STATUS (ETHTOOL) ==="
UPLINK=$(ip route | awk '/default/{print $5}' | xargs -r -I{} ls /sys/class/net/{}/brif 2>/dev/null | head -n 1 || true)
if [[ -n "${UPLINK:-}" ]] && command -v ethtool >/dev/null 2>&1; then
  echo "--- Interface: $UPLINK ---"
  ethtool "$UPLINK" | grep -iE "Speed|Duplex|Link detected|Auto-negotiation" || true
else
  ip -br link
fi

echo ""
echo "=== 8. IPMI / BMC CHECK ==="
if command -v ipmitool >/dev/null 2>&1; then
  ipmitool sdr list | head -n 15 || echo "No IPMI/BMC exposed on this motherboard"
else
  echo "ipmitool not installed (skipping BMC check)"
fi
