#!/usr/bin/env bash
# gosystem — installation clé en main (macOS + Linux)
# Usage : ./scripts/install.sh
# Variables optionnelles : GOSYSTEM_REMOTE_URL, GOSYSTEM_LISTEN_PORT (défaut 8080)
#   --port-80   → port 80 = URLs http://go/<slug> sans :port (LaunchDaemon root sur macOS,
#                 unité systemd système sur Linux avec CAP_NET_BIND_SERVICE)

set -euo pipefail

LISTEN_PORT="${GOSYSTEM_LISTEN_PORT:-8080}"
SKIP_SERVICE=0
SKIP_GO_INSTALL=0
USE_PORT_80=0

usage() {
  sed -n '1,30p' "$0" | tail -n +2
  exit 0
}

for arg in "$@"; do
  case "$arg" in
    -h|--help) usage ;;
    --skip-service) SKIP_SERVICE=1 ;;
    --skip-sudo-install) SKIP_GO_INSTALL=1 ;;
    --port-80) USE_PORT_80=1 ;;
    --port=*) LISTEN_PORT="${arg#--port=}" ;;
  esac
done

if [[ "$USE_PORT_80" -eq 1 ]]; then
  LISTEN_PORT=80
fi

BAR='================================================================================'

# Étapes importantes (une ligne titre)
block_section() {
  echo ""
  echo "$BAR"
  printf '\033[1m  %s\033[0m\n' "$*"
  echo "$BAR"
}

# Résumé / en-tête multi-lignes (1re ligne en gras)
block_intro() {
  echo ""
  echo "$BAR"
  printf '\033[1m  %s\033[0m\n' "$1"
  shift
  while [[ $# -gt 0 ]]; do printf '  %s\n' "$1"; shift; done
  echo "$BAR"
}

# Avertissements (toutes les lignes en jaune)
block_warn() {
  echo ""
  echo "$BAR"
  while [[ $# -gt 0 ]]; do printf '\033[33m  %s\033[0m\n' "$1"; shift; done
  echo "$BAR"
}

# Erreur courte
block_err() {
  echo "" >&2
  echo "$BAR" >&2
  printf '\033[31m  ✗ %s\033[0m\n' "$*" >&2
  echo "$BAR" >&2
}

# Erreur + explications (lignes suivantes en rouge)
block_err_detail() {
  echo "" >&2
  echo "$BAR" >&2
  while [[ $# -gt 0 ]]; do printf '\033[31m  %s\033[0m\n' "$1" >&2; shift; done
  echo "$BAR" >&2
}

ok() { printf '  \033[32m✓\033[0m %s\n' "$*"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
if [[ -n "${GOSYSTEM_DATA_DIR:-}" ]]; then
  INSTALL_DIR="$GOSYSTEM_DATA_DIR"
else
  case "$(uname -s)" in
    Darwin) INSTALL_DIR="${HOME}/Library/Application Support/gosystem" ;;
    *)      INSTALL_DIR="${HOME}/.local/share/gosystem" ;;
  esac
fi
BIN="${INSTALL_DIR}/gosystem"
LA_PLIST="${HOME}/Library/LaunchAgents/com.gosystem.serve.plist"
SYSTEMD_USER_DIR="${HOME}/.config/systemd/user"
SYSTEMD_UNIT="${SYSTEMD_USER_DIR}/gosystem-serve.service"

# Go minimal : 1.22 (aligné sur go.mod)
go_version_ok() {
  command -v go >/dev/null 2>&1 || return 1
  local gv maj min
  gv="$(go env GOVERSION 2>/dev/null | sed 's/^go//' || true)"
  [[ -z "$gv" ]] && gv="$(go version 2>/dev/null | awk '{print $3}' | sed 's/^go//' || true)"
  [[ -z "$gv" ]] && return 1
  IFS=. read -r maj min _ <<<"$gv"
  maj="${maj:-0}"
  min="${min:-0}"
  (( maj > 1 )) && return 0
  (( maj == 1 && min >= 22 )) && return 0
  return 1
}

prepend_local_go() {
  [[ -x "$INSTALL_DIR/go/bin/go" ]] || return 1
  export PATH="$INSTALL_DIR/go/bin:$PATH"
  return 0
}

install_go_portable() {
  local ver goos arch tarball url
  block_section "Installation de Go (archive officielle go.dev, sans interaction)…"
  ver="$(curl -fsSL --connect-timeout 15 https://go.dev/VERSION?m=text | tr -d '\r\n')"
  [[ "$ver" == go* ]] || { block_err "Version Go inattendue : $ver"; return 1; }
  goos="$(uname -s | tr '[:upper:]' '[:lower:]')"
  case "$(uname -m)" in
    x86_64|amd64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) block_err "Architecture non prise en charge : $(uname -m)"; return 1 ;;
  esac
  if [[ "$goos" != "darwin" && "$goos" != "linux" ]]; then
    block_err "OS non pris en charge : $goos"
    return 1
  fi
  tarball="${ver}.${goos}-${arch}.tar.gz"
  url="https://go.dev/dl/${tarball}"
  mkdir -p "$INSTALL_DIR"
  rm -rf "$INSTALL_DIR/go"
  curl -fsSL --connect-timeout 30 --max-time 300 "$url" -o "$INSTALL_DIR/$tarball" || {
    block_err "Téléchargement Go échoué ($url)"
    return 1
  }
  tar -C "$INSTALL_DIR" -xzf "$INSTALL_DIR/$tarball" || return 1
  rm -f "$INSTALL_DIR/$tarball"
  export PATH="$INSTALL_DIR/go/bin:$PATH"
  chmod +x "$INSTALL_DIR/go/bin/go" 2>/dev/null || true
  ok "Go extrait dans $INSTALL_DIR/go"
}

install_go_brew() {
  command -v brew >/dev/null 2>&1 || return 1
  block_section "Installation de Go via Homebrew…"
  brew install go || return 1
}

install_go_linux_pkg() {
  if command -v apt-get >/dev/null 2>&1; then
    block_section "Installation de Go via apt (sudo requis pour cette étape)…"
    sudo env DEBIAN_FRONTEND=noninteractive apt-get update -qq || return 1
    sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y golang-go || return 1
    return 0
  fi
  if command -v dnf >/dev/null 2>&1; then
    block_section "Installation de Go via dnf (sudo)…"
    sudo dnf install -y golang || return 1
    return 0
  fi
  if command -v pacman >/dev/null 2>&1; then
    block_section "Installation de Go via pacman (sudo)…"
    sudo pacman -Sy --noconfirm go || return 1
    return 0
  fi
  if command -v zypper >/dev/null 2>&1; then
    block_section "Installation de Go via zypper (sudo)…"
    sudo zypper install -y go || return 1
    return 0
  fi
  return 1
}

ensure_go() {
  prepend_local_go && go_version_ok && {
    ok "Go détecté : $(go version)"
    return 0
  }

  if go_version_ok; then
    ok "Go détecté : $(go version)"
    return 0
  fi

  local os
  os="$(uname -s)"

  if [[ "$os" == "Darwin" ]]; then
    if install_go_brew; then
      hash -r 2>/dev/null || true
      if go_version_ok; then
        ok "Go détecté : $(go version)"
        return 0
      fi
      block_warn "Homebrew a installé une version de Go trop ancienne ou PATH incorrect — essai archive officielle."
    fi
  fi

  if [[ "$os" == "Linux" ]] && install_go_linux_pkg; then
    hash -r 2>/dev/null || true
    if go_version_ok; then
      ok "Go détecté : $(go version)"
      return 0
    fi
    block_warn "Paquet golang du dépôt trop ancien ou PATH incorrect — essai archive officielle."
  fi

  if install_go_portable; then
    if go_version_ok; then
      ok "Go prêt : $(go version)"
      return 0
    fi
  fi

  block_err_detail \
    "Impossible d’obtenir Go 1.22+ automatiquement." \
    "" \
    "Ce qu’il manque : compilateur Go 1.22+ dans le PATH." \
    "  macOS : brew install go  ou  https://go.dev/dl/" \
    "  Linux : sudo apt install golang-go  ou  https://go.dev/dl/" \
    "  Vérifie aussi ta connexion Internet (téléchargement go.dev)."
  exit 1
}

block_intro \
  "gosystem — vérification et installation" \
  "  Répertoire du projet : $REPO_ROOT" \
  "  Binaire cible        : $BIN" \
  "  Port HTTP            : $LISTEN_PORT (URL navigateur : http://go:${LISTEN_PORT}/<slug>)"

block_warn \
  "Une étape modifiera /etc/hosts et le planificateur (crontab)." \
  "Le mot de passe sudo sera demandé." \
  "" \
  "Si tu ne peux pas utiliser sudo : ./scripts/install.sh --skip-sudo-install puis configure à la main."

ensure_go

# --- Avertissement URL exemple ---
if [[ -f "$REPO_ROOT/internal/config/config.go" ]] && grep -q 'example.com' "$REPO_ROOT/internal/config/config.go" 2>/dev/null; then
  if [[ -z "${GOSYSTEM_REMOTE_URL:-}" ]]; then
    block_warn \
      "RemoteJSONURL pointe encore vers example.com." \
      "" \
      "Définis une URL réelle, par exemple :" \
      "  export GOSYSTEM_REMOTE_URL='https://ton-site/static/redirects.json'" \
      "Puis relance ce script, ou plus tard :" \
      "  $BIN sync -url 'https://…'"
  fi
fi

mkdir -p "$INSTALL_DIR"
block_section "Compilation…"
( cd "$REPO_ROOT" && go build -o "$BIN" ./cmd/gosystem )
chmod +x "$BIN"
ok "Binaire compilé."

block_section "Diagnostic (avant install système)…"
"$BIN" doctor || true

# --- install hosts + crontab (sudo) ---
if [[ "$SKIP_GO_INSTALL" -eq 1 ]]; then
  block_warn "Étape sudo ignorée (--skip-sudo-install)."
else
  block_section "Installation hosts + tâche quotidienne (sudo requis)"
  echo "  Saisis ton mot de passe administrateur si demandé."
  if ! sudo -v; then
    block_err_detail \
      "sudo impossible — sans droits administrateur on ne peut pas modifier /etc/hosts ni le crontab." \
      "" \
      "Ce qu’il manque : un compte avec sudo sur cette machine." \
      "Binaire déjà compilé : $BIN" \
      "" \
      "Quand tu as sudo, lance :" \
      "  sudo env PATH=\"\$PATH\" HOME=\"$HOME\" GOSYSTEM_REMOTE_URL=\"\${GOSYSTEM_REMOTE_URL:-}\" \"$BIN\" install"
    exit 1
  fi
  sudo env PATH="$PATH" HOME="$HOME" \
    GOSYSTEM_REMOTE_URL="${GOSYSTEM_REMOTE_URL:-}" \
    "$BIN" install
  ok "gosystem install (hosts + planificateur) terminé."
fi

# --- service au démarrage : serve ---
if [[ "$SKIP_SERVICE" -eq 1 ]]; then
  block_warn \
    "Service de démarrage ignoré (--skip-service)." \
    "" \
    "Démarre le serveur manuellement :" \
    "  \"$BIN\" serve -port \"$LISTEN_PORT\""
else
  OS="$(uname -s)"
  case "$OS" in
    Darwin)
      REMOTE_XML=""
      if [[ -n "${GOSYSTEM_REMOTE_URL:-}" ]]; then
        if command -v python3 >/dev/null 2>&1; then
          REMOTE_XML="$(GOSYSTEM_REMOTE_URL="$GOSYSTEM_REMOTE_URL" python3 -c "import os, xml.sax.saxutils as x; v=x.escape(os.environ['GOSYSTEM_REMOTE_URL']); print(f'<key>GOSYSTEM_REMOTE_URL</key><string>{v}</string>')")"
        else
          block_warn \
            "python3 absent — GOSYSTEM_REMOTE_URL non ajoutée au plist." \
            "Édite à la main le fichier plist du service."
        fi
      fi
      DATA_DIR_XML=""
      if command -v python3 >/dev/null 2>&1; then
        DATA_DIR_XML="$(INSTALL_DIR="$INSTALL_DIR" python3 -c "import os, xml.sax.saxutils as x; v=x.escape(os.environ['INSTALL_DIR']); print(f'<key>GOSYSTEM_DATA_DIR</key><string>{v}</string>')")"
      else
        DATA_DIR_XML="<key>GOSYSTEM_DATA_DIR</key><string>$(printf '%s' "$INSTALL_DIR" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')</string>"
      fi

      if [[ "$LISTEN_PORT" == "80" ]]; then
        block_section "Configuration macOS — port 80 (LaunchDaemon root, http://go/<slug>)"
        block_warn \
          "Le serveur tourne en root sur le port 80 uniquement pour écouter." \
          "Tes données restent dans ton dossier utilisateur (GOSYSTEM_DATA_DIR dans le plist)."
        LD_PLIST="/Library/LaunchDaemons/com.gosystem.serve.plist"
        launchctl bootout "gui/$(id -u)" "$LA_PLIST" 2>/dev/null || true
        rm -f "$LA_PLIST"
        TMP_LD="$(mktemp)"
        cat > "$TMP_LD" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.gosystem.serve</string>
  <key>ProgramArguments</key>
  <array>
    <string>$BIN</string>
    <string>serve</string>
    <string>-port</string>
    <string>80</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>GOSYSTEM_PORT</key>
    <string>80</string>
    $DATA_DIR_XML
    $REMOTE_XML
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
</dict>
</plist>
EOF
        sudo mv "$TMP_LD" "$LD_PLIST"
        sudo chown root:wheel "$LD_PLIST"
        sudo chmod 644 "$LD_PLIST"
        sudo launchctl bootout system "$LD_PLIST" 2>/dev/null || true
        sudo launchctl bootstrap system "$LD_PLIST"
        sudo launchctl kickstart -k system/com.gosystem.serve 2>/dev/null || true
        ok "LaunchDaemon $LD_PLIST chargé (port 80)."
      else
        block_section "Configuration du service macOS (LaunchAgent, port $LISTEN_PORT)…"
        sudo launchctl bootout system /Library/LaunchDaemons/com.gosystem.serve.plist 2>/dev/null || true
        sudo rm -f /Library/LaunchDaemons/com.gosystem.serve.plist
        mkdir -p "$(dirname "$LA_PLIST")"
        cat > "$LA_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.gosystem.serve</string>
  <key>ProgramArguments</key>
  <array>
    <string>$BIN</string>
    <string>serve</string>
    <string>-port</string>
    <string>$LISTEN_PORT</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>GOSYSTEM_PORT</key>
    <string>$LISTEN_PORT</string>
    $REMOTE_XML
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
</dict>
</plist>
EOF
        launchctl bootout "gui/$(id -u)" "$LA_PLIST" 2>/dev/null || true
        launchctl bootstrap "gui/$(id -u)" "$LA_PLIST"
        launchctl kickstart -k "gui/$(id -u)/com.gosystem.serve" 2>/dev/null || true
        ok "LaunchAgent com.gosystem.serve chargé."
      fi
      ;;
    Linux)
      if [[ "$LISTEN_PORT" == "80" ]]; then
        block_section "Configuration Linux — port 80 (systemd + CAP_NET_BIND_SERVICE)"
        RUN_AS="${SUDO_USER:-$USER}"
        if [[ "$RUN_AS" == "root" ]]; then
          block_err "Lance ./scripts/install.sh en tant qu’utilisateur normal (sudo demandé plus tard), pas en root pur."
          exit 1
        fi
        systemctl --user disable --now gosystem-serve.service 2>/dev/null || true
        LD_SYS="/etc/systemd/system/gosystem-serve.service"
        REMOTE_LINE=""
        if [[ -n "${GOSYSTEM_REMOTE_URL:-}" ]]; then
          _eu="${GOSYSTEM_REMOTE_URL//\\/\\\\}"
          _eu="${_eu//\"/\\\"}"
          REMOTE_LINE="Environment=\"GOSYSTEM_REMOTE_URL=$_eu\""
        fi
        _dd_escaped="${INSTALL_DIR//\\/\\\\}"
        _dd_escaped="${_dd_escaped//\"/\\\"}"
        tmp_sys="$(mktemp)"
        cat > "$tmp_sys" <<EOF
[Unit]
Description=gosystem — http://go/ (port 80)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$RUN_AS
Group=$RUN_AS
Environment="GOSYSTEM_DATA_DIR=$_dd_escaped"
Environment=GOSYSTEM_PORT=80
$REMOTE_LINE
ExecStart=$BIN serve -port 80
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
        sudo mv "$tmp_sys" "$LD_SYS"
        sudo systemctl daemon-reload
        sudo systemctl enable --now gosystem-serve.service
        ok "Service système gosystem-serve actif (port 80)."
      elif command -v systemctl >/dev/null 2>&1 && systemctl --user is-system-running >/dev/null 2>&1; then
        sudo systemctl disable --now gosystem-serve.service 2>/dev/null || true
        sudo rm -f /etc/systemd/system/gosystem-serve.service
        sudo systemctl daemon-reload 2>/dev/null || true
        block_section "Configuration du service Linux (systemd utilisateur, port $LISTEN_PORT)…"
        mkdir -p "$SYSTEMD_USER_DIR"
        REMOTE_LINE=""
        if [[ -n "${GOSYSTEM_REMOTE_URL:-}" ]]; then
          _eu="${GOSYSTEM_REMOTE_URL//\\/\\\\}"
          _eu="${_eu//\"/\\\"}"
          REMOTE_LINE="Environment=\"GOSYSTEM_REMOTE_URL=$_eu\""
        fi
        cat > "$SYSTEMD_UNIT" <<EOF
[Unit]
Description=gosystem — redirections http://go:$LISTEN_PORT/
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$BIN serve -port $LISTEN_PORT
Environment=GOSYSTEM_PORT=$LISTEN_PORT
$REMOTE_LINE
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
EOF
        systemctl --user daemon-reload
        systemctl --user enable --now gosystem-serve.service
        ok "Unit gosystem-serve.service active."
      else
        block_warn \
          "systemd --user indisponible (session sans user manager ou OS sans systemd)." \
          "" \
          "Démarre manuellement en arrière-plan, par exemple :" \
          "  nohup \"$BIN\" serve -port \"$LISTEN_PORT\" >> \"$INSTALL_DIR/serve.log\" 2>&1 &" \
          "" \
          "Sur une machine sans session graphique :" \
          "  sudo loginctl enable-linger \"$USER\""
      fi
      ;;
    *)
      block_warn \
        "OS inconnu ($OS) : pas de service auto configuré." \
        "" \
        "Lance manuellement :" \
        "  \"$BIN\" serve -port \"$LISTEN_PORT\""
      ;;
  esac
fi

sleep 1
block_section "Diagnostic final…"
"$BIN" doctor -check-http "127.0.0.1:${LISTEN_PORT}/" || true

if [[ "$LISTEN_PORT" == "80" ]]; then
  block_intro \
    "Terminé — port 80 actif." \
    "  Navigateur : http://go/<slug>  (ex. http://go/sonar) — pense à taper http:// devant go" \
    "  Sync manuel : \"$BIN\" sync" \
    "  Arrêt macOS (LaunchDaemon) : sudo launchctl bootout system /Library/LaunchDaemons/com.gosystem.serve.plist" \
    "  Arrêt Linux : sudo systemctl stop gosystem-serve.service"
else
  block_intro \
    "Terminé." \
    "  Navigateur : http://go:${LISTEN_PORT}/<slug>  (ex. http://go:${LISTEN_PORT}/sonar)" \
    "  Sync manuel : \"$BIN\" sync" \
    "  Arrêt service macOS : launchctl bootout gui/\$(id -u) \"$LA_PLIST\"" \
    "  Arrêt service Linux : systemctl --user stop gosystem-serve.service"
fi
echo
