# gosystem

Raccourcis navigateur : tu ouvres `http://go:<port>/<slug>` (ex. `http://go:8080/sonar`) et tu es redirigé vers l’URL définie dans un fichier JSON. Le JSON peut être synchronisé chaque jour depuis une URL statique.

**Auteur : Thibault BOULAY — CTO, Decibell `https://decibell.org`**

## Prérequis

- **macOS / Linux** : `curl` ; **sudo** pour modifier `/etc/hosts` et le crontab. Le script installe **Go** tout seul si besoin (Homebrew, paquets, ou archive officielle go.dev).
- **Windows** : connexion Internet. Le script tente une **élévation UAC** pour l’administrateur (hosts + tâches) ; sans accord, il compile quand même et affiche la marche à suivre. **Go** : winget / Chocolatey si dispo, sinon **téléchargement officiel** dans `%LOCALAPPDATA%\gosystem`.

## Installation clé en main

**macOS / Linux** (depuis la racine du dépôt) :

```bash
chmod +x scripts/install.sh
./scripts/install.sh
```

**Windows** (PowerShell ; de préférence **pas** déjà en admin : le script redemandera l’élévation) :

```powershell
cd chemin\vers\script-go
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force   # une seule fois si besoin
.\scripts\install-windows.ps1
```

Variables utiles avant l’install : `GOSYSTEM_REMOTE_URL` (URL du JSON), `GOSYSTEM_LISTEN_PORT` (défaut `8080`).

### `http://go/sonar` sans `:8080`

Sans port explicite, le navigateur utilise le **port 80**. Il faut donc lancer le serveur sur **80** (droits admin) :

```bash
export GOSYSTEM_REMOTE_URL='https://…/redirects.json'   # optionnel
./scripts/install.sh --port-80
```

- **macOS** : installe un **LaunchDaemon** (root) qui écoute sur 80 et lit ton JSON via `GOSYSTEM_DATA_DIR` (ton dossier utilisateur).
- **Linux** : unité **systemd** système avec `CAP_NET_BIND_SERVICE`, processus sous ton utilisateur.

Ensuite ouvre **`http://go/sonar`** (avec le préfixe **`http://`** — la barre d’adresse ne devine pas toujours `go/sonar` seul).

## Commandes du binaire `gosystem`

| Commande | Rôle |
|----------|------|
| `gosystem serve` | Démarre le serveur HTTP (option `-port`, ou env `GOSYSTEM_PORT`) |
| `gosystem sync` | Télécharge le JSON distant et met à jour le fichier local (`-url` ou `GOSYSTEM_REMOTE_URL`) |
| `gosystem install` | Écrit dans le fichier **hosts** + planifie un sync quotidien (souvent **sudo** / admin) |
| `gosystem uninstall` | Retire le bloc **hosts** et la tâche planifiée |
| `gosystem doctor` | Vérifie l’installation ; `-check-http 127.0.0.1:8080/` teste le serveur |

Compilation manuelle :

```bash
go build -o gosystem ./cmd/gosystem
```

## Configuration du JSON distant

- Par défaut : constante `RemoteJSONURL` dans `internal/config/config.go`
- Ou variable d’environnement **`GOSYSTEM_REMOTE_URL`**

Format du JSON : objet `slug → URL`, par exemple :

```json
{
  "sonar": "https://sonar.example.com",
  "gitlab": "https://gitlab.com"
}
```

## Fichier hosts

L’install ajoute une ligne du type `127.0.0.1 go` pour que le nom **`go`** pointe vers ta machine. Sans `--port-80`, le script utilise le port **8080** → **`http://go:8080/<slug>`**. Avec **`--port-80`**, utilise **`http://go/<slug>`**.

## Emplacement des données

- **macOS** : `~/Library/Application Support/gosystem/redirects.json` (évite souvent les soucis de droits sur `~/.local/share`)
- **Linux** : `~/.local/share/gosystem/redirects.json`
- Partout : surcharge possible avec la variable **`GOSYSTEM_DATA_DIR`**
- **Windows** : `%LOCALAPPDATA%\gosystem\redirects.json`
