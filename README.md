# Windows PowerShell Configuration

Plain-text, user-scoped PowerShell 7 and Windows PowerShell 5.1 profiles for keeping a consistent Vi-friendly shell across Windows laptops.

Everything here is minimally invasive, lives in your user profile directory (no registry or system-wide changes), and is completely reversible.

## Repository Layout

| Repo File | Target Location on Windows |
| --- | --- |
| `Microsoft.PowerShell_profile.ps1` | `$HOME\Documents\PowerShell\Microsoft.PowerShell_profile.ps1` |
| `WindowsPowerShell_profile.ps1` | `$HOME\Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1` |
| `install.ps1` | Bootstrap script (packages, modules, and profile deployment) |
| `uninstall.ps1` | Removes installed PowerShell profile scripts |

## Quick Start (New Machine)

```powershell
git clone https://github.com/BennyPenny1/Powershell-Config.git "$HOME\Repos\Personal\powershell-config"
cd "$HOME\Repos\Personal\powershell-config"
.\install.ps1
```

Restart PowerShell afterward (or run `. $PROFILE` in an open session).

### Installer Options

| Flag | What it does |
| --- | --- |
| `-WhatIf` | Preview every action without modifying anything on disk |
| `-SkipPackages` | Deploy profile scripts only (skip `winget`, execution policy, and `Install-Module`) |
| `-Symlink` | Symlink profile scripts directly into the repo instead of copying (requires Developer Mode or elevated prompt) |

Examples:

```powershell
# Dry run first
.\install.ps1 -WhatIf

# Only copy profiles on a machine that already has tools installed
.\install.ps1 -SkipPackages

# Symlink profiles so `git pull` updates live configs automatically
.\install.ps1 -Symlink
```

Existing files at a destination are automatically backed up as `<filename>.bak.<yyyyMMdd-HHmmss>` before being replaced.

## What's Included

### PowerShell 7 (`pwsh`) Profile
- Defaults the starting directory to `~` when launched in `System32` / `SysWOW64` / `WindowsPowerShell\v1.0`.
- **Vi modal editing** on the command prompt (`EditMode = 'Vi'`, `ViModeIndicator = 'Cursor'`).
- **Predictive IntelliSense** using `HistoryAndPlugin` with `CompletionPredictor` (`InlineView`; press `F2` to toggle `ListView`).
- **Interactive Tab menu completion** (`MenuComplete`) like zsh / JetBrains terminals.
- **Prefix-filtered history search** with `Up`/`Down` and `Ctrl+P`/`Ctrl+N`.
- **Fuzzy search** via `fzf` + `PSFzf` (using `fd --type f --hidden --exclude .git` when `fd` is installed).
- **Linux-style helpers**: `which`, `touch`, `ll`, `la`, `mkcd`, `..`, `...`.
- Every module and CLI tool is guarded with `Get-Module` / `Get-Command`, so nothing breaks if a dependency is missing.

### Windows PowerShell 5.1 Profile
Same core Vi editing, `MenuComplete`, history search, `Ctrl+L`, `fzf` (`Ctrl+T` / `Ctrl+R`), and helper functions, scoped for PS 5.1 (`PredictionSource = 'History'` if PSReadLine ≥ 2.2 is installed, without `CompletionPredictor` or `Alt+C`).

### CLI Tools & Modules (installed by `install.ps1`)
- **via `winget`**: `Microsoft.PowerShell` (`pwsh`), `junegunn.fzf` (`fzf`), `sharkdp.fd` (`fd`), `BurntSushi.ripgrep.MSVC` (`rg`)
- **ExecutionPolicy**: sets `CurrentUser` to `RemoteSigned` only if currently `Undefined` or `Restricted`
- **PowerShell 7 modules** (`CurrentUser`): `PSReadLine`, `PSFzf`, `CompletionPredictor`
- **Windows PowerShell 5.1 modules** (`CurrentUser`): `PSReadLine`, `PSFzf`

## Keybinding Cheat Sheet

### Prompt & Completion
| Key | Action |
| --- | --- |
| `Tab` | Open interactive completion menu (`MenuComplete`) |
| `F2` | Toggle inline vs. dropdown prediction view (PS 7) |
| `Ctrl+L` | Clear screen |
| `Ctrl+Left` / `Ctrl+Right` | Jump backward / forward by word (PS 7) |

### History & Fuzzy Search (`PSFzf`)
| Key | Action |
| --- | --- |
| `Up` / `Down` or `Ctrl+P` / `Ctrl+N` | Prefix-filtered history search |
| `Ctrl+R` | Fuzzy search command history |
| `Ctrl+T` | Fuzzy find files (uses `fd` when available) |
| `Alt+C` | Fuzzy `cd` into a directory (PS 7) |

### Vi Mode Essentials
| Key | Action |
| --- | --- |
| `Esc` or `Ctrl+[` | Enter Normal mode |
| `i` / `a` / `A` / `I` | Return to Insert mode |
| `h` / `j` / `k` / `l`, `w` / `b` / `e` | Move cursor in Normal mode |
| `0` / `$` | Start / end of line |
| `dw` / `dd` / `ciw` / `u` | Delete word / line, change inner word, undo |

## Helper Functions

| Command | Behavior |
| --- | --- |
| `which <cmd>` | Prints the resolved source path for a command |
| `touch <file>` | Creates an empty file or updates `LastWriteTime` |
| `ll [args]` | Runs `Get-ChildItem` |
| `la [args]` | Runs `Get-ChildItem -Force` (includes hidden items) |
| `mkcd <dir>` | Creates a directory (if needed) and `cd`s into it |
| `..` | `Set-Location ..` |
| `...` | `Set-Location ..\..` |

## Keeping Machines in Sync

- **Copy mode (default):** After editing a live profile, copy it back into the repo and commit/push. On another laptop, run `git pull` and `.\install.ps1 -SkipPackages`.
- **Symlink mode (`-Symlink`):** Live profile paths point directly into this repo, so edits are immediately tracked by git and `git pull` applies updates immediately on every machine.

## Temporary Bypass & Uninstalling

- **One-off stock session:**
  ```powershell
  pwsh -NoProfile
  powershell -NoProfile
  ```
- **Remove the installed profile scripts:**
  ```powershell
  .\uninstall.ps1
  ```
  Use `.\uninstall.ps1 -WhatIf` to preview first. `uninstall.ps1` removes only the two PowerShell profile files and leaves CLI tools, modules, and any `*.bak.*` backups untouched.

## Terminal Compatibility

These profiles run inside PowerShell itself, so they work in any terminal emulator that launches PowerShell (Windows Terminal, WezTerm, Alacritty, JetBrains/VS Code integrated terminals, etc.).
