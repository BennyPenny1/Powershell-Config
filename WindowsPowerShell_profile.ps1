# Windows PowerShell 5.1 Profile — Linux/Readline bindings + Menu completion

# Default to ~ instead of Windows\System32 (e.g. when launched directly or elevated)
if ($PWD.Path.TrimEnd('\') -in @(
        "$env:SystemRoot\System32",
        "$env:SystemRoot\SysWOW64",
        "$env:SystemRoot\System32\WindowsPowerShell\v1.0"
    )) {
    Set-Location ~
}

if (Get-Module -ListAvailable -Name PSReadLine) {
    Import-Module PSReadLine -ErrorAction SilentlyContinue

    $psrlOpts = @{
        # Built-in Vi modal editing on the prompt (Esc / Ctrl+[ for Normal mode)
        EditMode            = 'Vi'
        BellStyle           = 'None'
        HistoryNoDuplicates = $true
    }

    # Predictive IntelliSense & VT cursor shapes (PSReadLine >= 2.2, interactive terminals only)
    $useVtCursor = (Get-Module PSReadLine).Version -ge [version]'2.2.0' -and -not [Console]::IsOutputRedirected
    if ($useVtCursor) {
        $psrlOpts.PredictionSource    = 'History'
        $psrlOpts.PredictionViewStyle = 'InlineView'
        $psrlOpts.ViModeIndicator     = 'Script'
        $psrlOpts.ViModeChangeHandler = {
            if ($args[0] -eq 'Command') {
                # Steady block cursor in Vi Normal mode
                Write-Host -NoNewLine "$([char]27)[2 q"
            } else {
                # Blinking vertical bar cursor in Vi Insert mode
                Write-Host -NoNewLine "$([char]27)[5 q"
            }
        }
    }

    Set-PSReadLineOption @psrlOpts

    if ($useVtCursor) {
        # Start prompt with blinking vertical bar cursor (Insert mode)
        Write-Host -NoNewLine "$([char]27)[5 q"
    }

    Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
    Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
    Set-PSReadLineKeyHandler -Key Ctrl+p -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key Ctrl+n -Function HistorySearchForward
    Set-PSReadLineKeyHandler -Key Ctrl+l -Function ClearScreen
}

if (Get-Command fd -ErrorAction SilentlyContinue) {
    $env:FZF_DEFAULT_COMMAND = 'fd --type f --hidden --exclude .git'
}

if ((Get-Command fzf -ErrorAction SilentlyContinue) -and (Get-Module -ListAvailable -Name PSFzf)) {
    Import-Module PSFzf -ErrorAction SilentlyContinue
    Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'
}

function which ($command) {
    Get-Command -Name $command -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
}

function touch ($file) {
    if (Test-Path $file) {
        (Get-Item $file).LastWriteTime = Get-Date
    } else {
        New-Item -ItemType File -Path $file | Out-Null
    }
}

function ll { Get-ChildItem @args }
function la { Get-ChildItem -Force @args }
function mkcd ($dir) { New-Item -ItemType Directory -Path $dir -Force | Out-Null; Set-Location $dir }
function .. { Set-Location .. }
function ... { Set-Location ..\.. }
