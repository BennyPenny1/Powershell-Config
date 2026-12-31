<#
.SYNOPSIS
    Bootstraps PowerShell 7 and Windows PowerShell 5.1 profiles and their CLI dependencies.
.PARAMETER SkipPackages
    Skip winget package installation, execution policy update, and PowerShell module installation.
.PARAMETER SkipTerminal
    Skip merging portable settings (theme, PowerShell 7 default, keybindings) into Windows Terminal settings.json.
.PARAMETER Symlink
    Create symbolic links instead of copying files (requires Windows Developer Mode or an elevated prompt).
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$SkipPackages,
    [switch]$SkipTerminal,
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

function Install-WingetFont {
    param(
        [Parameter(Mandatory)][string]$DisplayName,
        [Parameter(Mandatory)][string]$FilePattern,
        [Parameter(Mandatory)][string]$PackageId
    )

    $fontDirs = @(
        (Join-Path $env:WINDIR 'Fonts'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts')
    )
    $found = $false
    foreach ($dir in $fontDirs) {
        if (Test-Path -LiteralPath $dir) {
            if (Get-ChildItem -LiteralPath $dir -Filter $FilePattern -ErrorAction SilentlyContinue | Select-Object -First 1) {
                $found = $true
                break
            }
        }
    }

    if ($found) {
        Write-Host "[ok] $DisplayName is already installed ($PackageId)" -ForegroundColor DarkGray
        return
    }

    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Warning "winget not found; skipping $PackageId. Install it manually if needed."
        return
    }

    if ($PSCmdlet.ShouldProcess($PackageId, "Install font via winget")) {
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
    $extraFlags = if ($ShellExe -eq 'powershell') { ' -SkipPublisherCheck -Confirm:$false' } else { ' -Confirm:$false' }
    $ps5Bootstrap = if ($ShellExe -eq 'powershell') {
        @"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
if (-not (Get-PackageProvider -Name NuGet -ListAvailable -ErrorAction SilentlyContinue | Where-Object { `$_.Version -ge [version]'2.8.5.201' })) {
    Write-Host "[install] Bootstrapping NuGet package provider for Windows PowerShell 5.1..." -ForegroundColor Cyan
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force -Confirm:`$false | Out-Null
}
"@
    } else {
        ''
    }
    $script = @"
`$ErrorActionPreference = 'Stop'
$ps5Bootstrap
foreach (`$name in @($moduleList)) {
    `$installed = Get-Module -ListAvailable -Name `$name | Sort-Object Version -Descending | Select-Object -First 1
    if (`$name -eq 'PSReadLine' -and (`$null -eq `$installed -or `$installed.Version -lt [version]'2.2.0')) {
        `$verText = if (`$installed) { `$installed.Version } else { 'none' }
        Write-Host "[upgrade] $ShellExe module PSReadLine (`$verText -> latest >= 2.2.0)..." -ForegroundColor Cyan
        Install-Module -Name PSReadLine -Scope CurrentUser -Force -AllowClobber$extraFlags
    } elseif (`$installed) {
        Write-Host "[ok] $ShellExe module `$name is already installed (`$(`$installed.Version))" -ForegroundColor DarkGray
    } else {
        Write-Host "[install] $ShellExe module `$name..." -ForegroundColor Cyan
        Install-Module -Name `$name -Scope CurrentUser -Force -AllowClobber$extraFlags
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

function Set-JsonProperty {
    param(
        [Parameter(Mandatory)][psobject]$Object,
        [Parameter(Mandatory)][string]$Name,
        $Value
    )

    if ($Object.PSObject.Properties[$Name]) {
        $Object.$Name = $Value
    } else {
        $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
    }
}

function Merge-WindowsTerminalSettings {
    param(
        [Parameter(Mandatory)][string]$OverlayPath,
        [string]$TargetPath
    )

    if (-not (Test-Path -LiteralPath $OverlayPath)) {
        Write-Warning "Windows Terminal overlay file missing: $OverlayPath"
        $skipped.Add('Windows Terminal settings.json (overlay missing)')
        return
    }

    if (-not $TargetPath) {
        $candidates = @(
            (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'),
            (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json')
        )
        $TargetPath = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    }

    if (-not $TargetPath -or -not (Test-Path -LiteralPath $TargetPath)) {
        Write-Warning "Windows Terminal settings.json not found; skipping terminal theme merge."
        $skipped.Add('Windows Terminal settings.json (not installed)')
        return
    }

    $overlay = Get-Content -LiteralPath $OverlayPath -Raw | ConvertFrom-Json

    try {
        $target = Get-Content -LiteralPath $TargetPath -Raw | ConvertFrom-Json
    } catch {
        Write-Warning "Could not parse '$TargetPath' as strict JSON (it may contain comments or trailing commas); skipping merge without modifying it."
        $skipped.Add("$TargetPath (could not parse JSON)")
        return
    }

    # Top-level portable settings
    foreach ($prop in @('defaultProfile', 'theme', 'copyOnSelect', 'copyFormatting')) {
        if ($overlay.PSObject.Properties[$prop]) {
            Set-JsonProperty -Object $target -Name $prop -Value $overlay.$prop
        }
    }

    # Ensure profiles and profiles.defaults exist
    if (-not $target.PSObject.Properties['profiles'] -or $null -eq $target.profiles) {
        Set-JsonProperty -Object $target -Name 'profiles' -Value ([PSCustomObject]@{})
    }
    if (-not $target.profiles.PSObject.Properties['defaults'] -or $null -eq $target.profiles.defaults) {
        Set-JsonProperty -Object $target.profiles -Name 'defaults' -Value ([PSCustomObject]@{})
    }

    foreach ($p in $overlay.profileDefaults.PSObject.Properties) {
        if ($p.Value -is [pscustomobject]) {
            $existingNested = $null
            if ($target.profiles.defaults.PSObject.Properties[$p.Name]) {
                $existingNested = $target.profiles.defaults.$($p.Name)
            }
            if ($null -eq $existingNested -or $existingNested -isnot [pscustomobject]) {
                $existingNested = [PSCustomObject]@{}
                Set-JsonProperty -Object $target.profiles.defaults -Name $p.Name -Value $existingNested
            }
            foreach ($sub in $p.Value.PSObject.Properties) {
                Set-JsonProperty -Object $existingNested -Name $sub.Name -Value $sub.Value
            }
        } else {
            Set-JsonProperty -Object $target.profiles.defaults -Name $p.Name -Value $p.Value
        }
    }

    # Set startingDirectory on existing PowerShell profiles without touching other profiles
    if ($target.profiles.PSObject.Properties['list'] -and $null -ne $target.profiles.list) {
        $psGuids = @($overlay.powershellProfileGuids | ForEach-Object { $_.ToLowerInvariant() })
        foreach ($profile in @($target.profiles.list)) {
            if ($profile.PSObject.Properties['guid'] -and $null -ne $profile.guid) {
                if ($psGuids -contains $profile.guid.ToString().ToLowerInvariant()) {
                    Set-JsonProperty -Object $profile -Name 'startingDirectory' -Value $overlay.startingDirectory
                }
            }
        }
    }

    # Upsert color scheme by name (preserving all other schemes)
    $schemeList = [System.Collections.Generic.List[object]]::new()
    if ($target.PSObject.Properties['schemes'] -and $null -ne $target.schemes) {
        foreach ($existingScheme in @($target.schemes)) {
            $existingName = if ($existingScheme.PSObject.Properties['name']) { [string]$existingScheme.name } else { '' }
            if ($existingName -ne [string]$overlay.scheme.name) {
                $schemeList.Add($existingScheme)
            }
        }
    }
    $schemeList.Add($overlay.scheme)
    Set-JsonProperty -Object $target -Name 'schemes' -Value @($schemeList.ToArray())

    # Upsert keybindings by id or keys (preserving all other bindings)
    $overlayIds = @($overlay.keybindings | ForEach-Object { [string]$_.id })
    $overlayKeys = @($overlay.keybindings | ForEach-Object { ([string]$_.keys).ToLowerInvariant() })
    $kbList = [System.Collections.Generic.List[object]]::new()
    if ($target.PSObject.Properties['keybindings'] -and $null -ne $target.keybindings) {
        foreach ($existingKb in @($target.keybindings)) {
            $kbId = if ($existingKb.PSObject.Properties['id']) { [string]$existingKb.id } else { '' }
            $kbKeys = if ($existingKb.PSObject.Properties['keys']) { ([string]$existingKb.keys).ToLowerInvariant() } else { '' }
            if (($overlayIds -notcontains $kbId) -and ($overlayKeys -notcontains $kbKeys)) {
                $kbList.Add($existingKb)
            }
        }
    }
    foreach ($newKb in @($overlay.keybindings)) {
        $kbList.Add($newKb)
    }
    Set-JsonProperty -Object $target -Name 'keybindings' -Value @($kbList.ToArray())

    $mergedJson = $target | ConvertTo-Json -Depth 10
    $backupPath = "$TargetPath.bak.$timestamp"

    if ($PSCmdlet.ShouldProcess($TargetPath, "Back up to $backupPath and merge portable Windows Terminal settings")) {
        Copy-Item -LiteralPath $TargetPath -Destination $backupPath -Force
        Write-Host "[backup] $TargetPath -> $backupPath" -ForegroundColor Yellow
        $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText($TargetPath, $mergedJson, $utf8NoBom)
        Write-Host "[merge] $OverlayPath -> $TargetPath" -ForegroundColor Green
        $deployed.Add("$TargetPath (merged portable settings)")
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

    Install-WingetFont -DisplayName 'JetBrainsMonoNL NF' -FilePattern 'JetBrainsMono*NerdFont*.ttf' -PackageId 'DEVCOM.JetBrainsMonoNerdFont'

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

# 3. Merge portable Windows Terminal settings (theme, PowerShell 7 default, keybindings)
if (-not $SkipTerminal) {
    Write-Host "`n=== Windows Terminal ===" -ForegroundColor White
    $wtOverlay = Join-Path $repoRoot 'windows-terminal.json'
    Merge-WindowsTerminalSettings -OverlayPath $wtOverlay
} else {
    Write-Host "`n[skip] Windows Terminal settings merge (-SkipTerminal)" -ForegroundColor DarkGray
    $skipped.Add('Windows Terminal settings.json (-SkipTerminal)')
}

# Summary
Write-Host "`n=== Summary ===" -ForegroundColor White
if ($deployed.Count -gt 0) {
    $deployed | ForEach-Object { Write-Host "  + $_" -ForegroundColor Green }
}
if ($skipped.Count -gt 0) {
    $skipped | ForEach-Object { Write-Host "  - $_" -ForegroundColor Yellow }
}
Write-Host "`nDone. Restart PowerShell or run '. `$PROFILE' to load the updated profile." -ForegroundColor Cyan
