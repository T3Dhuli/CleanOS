# CleanOS

A safe, interactive Windows system cleaner. One script, no install, no bloat.

```
   ██████╗██╗     ███████╗ █████╗ ███╗   ██╗ ██████╗ ███████╗
  ██╔════╝██║     ██╔════╝██╔══██╗████╗  ██║██╔═══██╗██╔════╝
  ██║     ██║     █████╗  ███████║██╔██╗ ██║██║   ██║███████╗
  ██║     ██║     ██╔══╝  ██╔══██║██║╚██╗██║██║   ██║╚════██║
  ╚██████╗███████╗███████╗██║  ██║██║ ╚████║╚██████╔╝███████║
   ╚═════╝╚══════╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝ ╚═════╝ ╚══════╝
```

## What It Does

CleanOS is a single PowerShell script that helps you reclaim disk space by cleaning temp files, browser caches, developer tool caches, and more. It shows you exactly what it's doing and how much space it freed.

- No installation required
- No third-party dependencies
- No registry modifications
- Self-updating — checks GitHub for new versions on launch
- Everything logged to `CleanOS_log.txt`

## Quick Start

### Option A: One-Line Install

Open PowerShell and paste:

```powershell
irm https://raw.githubusercontent.com/YourUsername/CleanOS/main/install.ps1 | iex
```

This downloads CleanOS to your Desktop and creates a shortcut.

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

CleanOS needs Administrator privileges to clean system temp files and caches. It will automatically prompt for elevation when you run it.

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
── Clean ───────────────────────────────────────
  1.  Quick Clean          Temp files, browser cache, recycle bin
  2.  Developer Clean      npm, pip, NuGet, Gradle, Docker prune
── Analyze ─────────────────────────────────────
  3.  Deep Scan            Top 20 folders eating disk space
  4.  Full Report          Disk usage overview and reclaimable space
  5.  System Info          OS version, uptime, drive health
── Manage ──────────────────────────────────────
  6.  App Graveyard        Installed apps by size, find dormant software
  7.  Startup Manager      View and disable startup programs
  8.  Schedule Weekly      Auto Quick Clean every Sunday at 9 AM
────────────────────────────────────────────────
  9.  Exit
```

### 1. Quick Clean

The safest option. Cleans common junk that builds up over time:

| Target | What Gets Cleaned |
|---|---|
| User temp files | Files older than 24 hours in `%TEMP%` |
| Windows temp | System temp folder (`C:\Windows\Temp`) |
| Browser caches | Chrome, Edge cache and code cache folders |
| Windows Update | Downloaded update files |
| Thumbnail cache | Explorer thumbnail cache files |
| Recycle Bin | All items in the Recycle Bin |

### 2. Developer Clean

Clears caches from development tools. Safe to run — these tools will re-download what they need:

| Target | What Gets Cleaned |
|---|---|
| npm | `npm-cache` folder (runs `npm cache clean --force`) |
| pip | pip download cache |
| NuGet | NuGet v3 package cache |
| Gradle | Gradle build caches |
| Docker | Unused containers, images, networks (`docker system prune`) |
| Windows Installer | Orphaned patch cache files |

### 3. Deep Scan

Read-only. Scans your system drive and shows the **top 20 largest folders**, color-coded:

- **Red** — 10 GB or larger
- **Yellow** — 1 GB or larger
- **White** — Under 1 GB

### 4. Full Report

A comprehensive overview: disk usage per drive with visual progress bars, reclaimable space estimates for each cache category. Nothing is deleted.

### 5. System Info

Quick snapshot of your system: OS version, CPU, RAM, uptime, and drive health bars.

### 6. App Graveyard

Lists every installed program sorted by disk usage (largest first):

| Column | Description |
|---|---|
| **Size** | Estimated disk space used |
| **Last Used** | Most recent file modification in the app's install folder |
| **Status** | `DORMANT` if not used in 90+ days, `Active` otherwise |

- Scans both traditional desktop apps and Microsoft Store apps
- Color-coded by size: **Red** = 1 GB+, **Yellow** = 100 MB+
- Nothing is uninstalled — this is a read-only scan
- Use `winget uninstall <name>` or **Settings > Apps** to remove dormant apps

### 7. Startup Manager

Lists all programs that run at Windows startup, then lets you **disable them interactively**:

| Verdict | Meaning | Can Disable? |
|---|---|---|
| **SAFE** (yellow) | Non-essential apps (Steam, Discord, Spotify, etc.) | Yes |
| **UNKNOWN** (gray) | Not recognized — research before disabling | Yes (with confirmation) |
| **KEEP** (green) | Antivirus, drivers, audio, system components | **Blocked** |

Sources scanned:
- Registry `Run` keys (HKLM, HKCU, WOW6432Node)
- User and system Startup folders
- Task Scheduler logon triggers

After the list is shown, type a number to disable that entry:
- **Registry entries** are removed from the Run key
- **Startup folder shortcuts** are moved to a `_CleanOS_Disabled` subfolder
- **Scheduled tasks** are disabled (not deleted)
- **KEEP items cannot be disabled** — CleanOS refuses to touch antivirus, drivers, or system components

### 8. Schedule Weekly Clean

Creates a Windows Task Scheduler entry:

| Setting | Value |
|---|---|
| Task name | `CleanOS Weekly Clean` |
| Schedule | Every Sunday at 9:00 AM |
| Action | Quick Clean (silent mode) |
| Window | Hidden (no popup) |
| Battery | Runs even on battery |
| Log | Results written to `CleanOS_log.txt` |

Re-running this option lets you remove and recreate the schedule.

### 9. Exit

Exits CleanOS. All actions are logged to `CleanOS_log.txt`.

## Auto-Update

On every launch, CleanOS fetches the latest `CleanOS.ps1` from GitHub and compares the version number. If a newer version exists:

```
  ┌─────────────────────────────────────────┐
  │         Update available!                │
  │  Current: v1.1.0                         │
  │  Latest:  v1.2.0                         │
  └─────────────────────────────────────────┘

  Download now? (Y/N)
```

- **Y** — backs up current script to `.bak`, downloads the new version, restarts
- **N** — skips the update, continues normally
- **Offline** — check is silently skipped

## Safety Notes

- **No system files are touched.** CleanOS only targets known safe cache and temp locations.
- **Temp files are filtered by age.** Only files older than 24 hours are removed, so active processes aren't disrupted.
- **Browser caches regenerate automatically.** You may notice slightly slower page loads on the first visit after cleaning.
- **Developer caches regenerate on next use.** Running `npm install`, `pip install`, etc. will re-download needed packages.
- **Deep Scan is read-only.** It reports folder sizes but doesn't delete anything.
- **Everything is logged.** Check `CleanOS_log.txt` for a full record of what was done.
- **Startup Manager protects critical items.** Antivirus, drivers, and system components are marked KEEP and cannot be disabled. Unknown items require explicit confirmation.
- **Startup disables are non-destructive.** Registry entries are removed (not backed up — they're recreated next time you run the app). Startup folder shortcuts are moved to `_CleanOS_Disabled`, not deleted.
- **Scheduled task is removable.** Re-run option 8 to remove and optionally recreate the schedule.
- **Auto-update is optional.** You can decline updates. A backup (`.bak`) is kept before overwriting.
- **Minimal network use.** CleanOS only contacts GitHub for update checks and Docker's local daemon for prune.

## Logging

Every action is logged with a timestamp to `CleanOS_log.txt` in the same folder as the script:

```
2025-01-15 10:30:45  [+] Running as Administrator.
2025-01-15 10:30:45  === Quick Clean Started ===
2025-01-15 10:30:46  [*] Estimated reclaimable space: 2.34 GB
2025-01-15 10:30:48  [+] Removed 847 temp files.
...
```

## Requirements

- Windows 10 or Windows 11
- PowerShell 5.1 or later (included with Windows)
- Administrator privileges (the script prompts for elevation)

## License

MIT License. See [LICENSE](LICENSE) for details.
