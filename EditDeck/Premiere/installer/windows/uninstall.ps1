# Removes the Edit Deck panel. Your library, assets, presets and projects are NOT touched.
$dest = Join-Path $env:APPDATA "Adobe\CEP\extensions\com.editdeck.panel"
if (Test-Path $dest) { Remove-Item -Recurse -Force $dest; Write-Host "Edit Deck removed. Restart Premiere Pro." -ForegroundColor Green }
else { Write-Host "Edit Deck isn't installed." }
