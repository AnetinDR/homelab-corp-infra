#!/usr/bin/env bash
# ==============================================================================
# Batch-clone N virtual machines from a Proxmox VE template with Cloud-Init
# networking (DHCP or sequential static IPs), optional disk resize, and auto-start.
#
# Defaults to linked clones for fast provisioning and low disk footprint.
# Pass --full for independent full clones (recommended for long-lived servers).
# ==============================================================================
set -euo pipefail

TEMPLATE_ID="9000"
START_ID="300"
COUNT="3"
PREFIX="lab-node"
CORES="2"
MEMORY="2048"
DISK_RESIZE=""
DISK_NAME="scsi0"
BRIDGE="vmbr50"
NET_MODEL=""
STORAGE="nvme0n1"
IP_MODE="dhcp"
IP_BASE="10.10.20"
IP_START="50"
CIDR="24"
GATEWAY=""
DNS=""
SEARCHDOMAIN=""
TAGS=""
FULL_CLONE=0
AUTO_START=0
DRY_RUN=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Clone a fleet of VMs from a Proxmox VE template.

Options:
  --template <VMID>       Source template VMID (default: ${TEMPLATE_ID})
  --start-id <VMID>       First VMID to create (default: ${START_ID})
  --count <N>             Number of VMs to create (default: ${COUNT})
  --prefix <NAME>         VM name prefix (default: ${PREFIX} -> ${PREFIX}-01, ...)
  --cores <N>             vCPU cores per VM (default: ${CORES})
  --memory <MB>           RAM in MiB per VM (default: ${MEMORY})
  --disk-resize <+SIZE>   Optional disk grow, e.g. +20G
  --disk-name <DEV>       Disk device to resize (default: ${DISK_NAME})
  --bridge <BRIDGE>       Network bridge (default: ${BRIDGE})
  --net-model <MODEL>     Optional NIC model override (e.g. virtio or e1000)
  --storage <STORE>       Target storage for --full clones (default: ${STORAGE})
  --ip-mode <dhcp|static> Cloud-Init IP assignment mode (default: ${IP_MODE})
  --ip-base <A.B.C>       First three octets for static IPs (default: ${IP_BASE})
  --ip-start <N>          Starting host octet for static IPs (default: ${IP_START})
  --cidr <N>              CIDR prefix length for static IPs (default: ${CIDR})
  --gateway <IP>          Default gateway for static IPs
  --dns <IP>              DNS server for Cloud-Init nameserver
  --searchdomain <DOM>    Optional DNS search domain (e.g. corp.local)
  --tags <TAGS>           Optional semicolon-separated Proxmox tags (e.g. lab;auto)
  --full                  Create full independent clones (default: linked clone)
  --start                 Start each VM immediately after provisioning
  --dry-run               Preview all qm commands without modifying Proxmox
  -h, --help              Show this help message

Examples:
  # Preview 3 linked-clone Debian nodes with sequential static IPs
  $(basename "$0") --template 9000 --start-id 300 --count 3 --prefix app \\
    --ip-mode static --ip-base 10.10.20 --ip-start 50 --gateway 10.10.20.1 \\
    --dns 10.10.20.10 --dry-run

  # Create 2 full clones on vmbr50 with +20G disks and start them
  $(basename "$0") --template 9000 --start-id 310 --count 2 --prefix worker \\
    --cores 4 --memory 4096 --disk-resize +20G --full --start
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --template) TEMPLATE_ID="$2"; shift 2 ;;
    --start-id) START_ID="$2"; shift 2 ;;
    --count) COUNT="$2"; shift 2 ;;
    --prefix) PREFIX="$2"; shift 2 ;;
    --cores) CORES="$2"; shift 2 ;;
    --memory) MEMORY="$2"; shift 2 ;;
    --disk-resize) DISK_RESIZE="$2"; shift 2 ;;
    --disk-name) DISK_NAME="$2"; shift 2 ;;
    --bridge) BRIDGE="$2"; shift 2 ;;
    --net-model) NET_MODEL="$2"; shift 2 ;;
    --storage) STORAGE="$2"; shift 2 ;;
    --ip-mode) IP_MODE="$2"; shift 2 ;;
    --ip-base) IP_BASE="$2"; shift 2 ;;
    --ip-start) IP_START="$2"; shift 2 ;;
    --cidr) CIDR="$2"; shift 2 ;;
    --gateway) GATEWAY="$2"; shift 2 ;;
    --dns) DNS="$2"; shift 2 ;;
    --searchdomain) SEARCHDOMAIN="$2"; shift 2 ;;
    --tags) TAGS="$2"; shift 2 ;;
    --full) FULL_CLONE=1; shift ;;
    --start) AUTO_START=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "ERROR: Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ "$IP_MODE" != "dhcp" && "$IP_MODE" != "static" ]]; then
  echo "ERROR: --ip-mode must be 'dhcp' or 'static' (got '${IP_MODE}')" >&2
  exit 1
fi

if ! [[ "$COUNT" =~ ^[1-9][0-9]*$ ]]; then
  echo "ERROR: --count must be a positive integer (got '${COUNT}')" >&2
  exit 1
fi

if [[ "$IP_MODE" == "static" ]]; then
  LAST_OCTET=$(( IP_START + COUNT - 1 ))
  if (( LAST_OCTET > 254 )); then
    echo "ERROR: Static IP range overflows .254 (${IP_BASE}.${IP_START}..${LAST_OCTET})" >&2
    exit 1
  fi
fi

run() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '[dry-run]'
    for arg in "$@"; do
      printf ' %q' "$arg"
    done
    printf '\n'
  else
    "$@"
  fi
}

# Pre-flight validation when executing live
if [[ "$DRY_RUN" -eq 0 ]]; then
  if ! qm config "$TEMPLATE_ID" 2>/dev/null | grep -q '^template: 1'; then
    echo "ERROR: VMID ${TEMPLATE_ID} does not exist or is not marked as a template (template: 1)." >&2
    exit 1
  fi
  for ((i=0; i<COUNT; i++)); do
    CANDIDATE_ID=$(( START_ID + i ))
    if qm status "$CANDIDATE_ID" >/dev/null 2>&1; then
      echo "ERROR: Target VMID ${CANDIDATE_ID} already exists. Aborting before making changes." >&2
      exit 1
    fi
  done
fi

echo "=== Proxmox Fleet Provisioner ==="
echo "Template: ${TEMPLATE_ID} | Count: ${COUNT} | Mode: $([[ $FULL_CLONE -eq 1 ]] && echo 'full' || echo 'linked')"
echo "Bridge: ${BRIDGE} | IP Mode: ${IP_MODE} | Resources: ${CORES} vCPU / ${MEMORY} MiB RAM | Dry-run: ${DRY_RUN}"
echo ""

SUMMARY_ROWS=()

for ((i=0; i<COUNT; i++)); do
  VMID=$(( START_ID + i ))
  IDX=$(printf "%02d" $(( i + 1 )))
  VM_NAME="${PREFIX}-${IDX}"

  echo "--- Provisioning ${VM_NAME} (VMID ${VMID}) ---"

  if [[ "$FULL_CLONE" -eq 1 ]]; then
    run qm clone "$TEMPLATE_ID" "$VMID" --name "$VM_NAME" --full 1 --storage "$STORAGE"
  else
    run qm clone "$TEMPLATE_ID" "$VMID" --name "$VM_NAME" --full 0
  fi

  SET_ARGS=(--cores "$CORES" --memory "$MEMORY")

  if [[ -n "$NET_MODEL" ]]; then
    SET_ARGS+=(--net0 "${NET_MODEL},bridge=${BRIDGE}")
  else
    SET_ARGS+=(--net0 "virtio,bridge=${BRIDGE}")
  fi

  if [[ "$IP_MODE" == "static" ]]; then
    OCTET=$(( IP_START + i ))
    IP_ADDR="${IP_BASE}.${OCTET}/${CIDR}"
    IPCFG="ip=${IP_ADDR}"
    [[ -n "$GATEWAY" ]] && IPCFG="${IPCFG},gw=${GATEWAY}"
    SET_ARGS+=(--ipconfig0 "$IPCFG")
    IP_LABEL="$IP_ADDR"
  else
    SET_ARGS+=(--ipconfig0 "ip=dhcp")
    IP_LABEL="dhcp"
  fi

  [[ -n "$DNS" ]] && SET_ARGS+=(--nameserver "$DNS")
  [[ -n "$SEARCHDOMAIN" ]] && SET_ARGS+=(--searchdomain "$SEARCHDOMAIN")
  [[ -n "$TAGS" ]] && SET_ARGS+=(--tags "$TAGS")

  run qm set "$VMID" "${SET_ARGS[@]}"

  if [[ -n "$DISK_RESIZE" ]]; then
    run qm disk resize "$VMID" "$DISK_NAME" "$DISK_RESIZE"
  fi

  if [[ "$AUTO_START" -eq 1 ]]; then
    run qm start "$VMID"
  fi

  SUMMARY_ROWS+=("$(printf '| %-5s | %-18s | %-16s | %-14s | %-8s |' "$VMID" "$VM_NAME" "$IP_LABEL" "${CORES}c / ${MEMORY}M" "$BRIDGE")")
done

echo ""
echo "=== Summary ==="
printf '| %-5s | %-18s | %-16s | %-14s | %-8s |\n' "VMID" "Name" "IP / Mode" "vCPU / RAM" "Bridge"
printf '|-%-5s-|-%-18s-|-%-16s-|-%-14s-|-%-8s-|\n' "-----" "------------------" "----------------" "--------------" "--------"
for row in "${SUMMARY_ROWS[@]}"; do
  echo "$row"
done
