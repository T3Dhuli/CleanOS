<#
.SYNOPSIS
    CleanOS - Windows System Cleaner
.DESCRIPTION
    A safe, interactive system cleaner for Windows. Removes temp files,
    browser caches, developer caches, and provides disk usage reports.
.NOTES
    Version: 1.0.0
    License: MIT
    Repository: https://github.com/YourUsername/CleanOS
#>

#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'SilentlyContinue'

# ── Configuration ──────────────────────────────────────────────────────────────

$Script:Version   = "1.0.0"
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

# ── Main Menu ──────────────────────────────────────────────────────────────────

function Show-Menu {
    Write-Host "  Choose an option:" -ForegroundColor White
    Write-Host ""
    Write-Host "    1.  Quick Clean       " -NoNewline -ForegroundColor Green
    Write-Host "Temp files, browser cache, recycle bin" -ForegroundColor Gray
    Write-Host "    2.  Developer Clean   " -NoNewline -ForegroundColor Green
    Write-Host "npm, pip, NuGet, Gradle, Docker prune" -ForegroundColor Gray
    Write-Host "    3.  Deep Scan         " -NoNewline -ForegroundColor Yellow
    Write-Host "Show top 20 folders eating disk space" -ForegroundColor Gray
    Write-Host "    4.  Full Report       " -NoNewline -ForegroundColor Cyan
    Write-Host "Disk usage overview and reclaimable space" -ForegroundColor Gray
    Write-Host "    5.  Exit" -ForegroundColor DarkGray
    Write-Host ""
}

function Start-CleanOS {
    Show-Banner
    Assert-Administrator
    Write-Log "=== CleanOS v$Script:Version started ==="
    Write-Host ""

    while ($true) {
        Show-Menu
        $choice = Read-Host "  Enter choice (1-5)"
        Write-Host ""

        switch ($choice) {
            "1" { Invoke-QuickClean }
            "2" { Invoke-DevClean }
            "3" { Invoke-DeepScan }
            "4" { Invoke-FullReport }
            "5" {
                Write-Status "Thanks for using CleanOS. Stay clean!" "Success"
                Write-Log "=== CleanOS exited ==="
                Write-Host ""
                return
            }
            default {
                Write-Status "Invalid choice. Enter a number 1-5." "Warning"
            }
        }

        Write-Host ""
        Write-Host "  $Script:Separator" -ForegroundColor DarkGray
        Write-Host ""
    }
}

# ── Entry Point ────────────────────────────────────────────────────────────────

Start-CleanOS
