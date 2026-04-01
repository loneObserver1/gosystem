# gosystem — installation clé en main (Windows)
# Usage : .\scripts\install-windows.ps1
# Variables optionnelles : GOSYSTEM_REMOTE_URL, GOSYSTEM_LISTEN_PORT (défaut 8080)

$ErrorActionPreference = "Stop"

$script:Bar = "================================================================================"

function Write-Step {
    param([string]$Msg)
    Write-Host ""
    Write-Host $script:Bar -ForegroundColor Cyan
    Write-Host "  $Msg" -ForegroundColor Cyan
    Write-Host $script:Bar -ForegroundColor Cyan
}

function Write-Ok { param([string]$Msg) Write-Host "  [OK] $Msg" -ForegroundColor Green }

# Avertissements : une ou plusieurs lignes entre barres
function Write-Warn {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Lines)
    Write-Host ""
    Write-Host $script:Bar
    foreach ($l in $Lines) { Write-Host "  $l" -ForegroundColor Yellow }
    Write-Host $script:Bar
}

# Erreurs : une ou plusieurs lignes entre barres
function Write-Err {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Lines)
    Write-Host ""
    Write-Host $script:Bar -ForegroundColor Red
    foreach ($l in $Lines) { Write-Host "  $l" -ForegroundColor Red }
    Write-Host $script:Bar -ForegroundColor Red
}

function Test-GoAvailable {
    $g = Get-Command go -ErrorAction SilentlyContinue
    if (-not $g) { return $false }
    try {
        $verLine = go env GOVERSION 2>$null
        if (-not $verLine) { $verLine = (go version) -replace '^go version go', 'go' }
        $verLine = $verLine.Trim() -replace '^go', ''
        $parts = $verLine.Split('.')
        $maj = [int]$parts[0]
        $min = [int]$parts[1]
        return ($maj -gt 1 -or ($maj -eq 1 -and $min -ge 22))
    } catch {
        return $false
    }
}

function Update-PathFromRegistry {
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($machine -or $user) {
        $env:Path = "$machine;$user"
    }
}

function Install-GoPortable {
    param([string]$DestParent)
    Write-Step "Téléchargement de Go (archive officielle, sans droits admin requis)"
    $ver = (Invoke-RestMethod -Uri "https://go.dev/VERSION?m=text" -TimeoutSec 30).Trim()
    if (-not $ver.StartsWith("go")) { throw "Version Go inattendue : $ver" }
    $goArch = "amd64"
    if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { $goArch = "arm64" }
    $zipName = "$ver.windows-$goArch.zip"
    $url = "https://go.dev/dl/$zipName"
    $zipPath = Join-Path $env:TEMP $zipName
    Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing -TimeoutSec 120
    $sdkRoot = Join-Path $DestParent "go-sdk-tmp"
    if (Test-Path $sdkRoot) { Remove-Item -Recurse -Force $sdkRoot }
    Expand-Archive -Path $zipPath -DestinationPath $sdkRoot -Force
    $goBin = Join-Path $sdkRoot "go\bin\go.exe"
    if (-not (Test-Path $goBin)) { throw "Extraction Go invalide : $goBin introuvable" }
    $final = Join-Path $DestParent "go"
    if (Test-Path $final) { Remove-Item -Recurse -Force $final }
    Move-Item (Join-Path $sdkRoot "go") $final
    Remove-Item -Recurse -Force $sdkRoot -ErrorAction SilentlyContinue
    Remove-Item $zipPath -Force -ErrorAction SilentlyContinue
    $env:Path = "$(Join-Path $final 'bin');$env:Path"
    Write-Ok "Go installé en local : $final"
}

function Install-GoWinget {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return $false }
    Write-Step "Installation de Go via winget"
    & winget install -e --id GoLang.Go --accept-package-agreements --accept-source-agreements --silent
    if ($LASTEXITCODE -ne 0) { return $false }
    Update-PathFromRegistry
    return (Test-GoAvailable)
}

function Install-GoChoco {
    if (-not (Get-Command choco -ErrorAction SilentlyContinue)) { return $false }
    Write-Step "Installation de Go via Chocolatey"
    & choco install golang -y
    if ($LASTEXITCODE -ne 0) { return $false }
    Update-PathFromRegistry
    return (Test-GoAvailable)
}

function Ensure-Go {
    param([string]$InstallDirForPortable, [bool]$PreferPackageManagers)
    Update-PathFromRegistry
    if (Test-GoAvailable) {
        Write-Ok ("Go détecté : " + (go version))
        return
    }
    if ($PreferPackageManagers) {
        if (Get-Command winget -ErrorAction SilentlyContinue) {
            if (Install-GoWinget) { return }
            Write-Warn "winget : échec ou Go toujours absent du PATH — essai suivant."
        }
        if (Install-GoChoco) { return }
    }
    try {
        New-Item -ItemType Directory -Force -Path $InstallDirForPortable | Out-Null
        Install-GoPortable -DestParent $InstallDirForPortable
    } catch {
        Write-Err "Impossible d’installer Go automatiquement : $($_.Exception.Message)" "" `
            "Ce qu’il manque : Go 1.22+ dans le PATH." `
            "Fais l’un des suivants puis relance ce script :" `
            "  - https://go.dev/dl/  (installateur MSI)" `
            "  - winget install GoLang.Go" `
            "  - choco install golang"
        exit 1
    }
    if (-not (Test-GoAvailable)) {
        Write-Err "Go installé mais toujours non détecté. Rouvre PowerShell et relance."
        exit 1
    }
    Write-Ok ("Go prêt : " + (go version))
}

# --- Chemins & droits ---
$ListenPort = if ($env:GOSYSTEM_LISTEN_PORT) { $env:GOSYSTEM_LISTEN_PORT } else { "8080" }
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$RepoRoot = (Resolve-Path (Join-Path $ScriptDir "..")).Path
$InstallDir = Join-Path $env:LOCALAPPDATA "gosystem"
$BinPath = Join-Path $InstallDir "gosystem.exe"
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

Write-Host ""
Write-Host $script:Bar -ForegroundColor Cyan
Write-Host "  gosystem — vérification et installation" -ForegroundColor Cyan
Write-Host "  Projet          : $RepoRoot"
Write-Host "  Binaire cible   : $BinPath"
Write-Host "  Port HTTP       : $ListenPort  →  http://go:${ListenPort}/<slug>"
Write-Host "  Administrateur  : $IsAdmin"
Write-Host $script:Bar -ForegroundColor Cyan

# --- Sans admin : tenter une relance élevée (hosts + tâches) ---
if (-not $IsAdmin) {
    Write-Warn "Le mode administrateur est requis pour modifier le fichier hosts et enregistrer les tâches planifiées." `
        "Une fenêtre UAC va s’ouvrir — accepte pour continuer en mode administrateur."
    $scriptPath = $MyInvocation.MyCommand.Path
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "powershell.exe"
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
        $psi.UseShellExecute = $true
        $psi.Verb = "runas"
        $p = [System.Diagnostics.Process]::Start($psi)
        $p.WaitForExit()
        exit $p.ExitCode
    } catch {
        Write-Warn "Élévation refusée ou impossible." "On continue sans droits admin : Go + compilation uniquement."
        Ensure-Go -InstallDirForPortable $InstallDir -PreferPackageManagers $false
        New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
        Write-Step "Compilation (sans install système)"
        Push-Location $RepoRoot
        try { go build -o $BinPath .\cmd\gosystem } finally { Pop-Location }
        Write-Ok "Binaire : $BinPath"
        Write-Err "Pour terminer (hosts + tâches + démarrage auto) :" "" `
            "1. Clic droit sur « Windows PowerShell » ou « Terminal »" `
            "2. « Exécuter en tant qu’administrateur »" `
            "3. Puis :" `
            "     cd `"$RepoRoot`"" `
            "     .\scripts\install-windows.ps1" `
            "" `
            "(Le binaire est déjà compilé — l’étape admin ira plus vite.)"
        exit 1
    }
}

# --- Admin : Go puis suite complète ---
Ensure-Go -InstallDirForPortable $InstallDir -PreferPackageManagers $true

# --- URL exemple ---
$cfg = Join-Path $RepoRoot "internal\config\config.go"
if ((Test-Path $cfg) -and (Select-String -Path $cfg -Pattern "example.com" -Quiet)) {
    if (-not $env:GOSYSTEM_REMOTE_URL) {
        Write-Warn "RemoteJSONURL pointe encore vers example.com." "" `
            "Définis une URL réelle, puis relance ou exécute plus tard :" `
            '  $env:GOSYSTEM_REMOTE_URL = "https://ton-site/static/redirects.json"' `
            "  & `"$BinPath`" sync"
    }
}

New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null

Write-Step "Compilation"
Push-Location $RepoRoot
try {
    go build -o $BinPath .\cmd\gosystem
} finally {
    Pop-Location
}
Write-Ok "Binaire compilé."

Write-Step "Diagnostic (avant install système)"
& $BinPath doctor

Write-Step "Installation hosts + tâche sync quotidienne (gosystem install)"
if ($env:GOSYSTEM_REMOTE_URL) { Set-Item -Path "env:GOSYSTEM_REMOTE_URL" -Value $env:GOSYSTEM_REMOTE_URL }
& $BinPath install
Write-Ok "gosystem install terminé."

Write-Step "Tâche planifiée — serveur au démarrage (port $ListenPort)"
$taskName = "GoSystemServe"
schtasks /Delete /TN $taskName /F 2>$null | Out-Null
$tr = "`"$BinPath`" serve -port $ListenPort"
$create = schtasks /Create /TN $taskName /TR $tr /SC ONLOGON /RL LIMITED /F 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Warn "Création de la tâche $taskName échouée : $create" "" `
        "Démarre manuellement :" `
        "  & `"$BinPath`" serve -port $ListenPort"
} else {
    Write-Ok "Tâche $taskName : exécution à chaque ouverture de session."
    schtasks /Run /TN $taskName 2>$null | Out-Null
}

Start-Sleep -Seconds 2

Write-Step "Diagnostic final"
& $BinPath doctor -check-http "127.0.0.1:${ListenPort}/"

Write-Host ""
Write-Host $script:Bar -ForegroundColor Cyan
Write-Host "  Terminé." -ForegroundColor Cyan
Write-Host "  Navigateur : http://go:${ListenPort}/<slug>"
Write-Host "  Sync manuel : & `"$BinPath`" sync"
Write-Host "  Désinstaller tâche serveur : schtasks /Delete /TN GoSystemServe /F"
Write-Host "  Désinstaller sync + hosts   : & `"$BinPath`" uninstall"
Write-Host $script:Bar -ForegroundColor Cyan
Write-Host ""
