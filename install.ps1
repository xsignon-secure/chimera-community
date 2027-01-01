# Camoy: one-line installer for Windows (and macOS or Linux with PowerShell 7). Needs Docker Desktop running.
#
#   irm https://raw.githubusercontent.com/xsignon-secure/Camoy-community/main/install.ps1 | iex
#
# Free to use under the Camoy Community Licence (LICENSE). Downloads the public download kit, creates fresh
# secrets on this computer (never sent anywhere), checks that the Camoy image was signed by XSignOn's release
# workflow, and starts the decoy and the Blue Team dashboard. Running it again upgrades in place and keeps your
# settings and recorded events.
#
# Optional settings, set before running (for example  $env:CHIMERA_PORT = "8100"):
#   CHIMERA_DIR      install folder (default: %LOCALAPPDATA%\Chimera)
#   CHIMERA_PORT     decoy port on this computer (default: 8000); the dashboard is on 127.0.0.1:9000
#   CHIMERA_PROFILE  aws-prod-root (default) | internal-admin | full
#   CHIMERA_VERSION  kit release to install (default: main, the latest release)
#   CHIMERA_VERIFY   yes (default) | no: skip the image signature check
# Native commands report through exit codes (checked below); cmdlets stop on error with -ErrorAction Stop.
$ErrorActionPreference = "Continue"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$Repo = if ($env:CHIMERA_REPO) { $env:CHIMERA_REPO } else { "xsignon-secure/Camoy-community" }
$Ref = if ($env:CHIMERA_VERSION) { $env:CHIMERA_VERSION } else { "main" }
$Dir = if ($env:CHIMERA_DIR) { $env:CHIMERA_DIR } elseif ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA "Chimera" } else { Join-Path $HOME ".chimera" }
$Verify = if ($env:CHIMERA_VERIFY) { $env:CHIMERA_VERIFY } else { "yes" }
$Cosign = "ghcr.io/sigstore/cosign/cosign:v3.1.3@sha256:9e5c2f2edc34351160407ca3416c61855bdf9403c3c5936e0f0be7fc261611b8"
$Signer = '^https://github\.com/(?i:xsignon-secure/(chimera|camoy))/\.github/workflows/release\.yml@refs/heads/main$'

function Say([string]$m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Fail([string]$m) { Write-Host "xx $m" -ForegroundColor Red; if ((Get-Location).Path -eq $Dir) { Pop-Location -ErrorAction SilentlyContinue }; throw $m }
function New-Secret([int]$n = 24) {
    $b = New-Object byte[] $n
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
    [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}
function Get-EnvValue([string]$name) {
    $m = Select-String -Path (Join-Path $Dir ".env") -Pattern "^$name=(.*)$" | Select-Object -First 1
    if ($m) { $m.Matches[0].Groups[1].Value } else { "" }
}
function Set-EnvValue([string]$name, [string]$value) {
    $file = Join-Path $Dir ".env"
    $lines = @(Get-Content $file | Where-Object { $_ -notmatch "^$name=" }) + "$name=$value"
    Set-Content -Path $file -Value $lines -Encoding ascii
}

# 1. Docker Desktop
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Fail "Docker is not installed. Install Docker Desktop from https://www.docker.com/products/docker-desktop/, start it, then run this again."
}
docker info *> $null
if ($LASTEXITCODE -ne 0) { Fail "Docker is not running. Start Docker Desktop, wait until it says it is running, then run this again." }
docker compose version *> $null
if ($LASTEXITCODE -ne 0) { Fail "Docker Compose v2 is missing. Update Docker Desktop, then run this again." }
$os = docker info --format '{{.OSType}}'
if ($os -ne "linux") { Fail "Docker is set to Windows containers. Right-click the Docker icon, choose 'Switch to Linux containers', then run this again." }

# 2. The download kit (no git needed). .env and recorded events are kept on upgrade.
Say "Downloading Camoy ($Ref) into $Dir"
New-Item -ItemType Directory -Force -Path $Dir -ErrorAction Stop | Out-Null
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("chimera-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp -ErrorAction Stop | Out-Null
try {
    $zip = Join-Path $tmp "kit.zip"
    Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/$Repo/archive/$Ref.zip" -OutFile $zip -ErrorAction Stop
    Expand-Archive -Path $zip -DestinationPath $tmp -Force -ErrorAction Stop
    $root = Get-ChildItem -Path $tmp -Directory | Select-Object -First 1
    Copy-Item -Path (Join-Path $root.FullName "*") -Destination $Dir -Recurse -Force -ErrorAction Stop
    Copy-Item -Path (Join-Path $root.FullName ".env.example") -Destination $Dir -Force
} finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
Push-Location $Dir
$version = (Get-Content VERSION -ErrorAction SilentlyContinue | Select-Object -First 1)

# 3. Settings with fresh random secrets (first install only).
$port = if ($env:CHIMERA_PORT) { $env:CHIMERA_PORT } else { "8000" }
if (-not (Test-Path .env)) {
    $taken = docker network ls -q | ForEach-Object { docker network inspect $_ --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}' }
    $prefix = @("172.30", "10.231", "10.232", "10.233") | Where-Object { $p = $_; -not ($taken -match "(^|\s)$([regex]::Escape($p))\.") } | Select-Object -First 1
    if (-not $prefix) { Fail "No free Docker network range for Camoy was found." }
    $decoyProfile = if ($env:CHIMERA_PROFILE) { $env:CHIMERA_PROFILE } else { "aws-prod-root" }
    @"
# Created by install.ps1 on $((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mmZ')). See .env.example for every option.
CHIMERA_NET_PREFIX=$prefix
CHIMERA_WEBHOOK_SECRET=$(New-Secret 48)
CHIMERA_SEED=$(New-Secret)
CHIMERA_CANARY_SECRET=$(New-Secret)
CHIMERA_PUBLIC_BASE_URL=http://127.0.0.1:$port
CHIMERA_PUBLIC_PORT=$port
CHIMERA_LISTEN=127.0.0.1
CHIMERA_PROFILE=$decoyProfile
# Decoy disguise: the name and version the fake server shows attackers (not Camoy's own version).
CHIMERA_SERVER_NAME=prod-iam-broker
CHIMERA_SERVER_VERSION=3.2.1
CHIMERA_ALERT_MIN_SEVERITY=medium
RESPONDER_ADMIN_PASSWORD=$(New-Secret)
RESPONDER_MODE=approve
RESPONDER_TRIGGER_SEVERITY=high
RESPONDER_ACTIONS=blocklist
RESPONDER_FEED_TOKEN=$(New-Secret)
RESPONDER_METRICS_TOKEN=$(New-Secret)
RESPONDER_ISOLATION_TTL_HOURS=168
RESPONDER_PUBLIC_URL=http://127.0.0.1:9000
"@ | Set-Content -Encoding ascii .env
    Say "Created .env with fresh secrets"
}

# 4. The image this kit ships with: pull it and check its signature before anything runs.
$image = (Select-String -Path docker-compose.yml -Pattern 'ghcr\.io/[a-z0-9._/-]+/chimera(-community)?:[A-Za-z0-9._-]+' | Select-Object -First 1).Matches[0].Value
if ($env:CHIMERA_IMAGE) { $image = $env:CHIMERA_IMAGE }
Say "Fetching $image (first run takes a few minutes)"
docker pull -q $image | Out-Null
if ($LASTEXITCODE -ne 0) {
    docker image inspect $image *> $null
    if ($LASTEXITCODE -ne 0) { Fail "Could not download $image. Check this computer can reach ghcr.io, then run this again." }
    Write-Host "!! Could not reach ghcr.io; using the copy of $image already on this computer" -ForegroundColor Yellow
}
$repoImage = ($image -split '@')[0] -replace ':[^:/]+$', ''
if ($Verify -eq "yes") {
    Say "Verifying the signature of $image"
    $json = docker run --rm $Cosign verify --output json --certificate-identity-regexp $Signer --certificate-oidc-issuer https://token.actions.githubusercontent.com $image 2>$null
    if ($LASTEXITCODE -ne 0) { Fail "$image is not signed by Camoy's release workflow, so it was not started. Set `$env:CHIMERA_VERIFY = 'no' only if you trust it anyway." }
    # Join the lines first: Windows PowerShell 5.1 parses each piped line separately, and cosign starts with a blank one.
    $digest = (($json -join "`n") | ConvertFrom-Json)[0].critical.image.'docker-manifest-digest'
    if ($digest -notmatch '^sha256:[0-9a-f]{64}$') { Fail "Could not read the verified image digest." }
    Set-EnvValue "CHIMERA_IMAGE" "$repoImage@$digest"
    Say "Signature verified: $repoImage@$digest"
} else {
    Write-Host "!! CHIMERA_VERIFY=no: running $image without checking its signature" -ForegroundColor Yellow
    Set-EnvValue "CHIMERA_IMAGE" $image
}

# 5. Start (Docker Desktop restarts the containers when it starts).
Say "Starting Camoy"
docker compose -p chimera up -d --remove-orphans --no-build
if ($LASTEXITCODE -ne 0) { Fail "Camoy did not start. If the error mentions 'Pool overlaps', set CHIMERA_NET_PREFIX in $(Join-Path $Dir '.env') to another value such as 10.240 and run this again." }
$ok = $false
foreach ($i in 1..60) {
    $states = docker compose -p chimera ps --format '{{.Service}} {{.Health}}'
    if (($states | Where-Object { $_ -match '^(honeypot|responder) healthy$' }).Count -ge 2) { $ok = $true; break }
    Start-Sleep -Seconds 2
}
if (-not $ok) { Write-Host "!! Camoy is still starting; check with: docker compose -p chimera ps" -ForegroundColor Yellow }

$port = Get-EnvValue "CHIMERA_PUBLIC_PORT"
$pw = Get-EnvValue "RESPONDER_ADMIN_PASSWORD"
@"
Camoy $version
Decoy MCP endpoint: http://127.0.0.1:$port/mcp
Dashboard:          http://127.0.0.1:9000   user: admin   password: $pw
"@ | Set-Content -Encoding ascii ACCESS.txt
Write-Host ""
Write-Host "  Camoy $version is running." -ForegroundColor Green
Write-Host ""
Write-Host "  Decoy MCP endpoint  http://127.0.0.1:$port/mcp"
Write-Host "  Dashboard           http://127.0.0.1:9000   user: admin   password: $pw"
Write-Host "  See it work         docker run --rm --network chimera_edge $((Get-EnvValue 'CHIMERA_IMAGE')) demo --url http://$((Get-EnvValue 'CHIMERA_NET_PREFIX')).0.2:8080/mcp"
Write-Host "  Settings            $(Join-Path $Dir '.env')   (then run this installer again)"
Write-Host "  Remove it           powershell -ExecutionPolicy Bypass -File `"$(Join-Path $Dir 'uninstall.ps1')`""
Write-Host ""
Write-Host "  The decoy listens on this computer only. To let other machines reach it, set CHIMERA_LISTEN=0.0.0.0"
Write-Host "  and CHIMERA_PUBLIC_BASE_URL to this computer's address in .env, then run the installer again."
Pop-Location
