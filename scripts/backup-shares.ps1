# Automated 3-2-1 Backup Script for Corporate Shares (lab-app01)
# Runs nightly at 03:00 via Windows Task Scheduler under NT AUTHORITY\SYSTEM
#
# Prerequisites:
#   1. Dedicated SSH key for SYSTEM: C:\Scripts\backup_key_sys
#      icacls C:\Scripts\backup_key_sys /setowner "NT AUTHORITY\SYSTEM"
#      icacls C:\Scripts\backup_key_sys /inheritance:r /grant:r "SYSTEM:F"
#   2. Public key appended to ~<BACKUP_USER>/.ssh/authorized_keys on lab-gw (10.10.20.1)
#   3. Target directory created on lab-gw: /var/backups/shares

$Date      = Get-Date -Format "yyyy-MM-dd_HH-mm"
$Source    = "C:\Shares"
$LocalDir  = "C:\Backups"
$Archive   = "$LocalDir\Shares_$Date.zip"
$KeyPath   = "C:\Scripts\backup_key_sys"
$HostsFile = "C:\Scripts\known_hosts"
$RemoteDst = "<BACKUP_USER>@10.10.20.1:/var/backups/shares/"
$KeepDays  = 7
$LogFile   = "C:\Scripts\backup.log"

New-Item -ItemType Directory -Path $LocalDir -Force | Out-Null

# 1. Compress local shares into timestamped archive
Compress-Archive -Path "$Source\*" -DestinationPath $Archive -Force

# 2. Ship off-host copy to Linux backup host over key-only SSH
#    Explicit UserKnownHostsFile is required because SYSTEM has no default ~/.ssh profile
$out = & scp -i $KeyPath `
    -o BatchMode=yes `
    -o StrictHostKeyChecking=accept-new `
    -o UserKnownHostsFile=$HostsFile `
    $Archive $RemoteDst 2>&1

"[$Date] exit=$LASTEXITCODE archive=$Archive $out" | Add-Content -Path $LogFile

# 3. Rotate local archives older than retention window
Get-ChildItem -Path $LocalDir -Filter "Shares_*.zip" |
    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$KeepDays) } |
    Remove-Item -Force
