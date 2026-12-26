#!/usr/bin/env bash
# Creates a timestamped Git snapshot of a local vault directory only when changes exist.
#
# Cron schedule (daily at 04:00):
#   0 4 * * * /usr/local/bin/vault-git-snapshot.sh daily-backup >> /var/log/vault-snapshot.log 2>&1
set -euo pipefail

REASON="${1:-manual}"
VAULT="${VAULT_DIR:-/srv/obsidian-vault}"
TS="$(date '+%Y-%m-%d %H:%M:%S')"

git -C "$VAULT" add -A
if git -C "$VAULT" diff --cached --quiet; then
  echo "[$TS] snapshot($REASON): no changes"
else
  git -C "$VAULT" commit -m "snapshot($REASON): $TS"
  echo "[$TS] snapshot($REASON): committed"
fi
