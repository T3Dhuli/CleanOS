# CleanOS

A safe, interactive Windows system cleaner with smart learning. One script, no install, no bloat.

```
   ██████╗██╗     ███████╗ █████╗ ███╗   ██╗ ██████╗ ███████╗
  ██╔════╝██║     ██╔════╝██╔══██╗████╗  ██║██╔═══██╗██╔════╝
  ██║     ██║     █████╗  ███████║██╔██╗ ██║██║   ██║███████╗
  ██║     ██║     ██╔══╝  ██╔══██║██║╚██╗██║██║   ██║╚════██║
  ╚██████╗███████╗███████╗██║  ██║██║ ╚████║╚██████╔╝███████║
   ╚═════╝╚══════╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝ ╚═════╝ ╚══════╝
```

## What It Does

CleanOS is a single PowerShell script that helps you reclaim disk space, find forgotten files, manage startup programs, and understand your system's health. It gets smarter the more you use it.

- No installation required
- No third-party dependencies
- No registry modifications (except the startup entries you choose to disable)
- Self-updating — checks GitHub for new versions on launch
- Smart learning — tracks patterns across runs in `CleanOS_data.json`
- Everything logged to `CleanOS_log.txt`

## Quick Start

### Option A: One-Line Install

Open PowerShell and paste:

```powershell
irm https://raw.githubusercontent.com/YourUsername/CleanOS/main/install.ps1 | iex
```

### Option B: Manual Download

1. Download [CleanOS.ps1](https://raw.githubusercontent.com/YourUsername/CleanOS/main/CleanOS.ps1)
2. Right-click it and select **Run with PowerShell**

### Option C: Clone the Repo

```powershell
git clone https://github.com/YourUsername/CleanOS.git
cd CleanOS
.\CleanOS.ps1
```

## Running as Administrator

CleanOS needs Administrator privileges. It will automatically prompt for elevation when you run it.

**To run manually as Administrator:**

1. Press `Win`, type `PowerShell`
2. Right-click **Windows PowerShell** and select **Run as administrator**
3. Navigate to the script location and run:
   ```powershell
   Set-ExecutionPolicy Bypass -Scope Process -Force
   .\CleanOS.ps1
   ```

## Menu Options

```
── Clean ───────────────────────────────────────────
  1.  Quick Clean          Temp files, browser cache, recycle bin
  2.  Developer Clean      npm, pip, NuGet, Gradle, Docker prune
── Analyze ─────────────────────────────────────────
  3.  Deep Scan            Top 20 folders eating disk space
  4.  Full Report          Disk usage overview and reclaimable space
  5.  System Info          OS version, uptime, drive health
── Manage ──────────────────────────────────────────
  6.  App Graveyard        Installed apps by size, find dormant software
  7.  Startup Manager      View and disable startup programs
  8.  Schedule Weekly      Auto Quick Clean every Sunday at 9 AM
── Smart (v2.0) ────────────────────────────────────
  9.  Smart Insights       Learning: apps you never use
 10.  Duplicate Finder     Find & remove duplicate files
 11.  Forgotten Files      Large files untouched for 180+ days
 12.  Health Score         Rate your system 0-100 with grade
────────────────────────────────────────────────────
  0.  Exit
```

### 1. Quick Clean

The safest option. Cleans common junk:

| Target | What Gets Cleaned |
|---|---|
| User temp files | Files older than 24 hours in `%TEMP%` |
| Windows temp | System temp folder (`C:\Windows\Temp`) |
| Browser caches | Chrome, Edge cache and code cache folders |
| Windows Update | Downloaded update files |
| Thumbnail cache | Explorer thumbnail cache files |
| Recycle Bin | All items in the Recycle Bin |

### 2. Developer Clean

Clears caches from development tools. Safe to run — tools re-download what they need:

| Target | What Gets Cleaned |
|---|---|
| npm | `npm-cache` folder |
| pip | pip download cache |
| NuGet | NuGet v3 package cache |
| Gradle | Gradle build caches |
| Docker | Unused containers, images, networks |
| Windows Installer | Orphaned patch cache files |

### 3. Deep Scan

Read-only. Shows the **top 20 largest folders** on your system drive, color-coded by size.

### 4. Full Report

Disk usage per drive with visual progress bars, reclaimable space estimates per cache category. Nothing deleted.

### 5. System Info

OS version, CPU, RAM, uptime, and drive health bars.

### 6. App Graveyard

Lists every installed program sorted by size with last-used dates and **DORMANT** tagging for apps untouched in 90+ days. Read-only — nothing is uninstalled.

### 7. Startup Manager

Lists all startup programs, then lets you **disable them interactively** by typing a number:

| Verdict | Meaning | Can Disable? |
|---|---|---|
| **SAFE** (yellow) | Non-essential apps (Steam, Discord, etc.) | Yes |
| **UNKNOWN** (gray) | Not recognized — research first | Yes (with confirmation) |
| **KEEP** (green) | Antivirus, drivers, system components | **Blocked** |

### 8. Schedule Weekly Clean

Creates a Task Scheduler entry: Quick Clean every **Sunday at 9 AM**, silent, background, logs to `CleanOS_log.txt`.

### 9. Smart Insights (v2.0)

The learning system. Each time you run this, CleanOS records which apps are dormant and stores the history in `CleanOS_data.json`.

After **3+ scans**, it shows confidence-scored recommendations:

```
  1.  Discord — last used 47 days ago (seen dormant 3/3 scans, 100% confidence)
  2.  Adobe Reader — last used 112 days ago (seen dormant 5/6 scans, 83% confidence)
```

The more you scan, the more accurate it gets. Data persists across sessions.

### 10. Duplicate Finder (v2.0)

Scans **Documents, Downloads, Desktop, and Pictures** for files with identical names AND identical sizes:

- Groups duplicates, shows which to keep (newest) and which to delete
- Shows total recoverable space before asking
- Never touches system folders
- You choose: delete all duplicates at once, or skip

### 11. Forgotten Files (v2.0)

Finds files **larger than 100 MB** that haven't been accessed in **180+ days**:

- Scans your user profile (skips AppData and system internals)
- Shows size, last access date, and location
- Interactive: type a number to delete that file, with confirmation
- Each deletion is individual — no bulk delete

### 12. Health Score (v2.0)

Calculates a **0-100 score** with a letter grade based on four factors:

| Factor | Max Points | What It Measures |
|---|---|---|
| Disk Space Free | 35 | % free space on system drive |
| Dormant Apps | 25 | Number of apps not used in 90+ days |
| Temp File Buildup | 25 | Size of temp/cache folders |
| Startup Programs | 15 | Number of programs running at boot |

```
  ┌───────────────────────────────────┐
  │                                   │
  │     HEALTH SCORE:   82/100  (B)   │
  │                                   │
  └───────────────────────────────────┘
```

Shows a progress bar for each factor and lists what's dragging your score down.

## Auto-Update

On every launch, CleanOS fetches the latest version from GitHub. If newer:

```
  ┌─────────────────────────────────────────┐
  │         Update available!                │
  │  Current: v2.0.0                         │
  │  Latest:  v2.1.0                         │
  └─────────────────────────────────────────┘

  Download now? (Y/N)
```

- **Y** — backs up to `.bak`, downloads new version, restarts
- **N** — skips, continues normally
- **Offline** — silently skipped

## Safety Notes

- **No system files are touched.** Only known safe cache and temp locations.
- **Temp files filtered by age.** Only files older than 24 hours are removed.
- **Browser/developer caches regenerate** automatically on next use.
- **Deep Scan, Full Report, System Info, App Graveyard, Smart Insights, and Health Score are read-only.**
- **Startup Manager protects critical items.** Antivirus, drivers, and system components are blocked from disable.
- **Duplicate Finder only scans user folders** (Documents, Downloads, Desktop, Pictures). Never system folders.
- **Forgotten Files requires individual confirmation** for each deletion. No bulk delete.
- **Learning data is local.** `CleanOS_data.json` stays on your machine and is never uploaded.
- **Auto-update is optional.** You can decline. A `.bak` backup is kept.
- **Minimal network use.** Only contacts GitHub for update checks.

## Files

| File | Purpose |
|---|---|
| `CleanOS.ps1` | The main script |
| `CleanOS_log.txt` | Timestamped log of all actions (auto-created) |
| `CleanOS_data.json` | Learning data for Smart Insights (auto-created) |
| `install.ps1` | One-liner installer |

## Requirements

- Windows 10 or Windows 11
- PowerShell 5.1 or later (included with Windows)
- Administrator privileges (the script prompts for elevation)

## License

MIT License. See [LICENSE](LICENSE) for details.
