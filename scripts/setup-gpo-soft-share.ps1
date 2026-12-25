# Create hidden SMB share Soft$ for Computer-level GPO MSI software deployment
# Run on lab-app01 as CORP\Administrator
#
# Note: Computer Configuration GPOs execute BEFORE user logon under the workstation's
# machine account (e.g. LAB-PC01$), so ReadAccess MUST include "CORP\Domain Computers".

New-Item -ItemType Directory -Path "C:\Shares\Soft" -Force | Out-Null

# Example package: official 7-Zip x64 MSI installer
Invoke-WebRequest `
    -Uri "https://www.7-zip.org/a/7z2409-x64.msi" `
    -OutFile "C:\Shares\Soft\7z2409-x64.msi"

# Trailing '$' hides the share from Network browsing while staying accessible via UNC
New-SmbShare `
    -Name "Soft$" `
    -Path "C:\Shares\Soft" `
    -ReadAccess "Authenticated Users", "CORP\Domain Computers" `
    -FullAccess "CORP\Domain Admins"

Get-SmbShare -Name "Soft$"
