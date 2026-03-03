<#
.SYNOPSIS
    CleanOS Installer - Downloads CleanOS.ps1 and creates a desktop shortcut.
.DESCRIPTION
    Run this script to install CleanOS on your system:
      irm https://raw.githubusercontent.com/YourUsername/CleanOS/main/install.ps1 | iex
#>

$ErrorActionPreference = 'Stop'

$repoUrl  = "https://raw.githubusercontent.com/YourUsername/CleanOS/main/CleanOS.ps1"
$desktop  = [Environment]::GetFolderPath("Desktop")
$scriptDest = Join-Path $desktop "CleanOS.ps1"
$shortcutPath = Join-Path $desktop "CleanOS.lnk"

Write-Host ""
Write-Host "  CleanOS Installer" -ForegroundColor Cyan
Write-Host "  ────────────────────────────────────" -ForegroundColor DarkGray
Write-Host ""

# Download CleanOS.ps1
Write-Host "  [1/3] Downloading CleanOS.ps1..." -ForegroundColor Yellow
try {
    Invoke-WebRequest -Uri $repoUrl -OutFile $scriptDest -UseBasicParsing
    Write-Host "  [+]   Saved to: $scriptDest" -ForegroundColor Green
} catch {
    Write-Host "  [-]   Download failed: $_" -ForegroundColor Red
    Write-Host "        Try downloading manually from the GitHub repo." -ForegroundColor Gray
    return
}

# Create shortcut with "Run as Administrator"
Write-Host "  [2/3] Creating desktop shortcut..." -ForegroundColor Yellow
try {
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = "powershell.exe"
    $shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$scriptDest`""
    $shortcut.WorkingDirectory = $desktop
    $shortcut.Description = "CleanOS - Windows System Cleaner"
    $shortcut.IconLocation = "shell32.dll,22"
    $shortcut.Save()

    # Set the shortcut to run as administrator
    $bytes = [System.IO.File]::ReadAllBytes($shortcutPath)
    $bytes[0x15] = $bytes[0x15] -bor 0x20  # Set the "Run as Administrator" flag
    [System.IO.File]::WriteAllBytes($shortcutPath, $bytes)

    Write-Host "  [+]   Shortcut created (Run as Administrator enabled)" -ForegroundColor Green
} catch {
    Write-Host "  [!]   Could not create shortcut: $_" -ForegroundColor Yellow
    Write-Host "        You can still run CleanOS.ps1 directly." -ForegroundColor Gray
}

# Done
Write-Host "  [3/3] Done!" -ForegroundColor Yellow
Write-Host ""
Write-Host "  ────────────────────────────────────" -ForegroundColor DarkGray
Write-Host "  CleanOS is ready on your Desktop." -ForegroundColor Green
Write-Host "  Double-click the shortcut to run it." -ForegroundColor Gray
Write-Host ""
