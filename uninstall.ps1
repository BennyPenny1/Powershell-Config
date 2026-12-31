<#
.SYNOPSIS
    Removes the installed PowerShell 7 and Windows PowerShell 5.1 profile files.
.DESCRIPTION
    Leaves CLI tools (pwsh, fzf, fd, rg), PowerShell modules, and any *.bak.*
    backups created by install.ps1 intact.
    For a temporary one-off bypass without uninstalling, run: pwsh -NoProfile
#>
[CmdletBinding(SupportsShouldProcess)]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$profilePaths = @(
    (Join-Path $HOME 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1'),
    (Join-Path $HOME 'Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1')
)

$removed = 0
foreach ($path in $profilePaths) {
    if (Test-Path -LiteralPath $path) {
        if ($PSCmdlet.ShouldProcess($path, 'Remove PowerShell profile')) {
            Remove-Item -LiteralPath $path -Force
            Write-Host "[removed] $path" -ForegroundColor Yellow
            $removed++
        }
    } else {
        Write-Host "[skip] Not present: $path" -ForegroundColor DarkGray
    }
}

Write-Host ""
if ($removed -gt 0) {
    Write-Host "Removed $removed profile file(s). Open a new shell to return to stock PowerShell." -ForegroundColor Cyan
} else {
    Write-Host "No profile files needed removal." -ForegroundColor Cyan
}
Write-Host "Note: CLI tools, PowerShell modules, and *.bak.* backups were left intact." -ForegroundColor DarkGray
Write-Host "Tip: For a one-off stock session without removing anything, run 'pwsh -NoProfile' (or 'powershell -NoProfile')." -ForegroundColor DarkGray
