<#
.SYNOPSIS
    CleanOS - Windows System Cleaner
.DESCRIPTION
    A safe, interactive system cleaner for Windows. Removes temp files,
    browser caches, developer caches, and provides disk usage reports.
.PARAMETER Silent
    Run Quick Clean silently (no menu). Used by the scheduled task.
.NOTES
    Version: 1.1.0
    License: MIT
    Repository: https://github.com/YourUsername/CleanOS
#>

param(
    [switch]$Silent
)

#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'SilentlyContinue'

# ── Configuration ──────────────────────────────────────────────────────────────

$Script:Version   = "1.1.0"
$Script:RepoOwner = "YourUsername"
$Script:RepoName  = "CleanOS"
$Script:LogFile   = Join-Path $PSScriptRoot "CleanOS_log.txt"
$Script:Separator = "─" * 60

# ── Helpers ────────────────────────────────────────────────────────────────────

function Write-Log {
    param([string]$Message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "$timestamp  $Message" | Out-File -Append -FilePath $Script:LogFile -Encoding utf8
}

function Write-Status {
    param(
        [string]$Message,
        [ValidateSet("Info","Success","Warning","Error")]
        [string]$Level = "Info"
    )
    $colors = @{
        Info    = "Cyan"
        Success = "Green"
        Warning = "Yellow"
        Error   = "Red"
    }
    $prefixes = @{
        Info    = "[*]"
        Success = "[+]"
        Warning = "[!]"
        Error   = "[-]"
    }
    Write-Host "$($prefixes[$Level]) $Message" -ForegroundColor $colors[$Level]
    Write-Log "$($prefixes[$Level]) $Message"
}

function Format-Size {
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return "{0:N2} MB" -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return "{0:N2} KB" -f ($Bytes / 1KB) }
    return "$Bytes Bytes"
}

function Get-FolderSize {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return 0 }
    try {
        (Get-ChildItem -Path $Path -Recurse -Force -File |
            Measure-Object -Property Length -Sum).Sum
    } catch { 0 }
}

function Get-DiskFreeSpace {
    $drive = (Get-Item $env:SystemDrive)
    $vol = Get-CimInstance -ClassName Win32_LogicalDisk |
        Where-Object { $_.DeviceID -eq $env:SystemDrive }
    return $vol.FreeSpace
}

function Show-Banner {
    Clear-Host
    Write-Host ""
    Write-Host "   ██████╗██╗     ███████╗ █████╗ ███╗   ██╗ ██████╗ ███████╗" -ForegroundColor Cyan
    Write-Host "  ██╔════╝██║     ██╔════╝██╔══██╗████╗  ██║██╔═══██╗██╔════╝" -ForegroundColor Cyan
    Write-Host "  ██║     ██║     █████╗  ███████║██╔██╗ ██║██║   ██║███████╗" -ForegroundColor Cyan
    Write-Host "  ██║     ██║     ██╔══╝  ██╔══██║██║╚██╗██║██║   ██║╚════██║" -ForegroundColor Cyan
    Write-Host "  ╚██████╗███████╗███████╗██║  ██║██║ ╚████║╚██████╔╝███████║" -ForegroundColor Cyan
    Write-Host "   ╚═════╝╚══════╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝ ╚═════╝ ╚══════╝" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  Windows System Cleaner v$Script:Version" -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host ""
}

# ── Self-Update ────────────────────────────────────────────────────────────────

function Invoke-UpdateCheck {
    Write-Status "Checking for updates..." "Info"

    $rawUrl = "https://raw.githubusercontent.com/$Script:RepoOwner/$Script:RepoName/main/CleanOS.ps1"

    # Fetch just enough of the remote script to find the version line
    try {
        $remoteContent = (Invoke-WebRequest -Uri $rawUrl -UseBasicParsing -TimeoutSec 10).Content
    } catch {
        Write-Status "Could not reach GitHub (offline?). Skipping update check." "Warning"
        return
    }

    # Parse version from the remote script's $Script:Version line
    if ($remoteContent -match '\$Script:Version\s*=\s*"([^"]+)"') {
        $remoteTag = $Matches[1]
    } else {
        Write-Status "Could not parse remote version. Skipping." "Warning"
        return
    }

    try {
        $remoteVer = [Version]$remoteTag
        $localVer  = [Version]$Script:Version
    } catch {
        Write-Status "Invalid version format. Skipping." "Warning"
        return
    }

    if ($remoteVer -le $localVer) {
        Write-Status "You are running the latest version (v$Script:Version)." "Success"
        return
    }

    # Newer version found — prompt user
    Write-Host ""
    Write-Host "  ┌─────────────────────────────────────────┐" -ForegroundColor Yellow
    Write-Host "  │         Update available!                │" -ForegroundColor Yellow
    Write-Host "  │  Current: v$($Script:Version.PadRight(37 - "Current: v".Length))│" -ForegroundColor Yellow
    Write-Host "  │  Latest:  v$($remoteTag.PadRight(37 - "Latest:  v".Length))│" -ForegroundColor Green
    Write-Host "  └─────────────────────────────────────────┘" -ForegroundColor Yellow
    Write-Host ""

    $answer = Read-Host "  Download now? (Y/N)"
    if ($answer -notmatch '^[Yy]') {
        Write-Status "Update skipped." "Info"
        return
    }

    # Download and replace
    $scriptPath = $PSCommandPath
    if (-not $scriptPath) { $scriptPath = $MyInvocation.ScriptName }
    $backupPath = "$scriptPath.bak"

    try {
        Write-Status "Downloading v$remoteTag..." "Info"

        # Backup current script
        Copy-Item -Path $scriptPath -Destination $backupPath -Force
        Write-Status "Backup saved to $backupPath" "Info"

        # Write the already-downloaded content to replace current script
        [System.IO.File]::WriteAllText($scriptPath, $remoteContent)

        Write-Status "Updated to v$remoteTag!" "Success"
        Write-Status "Restarting CleanOS..." "Info"
        Write-Log "Self-updated from v$Script:Version to v$remoteTag"

        # Restart with the new script
        Start-Process powershell.exe -ArgumentList @(
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-File", "`"$scriptPath`""
        ) -Verb RunAs
        exit
    } catch {
        Write-Status "Update failed: $_" "Error"
        if (Test-Path $backupPath) {
            Copy-Item -Path $backupPath -Destination $scriptPath -Force
            Write-Status "Restored previous version from backup." "Warning"
        }
    }
}

# ── Admin Check ────────────────────────────────────────────────────────────────

function Assert-Administrator {
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $isAdmin   = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if (-not $isAdmin) {
        Write-Status "CleanOS requires Administrator privileges." "Warning"
        Write-Status "Restarting as Administrator..." "Info"
        Write-Log "Elevating to Administrator."

        $scriptPath = $MyInvocation.ScriptName
        if (-not $scriptPath) { $scriptPath = $PSCommandPath }

        try {
            Start-Process powershell.exe -Verb RunAs -ArgumentList @(
                "-NoProfile",
                "-ExecutionPolicy", "Bypass",
                "-File", "`"$scriptPath`""
            )
        } catch {
            Write-Status "Failed to elevate. Right-click the script and select 'Run as Administrator'." "Error"
            Write-Host ""
            pause
        }
        exit
    }

    Write-Status "Running as Administrator." "Success"
}

# ── Estimation ─────────────────────────────────────────────────────────────────

function Get-QuickCleanEstimate {
    Write-Status "Estimating space to reclaim..." "Info"
    $total = 0

    $tempPaths = @(
        $env:TEMP,
        "$env:SystemRoot\Temp",
        "$env:LOCALAPPDATA\Microsoft\Windows\INetCache",
        "$env:LOCALAPPDATA\Microsoft\Windows\Explorer"
    )
    foreach ($p in $tempPaths) {
        $total += Get-FolderSize $p
    }

    # Browser caches
    $browsers = @(
        "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache",
        "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Code Cache",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Code Cache",
        "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles"
    )
    foreach ($b in $browsers) {
        $total += Get-FolderSize $b
    }

    return $total
}

function Get-DevCleanEstimate {
    Write-Status "Estimating developer cache sizes..." "Info"
    $total = 0

    # npm cache
    $npmCache = "$env:APPDATA\npm-cache"
    $total += Get-FolderSize $npmCache

    # pip cache
    $pipCache = "$env:LOCALAPPDATA\pip\cache"
    $total += Get-FolderSize $pipCache

    # NuGet cache
    $nugetCache = "$env:LOCALAPPDATA\NuGet\v3-cache"
    $total += Get-FolderSize $nugetCache

    # Gradle cache
    $gradleCache = "$env:USERPROFILE\.gradle\caches"
    $total += Get-FolderSize $gradleCache

    return $total
}

# ── Cleaning Operations ───────────────────────────────────────────────────────

function Invoke-QuickClean {
    Write-Host ""
    Write-Host "  QUICK CLEAN" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Quick Clean Started ==="

    $estimate = Get-QuickCleanEstimate
    Write-Status "Estimated reclaimable space: $(Format-Size $estimate)" "Info"
    Write-Host ""

    $beforeFree = Get-DiskFreeSpace

    # 1. User temp files
    Write-Status "Cleaning user temp files..." "Info"
    $removed = 0
    Get-ChildItem -Path $env:TEMP -Recurse -Force -ErrorAction SilentlyContinue |
        Where-Object { -not $_.PSIsContainer -and $_.LastWriteTime -lt (Get-Date).AddDays(-1) } |
        ForEach-Object {
            try { Remove-Item $_.FullName -Force; $removed++ } catch {}
        }
    Write-Status "Removed $removed temp files." "Success"

    # 2. Windows temp files
    Write-Status "Cleaning Windows temp files..." "Info"
    $removed = 0
    $winTemp = "$env:SystemRoot\Temp"
    if (Test-Path $winTemp) {
        Get-ChildItem -Path $winTemp -Recurse -Force -ErrorAction SilentlyContinue |
            Where-Object { -not $_.PSIsContainer -and $_.LastWriteTime -lt (Get-Date).AddDays(-1) } |
            ForEach-Object {
                try { Remove-Item $_.FullName -Force; $removed++ } catch {}
            }
    }
    Write-Status "Removed $removed Windows temp files." "Success"

    # 3. Browser caches
    Write-Status "Cleaning browser caches..." "Info"
    $browserPaths = @{
        "Chrome Cache"    = "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache"
        "Chrome CodeCache"= "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Code Cache"
        "Edge Cache"      = "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache"
        "Edge CodeCache"  = "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Code Cache"
    }
    foreach ($name in $browserPaths.Keys) {
        $path = $browserPaths[$name]
        if (Test-Path $path) {
            $size = Get-FolderSize $path
            Remove-Item "$path\*" -Recurse -Force -ErrorAction SilentlyContinue
            Write-Status "$name cleared ($(Format-Size $size))." "Success"
        }
    }

    # 4. Windows Update cache
    Write-Status "Cleaning Windows Update cache..." "Info"
    $wuPath = "$env:SystemRoot\SoftwareDistribution\Download"
    if (Test-Path $wuPath) {
        $size = Get-FolderSize $wuPath
        Remove-Item "$wuPath\*" -Recurse -Force -ErrorAction SilentlyContinue
        Write-Status "Update cache cleared ($(Format-Size $size))." "Success"
    }

    # 5. Thumbnail cache
    Write-Status "Cleaning thumbnail cache..." "Info"
    $thumbPath = "$env:LOCALAPPDATA\Microsoft\Windows\Explorer"
    if (Test-Path $thumbPath) {
        Get-ChildItem -Path $thumbPath -Filter "thumbcache_*" -Force -ErrorAction SilentlyContinue |
            ForEach-Object {
                try { Remove-Item $_.FullName -Force } catch {}
            }
        Write-Status "Thumbnail cache cleared." "Success"
    }

    # 6. Recycle bin
    Write-Status "Emptying Recycle Bin..." "Info"
    try {
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        Write-Status "Recycle Bin emptied." "Success"
    } catch {
        Write-Status "Could not empty Recycle Bin (may already be empty)." "Warning"
    }

    # Summary
    $afterFree = Get-DiskFreeSpace
    $freed = $afterFree - $beforeFree
    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    if ($freed -gt 0) {
        Write-Status "Space freed: $(Format-Size $freed)" "Success"
    } else {
        Write-Status "Minimal space freed (files may be in use)." "Info"
    }
    Write-Log "=== Quick Clean Finished ==="
}

function Invoke-DevClean {
    Write-Host ""
    Write-Host "  DEVELOPER CLEAN" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Developer Clean Started ==="

    $estimate = Get-DevCleanEstimate
    Write-Status "Estimated reclaimable space: $(Format-Size $estimate)" "Info"
    Write-Host ""

    $beforeFree = Get-DiskFreeSpace

    # 1. npm cache
    Write-Status "Cleaning npm cache..." "Info"
    $npmCache = "$env:APPDATA\npm-cache"
    if (Test-Path $npmCache) {
        $size = Get-FolderSize $npmCache
        if (Get-Command npm -ErrorAction SilentlyContinue) {
            & npm cache clean --force 2>$null
        } else {
            Remove-Item "$npmCache\*" -Recurse -Force -ErrorAction SilentlyContinue
        }
        Write-Status "npm cache cleared ($(Format-Size $size))." "Success"
    } else {
        Write-Status "npm cache not found, skipping." "Info"
    }

    # 2. pip cache
    Write-Status "Cleaning pip cache..." "Info"
    $pipCache = "$env:LOCALAPPDATA\pip\cache"
    if (Test-Path $pipCache) {
        $size = Get-FolderSize $pipCache
        if (Get-Command pip -ErrorAction SilentlyContinue) {
            & pip cache purge 2>$null
        } else {
            Remove-Item "$pipCache\*" -Recurse -Force -ErrorAction SilentlyContinue
        }
        Write-Status "pip cache cleared ($(Format-Size $size))." "Success"
    } else {
        Write-Status "pip cache not found, skipping." "Info"
    }

    # 3. NuGet cache
    Write-Status "Cleaning NuGet cache..." "Info"
    $nugetCache = "$env:LOCALAPPDATA\NuGet\v3-cache"
    if (Test-Path $nugetCache) {
        $size = Get-FolderSize $nugetCache
        Remove-Item "$nugetCache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Write-Status "NuGet cache cleared ($(Format-Size $size))." "Success"
    } else {
        Write-Status "NuGet cache not found, skipping." "Info"
    }

    # 4. Gradle cache
    Write-Status "Cleaning Gradle cache..." "Info"
    $gradleCache = "$env:USERPROFILE\.gradle\caches"
    if (Test-Path $gradleCache) {
        $size = Get-FolderSize $gradleCache
        Remove-Item "$gradleCache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Write-Status "Gradle cache cleared ($(Format-Size $size))." "Success"
    } else {
        Write-Status "Gradle cache not found, skipping." "Info"
    }

    # 5. Docker prune
    Write-Status "Pruning Docker resources..." "Info"
    if (Get-Command docker -ErrorAction SilentlyContinue) {
        try {
            $output = & docker system prune -f 2>&1
            $reclaimedLine = $output | Select-String "reclaimed"
            if ($reclaimedLine) {
                Write-Status "Docker: $reclaimedLine" "Success"
            } else {
                Write-Status "Docker pruned." "Success"
            }
        } catch {
            Write-Status "Docker prune failed (daemon may not be running)." "Warning"
        }
    } else {
        Write-Status "Docker not found, skipping." "Info"
    }

    # 6. Windows Installer orphans
    Write-Status "Cleaning Windows Installer patch cache..." "Info"
    $patchCache = "$env:SystemRoot\Installer\$PatchCache$"
    if (Test-Path $patchCache) {
        $size = Get-FolderSize $patchCache
        Remove-Item "$patchCache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Write-Status "Installer patch cache cleared ($(Format-Size $size))." "Success"
    }

    # Summary
    $afterFree = Get-DiskFreeSpace
    $freed = $afterFree - $beforeFree
    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    if ($freed -gt 0) {
        Write-Status "Space freed: $(Format-Size $freed)" "Success"
    } else {
        Write-Status "Minimal space freed (caches may already be clean)." "Info"
    }
    Write-Log "=== Developer Clean Finished ==="
}

function Invoke-DeepScan {
    Write-Host ""
    Write-Host "  DEEP SCAN - Top 20 Largest Folders" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Deep Scan Started ==="

    Write-Status "Scanning $env:SystemDrive\ (this may take a minute)..." "Info"
    Write-Host ""

    $results = @()
    $rootFolders = Get-ChildItem -Path "$env:SystemDrive\" -Directory -Force -ErrorAction SilentlyContinue

    $i = 0
    $total = $rootFolders.Count
    foreach ($folder in $rootFolders) {
        $i++
        Write-Host "`r  Scanning: $($folder.Name.PadRight(40)) ($i/$total)" -NoNewline -ForegroundColor DarkGray

        try {
            $size = (Get-ChildItem -Path $folder.FullName -Recurse -Force -File -ErrorAction SilentlyContinue |
                Measure-Object -Property Length -Sum).Sum
            if ($size -gt 0) {
                $results += [PSCustomObject]@{
                    Path = $folder.FullName
                    Size = [long]$size
                }
            }
        } catch {}
    }

    # Also scan user profile subfolders for more detail
    $userFolders = Get-ChildItem -Path $env:USERPROFILE -Directory -Force -ErrorAction SilentlyContinue
    foreach ($folder in $userFolders) {
        try {
            $size = (Get-ChildItem -Path $folder.FullName -Recurse -Force -File -ErrorAction SilentlyContinue |
                Measure-Object -Property Length -Sum).Sum
            if ($size -gt 100MB) {
                $results += [PSCustomObject]@{
                    Path = $folder.FullName
                    Size = [long]$size
                }
            }
        } catch {}
    }

    Write-Host "`r$(' ' * 70)`r" -NoNewline  # clear the scanning line

    $top20 = $results | Sort-Object Size -Descending | Select-Object -First 20

    Write-Host "  Rank  Size            Path" -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $rank = 1
    foreach ($item in $top20) {
        $sizeStr = (Format-Size $item.Size).PadLeft(12)
        $color = if ($item.Size -ge 10GB) { "Red" }
                 elseif ($item.Size -ge 1GB) { "Yellow" }
                 else { "White" }
        Write-Host ("  {0,-4}  {1}    {2}" -f "$rank.", $sizeStr, $item.Path) -ForegroundColor $color
        Write-Log ("  #$rank  $(Format-Size $item.Size)  $($item.Path)")
        $rank++
    }

    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Status "Color key: Red = 10GB+, Yellow = 1GB+, White = under 1GB" "Info"
    Write-Log "=== Deep Scan Finished ==="
}

function Invoke-FullReport {
    Write-Host ""
    Write-Host "  FULL REPORT" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Full Report Started ==="

    # Disk overview
    Write-Host ""
    Write-Host "  DISK OVERVIEW" -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $disks = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3"
    foreach ($disk in $disks) {
        $total = $disk.Size
        $free  = $disk.FreeSpace
        $used  = $total - $free
        $pct   = [math]::Round(($used / $total) * 100, 1)

        $barLen  = 30
        $filled  = [math]::Round($pct / 100 * $barLen)
        $empty   = $barLen - $filled
        $bar     = ("█" * $filled) + ("░" * $empty)

        $color = if ($pct -ge 90) { "Red" }
                 elseif ($pct -ge 70) { "Yellow" }
                 else { "Green" }

        Write-Host ""
        Write-Host "  Drive $($disk.DeviceID)" -ForegroundColor White
        Write-Host "    Total:  $(Format-Size $total)" -ForegroundColor Gray
        Write-Host "    Used:   $(Format-Size $used) ($pct%)" -ForegroundColor $color
        Write-Host "    Free:   $(Format-Size $free)" -ForegroundColor Gray
        Write-Host "    [$bar] $pct%" -ForegroundColor $color

        Write-Log "Drive $($disk.DeviceID): Total=$(Format-Size $total), Used=$(Format-Size $used) ($pct%), Free=$(Format-Size $free)"
    }

    # Reclaimable space estimates
    Write-Host ""
    Write-Host ""
    Write-Host "  RECLAIMABLE SPACE ESTIMATES" -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $categories = [ordered]@{
        "User Temp Files"    = $env:TEMP
        "Windows Temp"       = "$env:SystemRoot\Temp"
        "Chrome Cache"       = "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache"
        "Edge Cache"         = "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache"
        "npm Cache"          = "$env:APPDATA\npm-cache"
        "pip Cache"          = "$env:LOCALAPPDATA\pip\cache"
        "NuGet Cache"        = "$env:LOCALAPPDATA\NuGet\v3-cache"
        "Gradle Cache"       = "$env:USERPROFILE\.gradle\caches"
        "Update Cache"       = "$env:SystemRoot\SoftwareDistribution\Download"
        "Thumbnail Cache"    = "$env:LOCALAPPDATA\Microsoft\Windows\Explorer"
    }

    $grandTotal = 0
    foreach ($name in $categories.Keys) {
        $path = $categories[$name]
        $size = Get-FolderSize $path
        $grandTotal += $size
        if ($size -gt 0) {
            $sizeStr = (Format-Size $size).PadLeft(12)
            Write-Host "    $sizeStr    $name" -ForegroundColor Yellow
        } else {
            Write-Host "    $('--'.PadLeft(12))    $name (clean)" -ForegroundColor DarkGray
        }
    }

    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host "    $($(Format-Size $grandTotal).PadLeft(12))    TOTAL RECLAIMABLE (est.)" -ForegroundColor Green
    Write-Host ""

    # System info
    Write-Host "  SYSTEM INFO" -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    Write-Host "    OS:       $($os.Caption) $($os.OSArchitecture)" -ForegroundColor Gray
    Write-Host "    Build:    $($os.BuildNumber)" -ForegroundColor Gray
    Write-Host "    Uptime:   $($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m" -ForegroundColor Gray
    Write-Host "    Computer: $env:COMPUTERNAME" -ForegroundColor Gray
    Write-Host ""

    Write-Log "=== Full Report Finished ==="
}

# ── System Info ────────────────────────────────────────────────────────────────

function Invoke-SystemInfo {
    Write-Host ""
    Write-Host "  SYSTEM INFO" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== System Info ==="

    $os     = Get-CimInstance -ClassName Win32_OperatingSystem
    $cpu    = Get-CimInstance -ClassName Win32_Processor | Select-Object -First 1
    $uptime = (Get-Date) - $os.LastBootUpTime
    $ram    = $os.TotalVisibleMemorySize * 1KB

    Write-Host ""
    Write-Host "    OS:        $($os.Caption) $($os.OSArchitecture)" -ForegroundColor Gray
    Write-Host "    Build:     $($os.BuildNumber)" -ForegroundColor Gray
    Write-Host "    CPU:       $($cpu.Name.Trim())" -ForegroundColor Gray
    Write-Host "    RAM:       $(Format-Size $ram)" -ForegroundColor Gray
    Write-Host "    Computer:  $env:COMPUTERNAME" -ForegroundColor Gray
    Write-Host "    Uptime:    $($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m" -ForegroundColor Gray
    Write-Host ""

    # Drive health
    Write-Host "  DRIVE HEALTH" -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $disks = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3"
    foreach ($disk in $disks) {
        $total  = $disk.Size
        $free   = $disk.FreeSpace
        $used   = $total - $free
        $pct    = [math]::Round(($used / $total) * 100, 1)
        $barLen = 30
        $filled = [math]::Round($pct / 100 * $barLen)
        $empty  = $barLen - $filled
        $bar    = ("█" * $filled) + ("░" * $empty)
        $color  = if ($pct -ge 90) { "Red" } elseif ($pct -ge 70) { "Yellow" } else { "Green" }

        Write-Host "    $($disk.DeviceID) [$bar] $pct% used  ($(Format-Size $free) free)" -ForegroundColor $color
        Write-Log "Drive $($disk.DeviceID): $pct% used, $(Format-Size $free) free"
    }
    Write-Host ""
}

# ── App Graveyard Scan ─────────────────────────────────────────────────────────

function Invoke-AppGraveyardScan {
    Write-Host ""
    Write-Host "  APP GRAVEYARD - Find Forgotten & Bloated Software" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== App Graveyard Scan Started ==="

    Write-Status "Scanning installed programs (this may take a moment)..." "Info"
    Write-Host ""

    $dormantDays = 90
    $now = Get-Date

    # Query 64-bit, 32-bit, and per-user uninstall registry keys
    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )

    $apps = @()
    foreach ($regPath in $regPaths) {
        Get-ItemProperty $regPath -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -and $_.EstimatedSize } |
            ForEach-Object {
                # Determine install location for last-used check
                $installDir = $_.InstallLocation
                $lastUsed   = $null

                if ($installDir -and (Test-Path $installDir)) {
                    # Use the most recent write time of any file in the folder
                    # as a proxy for "last used" (executables get touched on run)
                    try {
                        $recentFile = Get-ChildItem -Path $installDir -Recurse -Force -File -ErrorAction SilentlyContinue |
                            Sort-Object LastWriteTime -Descending | Select-Object -First 1
                        if ($recentFile) { $lastUsed = $recentFile.LastWriteTime }
                    } catch {}
                }

                # Fall back to InstallDate from registry if no folder date
                if (-not $lastUsed -and $_.InstallDate) {
                    try { $lastUsed = [DateTime]::ParseExact($_.InstallDate, "yyyyMMdd", $null) } catch {}
                }

                $apps += [PSCustomObject]@{
                    Name      = $_.DisplayName
                    Size      = [long]($_.EstimatedSize) * 1KB  # Registry stores KB
                    Version   = $_.DisplayVersion
                    Publisher = $_.Publisher
                    LastUsed  = $lastUsed
                }
            }
    }

    # Also query Store / modern apps via Get-AppxPackage
    try {
        Get-AppxPackage -ErrorAction SilentlyContinue |
            Where-Object { $_.InstallLocation -and (Test-Path $_.InstallLocation) } |
            ForEach-Object {
                $size = Get-FolderSize $_.InstallLocation
                if ($size -gt 1MB) {
                    $lastUsed = $null
                    try {
                        $recentFile = Get-ChildItem -Path $_.InstallLocation -Recurse -Force -File -ErrorAction SilentlyContinue |
                            Sort-Object LastWriteTime -Descending | Select-Object -First 1
                        if ($recentFile) { $lastUsed = $recentFile.LastWriteTime }
                    } catch {}

                    $apps += [PSCustomObject]@{
                        Name      = $_.Name.Split('.')[-1]
                        Size      = $size
                        Version   = $_.Version
                        Publisher = $_.Publisher
                        LastUsed  = $lastUsed
                    }
                }
            }
    } catch {}

    # Deduplicate by name, keep the entry with the larger size
    $apps = $apps | Group-Object Name | ForEach-Object {
        $_.Group | Sort-Object Size -Descending | Select-Object -First 1
    }

    $sorted = $apps | Sort-Object Size -Descending

    if ($sorted.Count -eq 0) {
        Write-Status "No installed programs found with size data." "Warning"
        Write-Log "=== App Graveyard Scan Finished (no results) ==="
        return
    }

    # Display table header
    Write-Host ("  {0,-4} {1,10} {2,-12} {3,-9} {4}" -f "#", "Size", "Last Used", "Status", "Application") -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $rank = 1
    $totalSize   = 0
    $dormantCount = 0

    foreach ($app in $sorted) {
        $totalSize += $app.Size
        $sizeStr = (Format-Size $app.Size).PadLeft(10)

        # Format last-used date
        if ($app.LastUsed) {
            $dateStr   = $app.LastUsed.ToString("yyyy-MM-dd")
            $daysSince = ($now - $app.LastUsed).Days
            $isDormant = $daysSince -ge $dormantDays
        } else {
            $dateStr   = "Unknown"
            $daysSince = -1
            $isDormant = $false
        }
        $dateStr = $dateStr.PadRight(12)

        # Status label
        if ($isDormant) {
            $status = "DORMANT"
            $statusColor = "Red"
            $dormantCount++
        } else {
            $status = "Active"
            $statusColor = "Green"
        }
        $statusStr = $status.PadRight(9)

        # Row color based on size
        $sizeColor = if ($app.Size -ge 1GB) { "Red" }
                     elseif ($app.Size -ge 100MB) { "Yellow" }
                     else { "White" }

        $nameStr = $app.Name
        if ($app.Version) { $nameStr += " ($($app.Version))" }

        Write-Host ("  {0,-4} " -f "$rank.") -NoNewline -ForegroundColor White
        Write-Host "$sizeStr " -NoNewline -ForegroundColor $sizeColor
        Write-Host "$dateStr " -NoNewline -ForegroundColor Gray
        Write-Host "$statusStr " -NoNewline -ForegroundColor $statusColor
        Write-Host $nameStr -ForegroundColor White

        Write-Log ("  #$rank  $(Format-Size $app.Size)  $dateStr  $status  $($app.Name)")
        $rank++

        # Show top 50 then summarize
        if ($rank -gt 50) {
            Write-Host "  ... and $($sorted.Count - 50) more programs" -ForegroundColor DarkGray
            break
        }
    }

    # Summary
    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host "  Total: $($sorted.Count) programs using ~$(Format-Size $totalSize)" -ForegroundColor Cyan
    if ($dormantCount -gt 0) {
        Write-Host "  DORMANT: $dormantCount apps not used in $dormantDays+ days" -ForegroundColor Red
    }
    Write-Host ""
    Write-Status "Size:   Red = 1GB+, Yellow = 100MB+, White = under 100MB" "Info"
    Write-Status "Status: DORMANT = not used in $dormantDays+ days (candidate for removal)" "Info"
    Write-Status "To uninstall: Settings > Apps, or run 'winget uninstall <name>'" "Info"
    Write-Log "=== App Graveyard Scan Finished ($dormantCount dormant) ==="
}

# ── Startup Programs Manager ──────────────────────────────────────────────────

function Invoke-StartupScan {
    Write-Host ""
    Write-Host "  STARTUP PROGRAMS MANAGER" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Startup Programs Manager Started ==="

    Write-Status "Scanning startup entries..." "Info"
    Write-Host ""

    # Known programs that are generally safe to disable
    $safeToDisable = @(
        "Steam", "Discord", "Spotify", "Skype", "Teams",
        "OneDrive", "Adobe", "iTunes", "Dropbox", "Slack",
        "Zoom", "Epic Games", "Google Chrome", "Microsoft Edge",
        "Opera", "Brave", "Firefox", "Cortana", "GameBar",
        "YourPhone", "Phone Link", "Xbox", "Nahimic", "Razer",
        "Logitech", "Corsair", "SteelSeries", "HyperX",
        "Java Update", "QuickTime", "CCleaner", "WinZip",
        "7-Zip", "VLC", "Telegram", "Signal", "WhatsApp",
        "Spotify", "uTorrent", "qBittorrent", "OBS",
        "Battle.net", "Origin", "GOG Galaxy"
    )

    # Known programs that should NEVER be disabled (antivirus, drivers, system)
    $neverDisable = @(
        "SecurityHealth", "Windows Security", "Windows Defender",
        "Defender", "MsMpEng", "WinDefend",
        "RealTek", "Realtek", "Audio", "Synaptics", "Touchpad",
        "Intel", "AMD", "NVIDIA", "Display", "Graphics",
        "Bluetooth", "WiFi", "Wireless", "Network",
        "ctfmon", "Windows Audio", "AudioSrv",
        "Malwarebytes", "Norton", "Avast", "AVG", "Kaspersky",
        "Bitdefender", "McAfee", "ESET", "Sophos", "Webroot",
        "TabletInput", "DWM", "Explorer", "igfx", "HDAudio"
    )

    $startupItems = [System.Collections.ArrayList]@()

    # 1. Registry Run keys
    $regKeys = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"
    )
    foreach ($key in $regKeys) {
        if (-not (Test-Path $key)) { continue }
        $props = Get-ItemProperty $key -ErrorAction SilentlyContinue
        $props.PSObject.Properties | Where-Object {
            $_.Name -notin @("PSPath","PSParentPath","PSChildName","PSDrive","PSProvider")
        } | ForEach-Object {
            $cmdRaw = $_.Value -replace '"', ''
            $cmdDisplay = $cmdRaw.Substring(0, [Math]::Min(60, $cmdRaw.Length))

            [void]$startupItems.Add([PSCustomObject]@{
                Name       = $_.Name
                Command    = $cmdDisplay
                Source     = "Registry"
                Location   = $key
                RegKey     = $key         # Full PS path for removal
                RegValue   = $_.Name      # Value name for removal
                TaskName   = $null
                FilePath   = $null
            })
        }
    }

    # 2. Startup folders
    $startupFolders = @(
        [Environment]::GetFolderPath("Startup"),
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup"
    )
    foreach ($folder in $startupFolders) {
        if (-not (Test-Path $folder)) { continue }
        Get-ChildItem -Path $folder -File -ErrorAction SilentlyContinue | ForEach-Object {
            $cmdDisplay = $_.FullName.Substring(0, [Math]::Min(60, $_.FullName.Length))

            [void]$startupItems.Add([PSCustomObject]@{
                Name       = $_.BaseName
                Command    = $cmdDisplay
                Source     = "Startup Folder"
                Location   = $folder
                RegKey     = $null
                RegValue   = $null
                TaskName   = $null
                FilePath   = $_.FullName   # Full path for removal
            })
        }
    }

    # 3. Task Scheduler logon triggers
    try {
        Get-ScheduledTask -ErrorAction SilentlyContinue |
            Where-Object { $_.State -eq 'Ready' -and $_.Triggers } |
            ForEach-Object {
                $task = $_
                $hasLogonTrigger = $task.Triggers | Where-Object {
                    $_.CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger'
                }
                if ($hasLogonTrigger) {
                    $exe = ($task.Actions | Select-Object -First 1).Execute
                    if (-not $exe) { $exe = "--" }
                    $cmdDisplay = $exe.Substring(0, [Math]::Min(60, $exe.Length))

                    [void]$startupItems.Add([PSCustomObject]@{
                        Name       = $task.TaskName
                        Command    = $cmdDisplay
                        Source     = "Scheduled Task"
                        Location   = $task.TaskPath
                        RegKey     = $null
                        RegValue   = $null
                        TaskName   = $task.TaskName   # For Disable-ScheduledTask
                        FilePath   = $null
                    })
                }
            }
    } catch {}

    if ($startupItems.Count -eq 0) {
        Write-Status "No startup programs found." "Info"
        Write-Log "=== Startup Programs Manager Finished (no results) ==="
        return
    }

    # Classify each item and build display
    $classified = [System.Collections.ArrayList]@()
    $num = 1

    foreach ($item in $startupItems | Sort-Object Name) {
        $isSafe      = $false
        $isProtected = $false

        foreach ($pattern in $safeToDisable) {
            if ($item.Name -match [Regex]::Escape($pattern)) { $isSafe = $true; break }
        }
        if (-not $isSafe) {
            foreach ($pattern in $neverDisable) {
                if ($item.Name -match [Regex]::Escape($pattern) -or
                    $item.Command -match [Regex]::Escape($pattern)) {
                    $isProtected = $true; break
                }
            }
        }

        if ($isSafe) {
            $verdict = "SAFE"
            $verdictColor = "Yellow"
        } elseif ($isProtected) {
            $verdict = "KEEP"
            $verdictColor = "Green"
        } else {
            $verdict = "UNKNOWN"
            $verdictColor = "Gray"
        }

        [void]$classified.Add([PSCustomObject]@{
            Num          = $num
            Item         = $item
            Verdict      = $verdict
            VerdictColor = $verdictColor
            IsProtected  = $isProtected
        })
        $num++
    }

    # Display the numbered table
    $locHeader = "Registry / Location"
    Write-Host ("  {0,-4} {1,-7} {2,-26} {3,-15} {4}" -f "#", "Verdict", "Program", "Source", $locHeader) -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $safeCount = 0; $keepCount = 0; $unknownCount = 0

    foreach ($c in $classified) {
        switch ($c.Verdict) {
            "SAFE"    { $safeCount++ }
            "KEEP"    { $keepCount++ }
            "UNKNOWN" { $unknownCount++ }
        }

        $numStr     = "$($c.Num).".PadRight(4)
        $verdictStr = $c.Verdict.PadRight(7)
        $nameStr    = $c.Item.Name.PadRight(26).Substring(0, 26)
        $srcStr     = $c.Item.Source.PadRight(15).Substring(0, 15)

        # Show registry path or file path shortened
        $locStr = $c.Item.Location -replace 'HKLM:\\SOFTWARE\\', 'HKLM\..\' `
                                   -replace 'HKCU:\\SOFTWARE\\', 'HKCU\..\' `
                                   -replace 'Microsoft\\Windows\\CurrentVersion\\', ''

        Write-Host "  $numStr " -NoNewline -ForegroundColor White
        Write-Host "$verdictStr " -NoNewline -ForegroundColor $c.VerdictColor
        Write-Host "$nameStr " -NoNewline -ForegroundColor White
        Write-Host "$srcStr " -NoNewline -ForegroundColor DarkGray
        Write-Host $locStr -ForegroundColor DarkGray

        Write-Log "Startup #$($c.Num): $($c.Item.Name) | $($c.Item.Source) | $($c.Verdict)"
    }

    # Summary
    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host "  Total: $($classified.Count) startup items" -ForegroundColor Cyan
    Write-Host "    SAFE to disable: $safeCount" -ForegroundColor Yellow
    Write-Host "    KEEP (protected): $keepCount" -ForegroundColor Green
    Write-Host "    UNKNOWN (research first): $unknownCount" -ForegroundColor Gray

    # Interactive disable loop
    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host "  Type a number to disable that startup entry, or press Enter to go back." -ForegroundColor White
    Write-Host ""

    while ($true) {
        $input = Read-Host "  Disable entry #"
        if ([string]::IsNullOrWhiteSpace($input)) { break }

        $pick = 0
        if (-not [int]::TryParse($input, [ref]$pick)) {
            Write-Status "Enter a valid number, or press Enter to go back." "Warning"
            continue
        }

        $target = $classified | Where-Object { $_.Num -eq $pick }
        if (-not $target) {
            Write-Status "No entry #$pick. Valid range: 1-$($classified.Count)" "Warning"
            continue
        }

        # Refuse to disable protected (KEEP) items
        if ($target.IsProtected) {
            Write-Status "BLOCKED: '$($target.Item.Name)' is a protected system component." "Error"
            Write-Status "Antivirus, drivers, and system services cannot be disabled here." "Warning"
            continue
        }

        # Confirm before disabling
        Write-Host ""
        Write-Host "  About to disable: $($target.Item.Name)" -ForegroundColor Yellow
        Write-Host "    Source:  $($target.Item.Source)" -ForegroundColor Gray
        Write-Host "    Command: $($target.Item.Command)" -ForegroundColor Gray
        $confirm = Read-Host "  Are you sure? (Y/N)"
        if ($confirm -notmatch '^[Yy]') {
            Write-Status "Skipped." "Info"
            continue
        }

        # Perform the disable based on source type
        $success = $false
        $item = $target.Item

        if ($item.Source -eq "Registry" -and $item.RegKey) {
            try {
                Remove-ItemProperty -Path $item.RegKey -Name $item.RegValue -Force -ErrorAction Stop
                $success = $true
            } catch {
                Write-Status "Failed to remove registry entry: $_" "Error"
            }
        }
        elseif ($item.Source -eq "Startup Folder" -and $item.FilePath) {
            # Move to a .disabled subfolder (non-destructive)
            $disabledDir = Join-Path (Split-Path $item.FilePath) "_CleanOS_Disabled"
            if (-not (Test-Path $disabledDir)) {
                New-Item -ItemType Directory -Path $disabledDir -Force | Out-Null
            }
            try {
                Move-Item -Path $item.FilePath -Destination $disabledDir -Force -ErrorAction Stop
                $success = $true
            } catch {
                Write-Status "Failed to move startup file: $_" "Error"
            }
        }
        elseif ($item.Source -eq "Scheduled Task" -and $item.TaskName) {
            try {
                Disable-ScheduledTask -TaskName $item.TaskName -ErrorAction Stop | Out-Null
                $success = $true
            } catch {
                Write-Status "Failed to disable scheduled task: $_" "Error"
            }
        }
        else {
            Write-Status "Cannot determine how to disable this entry." "Error"
        }

        if ($success) {
            Write-Status "Disabled: $($item.Name) (will no longer run at startup)" "Success"
            Write-Log "DISABLED startup: $($item.Name) | $($item.Source) | $($item.Location)"
        }

        Write-Host ""
    }

    Write-Log "=== Startup Programs Manager Finished ==="
}

# ── Schedule Weekly Clean ─────────────────────────────────────────────────────

function Invoke-ScheduleWeeklyClean {
    Write-Host ""
    Write-Host "  SCHEDULE WEEKLY CLEAN" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Schedule Weekly Clean ==="

    $taskName = "CleanOS Weekly Clean"
    $scriptPath = $PSCommandPath
    if (-not $scriptPath) { $scriptPath = $MyInvocation.ScriptName }

    # Check if task already exists
    $existingTask = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue

    if ($existingTask) {
        Write-Status "Scheduled task '$taskName' already exists." "Info"
        Write-Host ""
        Write-Host "    Status:  $($existingTask.State)" -ForegroundColor Gray
        Write-Host "    Next run: " -NoNewline -ForegroundColor Gray
        try {
            $taskInfo = Get-ScheduledTaskInfo -TaskName $taskName -ErrorAction SilentlyContinue
            if ($taskInfo.NextRunTime) {
                Write-Host "$($taskInfo.NextRunTime)" -ForegroundColor Cyan
            } else {
                Write-Host "Not scheduled" -ForegroundColor Yellow
            }
            if ($taskInfo.LastRunTime -and $taskInfo.LastRunTime.Year -gt 1999) {
                Write-Host "    Last run: $($taskInfo.LastRunTime)" -ForegroundColor Gray
            }
        } catch {
            Write-Host "Unknown" -ForegroundColor Gray
        }
        Write-Host ""

        $answer = Read-Host "  Remove and recreate it? (Y/n)"
        if ($answer -match '^[Nn]') {
            Write-Status "Keeping existing schedule." "Info"
            return
        }
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
        Write-Status "Removed existing task." "Info"
    }

    # Build the scheduled task
    Write-Status "Creating scheduled task..." "Info"

    $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument @"
-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$scriptPath" -Silent
"@

    # Every Sunday at 9:00 AM
    $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 9:00AM

    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" `
        -RunLevel Highest -LogonType S4U

    $settings = New-ScheduledTaskSettingsSet `
        -AllowStartIfOnBatteries `
        -DontStopIfGoingOnBatteries `
        -StartWhenAvailable `
        -RunOnlyIfNetworkAvailable:$false `
        -ExecutionTimeLimit (New-TimeSpan -Minutes 30)

    try {
        Register-ScheduledTask `
            -TaskName $taskName `
            -Action $action `
            -Trigger $trigger `
            -Principal $principal `
            -Settings $settings `
            -Description "CleanOS automatic Quick Clean - runs every Sunday at 9 AM." `
            -ErrorAction Stop | Out-Null

        Write-Host ""
        Write-Status "Scheduled task created successfully!" "Success"
        Write-Host ""
        Write-Host "    Task:     $taskName" -ForegroundColor Gray
        Write-Host "    Schedule: Every Sunday at 9:00 AM" -ForegroundColor Gray
        Write-Host "    Action:   Quick Clean (silent mode)" -ForegroundColor Gray
        Write-Host "    Script:   $scriptPath" -ForegroundColor Gray
        Write-Host ""
        Write-Status "The task runs silently in the background. Check CleanOS_log.txt for results." "Info"

        Write-Log "Scheduled task '$taskName' created: Sunday 9AM, silent Quick Clean."
    } catch {
        Write-Status "Failed to create scheduled task: $_" "Error"
        Write-Log "Failed to create scheduled task: $_"
    }

    Write-Log "=== Schedule Weekly Clean Finished ==="
}

# ── Main Menu ──────────────────────────────────────────────────────────────────

function Show-Menu {
    Write-Host "  Choose an option:" -ForegroundColor White
    Write-Host ""
    Write-Host "  ── Clean ─────────────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "    1.  Quick Clean         " -NoNewline -ForegroundColor Green
    Write-Host "Temp files, browser cache, recycle bin" -ForegroundColor Gray
    Write-Host "    2.  Developer Clean     " -NoNewline -ForegroundColor Green
    Write-Host "npm, pip, NuGet, Gradle, Docker prune" -ForegroundColor Gray
    Write-Host "  ── Analyze ───────────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "    3.  Deep Scan           " -NoNewline -ForegroundColor Yellow
    Write-Host "Top 20 folders eating disk space" -ForegroundColor Gray
    Write-Host "    4.  Full Report         " -NoNewline -ForegroundColor Cyan
    Write-Host "Disk usage overview and reclaimable space" -ForegroundColor Gray
    Write-Host "    5.  System Info         " -NoNewline -ForegroundColor Cyan
    Write-Host "OS version, uptime, drive health" -ForegroundColor Gray
    Write-Host "  ── Manage ────────────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "    6.  App Graveyard       " -NoNewline -ForegroundColor Magenta
    Write-Host "Installed apps by size, find dormant software" -ForegroundColor Gray
    Write-Host "    7.  Startup Manager     " -NoNewline -ForegroundColor Magenta
    Write-Host "View and disable startup programs" -ForegroundColor Gray
    Write-Host "    8.  Schedule Weekly     " -NoNewline -ForegroundColor DarkCyan
    Write-Host "Auto Quick Clean every Sunday at 9 AM" -ForegroundColor Gray
    Write-Host "  ──────────────────────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "    9.  Exit" -ForegroundColor DarkGray
    Write-Host ""
}

function Start-CleanOS {
    # Silent mode: run Quick Clean with no UI (for scheduled task)
    if ($Silent) {
        Write-Log "=== CleanOS v$Script:Version started (silent mode) ==="
        Invoke-QuickClean
        Write-Log "=== CleanOS silent run finished ==="
        return
    }

    Show-Banner
    Assert-Administrator
    Write-Log "=== CleanOS v$Script:Version started ==="
    Invoke-UpdateCheck
    Write-Host ""

    while ($true) {
        Show-Menu
        $choice = Read-Host "  Enter choice (1-9)"
        Write-Host ""

        switch ($choice) {
            "1" { Invoke-QuickClean }
            "2" { Invoke-DevClean }
            "3" { Invoke-DeepScan }
            "4" { Invoke-FullReport }
            "5" { Invoke-SystemInfo }
            "6" { Invoke-AppGraveyardScan }
            "7" { Invoke-StartupScan }
            "8" { Invoke-ScheduleWeeklyClean }
            "9" {
                Write-Status "Thanks for using CleanOS. Stay clean!" "Success"
                Write-Log "=== CleanOS exited ==="
                Write-Host ""
                return
            }
            default {
                Write-Status "Invalid choice. Enter a number 1-9." "Warning"
            }
        }

        Write-Host ""
        Write-Host "  $Script:Separator" -ForegroundColor DarkGray
        Write-Host ""
    }
}

# ── Entry Point ────────────────────────────────────────────────────────────────

Start-CleanOS
