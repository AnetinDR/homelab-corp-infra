#!/bin/sh
# Periodic ClamAV multiscan with automatic quarantine for staging SMB shares.
#
# Systemd timer (/etc/systemd/system/clamav-projects-scan.timer):
#   [Unit]
#   Description=Run ClamAV scan on staging share every 10 minutes
#   [Timer]
#   OnBootSec=2min
#   OnUnitActiveSec=10min
#   Unit=clamav-projects-scan.service
#   [Install]
#   WantedBy=timers.target
#
# Systemd service (/etc/systemd/system/clamav-projects-scan.service):
#   [Unit]
#   Description=Scan staging share with clamdscan and quarantine infected files
#   [Service]
#   Type=oneshot
#   ExecStart=/usr/local/sbin/scan-projects.sh
set -u

TARGET_DIR="${TARGET_DIR:-/srv/projects}"
LOG="${SCAN_LOG:-/var/log/clamav/projects-scan.log}"
QDIR="${QUARANTINE_DIR:-/var/lib/clamav-quarantine}"

mkdir -p "$QDIR"
chmod 700 "$QDIR"

OUT=$(clamdscan --multiscan --fdpass --infected --no-summary --move="$QDIR" "$TARGET_DIR" 2>&1)
RC=$?

if [ "$RC" -eq 1 ]; then
  printf '%s [INFECTED_MOVED] %s\n' "$(date -Is)" "$OUT" >> "$LOG"
elif [ "$RC" -gt 1 ]; then
  printf '%s [ERROR rc=%d] %s\n' "$(date -Is)" "$RC" "$OUT" >> "$LOG"
fi

exit 0
