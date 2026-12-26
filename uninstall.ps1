# Removes Chimera from this computer: containers, recorded events, networks and the Chimera image.
#   powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Chimera\uninstall.ps1"
$ErrorActionPreference = "Continue"
$Dir = if ($env:CHIMERA_DIR) { $env:CHIMERA_DIR } else { $PSScriptRoot }
$answer = Read-Host "Remove Chimera and delete its recorded events? Type yes to continue"
if ($answer -ne "yes") { Write-Host "Nothing removed."; exit 1 }
Push-Location $Dir
$image = (Select-String -Path .env -Pattern '^CHIMERA_IMAGE=(.*)$' -ErrorAction SilentlyContinue | Select-Object -First 1)
docker compose -p chimera down -v
if ($image) { docker image rm $image.Matches[0].Groups[1].Value 2>$null | Out-Null }
Pop-Location
Remove-Item -Recurse -Force $Dir -ErrorAction SilentlyContinue
Write-Host "Chimera was removed, with its settings and secrets."
