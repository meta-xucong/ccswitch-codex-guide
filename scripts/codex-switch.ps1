param(
    [Parameter(Position = 0)]
    [ValidateSet("api", "official", "status", "save-official", "save-api")]
    [string]$Target = "status"
)

$ErrorActionPreference = "Stop"

$CodexHome = Join-Path $env:USERPROFILE ".codex"
$ProfileDir = Join-Path $CodexHome "profiles"
$BackupDir = Join-Path $ProfileDir "switch-backups"
$ConfigPath = Join-Path $CodexHome "config.toml"
$AuthPath = Join-Path $CodexHome "auth.json"

$OfficialConfig = Join-Path $ProfileDir "official.config.toml"
$OfficialAuth = Join-Path $ProfileDir "official.auth.json"
$ApiConfig = Join-Path $ProfileDir "api.config.toml"
$ApiAuth = Join-Path $ProfileDir "api.auth.json"

function Backup-LiveConfig {
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    if (Test-Path -LiteralPath $ConfigPath) {
        Copy-Item -LiteralPath $ConfigPath -Destination (Join-Path $BackupDir "config.$stamp.toml") -Force
    }
    if (Test-Path -LiteralPath $AuthPath) {
        Copy-Item -LiteralPath $AuthPath -Destination (Join-Path $BackupDir "auth.$stamp.json") -Force
    }
}

function Ensure-Profile([string]$configProfile, [string]$authProfile) {
    foreach ($path in @($configProfile, $authProfile)) {
        if (-not (Test-Path -LiteralPath $path)) {
            throw "Missing profile file: $path"
        }
    }
}

function Apply-Profile([string]$configProfile, [string]$authProfile, [string]$name) {
    Ensure-Profile $configProfile $authProfile
    Backup-LiveConfig
    Copy-Item -LiteralPath $configProfile -Destination $ConfigPath -Force
    Copy-Item -LiteralPath $authProfile -Destination $AuthPath -Force
    Write-Host "Codex profile switched to: $name"
    Write-Host "Restart Codex Desktop or running Codex CLI sessions to reload config."
}

function Save-Profile([string]$configProfile, [string]$authProfile, [string]$name) {
    New-Item -ItemType Directory -Force -Path $ProfileDir | Out-Null
    Backup-LiveConfig
    Copy-Item -LiteralPath $ConfigPath -Destination $configProfile -Force
    Copy-Item -LiteralPath $AuthPath -Destination $authProfile -Force
    Write-Host "Current live Codex config saved as profile: $name"
}

function Show-Status {
    $config = if (Test-Path -LiteralPath $ConfigPath) { Get-Content -LiteralPath $ConfigPath -Raw } else { "" }
    $provider = if ($config -match '(?m)^\s*model_provider\s*=\s*"([^"]+)"') { $Matches[1] } else { "(official/default)" }
    $model = if ($config -match '(?m)^\s*model\s*=\s*"([^"]+)"') { $Matches[1] } else { "(unset)" }
    $baseUrl = if ($config -match '(?m)^\s*base_url\s*=\s*"([^"]+)"') { $Matches[1] } else { "(official/default)" }
    $catalog = if ($config -match '(?m)^\s*model_catalog_json\s*=\s*"([^"]+)"') { $Matches[1] } else { "(default/cache)" }

    Write-Host "model_provider: $provider"
    Write-Host "model: $model"
    Write-Host "base_url: $baseUrl"
    Write-Host "model_catalog_json: $catalog"
}

New-Item -ItemType Directory -Force -Path $ProfileDir | Out-Null

switch ($Target) {
    "api" { Apply-Profile $ApiConfig $ApiAuth "api" }
    "official" { Apply-Profile $OfficialConfig $OfficialAuth "official" }
    "save-official" { Save-Profile $OfficialConfig $OfficialAuth "official" }
    "save-api" { Save-Profile $ApiConfig $ApiAuth "api" }
    "status" { Show-Status }
}

