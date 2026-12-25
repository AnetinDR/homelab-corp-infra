#!/usr/bin/env bash
# ==============================================================================
# Build a reusable Debian 12 Cloud-Init Golden Template on Proxmox VE.
#
# Uses the full generic image (debian-12-generic-amd64.qcow2), which includes
# drivers for both VirtIO and SATA/AHCI hardware emulation.
#
# Windows Template Note:
#   For Windows Server / Windows 11 templates, ALWAYS run:
#     sysprep /generalize /oobe /shutdown
#   inside the VM BEFORE converting it with `qm template <VMID>`, otherwise
#   cloned VMs will share identical Machine SIDs and break Active Directory.
# ==============================================================================
set -euo pipefail

VMID="9000"
NAME="debian12-cloud-tpl"
STORAGE="nvme0n1"
BRIDGE="vmbr50"
MEMORY="1024"
CORES="1"
BUS="scsi0"
NET_MODEL="virtio"
CI_USER="labadmin"
SSH_KEY=""
IMG_URL="https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-generic-amd64.qcow2"
IMG_CACHE="/var/lib/vz/template/cache/debian-12-generic-amd64.qcow2"
DRY_RUN=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Build a Proxmox VE Debian 12 Cloud-Init golden template.

Options:
  --vmid <ID>         Template VMID (default: ${VMID})
  --name <NAME>       Template name (default: ${NAME})
  --storage <STORE>   Target Proxmox storage pool (default: ${STORAGE})
  --bridge <BRIDGE>   Network bridge (default: ${BRIDGE})
  --memory <MB>       RAM in MiB (default: ${MEMORY})
  --cores <N>         vCPU cores (default: ${CORES})
  --bus <scsi0|sata0> Disk controller bus (default: ${BUS})
  --net-model <MODEL> NIC model: virtio or e1000 (default: ${NET_MODEL})
  --ci-user <USER>    Default Cloud-Init user (default: ${CI_USER})
  --ssh-key <PATH>    Optional path to public SSH key file (.pub)
  --dry-run           Print commands without modifying Proxmox
  -h, --help          Show this help message

Example:
  $(basename "$0") --vmid 9000 --storage nvme0n1 --bridge vmbr50 --ssh-key ~/.ssh/id_ed25519.pub
  $(basename "$0") --bus sata0 --net-model e1000 --dry-run
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --vmid) VMID="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    --storage) STORAGE="$2"; shift 2 ;;
    --bridge) BRIDGE="$2"; shift 2 ;;
    --memory) MEMORY="$2"; shift 2 ;;
    --cores) CORES="$2"; shift 2 ;;
    --bus) BUS="$2"; shift 2 ;;
    --net-model) NET_MODEL="$2"; shift 2 ;;
    --ci-user) CI_USER="$2"; shift 2 ;;
    --ssh-key) SSH_KEY="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "ERROR: Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ "$BUS" != "scsi0" && "$BUS" != "sata0" ]]; then
  echo "ERROR: --bus must be 'scsi0' or 'sata0' (got '${BUS}')" >&2
  exit 1
fi

if [[ "$NET_MODEL" != "virtio" && "$NET_MODEL" != "e1000" ]]; then
  echo "ERROR: --net-model must be 'virtio' or 'e1000' (got '${NET_MODEL}')" >&2
  exit 1
fi

if [[ -n "$SSH_KEY" && ! -f "$SSH_KEY" ]]; then
  echo "ERROR: SSH public key file not found: ${SSH_KEY}" >&2
  exit 1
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

echo "=== Proxmox Cloud-Init Template Builder ==="
echo "VMID: ${VMID} | Name: ${NAME} | Storage: ${STORAGE} | Bridge: ${BRIDGE}"
echo "Resources: ${CORES} vCPU / ${MEMORY} MiB RAM | Bus: ${BUS} | NIC: ${NET_MODEL}"
echo "Cloud-Init user: ${CI_USER} | SSH key: ${SSH_KEY:-<none>} | Dry-run: ${DRY_RUN}"
echo ""

if [[ "$DRY_RUN" -eq 0 ]]; then
  if qm status "$VMID" >/dev/null 2>&1; then
    echo "ERROR: VMID ${VMID} already exists. Refusing to overwrite." >&2
    exit 1
  fi
  if [[ ! -f "$IMG_CACHE" ]]; then
    echo "Downloading Debian 12 generic cloud image..."
    mkdir -p "$(dirname "$IMG_CACHE")"
    curl -fSL -o "$IMG_CACHE" "$IMG_URL"
  fi
else
  if [[ ! -f "$IMG_CACHE" ]]; then
    echo "[dry-run] mkdir -p $(dirname "$IMG_CACHE")"
    echo "[dry-run] curl -fSL -o ${IMG_CACHE} ${IMG_URL}"
  fi
fi

# 1. Create base VM
run qm create "$VMID" \
  --name "$NAME" \
  --memory "$MEMORY" \
  --cores "$CORES" \
  --cpu host \
  --net0 "${NET_MODEL},bridge=${BRIDGE}" \
  --serial0 socket \
  --vga serial0 \
  --agent enabled=1

# 2. Import disk image and attach on requested bus
run qm importdisk "$VMID" "$IMG_CACHE" "$STORAGE" --format qcow2

DISK_REF="${STORAGE}:${VMID}/vm-${VMID}-disk-0.qcow2"
if [[ "$BUS" == "scsi0" ]]; then
  run qm set "$VMID" --scsihw virtio-scsi-pci --scsi0 "${DISK_REF},discard=on,ssd=1"
else
  run qm set "$VMID" --sata0 "${DISK_REF},discard=on,ssd=1"
fi

# 3. Configure boot order, Cloud-Init drive, and defaults
run qm set "$VMID" \
  --boot "order=${BUS}" \
  --ide2 "${STORAGE}:cloudinit" \
  --ciuser "$CI_USER" \
  --ipconfig0 "ip=dhcp"

if [[ -n "$SSH_KEY" ]]; then
  run qm set "$VMID" --sshkeys "$SSH_KEY"
fi

# 4. Convert VM to reusable template
run qm template "$VMID"

echo ""
echo "DONE: Template ${NAME} (VMID ${VMID}) ready."
if [[ "$DRY_RUN" -eq 0 ]]; then
  qm config "$VMID"
fi
