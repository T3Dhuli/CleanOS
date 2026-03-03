<#
.SYNOPSIS
    CleanOS - Windows System Cleaner
.DESCRIPTION
    A safe, interactive system cleaner for Windows. Removes temp files,
    browser caches, developer caches, and provides disk usage reports.
.PARAMETER Silent
    Run Quick Clean silently (no menu). Used by the scheduled task.
.NOTES
    Version: 3.0.0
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

$Script:Version   = "3.0.0"
$Script:RepoOwner = "YourUsername"
$Script:RepoName  = "CleanOS"
$Script:LogFile   = Join-Path $PSScriptRoot "CleanOS_log.txt"
$Script:DataFile  = Join-Path $PSScriptRoot "CleanOS_data.json"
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
    $vol = Get-CimInstance -ClassName Win32_LogicalDisk |
        Where-Object { $_.DeviceID -eq $env:SystemDrive }
    return $vol.FreeSpace
}

# ── Data Persistence ──────────────────────────────────────────────────────────
# CleanOS_data.json stores learning data across runs (dormant app history, etc.)

function Get-CleanOSData {
    if (Test-Path $Script:DataFile) {
        try {
            $json = Get-Content $Script:DataFile -Raw -ErrorAction Stop
            $data = $json | ConvertFrom-Json
            # Ensure v3.0 fields exist on older data files
            if (-not $data.PSObject.Properties['profiles'])       { $data | Add-Member -NotePropertyName profiles -NotePropertyValue @() }
            if (-not $data.PSObject.Properties['telegramToken'])  { $data | Add-Member -NotePropertyName telegramToken -NotePropertyValue "" }
            if (-not $data.PSObject.Properties['telegramChatId']) { $data | Add-Member -NotePropertyName telegramChatId -NotePropertyValue "" }
            return $data
        } catch {
            Write-Log "Warning: Could not read data file, starting fresh."
        }
    }
    # Return default structure
    return [PSCustomObject]@{
        scanHistory    = @()
        totalRuns      = 0
        lastCleanDate  = $null
        profiles       = @()     # v3.0: named cleanup profiles
        telegramToken  = ""      # v3.0: XOR-encrypted bot token
        telegramChatId = ""      # v3.0: XOR-encrypted chat ID
    }
}

function Save-CleanOSData {
    param($Data)
    try {
        $Data | ConvertTo-Json -Depth 10 | Out-File -FilePath $Script:DataFile -Encoding utf8 -Force
    } catch {
        Write-Log "Warning: Could not save data file: $_"
    }
}

# ── Crypto / Telegram / HTML Helpers ──────────────────────────────────────────

$Script:XorKey = "CleanOS-$env:COMPUTERNAME"   # Machine-specific XOR key

function Protect-String {
    param([string]$Plain)
    $keyBytes = [Text.Encoding]::UTF8.GetBytes($Script:XorKey)
    $plainBytes = [Text.Encoding]::UTF8.GetBytes($Plain)
    $out = [byte[]]::new($plainBytes.Length)
    for ($i = 0; $i -lt $plainBytes.Length; $i++) {
        $out[$i] = $plainBytes[$i] -bxor $keyBytes[$i % $keyBytes.Length]
    }
    return [Convert]::ToBase64String($out)
}

function Unprotect-String {
    param([string]$Cipher)
    if (-not $Cipher) { return "" }
    try {
        $keyBytes = [Text.Encoding]::UTF8.GetBytes($Script:XorKey)
        $cipherBytes = [Convert]::FromBase64String($Cipher)
        $out = [byte[]]::new($cipherBytes.Length)
        for ($i = 0; $i -lt $cipherBytes.Length; $i++) {
            $out[$i] = $cipherBytes[$i] -bxor $keyBytes[$i % $keyBytes.Length]
        }
        return [Text.Encoding]::UTF8.GetString($out)
    } catch { return "" }
}

function Send-TelegramMessage {
    param([string]$Message)
    $data = Get-CleanOSData
    $token  = Unprotect-String $data.telegramToken
    $chatId = Unprotect-String $data.telegramChatId
    if (-not $token -or -not $chatId) { return $false }

    $apiUrl = "https://api.telegram.org/bot$token/sendMessage"
    try {
        $body = @{ chat_id = $chatId; text = $Message; parse_mode = "HTML" }
        Invoke-RestMethod -Uri $apiUrl -Method Post -Body $body -TimeoutSec 10 | Out-Null
        return $true
    } catch {
        Write-Log "Telegram send failed: $_"
        return $false
    }
}

function Invoke-TelegramOffer {
    param([string]$Summary)
    $data = Get-CleanOSData
    if (-not $data.telegramToken) { return }   # Not configured

    Write-Host ""
    $answer = Read-Host "  Send summary to Telegram? (Y/N)"
    if ($answer -notmatch '^[Yy]') { return }

    $msg = "<b>CleanOS Report</b>`n"
    $msg += "Host: <code>$env:COMPUTERNAME</code>`n"
    $msg += "Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm')`n`n"
    $msg += $Summary

    if (Send-TelegramMessage $msg) {
        Write-Status "Sent to Telegram." "Success"
    } else {
        Write-Status "Telegram send failed. Check your token/chat ID in option 15." "Error"
    }
}

function Export-HtmlReport {
    param([string]$Title, [string]$BodyHtml)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $fileName  = "CleanOS_Report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    $filePath  = Join-Path $PSScriptRoot $fileName

    $html = @"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<title>CleanOS — $Title</title>
<style>
  body { font-family: 'Segoe UI', Tahoma, sans-serif; background: #0d1117; color: #c9d1d9; max-width: 800px; margin: 40px auto; padding: 0 20px; }
  h1 { color: #58a6ff; border-bottom: 1px solid #30363d; padding-bottom: 12px; }
  h2 { color: #79c0ff; margin-top: 30px; }
  table { width: 100%; border-collapse: collapse; margin: 16px 0; }
  th { text-align: left; padding: 8px 12px; background: #161b22; color: #58a6ff; border-bottom: 2px solid #30363d; }
  td { padding: 8px 12px; border-bottom: 1px solid #21262d; }
  tr:hover td { background: #161b22; }
  .good { color: #3fb950; } .warn { color: #d29922; } .bad { color: #f85149; }
  .bar-bg { background: #21262d; border-radius: 4px; height: 18px; width: 200px; display: inline-block; }
  .bar-fg { border-radius: 4px; height: 18px; display: inline-block; }
  .footer { margin-top: 40px; padding-top: 12px; border-top: 1px solid #30363d; color: #484f58; font-size: 0.85em; }
  code { background: #161b22; padding: 2px 6px; border-radius: 3px; }
</style>
</head>
<body>
<h1>CleanOS — $Title</h1>
<p>Generated: $timestamp &nbsp; | &nbsp; Computer: <code>$env:COMPUTERNAME</code></p>
$BodyHtml
<div class="footer">Generated by CleanOS v$Script:Version</div>
</body>
</html>
"@

    try {
        [System.IO.File]::WriteAllText($filePath, $html)
        Write-Status "Report saved: $filePath" "Success"
        Start-Process $filePath   # Open in default browser
        Write-Log "HTML report exported: $filePath"
    } catch {
        Write-Status "Could not save report: $_" "Error"
    }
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

    # Offer Telegram notification (skip in silent mode)
    if (-not $Silent) {
        $freedStr = if ($freed -gt 0) { Format-Size $freed } else { "minimal" }
        Invoke-TelegramOffer "Quick Clean on $env:COMPUTERNAME — freed $freedStr"
    }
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
    $freePctRaw = 0
    foreach ($disk in $disks) {
        $total = $disk.Size
        $free  = $disk.FreeSpace
        $used  = $total - $free
        $pct   = [math]::Round(($used / $total) * 100, 1)
        if ($disk.DeviceID -eq $env:SystemDrive) { $freePctRaw = [math]::Round(100 - $pct, 1) }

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

    # Offer HTML export
    Write-Host ""
    $export = Read-Host "  Export as HTML report? (Y/N)"
    if ($export -match '^[Yy]') {
        $body = "<h2>Disk Overview</h2><table><tr><th>Drive</th><th>Total</th><th>Used</th><th>Free</th><th>Usage</th></tr>"
        foreach ($disk in $disks) {
            $t = $disk.Size; $f = $disk.FreeSpace; $u = $t - $f
            $p = [math]::Round(($u / $t) * 100, 1)
            $cls = if ($p -ge 90) { "bad" } elseif ($p -ge 70) { "warn" } else { "good" }
            $body += "<tr><td>$($disk.DeviceID)</td><td>$(Format-Size $t)</td><td class='$cls'>$(Format-Size $u) ($p%)</td><td>$(Format-Size $f)</td>"
            $body += "<td><div class='bar-bg'><div class='bar-fg $cls' style='width:$([math]::Round($p * 2))px'></div></div></td></tr>"
        }
        $body += "</table>"
        $body += "<h2>Reclaimable Space</h2><table><tr><th>Category</th><th>Size</th></tr>"
        foreach ($name in $categories.Keys) {
            $s = Get-FolderSize $categories[$name]
            if ($s -gt 0) { $body += "<tr><td>$name</td><td class='warn'>$(Format-Size $s)</td></tr>" }
            else { $body += "<tr><td>$name</td><td style='color:#484f58'>clean</td></tr>" }
        }
        $body += "<tr style='font-weight:bold'><td>TOTAL RECLAIMABLE</td><td class='good'>$(Format-Size $grandTotal)</td></tr></table>"
        $body += "<h2>System Info</h2><table>"
        $body += "<tr><td>OS</td><td>$($os.Caption) $($os.OSArchitecture)</td></tr>"
        $body += "<tr><td>Build</td><td>$($os.BuildNumber)</td></tr>"
        $body += "<tr><td>Uptime</td><td>$($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m</td></tr>"
        $body += "<tr><td>Computer</td><td>$env:COMPUTERNAME</td></tr></table>"
        Export-HtmlReport "Full Report" $body
    }

    # Offer Telegram
    Invoke-TelegramOffer "Full Report on $env:COMPUTERNAME`nDisk: $freePctRaw% free`nReclaimable: $(Format-Size $grandTotal)"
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

# ── Smart Insights (Learning System) ──────────────────────────────────────────

function Invoke-SmartInsights {
    Write-Host ""
    Write-Host "  SMART INSIGHTS - Apps You Never Use" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Smart Insights Started ==="

    $data = Get-CleanOSData
    $dormantDays = 90
    $now = Get-Date

    # Scan current dormant apps (reuse logic from App Graveyard)
    Write-Status "Scanning installed programs..." "Info"

    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )

    $currentDormant = @()
    foreach ($regPath in $regPaths) {
        Get-ItemProperty $regPath -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -and $_.EstimatedSize } |
            ForEach-Object {
                $installDir = $_.InstallLocation
                $lastUsed   = $null
                $daysSince  = -1

                if ($installDir -and (Test-Path $installDir)) {
                    try {
                        $recentFile = Get-ChildItem -Path $installDir -Recurse -Force -File -ErrorAction SilentlyContinue |
                            Sort-Object LastWriteTime -Descending | Select-Object -First 1
                        if ($recentFile) {
                            $lastUsed  = $recentFile.LastWriteTime
                            $daysSince = ($now - $lastUsed).Days
                        }
                    } catch {}
                }
                if (-not $lastUsed -and $_.InstallDate) {
                    try {
                        $lastUsed  = [DateTime]::ParseExact($_.InstallDate, "yyyyMMdd", $null)
                        $daysSince = ($now - $lastUsed).Days
                    } catch {}
                }

                if ($daysSince -ge $dormantDays) {
                    $currentDormant += $_.DisplayName
                }
            }
    }

    # Record this scan in history
    $scanEntry = [PSCustomObject]@{
        date        = $now.ToString("yyyy-MM-dd HH:mm:ss")
        dormantApps = $currentDormant
    }

    # Append to history, keep last 20 scans
    $history = [System.Collections.ArrayList]@()
    if ($data.scanHistory) {
        foreach ($entry in $data.scanHistory) { [void]$history.Add($entry) }
    }
    [void]$history.Add($scanEntry)
    if ($history.Count -gt 20) {
        $history = [System.Collections.ArrayList]@($history | Select-Object -Last 20)
    }

    $data.scanHistory = @($history)
    $data.totalRuns   = $data.totalRuns + 1
    Save-CleanOSData $data

    $totalScans = $history.Count
    Write-Status "Scan #$($data.totalRuns) recorded. History: $totalScans scans on file." "Info"
    Write-Host ""

    if ($totalScans -lt 3) {
        Write-Host "  $Script:Separator" -ForegroundColor DarkGray
        Write-Status "Need at least 3 scans to build confidence scores." "Warning"
        Write-Status "Run this $( 3 - $totalScans ) more time(s) to unlock insights." "Info"
        Write-Host ""
        Write-Host "  Currently dormant ($dormantDays+ days): $($currentDormant.Count) apps" -ForegroundColor Yellow
        if ($currentDormant.Count -gt 0) {
            foreach ($name in ($currentDormant | Sort-Object) | Select-Object -First 10) {
                Write-Host "    - $name" -ForegroundColor Gray
            }
            if ($currentDormant.Count -gt 10) {
                Write-Host "    ... and $($currentDormant.Count - 10) more" -ForegroundColor DarkGray
            }
        }
        Write-Log "=== Smart Insights Finished (insufficient data) ==="
        return
    }

    # Build confidence scores: how many scans was each app seen as dormant?
    $appCounts = @{}
    foreach ($scan in $history) {
        $dormantList = $scan.dormantApps
        if (-not $dormantList) { continue }
        foreach ($appName in $dormantList) {
            if ($appCounts.ContainsKey($appName)) {
                $appCounts[$appName]++
            } else {
                $appCounts[$appName] = 1
            }
        }
    }

    # Only show apps dormant in 3+ scans
    $confident = $appCounts.GetEnumerator() |
        Where-Object { $_.Value -ge 3 } |
        Sort-Object Value -Descending

    if ($confident.Count -eq 0) {
        Write-Status "No apps have been consistently dormant across 3+ scans yet." "Info"
        Write-Status "Currently dormant: $($currentDormant.Count) apps." "Info"
        Write-Log "=== Smart Insights Finished (no confident results) ==="
        return
    }

    Write-Host "  APPS YOU NEVER USE (confirmed across multiple scans)" -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host ""

    $rank = 1
    foreach ($entry in $confident) {
        $appName   = $entry.Key
        $seenCount = $entry.Value
        $confidence = [math]::Round(($seenCount / $totalScans) * 100)
        $isCurrentlyDormant = $currentDormant -contains $appName

        # Get days since last used for this app
        $dayStr = ""
        foreach ($regPath in $regPaths) {
            $reg = Get-ItemProperty $regPath -ErrorAction SilentlyContinue |
                Where-Object { $_.DisplayName -eq $appName } | Select-Object -First 1
            if ($reg -and $reg.InstallLocation -and (Test-Path $reg.InstallLocation)) {
                try {
                    $rf = Get-ChildItem -Path $reg.InstallLocation -Recurse -Force -File -ErrorAction SilentlyContinue |
                        Sort-Object LastWriteTime -Descending | Select-Object -First 1
                    if ($rf) { $dayStr = "$((($now - $rf.LastWriteTime).Days)) days ago" }
                } catch {}
                break
            }
        }
        if (-not $dayStr) { $dayStr = "unknown" }

        $confColor = if ($confidence -ge 80) { "Red" } elseif ($confidence -ge 50) { "Yellow" } else { "Gray" }
        $statusTag = if ($isCurrentlyDormant) { "DORMANT" } else { "was dormant" }

        Write-Host ("  {0,-4}" -f "$rank.") -NoNewline -ForegroundColor White
        Write-Host "$appName" -NoNewline -ForegroundColor White
        Write-Host " — last used $dayStr " -NoNewline -ForegroundColor Gray
        Write-Host "(seen dormant $seenCount/$totalScans scans, $confidence% confidence)" -ForegroundColor $confColor

        Write-Log "Insight: $appName | $statusTag | $seenCount/$totalScans scans | $confidence%"
        $rank++

        if ($rank -gt 25) {
            Write-Host "  ... and $($confident.Count - 25) more" -ForegroundColor DarkGray
            break
        }
    }

    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host "  Confidence: Red = 80%+, Yellow = 50%+, Gray = building" -ForegroundColor Cyan
    Write-Status "To uninstall: 'winget uninstall <name>' or Settings > Apps" "Info"
    Write-Log "=== Smart Insights Finished ==="
}

# ── Duplicate File Finder ─────────────────────────────────────────────────────

function Invoke-DuplicateFinder {
    Write-Host ""
    Write-Host "  DUPLICATE FILE FINDER" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Duplicate Finder Started ==="

    # Only scan safe user folders — never system folders
    $scanFolders = @(
        [Environment]::GetFolderPath("MyDocuments"),
        (Join-Path $env:USERPROFILE "Downloads"),
        [Environment]::GetFolderPath("Desktop"),
        [Environment]::GetFolderPath("MyPictures")
    ) | Where-Object { $_ -and (Test-Path $_) }

    Write-Status "Scanning: $($scanFolders -join ', ')" "Info"
    Write-Status "Looking for files with identical name AND size..." "Info"
    Write-Host ""

    # Gather all files with name + size as the grouping key
    $fileMap = @{}
    $totalScanned = 0

    foreach ($folder in $scanFolders) {
        Get-ChildItem -Path $folder -Recurse -Force -File -ErrorAction SilentlyContinue |
            ForEach-Object {
                $totalScanned++
                if ($totalScanned % 500 -eq 0) {
                    Write-Host "`r  Scanned $totalScanned files..." -NoNewline -ForegroundColor DarkGray
                }
                $key = "$($_.Name)|$($_.Length)"
                if (-not $fileMap.ContainsKey($key)) {
                    $fileMap[$key] = [System.Collections.ArrayList]@()
                }
                [void]$fileMap[$key].Add($_)
            }
    }
    Write-Host "`r  Scanned $totalScanned files.                    " -ForegroundColor DarkGray

    # Filter to only groups with 2+ files (actual duplicates)
    $dupeGroups = $fileMap.GetEnumerator() | Where-Object { $_.Value.Count -ge 2 }

    if ($dupeGroups.Count -eq 0) {
        Write-Host ""
        Write-Status "No duplicate files found. Your folders are clean!" "Success"
        Write-Log "=== Duplicate Finder Finished (0 duplicates) ==="
        return
    }

    # Sort groups by total wasted space (descending)
    $sorted = $dupeGroups | ForEach-Object {
        $files = $_.Value
        $wastedBytes = ($files[0].Length) * ($files.Count - 1)  # All copies except one
        [PSCustomObject]@{
            Name       = $files[0].Name
            FileSize   = $files[0].Length
            Count      = $files.Count
            WastedBytes = $wastedBytes
            Files      = $files
        }
    } | Sort-Object WastedBytes -Descending

    $totalWasted = ($sorted | Measure-Object -Property WastedBytes -Sum).Sum

    Write-Host ""
    Write-Host "  Found $($sorted.Count) duplicate groups ($totalScanned files scanned)" -ForegroundColor Cyan
    Write-Host "  Total recoverable space: $(Format-Size $totalWasted)" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    # Display groups
    $groupNum = 1
    $allDeletable = [System.Collections.ArrayList]@()

    foreach ($group in ($sorted | Select-Object -First 20)) {
        Write-Host ""
        Write-Host "  Group $groupNum: $($group.Name) ($(Format-Size $group.FileSize) x $($group.Count) copies)" -ForegroundColor White

        # Sort files: newest first (the one to KEEP)
        $sortedFiles = $group.Files | Sort-Object LastWriteTime -Descending
        $first = $true

        foreach ($file in $sortedFiles) {
            $dateStr = $file.LastWriteTime.ToString("yyyy-MM-dd HH:mm")
            $relPath = $file.FullName.Replace($env:USERPROFILE, "~")

            if ($first) {
                Write-Host "    KEEP   $dateStr  $relPath" -ForegroundColor Green
                $first = $false
            } else {
                [void]$allDeletable.Add($file)
                Write-Host "    DELETE $dateStr  $relPath" -ForegroundColor Red
            }
        }

        Write-Log "Duplicate group: $($group.Name) x$($group.Count), wasted $(Format-Size $group.WastedBytes)"
        $groupNum++
    }

    if ($sorted.Count -gt 20) {
        Write-Host ""
        Write-Host "  ... and $($sorted.Count - 20) more groups" -ForegroundColor DarkGray
    }

    # Offer to delete
    if ($allDeletable.Count -gt 0) {
        Write-Host ""
        Write-Host "  $Script:Separator" -ForegroundColor DarkGray
        Write-Host "  $($allDeletable.Count) duplicate files can be removed to free $(Format-Size $totalWasted)" -ForegroundColor Yellow
        Write-Host ""
        $answer = Read-Host "  Delete all duplicates (keeping newest of each)? (Y/N)"

        if ($answer -match '^[Yy]') {
            $deleted = 0
            $freedBytes = 0
            foreach ($file in $allDeletable) {
                try {
                    $freedBytes += $file.Length
                    Remove-Item $file.FullName -Force -ErrorAction Stop
                    $deleted++
                } catch {
                    Write-Status "Could not delete: $($file.Name) — $_" "Warning"
                }
            }
            Write-Host ""
            Write-Status "Deleted $deleted files, freed $(Format-Size $freedBytes)" "Success"
            Write-Log "Deleted $deleted duplicate files, freed $(Format-Size $freedBytes)"
        } else {
            Write-Status "No files deleted." "Info"
        }
    }

    Write-Log "=== Duplicate Finder Finished ==="
}

# ── Large Forgotten Files ─────────────────────────────────────────────────────

function Invoke-LargeFileScan {
    Write-Host ""
    Write-Host "  LARGE FORGOTTEN FILES" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Large Forgotten Files Started ==="

    $minSizeMB  = 100
    $staleDays  = 180

    Write-Status "Finding files larger than ${minSizeMB}MB not accessed in ${staleDays}+ days..." "Info"

    # Scan user profile folders (skip AppData internals, system folders)
    $scanRoot = $env:USERPROFILE
    $skipFolders = @("AppData", ".nuget", ".gradle", ".dotnet", ".vscode", "node_modules")
    $cutoff = (Get-Date).AddDays(-$staleDays)

    $largeFiles = [System.Collections.ArrayList]@()
    $scanned = 0

    Get-ChildItem -Path $scanRoot -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notin $skipFolders } |
        ForEach-Object {
            Get-ChildItem -Path $_.FullName -Recurse -Force -File -ErrorAction SilentlyContinue |
                Where-Object {
                    $scanned++
                    if ($scanned % 1000 -eq 0) {
                        Write-Host "`r  Scanned $scanned files..." -NoNewline -ForegroundColor DarkGray
                    }
                    $_.Length -ge ($minSizeMB * 1MB) -and $_.LastAccessTime -lt $cutoff
                } |
                ForEach-Object {
                    [void]$largeFiles.Add($_)
                }
        }

    Write-Host "`r  Scanned $scanned files.                         " -ForegroundColor DarkGray
    Write-Host ""

    if ($largeFiles.Count -eq 0) {
        Write-Status "No large forgotten files found. Nice!" "Success"
        Write-Log "=== Large Forgotten Files Finished (0 found) ==="
        return
    }

    $sorted = $largeFiles | Sort-Object Length -Descending
    $totalReclaimable = ($sorted | Measure-Object -Property Length -Sum).Sum

    Write-Host ("  {0,-4} {1,10} {2,-12} {3}" -f "#", "Size", "Last Access", "Location") -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $num = 1
    foreach ($file in $sorted) {
        $sizeStr = (Format-Size $file.Length).PadLeft(10)
        $dateStr = $file.LastAccessTime.ToString("yyyy-MM-dd")
        $relPath = $file.FullName.Replace($env:USERPROFILE, "~")
        if ($relPath.Length -gt 60) { $relPath = "..." + $relPath.Substring($relPath.Length - 57) }

        $sizeColor = if ($file.Length -ge 1GB) { "Red" } elseif ($file.Length -ge 500MB) { "Yellow" } else { "White" }

        Write-Host ("  {0,-4} " -f "$num.") -NoNewline -ForegroundColor White
        Write-Host "$sizeStr " -NoNewline -ForegroundColor $sizeColor
        Write-Host "$($dateStr.PadRight(12)) " -NoNewline -ForegroundColor Gray
        Write-Host $relPath -ForegroundColor White

        Write-Log "Large file #$num: $(Format-Size $file.Length) | $dateStr | $($file.FullName)"
        $num++

        if ($num -gt 30) {
            Write-Host "  ... and $($sorted.Count - 30) more files" -ForegroundColor DarkGray
            break
        }
    }

    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host "  Total: $($sorted.Count) files, $(Format-Size $totalReclaimable) recoverable" -ForegroundColor Cyan

    # Interactive delete one-by-one
    Write-Host ""
    Write-Host "  Type a number to delete that file, or press Enter to go back." -ForegroundColor White
    Write-Host ""

    while ($true) {
        $input = Read-Host "  Delete file #"
        if ([string]::IsNullOrWhiteSpace($input)) { break }

        $pick = 0
        if (-not [int]::TryParse($input, [ref]$pick)) {
            Write-Status "Enter a valid number, or press Enter to go back." "Warning"
            continue
        }

        if ($pick -lt 1 -or $pick -gt $sorted.Count) {
            Write-Status "No file #$pick. Valid range: 1-$($sorted.Count)" "Warning"
            continue
        }

        $target = $sorted[$pick - 1]
        Write-Host ""
        Write-Host "  File: $($target.FullName)" -ForegroundColor Yellow
        Write-Host "  Size: $(Format-Size $target.Length) | Last accessed: $($target.LastAccessTime.ToString('yyyy-MM-dd'))" -ForegroundColor Gray
        $confirm = Read-Host "  Delete permanently? (Y/N)"

        if ($confirm -match '^[Yy]') {
            try {
                Remove-Item $target.FullName -Force -ErrorAction Stop
                Write-Status "Deleted: $($target.Name) ($(Format-Size $target.Length) freed)" "Success"
                Write-Log "Deleted large file: $($target.FullName) ($(Format-Size $target.Length))"
            } catch {
                Write-Status "Could not delete: $_" "Error"
            }
        } else {
            Write-Status "Skipped." "Info"
        }
        Write-Host ""
    }

    Write-Log "=== Large Forgotten Files Finished ==="
}

# ── Disk Health Score ─────────────────────────────────────────────────────────

function Invoke-HealthScore {
    Write-Host ""
    Write-Host "  DISK HEALTH SCORE" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Health Score Started ==="

    Write-Status "Calculating your system health..." "Info"
    Write-Host ""

    $penalties = @()
    $totalScore = 100

    # ── Factor 1: Disk space free (0-35 points) ──
    $disk = Get-CimInstance -ClassName Win32_LogicalDisk |
        Where-Object { $_.DeviceID -eq $env:SystemDrive }
    $freePct = [math]::Round(($disk.FreeSpace / $disk.Size) * 100, 1)

    if ($freePct -ge 30) {
        $diskScore = 35
    } elseif ($freePct -ge 20) {
        $diskScore = 28
    } elseif ($freePct -ge 10) {
        $diskScore = 18
        $penalties += "Low disk space ($freePct% free) — run Quick Clean or Developer Clean"
    } elseif ($freePct -ge 5) {
        $diskScore = 8
        $penalties += "Very low disk space ($freePct% free) — urgent cleanup needed"
    } else {
        $diskScore = 0
        $penalties += "CRITICAL: Disk almost full ($freePct% free)"
    }

    # ── Factor 2: Dormant apps (0-25 points) ──
    $dormantDays = 90
    $now = Get-Date
    $dormantCount = 0

    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    foreach ($regPath in $regPaths) {
        Get-ItemProperty $regPath -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -and $_.InstallLocation -and (Test-Path $_.InstallLocation) } |
            ForEach-Object {
                try {
                    $rf = Get-ChildItem -Path $_.InstallLocation -Recurse -Force -File -ErrorAction SilentlyContinue |
                        Sort-Object LastWriteTime -Descending | Select-Object -First 1
                    if ($rf -and ($now - $rf.LastWriteTime).Days -ge $dormantDays) {
                        $dormantCount++
                    }
                } catch {}
            }
    }

    if ($dormantCount -eq 0) {
        $appScore = 25
    } elseif ($dormantCount -le 3) {
        $appScore = 20
    } elseif ($dormantCount -le 8) {
        $appScore = 13
        $penalties += "$dormantCount dormant apps installed — check App Graveyard"
    } elseif ($dormantCount -le 15) {
        $appScore = 6
        $penalties += "$dormantCount dormant apps hogging space — review with App Graveyard"
    } else {
        $appScore = 0
        $penalties += "$dormantCount dormant apps — major bloat, run App Graveyard"
    }

    # ── Factor 3: Temp file accumulation (0-25 points) ──
    $tempSize = 0
    $tempSize += Get-FolderSize $env:TEMP
    $tempSize += Get-FolderSize "$env:SystemRoot\Temp"
    $tempSize += Get-FolderSize "$env:LOCALAPPDATA\Microsoft\Windows\INetCache"

    $tempMB = [math]::Round($tempSize / 1MB)

    if ($tempMB -lt 200) {
        $tempScore = 25
    } elseif ($tempMB -lt 500) {
        $tempScore = 20
    } elseif ($tempMB -lt 1000) {
        $tempScore = 13
        $penalties += "$(Format-Size $tempSize) of temp files — run Quick Clean"
    } elseif ($tempMB -lt 3000) {
        $tempScore = 6
        $penalties += "$(Format-Size $tempSize) of temp files accumulated"
    } else {
        $tempScore = 0
        $penalties += "$(Format-Size $tempSize) of temp junk — overdue for cleanup"
    }

    # ── Factor 4: Startup program count (0-15 points) ──
    $startupCount = 0
    $regKeys = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"
    )
    foreach ($key in $regKeys) {
        if (Test-Path $key) {
            $props = Get-ItemProperty $key -ErrorAction SilentlyContinue
            $startupCount += ($props.PSObject.Properties | Where-Object {
                $_.Name -notin @("PSPath","PSParentPath","PSChildName","PSDrive","PSProvider")
            }).Count
        }
    }
    # Also count startup folder items
    @([Environment]::GetFolderPath("Startup"),
      "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup") |
        Where-Object { Test-Path $_ } |
        ForEach-Object {
            $startupCount += (Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue).Count
        }

    if ($startupCount -le 5) {
        $startupScore = 15
    } elseif ($startupCount -le 10) {
        $startupScore = 12
    } elseif ($startupCount -le 15) {
        $startupScore = 8
        $penalties += "$startupCount startup programs — slowing boot time"
    } elseif ($startupCount -le 25) {
        $startupScore = 4
        $penalties += "$startupCount startup programs — use Startup Manager to trim"
    } else {
        $startupScore = 0
        $penalties += "$startupCount startup programs — severely impacting boot time"
    }

    # ── Calculate final score ──
    $totalScore = $diskScore + $appScore + $tempScore + $startupScore

    # Letter grade
    $grade = switch ($true) {
        ($totalScore -ge 90) { "A" }
        ($totalScore -ge 80) { "B" }
        ($totalScore -ge 65) { "C" }
        ($totalScore -ge 50) { "D" }
        default              { "F" }
    }
    $gradeColor = switch ($grade) {
        "A" { "Green" }
        "B" { "Green" }
        "C" { "Yellow" }
        "D" { "Yellow" }
        "F" { "Red" }
    }

    # Display the big score
    Write-Host "  ┌───────────────────────────────────┐" -ForegroundColor $gradeColor
    Write-Host "  │                                   │" -ForegroundColor $gradeColor
    Write-Host ("  │     HEALTH SCORE:  {0}/100  ({1})     │" -f $totalScore.ToString().PadLeft(3), $grade) -ForegroundColor $gradeColor
    Write-Host "  │                                   │" -ForegroundColor $gradeColor
    Write-Host "  └───────────────────────────────────┘" -ForegroundColor $gradeColor
    Write-Host ""

    # Breakdown
    Write-Host "  SCORE BREAKDOWN" -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $factors = @(
        @{ Name = "Disk Space Free ($freePct%)"; Score = $diskScore; Max = 35 },
        @{ Name = "Dormant Apps ($dormantCount found)"; Score = $appScore; Max = 25 },
        @{ Name = "Temp Files ($(Format-Size $tempSize))"; Score = $tempScore; Max = 25 },
        @{ Name = "Startup Programs ($startupCount)"; Score = $startupScore; Max = 15 }
    )

    foreach ($f in $factors) {
        $pct = [math]::Round(($f.Score / $f.Max) * 100)
        $barLen = 20
        $filled = [math]::Round($pct / 100 * $barLen)
        $empty  = $barLen - $filled
        $bar    = ("█" * $filled) + ("░" * $empty)
        $color  = if ($pct -ge 80) { "Green" } elseif ($pct -ge 50) { "Yellow" } else { "Red" }

        Write-Host ("    [{0}] {1}/{2}  {3}" -f $bar, $f.Score, $f.Max, $f.Name) -ForegroundColor $color
    }

    # Show what's dragging score down
    if ($penalties.Count -gt 0) {
        Write-Host ""
        Write-Host "  WHAT'S DRAGGING YOUR SCORE DOWN" -ForegroundColor White
        Write-Host "  $Script:Separator" -ForegroundColor DarkGray
        foreach ($p in $penalties) {
            Write-Host "    - $p" -ForegroundColor Yellow
        }
    } else {
        Write-Host ""
        Write-Host "  Your system is in great shape!" -ForegroundColor Green
    }

    Write-Host ""
    Write-Log "Health Score: $totalScore/100 ($grade) | Disk=$diskScore App=$appScore Temp=$tempScore Startup=$startupScore"
    Write-Log "=== Health Score Finished ==="

    # Offer HTML export
    Write-Host ""
    $export = Read-Host "  Export as HTML report? (Y/N)"
    if ($export -match '^[Yy]') {
        $body = "<h2>Health Score: $totalScore / 100 &nbsp; ($grade)</h2>"
        $body += "<table><tr><th>Factor</th><th>Score</th><th>Max</th><th>Bar</th></tr>"
        foreach ($f in $factors) {
            $p = [math]::Round(($f.Score / $f.Max) * 100)
            $cls = if ($p -ge 80) { "good" } elseif ($p -ge 50) { "warn" } else { "bad" }
            $body += "<tr><td>$($f.Name)</td><td class='$cls'>$($f.Score)</td><td>$($f.Max)</td>"
            $body += "<td><div class='bar-bg'><div class='bar-fg $cls' style='width:$([math]::Round($p * 2))px'></div></div></td></tr>"
        }
        $body += "</table>"
        if ($penalties.Count -gt 0) {
            $body += "<h2>Issues</h2><ul>"
            foreach ($p in $penalties) { $body += "<li class='warn'>$p</li>" }
            $body += "</ul>"
        }
        Export-HtmlReport "Health Score" $body
    }

    # Offer Telegram
    Invoke-TelegramOffer "Health Score: $totalScore/100 ($grade)`nDisk=$diskScore App=$appScore Temp=$tempScore Startup=$startupScore"
}

# ── Known Junk Database ────────────────────────────────────────────────────────

$Script:JunkDatabase = @{
    "Wondershare"             = "Aggressive bloatware, bundles unwanted software, hard to fully uninstall"
    "Wondershare Filmora"     = "Video editor that installs background services and is hard to remove"
    "McAfee WebAdvisor"       = "Unnecessary browser extension, slows browsing, redundant with modern browsers"
    "McAfee LiveSafe"         = "Pre-installed antivirus, Windows Defender is sufficient for most users"
    "McAfee Total Protection" = "Bundled antivirus, often comes pre-installed, Windows Defender works fine"
    "Norton 360"              = "Bundled antivirus with aggressive upselling, Defender is enough"
    "Norton Security"         = "Legacy antivirus, often pre-installed, resource-heavy"
    "WildTangent Games"       = "Pre-installed game portal, takes space and runs background services"
    "Candy Crush"             = "Pre-installed game, reinstalls itself after Windows updates"
    "Candy Crush Saga"        = "Promotional game installed by Windows, safe to remove"
    "Candy Crush Friends"     = "Another promotional game installed by Windows"
    "Disney Magic Kingdoms"   = "Pre-installed promotional game"
    "Bubble Witch"            = "Pre-installed promotional game"
    "March of Empires"        = "Pre-installed promotional game"
    "Dolby Access"            = "Audio app, only needed if you use Dolby Atmos headphones"
    "MuseHub"                 = "Muse Group music software, runs background service, rarely needed"
    "CyberLink"               = "Pre-installed media suite, large footprint, VLC is a better alternative"
    "CyberLink PowerDVD"      = "DVD player software, unnecessary if you use VLC"
    "CyberLink PhotoDirector" = "Photo editor bundle, often unused"
    "Bonjour"                 = "Apple network discovery, only needed for iTunes/AirPlay"
    "Apple Software Update"   = "Nags for updates even if you don't use Apple products"
    "HP Smart"                = "Printer app, you can print without it via Windows settings"
    "HP Wolf Security"        = "HP security suite, redundant with Windows Defender"
    "Dropbox"                 = "Cloud sync, only needed if you actively use Dropbox (uses RAM in background)"
    "ExpressVPN"              = "VPN trial, pre-installed on some machines"
    "Xaeon"                   = "Trading/crypto app, can be 40GB+, often installed and forgotten"
    "Coupon Printer"          = "Adware-adjacent coupon software"
    "Ask Toolbar"             = "Browser toolbar, adware, slows browsing"
    "Avast Free Antivirus"    = "Third-party AV, collects browsing data, Defender is sufficient"
    "AVG AntiVirus"           = "Same company as Avast, same data collection concerns"
    "CCleaner"                = "Registry cleaner of dubious value, was compromised in 2017"
    "Opera GX"                = "Gaming browser often installed via bundles, resource-heavy"
    "ByteFence"               = "PUP (potentially unwanted program) often bundled with downloads"
    "Segurazo"                = "Fake antivirus, considered PUP/adware"
    "PC Accelerate"           = "Fake system optimizer, PUP"
    "Driver Booster"          = "Driver updater of dubious value, Windows Update handles drivers"
    "IObit"                   = "System utilities with aggressive ads and bundled software"
}

function Invoke-JunkDetector {
    Write-Host ""
    Write-Host "  JUNK APP DETECTOR" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Junk App Detector Started ==="

    Write-Status "Scanning installed apps against known junk database ($($Script:JunkDatabase.Count) entries)..." "Info"
    Write-Host ""

    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )

    $matches = [System.Collections.ArrayList]@()

    foreach ($regPath in $regPaths) {
        Get-ItemProperty $regPath -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName } |
            ForEach-Object {
                $appName = $_.DisplayName
                $appSize = if ($_.EstimatedSize) { [long]($_.EstimatedSize) * 1KB } else { 0 }

                foreach ($junkName in $Script:JunkDatabase.Keys) {
                    if ($appName -match [Regex]::Escape($junkName)) {
                        # Avoid duplicate matches
                        $existing = $matches | Where-Object { $_.AppName -eq $appName }
                        if (-not $existing) {
                            [void]$matches.Add([PSCustomObject]@{
                                AppName  = $appName
                                JunkName = $junkName
                                Reason   = $Script:JunkDatabase[$junkName]
                                Size     = $appSize
                                Version  = $_.DisplayVersion
                            })
                        }
                        break
                    }
                }
            }
    }

    if ($matches.Count -eq 0) {
        Write-Host ""
        Write-Status "No known junk apps found. Your system is clean!" "Success"
        Write-Log "=== Junk App Detector Finished (0 matches) ==="
        return
    }

    $sorted = $matches | Sort-Object Size -Descending
    $totalJunkSize = ($sorted | Measure-Object -Property Size -Sum).Sum

    Write-Host ("  {0,-4} {1,10} {2}" -f "#", "Size", "Application") -ForegroundColor White
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray

    $num = 1
    foreach ($m in $sorted) {
        $sizeStr = if ($m.Size -gt 0) { (Format-Size $m.Size).PadLeft(10) } else { "??".PadLeft(10) }
        $sizeColor = if ($m.Size -ge 1GB) { "Red" } elseif ($m.Size -ge 100MB) { "Yellow" } else { "White" }

        Write-Host ("  {0,-4} " -f "$num.") -NoNewline -ForegroundColor White
        Write-Host "$sizeStr  " -NoNewline -ForegroundColor $sizeColor
        Write-Host $m.AppName -ForegroundColor Red
        Write-Host "         Reason: $($m.Reason)" -ForegroundColor Gray

        Write-Log "Junk: $($m.AppName) | $(Format-Size $m.Size) | $($m.Reason)"
        $num++
    }

    Write-Host ""
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Host "  Found: $($sorted.Count) junk/bloatware apps" -ForegroundColor Red
    if ($totalJunkSize -gt 0) {
        Write-Host "  Space used by junk: ~$(Format-Size $totalJunkSize)" -ForegroundColor Yellow
    }
    Write-Host ""

    # Let user open Add/Remove Programs
    Write-Host "  Type a number to open its uninstall page, or press Enter to go back." -ForegroundColor White
    Write-Host ""

    while ($true) {
        $input = Read-Host "  Uninstall app #"
        if ([string]::IsNullOrWhiteSpace($input)) { break }

        $pick = 0
        if (-not [int]::TryParse($input, [ref]$pick) -or $pick -lt 1 -or $pick -gt $sorted.Count) {
            Write-Status "Enter a number 1-$($sorted.Count), or press Enter." "Warning"
            continue
        }

        $target = $sorted[$pick - 1]
        Write-Status "Opening Windows Apps settings to uninstall '$($target.AppName)'..." "Info"
        Start-Process "ms-settings:appsfeatures"
        Write-Host "  Search for: $($target.AppName)" -ForegroundColor Yellow
        Write-Host ""
    }

    Write-Log "=== Junk App Detector Finished ==="
}

# ── Cleanup Profiles ──────────────────────────────────────────────────────────

function Invoke-ProfileManager {
    Write-Host ""
    Write-Host "  CLEANUP PROFILES" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Cleanup Profiles ==="

    $data = Get-CleanOSData

    # Built-in presets
    $builtinProfiles = @(
        [PSCustomObject]@{ Name = "Gaming PC";          Tasks = @(1,6,7,9,12);  Desc = "Quick Clean + App Graveyard + Startup Manager + Insights + Health" }
        [PSCustomObject]@{ Name = "Developer Machine";  Tasks = @(1,2,7,10,12); Desc = "Quick + Dev Clean + Startup Manager + Duplicates + Health" }
        [PSCustomObject]@{ Name = "Office PC";          Tasks = @(1,10,11,12);  Desc = "Quick Clean + Duplicates + Forgotten Files + Health" }
    )

    while ($true) {
        Write-Host ""
        Write-Host "  Available Profiles:" -ForegroundColor White
        Write-Host "  $Script:Separator" -ForegroundColor DarkGray
        Write-Host ""

        # Show built-in profiles
        $allProfiles = [System.Collections.ArrayList]@()
        $idx = 1
        foreach ($p in $builtinProfiles) {
            Write-Host ("    {0,-4} {1,-24} {2}" -f "$idx.", $p.Name, $p.Desc) -ForegroundColor Cyan
            [void]$allProfiles.Add($p)
            $idx++
        }

        # Show user-saved profiles
        if ($data.profiles -and $data.profiles.Count -gt 0) {
            Write-Host "" -ForegroundColor DarkGray
            Write-Host "  Custom Profiles:" -ForegroundColor White
            foreach ($p in $data.profiles) {
                $taskList = ($p.Tasks -join ", ")
                Write-Host ("    {0,-4} {1,-24} Tasks: {2}" -f "$idx.", $p.Name, $taskList) -ForegroundColor Yellow
                [void]$allProfiles.Add($p)
                $idx++
            }
        }

        Write-Host ""
        Write-Host "    S.   Save current cleanup as a new profile" -ForegroundColor DarkGray
        Write-Host "    D.   Delete a custom profile" -ForegroundColor DarkGray
        Write-Host ""

        $choice = Read-Host "  Run profile # (or S/D/Enter to go back)"
        if ([string]::IsNullOrWhiteSpace($choice)) { break }

        # Save new profile
        if ($choice -match '^[Ss]') {
            Write-Host ""
            $profileName = Read-Host "  Profile name"
            if ([string]::IsNullOrWhiteSpace($profileName)) { continue }

            Write-Host "  Enter task numbers to include (comma-separated, e.g. 1,2,7,12):" -ForegroundColor Gray
            $taskInput = Read-Host "  Tasks"
            $taskNums = $taskInput -split '[,\s]+' | ForEach-Object { $_.Trim() } |
                Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ }

            if ($taskNums.Count -eq 0) {
                Write-Status "No valid task numbers entered." "Warning"
                continue
            }

            $newProfile = [PSCustomObject]@{ Name = $profileName; Tasks = @($taskNums) }
            $profiles = [System.Collections.ArrayList]@()
            if ($data.profiles) { foreach ($p in $data.profiles) { [void]$profiles.Add($p) } }
            [void]$profiles.Add($newProfile)
            $data.profiles = @($profiles)
            Save-CleanOSData $data

            Write-Status "Profile '$profileName' saved with tasks: $($taskNums -join ', ')" "Success"
            Write-Log "Profile saved: $profileName = [$($taskNums -join ', ')]"
            continue
        }

        # Delete a profile
        if ($choice -match '^[Dd]') {
            if (-not $data.profiles -or $data.profiles.Count -eq 0) {
                Write-Status "No custom profiles to delete." "Warning"
                continue
            }
            $delInput = Read-Host "  Delete profile # (custom profiles start at $($builtinProfiles.Count + 1))"
            $delIdx = 0
            if ([int]::TryParse($delInput, [ref]$delIdx)) {
                $customIdx = $delIdx - $builtinProfiles.Count - 1
                if ($customIdx -ge 0 -and $customIdx -lt $data.profiles.Count) {
                    $delName = $data.profiles[$customIdx].Name
                    $profiles = [System.Collections.ArrayList]@($data.profiles)
                    $profiles.RemoveAt($customIdx)
                    $data.profiles = @($profiles)
                    Save-CleanOSData $data
                    Write-Status "Deleted profile '$delName'." "Success"
                } else {
                    Write-Status "Cannot delete built-in profiles." "Warning"
                }
            }
            continue
        }

        # Run a profile
        $pick = 0
        if ([int]::TryParse($choice, [ref]$pick) -and $pick -ge 1 -and $pick -le $allProfiles.Count) {
            $profile = $allProfiles[$pick - 1]
            Write-Host ""
            Write-Status "Running profile: $($profile.Name)" "Info"
            Write-Host "  $Script:Separator" -ForegroundColor DarkGray

            $taskMap = @{
                1  = { Invoke-QuickClean }
                2  = { Invoke-DevClean }
                3  = { Invoke-DeepScan }
                4  = { Invoke-FullReport }
                5  = { Invoke-SystemInfo }
                6  = { Invoke-AppGraveyardScan }
                7  = { Invoke-StartupScan }
                8  = { Invoke-ScheduleWeeklyClean }
                9  = { Invoke-SmartInsights }
                10 = { Invoke-DuplicateFinder }
                11 = { Invoke-LargeFileScan }
                12 = { Invoke-HealthScore }
                13 = { Invoke-JunkDetector }
            }

            foreach ($taskNum in $profile.Tasks) {
                if ($taskMap.ContainsKey($taskNum)) {
                    & $taskMap[$taskNum]
                    Write-Host ""
                    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
                }
            }

            Write-Status "Profile '$($profile.Name)' complete." "Success"
            Write-Log "Ran profile: $($profile.Name) [$($profile.Tasks -join ', ')]"
            break
        }
    }

    Write-Log "=== Cleanup Profiles Finished ==="
}

# ── Telegram Setup ────────────────────────────────────────────────────────────

function Invoke-TelegramSetup {
    Write-Host ""
    Write-Host "  TELEGRAM NOTIFICATIONS" -ForegroundColor Green
    Write-Host "  $Script:Separator" -ForegroundColor DarkGray
    Write-Log "=== Telegram Setup ==="

    $data = Get-CleanOSData
    $currentToken  = Unprotect-String $data.telegramToken
    $currentChatId = Unprotect-String $data.telegramChatId

    $isConfigured = ($currentToken -and $currentChatId)

    if ($isConfigured) {
        $maskedToken = $currentToken.Substring(0, [Math]::Min(10, $currentToken.Length)) + "..."
        Write-Status "Telegram is configured." "Success"
        Write-Host "    Bot token: $maskedToken" -ForegroundColor Gray
        Write-Host "    Chat ID:   $currentChatId" -ForegroundColor Gray
        Write-Host ""

        Write-Host "    1.  Send a test message" -ForegroundColor Cyan
        Write-Host "    2.  Reconfigure" -ForegroundColor Yellow
        Write-Host "    3.  Remove credentials" -ForegroundColor Red
        Write-Host ""
        $action = Read-Host "  Choose (1/2/3, or Enter to go back)"

        switch ($action) {
            "1" {
                $testMsg = "<b>CleanOS Test</b>`nHost: <code>$env:COMPUTERNAME</code>`nTime: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`nStatus: Working!"
                if (Send-TelegramMessage $testMsg) {
                    Write-Status "Test message sent! Check your Telegram." "Success"
                } else {
                    Write-Status "Failed to send. Check your bot token and chat ID." "Error"
                }
                return
            }
            "2" { <# Fall through to setup below #> }
            "3" {
                $data.telegramToken  = ""
                $data.telegramChatId = ""
                Save-CleanOSData $data
                Write-Status "Telegram credentials removed." "Success"
                return
            }
            default { return }
        }
    }

    # Setup flow
    Write-Host ""
    Write-Host "  To set up Telegram notifications:" -ForegroundColor White
    Write-Host "    1. Message @BotFather on Telegram, create a bot, copy the token" -ForegroundColor Gray
    Write-Host "    2. Message @userinfobot to get your Chat ID" -ForegroundColor Gray
    Write-Host ""

    $token = Read-Host "  Enter Bot Token"
    if ([string]::IsNullOrWhiteSpace($token)) {
        Write-Status "Setup cancelled." "Info"
        return
    }

    $chatId = Read-Host "  Enter Chat ID"
    if ([string]::IsNullOrWhiteSpace($chatId)) {
        Write-Status "Setup cancelled." "Info"
        return
    }

    # Store encrypted
    $data.telegramToken  = Protect-String $token
    $data.telegramChatId = Protect-String $chatId
    Save-CleanOSData $data

    Write-Status "Credentials saved (encrypted)." "Success"

    # Test
    $testMsg = "<b>CleanOS Connected!</b>`nHost: <code>$env:COMPUTERNAME</code>`nTelegram alerts are now active."
    if (Send-TelegramMessage $testMsg) {
        Write-Status "Test message sent! Check your Telegram." "Success"
    } else {
        Write-Status "Could not send test message. Please verify your token and chat ID." "Error"
    }

    Write-Log "=== Telegram Setup Finished ==="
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
    Write-Host "  ── Smart (v2.0) ──────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "    9.  Smart Insights      " -NoNewline -ForegroundColor White
    Write-Host "AI learning: apps you never use" -ForegroundColor Gray
    Write-Host "   10.  Duplicate Finder    " -NoNewline -ForegroundColor White
    Write-Host "Find & remove duplicate files" -ForegroundColor Gray
    Write-Host "   11.  Forgotten Files     " -NoNewline -ForegroundColor White
    Write-Host "Large files untouched for 180+ days" -ForegroundColor Gray
    Write-Host "   12.  Health Score        " -NoNewline -ForegroundColor White
    Write-Host "Rate your system 0-100 with grade" -ForegroundColor Gray
    Write-Host "  ── Community (v3.0) ──────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "   13.  Junk Detector       " -NoNewline -ForegroundColor Red
    Write-Host "Scan for known bloatware and junk apps" -ForegroundColor Gray
    Write-Host "   14.  Cleanup Profiles    " -NoNewline -ForegroundColor Blue
    Write-Host "Save, load, and run named cleanup presets" -ForegroundColor Gray
    Write-Host "   15.  Telegram Setup      " -NoNewline -ForegroundColor DarkCyan
    Write-Host "Configure Telegram alerts for cleanup reports" -ForegroundColor Gray
    Write-Host "  ──────────────────────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "    0.  Exit" -ForegroundColor DarkGray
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
        $choice = Read-Host "  Enter choice (0-15)"
        Write-Host ""

        switch ($choice) {
            "1"  { Invoke-QuickClean }
            "2"  { Invoke-DevClean }
            "3"  { Invoke-DeepScan }
            "4"  { Invoke-FullReport }
            "5"  { Invoke-SystemInfo }
            "6"  { Invoke-AppGraveyardScan }
            "7"  { Invoke-StartupScan }
            "8"  { Invoke-ScheduleWeeklyClean }
            "9"  { Invoke-SmartInsights }
            "10" { Invoke-DuplicateFinder }
            "11" { Invoke-LargeFileScan }
            "12" { Invoke-HealthScore }
            "13" { Invoke-JunkDetector }
            "14" { Invoke-ProfileManager }
            "15" { Invoke-TelegramSetup }
            "0"  {
                Write-Status "Thanks for using CleanOS. Stay clean!" "Success"
                Write-Log "=== CleanOS exited ==="
                Write-Host ""
                return
            }
            default {
                Write-Status "Invalid choice. Enter 0-15." "Warning"
            }
        }

        Write-Host ""
        Write-Host "  $Script:Separator" -ForegroundColor DarkGray
        Write-Host ""
    }
}

# ── Entry Point ────────────────────────────────────────────────────────────────

Start-CleanOS
