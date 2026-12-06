# Edit Deck for Premiere Pro: Windows installer (per user, no admin needed).
# Copies the panel to %APPDATA%\Adobe\CEP\extensions and lets Premiere load unsigned panels.
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$src  = Join-Path $here "com.editdeck.panel"
$dest = Join-Path $env:APPDATA "Adobe\CEP\extensions\com.editdeck.panel"

Write-Host "Installing Edit Deck..."
if (-not (Test-Path $src)) { throw "The com.editdeck.panel folder is missing. Unzip the whole download first, then run Install again." }
if (Get-Process -Name "Adobe Premiere Pro" -ErrorAction SilentlyContinue) {
  Write-Host "Premiere Pro is open. Close it before installing, then run this again." -ForegroundColor Yellow
  exit 1
}
if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
Copy-Item -Recurse -Force $src $dest

# Unsigned panels: PlayerDebugMode = 1 for every CEP version Premiere may use
foreach ($v in 9..14) {
  $key = "HKCU:\Software\Adobe\CSXS.$v"
  New-Item -Path $key -Force | Out-Null
  Set-ItemProperty -Path $key -Name "PlayerDebugMode" -Value "1" -Type String
}

# Folder for settings, Whisper models and optional tools (ffmpeg.exe, whisper-cli.exe can go in \bin)
New-Item -ItemType Directory -Force -Path (Join-Path $env:APPDATA "Edit Deck\bin") | Out-Null

Write-Host ""
Write-Host "Done. Open Premiere Pro, then Window > Extensions > Edit Deck." -ForegroundColor Green
Write-Host "The first time, Edit Deck asks where to keep your asset library."
