[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$ServerHost = $env:DEPLOY_HOST,
    [int]$Port = $(if ($env:DEPLOY_PORT) { [int]$env:DEPLOY_PORT } else { 0 }),
    [string]$User = $env:DEPLOY_USER,
    [string]$Password = $env:DEPLOY_PASSWORD,
    [string]$SudoPassword = $env:DEPLOY_SUDO_PASSWORD,

    [string]$ServiceName = $env:DEPLOY_SERVICE,
    [string]$RemoteDir = $env:DEPLOY_REMOTE_DIR,
    [string]$RemoteJarName = $env:DEPLOY_JAR_NAME,
    [string]$HealthUrl = $env:DEPLOY_HEALTH_URL,
    [int]$HealthPort = $(if ($env:DEPLOY_HEALTH_PORT) { [int]$env:DEPLOY_HEALTH_PORT } else { 0 }),

    [switch]$WithTests,
    [switch]$SkipBuild,
    [switch]$SkipClean,
    [switch]$Rollback
)

$ErrorActionPreference = "Stop"

function Invoke-CheckedCommand {
    param(
        [string]$FilePath,
        [string[]]$Arguments
    )
    & $FilePath @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed with exit code ${LASTEXITCODE}: $FilePath $($Arguments -join ' ')"
    }
}

$localConfig = Join-Path $PSScriptRoot "deploy.local.ps1"
if (Test-Path $localConfig) {
    $localValues = & {
        $ServerHost = $null
        $Port = $null
        $User = $null
        $Password = $null
        $SudoPassword = $null
        $ServiceName = $null
        $RemoteDir = $null
        $RemoteJarName = $null
        $HealthUrl = $null
        $HealthPort = $null
        . $localConfig
        @{
            ServerHost    = $ServerHost
            Port          = $Port
            User          = $User
            Password      = $Password
            SudoPassword  = $SudoPassword
            ServiceName   = $ServiceName
            RemoteDir     = $RemoteDir
            RemoteJarName = $RemoteJarName
            HealthUrl     = $HealthUrl
            HealthPort    = $HealthPort
        }
    }
    if ([string]::IsNullOrWhiteSpace($ServerHost) -and -not [string]::IsNullOrWhiteSpace($localValues.ServerHost)) {
        $ServerHost = [string]$localValues.ServerHost
    }
    if ($Port -le 0 -and $localValues.Port) {
        $Port = [int]$localValues.Port
    }
    if ([string]::IsNullOrWhiteSpace($User) -and -not [string]::IsNullOrWhiteSpace($localValues.User)) {
        $User = [string]$localValues.User
    }
    if ([string]::IsNullOrEmpty($Password) -and -not [string]::IsNullOrEmpty($localValues.Password)) {
        $Password = [string]$localValues.Password
    }
    if ([string]::IsNullOrEmpty($SudoPassword) -and -not [string]::IsNullOrEmpty($localValues.SudoPassword)) {
        $SudoPassword = [string]$localValues.SudoPassword
    }
    if ([string]::IsNullOrWhiteSpace($ServiceName) -and -not [string]::IsNullOrWhiteSpace($localValues.ServiceName)) {
        $ServiceName = [string]$localValues.ServiceName
    }
    if ([string]::IsNullOrWhiteSpace($RemoteDir) -and -not [string]::IsNullOrWhiteSpace($localValues.RemoteDir)) {
        $RemoteDir = [string]$localValues.RemoteDir
    }
    if ([string]::IsNullOrWhiteSpace($RemoteJarName) -and -not [string]::IsNullOrWhiteSpace($localValues.RemoteJarName)) {
        $RemoteJarName = [string]$localValues.RemoteJarName
    }
    if ([string]::IsNullOrWhiteSpace($HealthUrl) -and -not [string]::IsNullOrWhiteSpace($localValues.HealthUrl)) {
        $HealthUrl = [string]$localValues.HealthUrl
    }
    if ($HealthPort -le 0 -and $localValues.HealthPort) {
        $HealthPort = [int]$localValues.HealthPort
    }
}

foreach ($req in @(
    @{ Name = "ServerHost"; Value = $ServerHost },
    @{ Name = "User"; Value = $User },
    @{ Name = "ServiceName"; Value = $ServiceName },
    @{ Name = "RemoteDir"; Value = $RemoteDir },
    @{ Name = "RemoteJarName"; Value = $RemoteJarName }
)) {
    if ([string]::IsNullOrWhiteSpace($req.Value)) {
        throw "Missing required setting '$($req.Name)'. Configure it in deploy.local.ps1 (see deploy.local.ps1.example) or pass -$($req.Name)."
    }
}

if ($Port -le 0) {
    $Port = 22
}
if ($HealthPort -le 0 -and -not [string]::IsNullOrWhiteSpace($HealthUrl)) {
    try {
        $uri = [Uri]$HealthUrl
        if ($uri.Port -gt 0) { $HealthPort = $uri.Port }
    } catch { }
}

$effectiveSudoPass = if (-not [string]::IsNullOrEmpty($SudoPassword)) { $SudoPassword } else { $Password }
$sudoPassB64 = if (-not [string]::IsNullOrEmpty($effectiveSudoPass)) {
    [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($effectiveSudoPass))
} else {
    ""
}

$sshTarget = "${User}@${ServerHost}"
# [OPTIONAL] Password-only SSH options. Remove first 2 lines if another server allows SSH keys:
$sshCommonOpts = @(
    "-o", "PubkeyAuthentication=no",
    "-o", "PreferredAuthentications=keyboard-interactive,password",
    "-o", "StrictHostKeyChecking=accept-new"
)

$askpassFile = $null
$prevAskpass = $env:SSH_ASKPASS
$prevAskpassReq = $env:SSH_ASKPASS_REQUIRE
$prevDisplay = $env:DISPLAY
$prevDeployPass = $env:__DEPLOY_PASS

if (-not [string]::IsNullOrEmpty($Password)) {
    $askpassFile = Join-Path ([System.IO.Path]::GetTempPath()) ("askpass_" + [Guid]::NewGuid().ToString("N") + ".cmd")
    Set-Content -Path $askpassFile -Value "@echo off`r`npowershell -NoProfile -Command `"[Environment]::GetEnvironmentVariable('__DEPLOY_PASS')`"" -Encoding ASCII
    $env:__DEPLOY_PASS = $Password
    $env:SSH_ASKPASS = $askpassFile
    $env:SSH_ASKPASS_REQUIRE = "force"
    $env:DISPLAY = ":0"
}

Push-Location $PSScriptRoot
try {
    if ($Rollback) {
        Write-Host "==> Rolling back $ServiceName on $sshTarget..." -ForegroundColor Yellow
        $rollbackScript = @'
set -euo pipefail
SERVICE="__SERVICE__"
JAR_PATH="__REMOTE_DIR__/__JAR_NAME__"
BAK_PATH="${JAR_PATH}.bak"
SUDO_PASS_B64="__SUDO_PASS_B64__"

SUDO_ASKPASS_SH=""
cleanup_askpass() { [ -n "$SUDO_ASKPASS_SH" ] && rm -f "$SUDO_ASKPASS_SH" || true; }
trap cleanup_askpass EXIT
if [ -n "$SUDO_PASS_B64" ]; then
    SUDO_ASKPASS_SH="/tmp/.sudo_askpass_$$.sh"
    (
        umask 077
        printf '#!/bin/sh\nprintf "%%s" "%s" | base64 -d\nprintf "\\n"\n' "$SUDO_PASS_B64" > "$SUDO_ASKPASS_SH"
        chmod 700 "$SUDO_ASKPASS_SH"
    )
    export SUDO_ASKPASS="$SUDO_ASKPASS_SH"
    sudo() { command sudo -A "$@"; }
fi

if [ ! -f "$BAK_PATH" ]; then
    echo "[remote] ERROR: Backup file not found: $BAK_PATH"
    exit 1
fi

echo "[remote] Restoring backup $BAK_PATH -> $JAR_PATH"
sudo cp -f "$BAK_PATH" "${JAR_PATH}.tmp"
sudo mv -f "${JAR_PATH}.tmp" "$JAR_PATH"

echo "[remote] Restarting service $SERVICE..."
sudo systemctl restart "$SERVICE"
sleep 3
sudo systemctl status "$SERVICE" --no-pager -l | head -n 20
'@
        $rollbackScript = $rollbackScript.
            Replace("__SERVICE__", $ServiceName).
            Replace("__REMOTE_DIR__", $RemoteDir).
            Replace("__JAR_NAME__", $RemoteJarName).
            Replace("__SUDO_PASS_B64__", $sudoPassB64) -replace "`r`n", "`n"

        $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($rollbackScript))
        $rbTs = Get-Date -Format "yyyyMMddHHmmss"
        $remoteRbScript = "/tmp/rollback_${ServiceName}_${rbTs}.sh"
        $remoteCmd = "umask 077 && echo $b64 | base64 -d > $remoteRbScript && bash $remoteRbScript; rc=`$?; rm -f $remoteRbScript; exit `$rc"
        Invoke-CheckedCommand -FilePath "ssh" -Arguments (@("-t", "-p", "$Port") + $sshCommonOpts + @($sshTarget, $remoteCmd))
        Write-Host "==> Rollback completed." -ForegroundColor Green
        return
    }

    # 1. Build JAR (Maven: uses .\mvnw.cmd if present, otherwise mvn)
    if (-not $SkipBuild) {
        $mvnCmd = if (Test-Path (Join-Path $PSScriptRoot "mvnw.cmd")) { ".\mvnw.cmd" } else { "mvn" }
        $mavenArgs = @()
        if (-not $SkipClean) { $mavenArgs += "clean" }
        $mavenArgs += "package"
        if (-not $WithTests) { $mavenArgs += "-DskipTests" }

        Write-Host "==> Building project: $mvnCmd $($mavenArgs -join ' ')" -ForegroundColor Cyan
        Invoke-CheckedCommand -FilePath $mvnCmd -Arguments $mavenArgs
    } else {
        Write-Host "==> Skipping Maven build (-SkipBuild)" -ForegroundColor Yellow
    }

    $targetDir = Join-Path $PSScriptRoot "target"
    if (-not (Test-Path $targetDir)) {
        throw "Build directory not found: $targetDir"
    }

    $jarFile = Get-ChildItem -Path $targetDir -Filter "*.jar" |
        Where-Object {
            $_.Name -notlike "original-*.jar" -and
            $_.Name -notlike "*-plain.jar" -and
            $_.Name -notlike "*-sources.jar" -and
            $_.Name -notlike "*-javadoc.jar"
        } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1

    if (-not $jarFile) {
        throw "Executable JAR not found in $targetDir"
    }
    if ($jarFile.Length -lt 1MB) {
        throw "JAR file looks too small ($($jarFile.Length) bytes): $($jarFile.FullName)"
    }

    $sizeMb = [Math]::Round($jarFile.Length / 1MB, 2)
    Write-Host "==> Artifact ready: $($jarFile.Name) ($sizeMb MB)" -ForegroundColor Green

    # 2. Upload JAR to /tmp on remote server
    $timestamp = Get-Date -Format "yyyyMMddHHmmss"
    $remoteTmp = "/tmp/${RemoteJarName}.${timestamp}.new"

    $passHint = if ([string]::IsNullOrEmpty($Password)) { " (enter SSH password)" } else { "" }
    Write-Host "==> Uploading to ${sshTarget}:${remoteTmp}${passHint}..." -ForegroundColor Cyan
    Invoke-CheckedCommand -FilePath "scp" -Arguments (@("-O", "-P", "$Port") + $sshCommonOpts + @($jarFile.FullName, "${sshTarget}:${remoteTmp}"))

    # 3. Replace JAR, restart systemd service, and check health
    $deployScript = @'
set -euo pipefail
SERVICE="__SERVICE__"
OWNER="__OWNER__"
REMOTE_DIR="__REMOTE_DIR__"
JAR_PATH="${REMOTE_DIR}/__JAR_NAME__"
TMP_UPLOAD="__TMP_UPLOAD__"
HEALTH_URL="__HEALTH_URL__"
HEALTH_PORT="__HEALTH_PORT__"
SUDO_PASS_B64="__SUDO_PASS_B64__"

SUDO_ASKPASS_SH=""
cleanup_askpass() { [ -n "$SUDO_ASKPASS_SH" ] && rm -f "$SUDO_ASKPASS_SH" || true; }
trap cleanup_askpass EXIT
if [ -n "$SUDO_PASS_B64" ]; then
    SUDO_ASKPASS_SH="/tmp/.sudo_askpass_$$.sh"
    (
        umask 077
        printf '#!/bin/sh\nprintf "%%s" "%s" | base64 -d\nprintf "\\n"\n' "$SUDO_PASS_B64" > "$SUDO_ASKPASS_SH"
        chmod 700 "$SUDO_ASKPASS_SH"
    )
    export SUDO_ASKPASS="$SUDO_ASKPASS_SH"
    sudo() { command sudo -A "$@"; }
fi

if [ ! -f "$TMP_UPLOAD" ]; then
    echo "[remote] ERROR: Uploaded file not found: $TMP_UPLOAD"
    exit 1
fi

echo "[remote] Deploying $JAR_PATH..."
sudo mkdir -p "$REMOTE_DIR"

if [ -f "$JAR_PATH" ]; then
    sudo cp -f "$JAR_PATH" "${JAR_PATH}.bak"
fi

sudo cp -f "$TMP_UPLOAD" "${JAR_PATH}.tmp"
sudo chown "${OWNER}:${OWNER}" "${JAR_PATH}.tmp" 2>/dev/null || true
sudo chmod 644 "${JAR_PATH}.tmp"
sudo mv -f "${JAR_PATH}.tmp" "$JAR_PATH"
rm -f "$TMP_UPLOAD"

echo "[remote] Restarting systemd service: $SERVICE"
sudo systemctl restart "$SERVICE"

echo "[remote] Waiting for application startup..."
# [OPTIONAL] 30 * 2s = 60s startup timeout; increase 30 -> 60 for slow apps (e.g. heavy DB migrations)
for i in $(seq 1 30); do
    if ! sudo systemctl is-active --quiet "$SERVICE"; then
        echo "[remote] ERROR: Service $SERVICE stopped unexpectedly!"
        sudo journalctl -u "$SERVICE" -n 50 --no-pager
        exit 1
    fi

    if [ -n "$HEALTH_URL" ] && command -v curl >/dev/null 2>&1; then
        if curl -fsS --max-time 2 "$HEALTH_URL" >/dev/null 2>&1; then
            echo "[remote] SUCCESS: Service is UP and responding at $HEALTH_URL"
            sudo systemctl status "$SERVICE" --no-pager -l | head -n 15
            exit 0
        fi
    elif [ "${HEALTH_PORT:-0}" -gt 0 ]; then
        if timeout 2 bash -c "cat < /dev/null > /dev/tcp/127.0.0.1/${HEALTH_PORT}" 2>/dev/null; then
            echo "[remote] SUCCESS: Service is UP and listening on port ${HEALTH_PORT}"
            sudo systemctl status "$SERVICE" --no-pager -l | head -n 15
            exit 0
        fi
    else
        if [ "$i" -ge 3 ]; then
            echo "[remote] SUCCESS: Service $SERVICE is active"
            sudo systemctl status "$SERVICE" --no-pager -l | head -n 15
            exit 0
        fi
    fi

    sleep 2
done

echo "[remote] ERROR: Service did not respond within 60s!"
sudo journalctl -u "$SERVICE" -n 50 --no-pager
exit 1
'@

    $deployScript = $deployScript.
        Replace("__SERVICE__", $ServiceName).
        Replace("__OWNER__", $User).
        Replace("__REMOTE_DIR__", $RemoteDir).
        Replace("__JAR_NAME__", $RemoteJarName).
        Replace("__TMP_UPLOAD__", $remoteTmp).
        Replace("__HEALTH_URL__", $(if ($HealthUrl) { $HealthUrl } else { "" })).
        Replace("__HEALTH_PORT__", "$HealthPort").
        Replace("__SUDO_PASS_B64__", $sudoPassB64) -replace "`r`n", "`n"

    $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($deployScript))
    $remoteScript = "/tmp/deploy_${ServiceName}_${timestamp}.sh"
    $remoteCmd = "umask 077 && echo $b64 | base64 -d > $remoteScript && bash $remoteScript; rc=`$?; rm -f $remoteScript; exit `$rc"

    $sudoHint = if ([string]::IsNullOrEmpty($Password)) { " (enter SSH / sudo password)" } else { "" }
    Write-Host "==> Replacing JAR, restarting service & checking health${sudoHint}..." -ForegroundColor Cyan
    Invoke-CheckedCommand -FilePath "ssh" -Arguments (@("-t", "-p", "$Port") + $sshCommonOpts + @($sshTarget, $remoteCmd))

    Write-Host "==> Deploy finished successfully!" -ForegroundColor Green
}
finally {
    $env:__DEPLOY_PASS = $prevDeployPass
    $env:SSH_ASKPASS = $prevAskpass
    $env:SSH_ASKPASS_REQUIRE = $prevAskpassReq
    $env:DISPLAY = $prevDisplay
    if ($askpassFile -and (Test-Path $askpassFile)) {
        Remove-Item -Path $askpassFile -Force -ErrorAction SilentlyContinue
    }
    Pop-Location
}
