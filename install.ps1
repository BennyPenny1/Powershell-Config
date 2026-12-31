<#
.SYNOPSIS
    Bootstraps PowerShell 7 and Windows PowerShell 5.1 profiles and their CLI dependencies.
.PARAMETER SkipPackages
    Skip winget package installation, execution policy update, and PowerShell module installation.
.PARAMETER Symlink
    Create symbolic links instead of copying files (requires Windows Developer Mode or an elevated prompt).
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$SkipPackages,
    [switch]$Symlink
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = $PSScriptRoot
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$deployed = [System.Collections.Generic.List[string]]::new()
$skipped = [System.Collections.Generic.List[string]]::new()

function Install-WingetPackage {
    param(
        [Parameter(Mandatory)][string]$CommandName,
        [Parameter(Mandatory)][string]$PackageId
    )

    if (Get-Command $CommandName -ErrorAction SilentlyContinue) {
        Write-Host "[ok] $CommandName is already installed ($PackageId)" -ForegroundColor DarkGray
        return
    }

    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Warning "winget not found; skipping $PackageId. Install it manually if needed."
        return
    }

    if ($PSCmdlet.ShouldProcess($PackageId, "Install via winget")) {
        Write-Host "[install] $PackageId..." -ForegroundColor Cyan
        winget install --id $PackageId --exact --accept-source-agreements --accept-package-agreements
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "winget exited with code $LASTEXITCODE while installing $PackageId."
        }
    }
}

function Ensure-CurrentUserExecutionPolicy {
    $current = Get-ExecutionPolicy -Scope CurrentUser
    if ($current -in @('Undefined', 'Restricted')) {
        if ($PSCmdlet.ShouldProcess('CurrentUser ExecutionPolicy', 'Set to RemoteSigned')) {
            Write-Host "[config] Setting CurrentUser ExecutionPolicy from $current to RemoteSigned..." -ForegroundColor Cyan
            Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
        }
    } else {
        Write-Host "[ok] CurrentUser ExecutionPolicy is already $current" -ForegroundColor DarkGray
    }
}

function Install-ModulesForShell {
    param(
        [Parameter(Mandatory)][string]$ShellExe,
        [Parameter(Mandatory)][string[]]$Modules
    )

    if (-not (Get-Command $ShellExe -ErrorAction SilentlyContinue)) {
        Write-Warning "$ShellExe not found; skipping module installation for it."
        return
    }

    $moduleList = ($Modules | ForEach-Object { "'$_'" }) -join ', '
    $script = @"
`$ErrorActionPreference = 'Stop'
foreach (`$name in @($moduleList)) {
    if (Get-Module -ListAvailable -Name `$name) {
        Write-Host "[ok] $ShellExe module `$name is already installed" -ForegroundColor DarkGray
    } else {
        Write-Host "[install] $ShellExe module `$name..." -ForegroundColor Cyan
        Install-Module -Name `$name -Scope CurrentUser -Force -AllowClobber
    }
}
"@

    if ($PSCmdlet.ShouldProcess("$ShellExe modules ($($Modules -join ', '))", 'Install missing CurrentUser modules')) {
        & $ShellExe -NoProfile -Command $script
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "$ShellExe exited with code $LASTEXITCODE while installing modules."
        }
    }
}

function Deploy-ConfigFile {
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Destination,
        [switch]$UseSymlink
    )

    if (-not (Test-Path -LiteralPath $Source)) {
        Write-Warning "Source file missing: $Source"
        $skipped.Add("$Destination (source missing)")
        return
    }

    $destDir = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $destDir)) {
        if ($PSCmdlet.ShouldProcess($destDir, 'Create directory')) {
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null
        }
    }

    # Check if destination already matches (identical symlink target or identical file hash)
    if (Test-Path -LiteralPath $Destination) {
        $existing = Get-Item -LiteralPath $Destination -Force
        if ($UseSymlink -and $existing.LinkType -eq 'SymbolicLink') {
            $target = @($existing.Target)[0]
            if ($target -eq $Source) {
                Write-Host "[ok] Symlink already points to $Source" -ForegroundColor DarkGray
                $deployed.Add("$Destination (unchanged symlink)")
                return
            }
        }

        if (-not $UseSymlink -and $existing.LinkType -ne 'SymbolicLink') {
            $srcHash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash
            $dstHash = (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash
            if ($srcHash -eq $dstHash) {
                Write-Host "[ok] $Destination is already up to date" -ForegroundColor DarkGray
                $deployed.Add("$Destination (unchanged)")
                return
            }
        }

        $backupPath = "$Destination.bak.$timestamp"
        if ($PSCmdlet.ShouldProcess($Destination, "Back up existing file to $backupPath")) {
            Move-Item -LiteralPath $Destination -Destination $backupPath -Force
            Write-Host "[backup] $Destination -> $backupPath" -ForegroundColor Yellow
        }
    }

    if ($UseSymlink) {
        if ($PSCmdlet.ShouldProcess($Destination, "Create symbolic link to $Source")) {
            try {
                New-Item -ItemType SymbolicLink -Path $Destination -Target $Source -Force | Out-Null
                Write-Host "[link] $Destination -> $Source" -ForegroundColor Green
                $deployed.Add("$Destination (symlink)")
            } catch [System.UnauthorizedAccessException] {
                Write-Error "Unable to create symbolic link at '$Destination'. Enable Windows Developer Mode (Settings -> System -> For developers -> Developer Mode) or re-run in an elevated PowerShell prompt, or omit -Symlink to copy files instead."
                throw
            }
        }
    } else {
        if ($PSCmdlet.ShouldProcess($Destination, "Copy from $Source")) {
            Copy-Item -LiteralPath $Source -Destination $Destination -Force
            Write-Host "[copy] $Source -> $Destination" -ForegroundColor Green
            $deployed.Add("$Destination (copied)")
        }
    }
}

# 1. CLI packages, execution policy, and PowerShell modules
if (-not $SkipPackages) {
    Write-Host "`n=== Packages & Execution Policy ===" -ForegroundColor White
    $packages = @(
        @{ Command = 'pwsh'; Id = 'Microsoft.PowerShell' },
        @{ Command = 'fzf';  Id = 'junegunn.fzf' },
        @{ Command = 'fd';   Id = 'sharkdp.fd' },
        @{ Command = 'rg';   Id = 'BurntSushi.ripgrep.MSVC' }
    )
    foreach ($pkg in $packages) {
        Install-WingetPackage -CommandName $pkg.Command -PackageId $pkg.Id
    }

    Ensure-CurrentUserExecutionPolicy

    Write-Host "`n=== PowerShell Modules ===" -ForegroundColor White
    Install-ModulesForShell -ShellExe 'pwsh' -Modules @('PSReadLine', 'PSFzf', 'CompletionPredictor')
    Install-ModulesForShell -ShellExe 'powershell' -Modules @('PSReadLine', 'PSFzf')
} else {
    Write-Host "`n[skip] Package, execution policy, and module installation (-SkipPackages)" -ForegroundColor DarkGray
}

# 2. Deploy PowerShell profile scripts
Write-Host "`n=== Profile Files ===" -ForegroundColor White
$ps7Src = Join-Path $repoRoot 'Microsoft.PowerShell_profile.ps1'
$ps7Dst = Join-Path $HOME 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1'
Deploy-ConfigFile -Source $ps7Src -Destination $ps7Dst -UseSymlink:$Symlink

$ps5Src = Join-Path $repoRoot 'WindowsPowerShell_profile.ps1'
$ps5Dst = Join-Path $HOME 'Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1'
Deploy-ConfigFile -Source $ps5Src -Destination $ps5Dst -UseSymlink:$Symlink

# Summary
Write-Host "`n=== Summary ===" -ForegroundColor White
if ($deployed.Count -gt 0) {
    $deployed | ForEach-Object { Write-Host "  + $_" -ForegroundColor Green }
}
if ($skipped.Count -gt 0) {
    $skipped | ForEach-Object { Write-Host "  - $_" -ForegroundColor Yellow }
}
Write-Host "`nDone. Restart PowerShell or run '. `$PROFILE' to load the updated profile." -ForegroundColor Cyan
