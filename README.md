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

Doesn't delete anything. Scans your system drive and shows the **top 20 largest folders**, color-coded by size:

- **Red** — 10 GB or larger
- **Yellow** — 1 GB or larger
- **White** — Under 1 GB

Use this to find what's eating your disk space before deciding what to clean.

### 4. Full Report

A comprehensive overview of your system:

- **Disk usage** per drive with visual progress bars
- **Reclaimable space** estimates for each cache category
- **System info** (OS version, uptime, build number)

Nothing is deleted. This is a read-only report.

### 5. App Graveyard

Lists every installed program on your system, sorted by disk usage (largest first):

- Scans both traditional desktop apps and Microsoft Store apps
- Color-coded: **Red** = 1 GB+, **Yellow** = 100 MB+, **White** = under 100 MB
- Shows app name, version, and estimated size
- Nothing is uninstalled — this is a read-only scan

Use this to identify bloatware or forgotten apps you can uninstall through Settings or `winget uninstall`.

### 6. Startup Programs

Shows everything that runs when Windows starts, and tells you what's safe to disable:

| Verdict | Meaning |
|---|---|
| **SAFE** (yellow) | Non-essential apps — disabling won't cause issues |
| **KEEP** (green) | Drivers, security, audio — leave these enabled |
| **UNKNOWN** (gray) | Research before disabling |

Sources scanned:
- Registry `Run` keys (HKLM and HKCU)
- Startup folders
- Task Scheduler logon triggers

To disable items: open **Task Manager > Startup tab**, or run `msconfig`.

### 7. Schedule Weekly Clean

Creates a Windows Task Scheduler entry that automatically runs Quick Clean every **Sunday at 9:00 AM**:

- Runs silently in the background (no window popup)
- Works even on battery power
- Results logged to `CleanOS_log.txt`
- Re-running this option lets you remove and recreate the schedule

### 8. Exit

Exits CleanOS. All actions are logged to `CleanOS_log.txt`.

## Auto-Update

Every time CleanOS launches, it checks GitHub for a newer version. If one is found, you'll see:

```
  A new version is available!
    Current: v1.1.0
    Latest:  v1.2.0

  Update now? (Y/n)
```

- Answering **Y** downloads the new version, backs up the current script, and restarts
- Answering **N** skips the update and continues normally
- If you're offline, the check is silently skipped

## Safety Notes

- **No system files are touched.** CleanOS only targets known safe cache and temp locations.
- **Temp files are filtered by age.** Only files older than 24 hours are removed, so active processes aren't disrupted.
- **Browser caches regenerate automatically.** You may notice slightly slower page loads on the first visit after cleaning.
- **Developer caches regenerate on next use.** Running `npm install`, `pip install`, etc. will re-download needed packages.
- **Deep Scan is read-only.** It reports folder sizes but doesn't delete anything.
- **Everything is logged.** Check `CleanOS_log.txt` for a full record of what was done.
- **Startup verdicts are conservative.** When in doubt, items are marked UNKNOWN rather than SAFE.
- **Scheduled task is removable.** Re-run option 7 to remove and optionally recreate the schedule.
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
