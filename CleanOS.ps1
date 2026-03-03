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

    $apiUrl = "https://api.github.com/repos/$Script:RepoOwner/$Script:RepoName/releases/latest"
    try {
        $release = Invoke-RestMethod -Uri $apiUrl -UseBasicParsing -TimeoutSec 10
    } catch {
        Write-Status "Could not reach GitHub (offline or rate-limited). Skipping update check." "Warning"
        return
    }

    # Parse remote version from tag (strip leading "v" if present)
    $remoteTag = $release.tag_name -replace '^v', ''
    try {
        $remoteVer = [Version]$remoteTag
        $localVer  = [Version]$Script:Version
    } catch {
        Write-Status "Could not parse version info. Skipping." "Warning"
        return
    }

    if ($remoteVer -le $localVer) {
        Write-Status "You are running the latest version (v$Script:Version)." "Success"
        return
    }

    Write-Host ""
    Write-Host "  A new version is available!" -ForegroundColor Yellow
    Write-Host "    Current: v$Script:Version" -ForegroundColor Gray
    Write-Host "    Latest:  v$remoteTag" -ForegroundColor Green
    Write-Host ""

    # Show release notes if available
    if ($release.body) {
        $notes = ($release.body -split "`n" | Select-Object -First 5) -join "`n"
        Write-Host "  Release notes:" -ForegroundColor White
        Write-Host "  $notes" -ForegroundColor Gray
        Write-Host ""
    }

    $answer = Read-Host "  Update now? (Y/n)"
    if ($answer -match '^[Nn]') {
        Write-Status "Update skipped." "Info"
        return
    }

    # Download the new version
    $rawUrl = "https://raw.githubusercontent.com/$Script:RepoOwner/$Script:RepoName/main/CleanOS.ps1"
    $scriptPath = $PSCommandPath
    if (-not $scriptPath) { $scriptPath = $MyInvocation.ScriptName }
    $backupPath = "$scriptPath.bak"

    try {
        Write-Status "Downloading v$remoteTag..." "Info"

        # Backup current script
        Copy-Item -Path $scriptPath -Destination $backupPath -Force
        Write-Status "Backup saved to $backupPath" "Info"

        # Download new version
        Invoke-WebRequest -Uri $rawUrl -OutFile $scriptPath -UseBasicParsing -TimeoutSec 30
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
        # Restore backup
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

# ── App Graveyard Scan ─────────────────────────────────────────────────────────

function Invoke-AppGraveyardScan {
    Write-Host ""
    Write-Host "  APP GRAVEYARD - Installed Programs by Size" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== App Graveyard Scan Started ==="

    Write-Status "Scanning installed programs (this may take a moment)..." "Info"
    Write-Host ""

    # Query both 64-bit and 32-bit uninstall registry keys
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
                $apps += [PSCustomObject]@{
                    Name    = $_.DisplayName
                    Size    = [long]($_.EstimatedSize) * 1KB  # Registry stores KB
                    Version = $_.DisplayVersion
                    Publisher = $_.Publisher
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
                    $apps += [PSCustomObject]@{
                        Name    = $_.Name.Split('.')[-1]
                        Size    = $size
                        Version = $_.Version
                        Publisher = $_.Publisher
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

    # Display header
    Write-Host ("  {0,-4} {1,12}  {2}" -f "Rank", "Size", "Application") -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $rank = 1
    $totalSize = 0
    foreach ($app in $sorted) {
        $totalSize += $app.Size
        $sizeStr = (Format-Size $app.Size).PadLeft(12)
        $color = if ($app.Size -ge 1GB) { "Red" }
                 elseif ($app.Size -ge 100MB) { "Yellow" }
                 else { "White" }

        $line = "  {0,-4} {1}  {2}" -f "$rank.", $sizeStr, $app.Name
        if ($app.Version) { $line += " ($($app.Version))" }
        Write-Host $line -ForegroundColor $color
        Write-Log ("  #$rank  $(Format-Size $app.Size)  $($app.Name)")

        $rank++
        if ($rank -gt 40) {
            Write-Host "  ... and $($sorted.Count - 40) more programs" -ForegroundColor DarkGray
            break
        }
    }

    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host "  Total installed: $($sorted.Count) programs using ~$(Format-Size $totalSize)" -ForegroundColor Cyan
    Write-Host ""
    Write-Status "Color key: Red = 1GB+, Yellow = 100MB+, White = under 100MB" "Info"
    Write-Status "To uninstall: Settings > Apps > Installed apps, or use 'winget uninstall <name>'" "Info"
    Write-Log "=== App Graveyard Scan Finished ==="
}

# ── Startup Programs ──────────────────────────────────────────────────────────

function Invoke-StartupScan {
    Write-Host ""
    Write-Host "  STARTUP PROGRAMS" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Startup Programs Scan Started ==="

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
        "7-Zip", "VLC", "Telegram", "Signal", "WhatsApp"
    )

    # Known programs that should NOT be disabled
    $essential = @(
        "SecurityHealth", "Windows Security", "Windows Defender",
        "RealTek", "Realtek", "Audio", "Synaptics", "Touchpad",
        "Intel", "AMD", "NVIDIA", "Display", "Graphics",
        "Bluetooth", "WiFi", "Wireless", "Network",
        "ctfmon", "SecurityHealth", "Windows Audio"
    )

    $startupItems = @()

    # 1. Registry: HKLM Run keys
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
            $startupItems += [PSCustomObject]@{
                Name     = $_.Name
                Command  = ($_.Value -replace '"', '').Substring(0, [Math]::Min(80, ($_.Value -replace '"', '').Length))
                Source   = "Registry"
                Location = $key -replace 'HKLM:\\', 'HKLM\' -replace 'HKCU:\\', 'HKCU\'
            }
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
            $startupItems += [PSCustomObject]@{
                Name     = $_.BaseName
                Command  = $_.FullName.Substring(0, [Math]::Min(80, $_.FullName.Length))
                Source   = "Startup Folder"
                Location = $folder
            }
        }
    }

    # 3. Task Scheduler (startup-triggered tasks)
    try {
        Get-ScheduledTask -ErrorAction SilentlyContinue |
            Where-Object { $_.State -eq 'Ready' -and $_.Triggers } |
            ForEach-Object {
                $hasLogonTrigger = $_.Triggers | Where-Object { $_.CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger' }
                if ($hasLogonTrigger) {
                    $startupItems += [PSCustomObject]@{
                        Name     = $_.TaskName
                        Command  = ($_.Actions | Select-Object -First 1).Execute
                        Source   = "Task Scheduler"
                        Location = $_.TaskPath
                    }
                }
            }
    } catch {}

    if ($startupItems.Count -eq 0) {
        Write-Status "No startup programs found." "Info"
        Write-Log "=== Startup Programs Scan Finished (no results) ==="
        return
    }

    # Classify each item
    Write-Host ("  {0,-30} {1,-16} {2,-10} {3}" -f "Program", "Source", "Verdict", "Command") -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $safeCount = 0
    $essentialCount = 0
    $unknownCount = 0

    foreach ($item in $startupItems | Sort-Object Name) {
        $isSafe = $false
        $isEssential = $false

        foreach ($pattern in $safeToDisable) {
            if ($item.Name -match [Regex]::Escape($pattern)) { $isSafe = $true; break }
        }
        if (-not $isSafe) {
            foreach ($pattern in $essential) {
                if ($item.Name -match [Regex]::Escape($pattern) -or $item.Command -match [Regex]::Escape($pattern)) {
                    $isEssential = $true; break
                }
            }
        }

        if ($isSafe) {
            $verdict = "SAFE"
            $color = "Yellow"
            $safeCount++
        } elseif ($isEssential) {
            $verdict = "KEEP"
            $color = "Green"
            $essentialCount++
        } else {
            $verdict = "UNKNOWN"
            $color = "Gray"
            $unknownCount++
        }

        $nameStr = $item.Name.PadRight(30).Substring(0, 30)
        $srcStr  = $item.Source.PadRight(16).Substring(0, 16)
        $cmdStr  = if ($item.Command) { $item.Command } else { "--" }
        if ($cmdStr.Length -gt 40) { $cmdStr = $cmdStr.Substring(0, 37) + "..." }

        Write-Host ("  {0} {1} " -f $nameStr, $srcStr) -NoNewline -ForegroundColor White
        Write-Host ("{0,-10} " -f $verdict) -NoNewline -ForegroundColor $color
        Write-Host $cmdStr -ForegroundColor DarkGray

        Write-Log "Startup: $($item.Name) | $($item.Source) | $verdict"
    }

    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host "  Total: $($startupItems.Count) startup items" -ForegroundColor Cyan
    Write-Host "    SAFE to disable: $safeCount" -ForegroundColor Yellow
    Write-Host "    KEEP (essential): $essentialCount" -ForegroundColor Green
    Write-Host "    UNKNOWN (research before disabling): $unknownCount" -ForegroundColor Gray
    Write-Host ""
    Write-Status "To disable: Task Manager > Startup tab, or run 'msconfig'" "Info"
    Write-Status "KEEP items are drivers/security — disabling them may cause issues." "Warning"
    Write-Log "=== Startup Programs Scan Finished ==="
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
    Write-Host "    1.  Quick Clean         " -NoNewline -ForegroundColor Green
    Write-Host "Temp files, browser cache, recycle bin" -ForegroundColor Gray
    Write-Host "    2.  Developer Clean     " -NoNewline -ForegroundColor Green
    Write-Host "npm, pip, NuGet, Gradle, Docker prune" -ForegroundColor Gray
    Write-Host "    3.  Deep Scan           " -NoNewline -ForegroundColor Yellow
    Write-Host "Show top 20 folders eating disk space" -ForegroundColor Gray
    Write-Host "    4.  Full Report         " -NoNewline -ForegroundColor Cyan
    Write-Host "Disk usage overview and reclaimable space" -ForegroundColor Gray
    Write-Host "    5.  App Graveyard       " -NoNewline -ForegroundColor Magenta
    Write-Host "Installed apps sorted by size" -ForegroundColor Gray
    Write-Host "    6.  Startup Programs    " -NoNewline -ForegroundColor Magenta
    Write-Host "What runs at boot and what's safe to disable" -ForegroundColor Gray
    Write-Host "    7.  Schedule Weekly     " -NoNewline -ForegroundColor DarkCyan
    Write-Host "Auto Quick Clean every Sunday at 9 AM" -ForegroundColor Gray
    Write-Host "    8.  Exit" -ForegroundColor DarkGray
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
        $choice = Read-Host "  Enter choice (1-8)"
        Write-Host ""

        switch ($choice) {
            "1" { Invoke-QuickClean }
            "2" { Invoke-DevClean }
            "3" { Invoke-DeepScan }
            "4" { Invoke-FullReport }
            "5" { Invoke-AppGraveyardScan }
            "6" { Invoke-StartupScan }
            "7" { Invoke-ScheduleWeeklyClean }
            "8" {
                Write-Status "Thanks for using CleanOS. Stay clean!" "Success"
                Write-Log "=== CleanOS exited ==="
                Write-Host ""
                return
            }
            default {
                Write-Status "Invalid choice. Enter a number 1-8." "Warning"
            }
        }

        Write-Host ""
        Write-Host "  $Script:Separator" -ForegroundColor DarkGray
        Write-Host ""
    }
}

# ── Entry Point ────────────────────────────────────────────────────────────────

Start-CleanOS
