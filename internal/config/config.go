package config

import (
	"os"
	"path/filepath"
	"runtime"
)

// RemoteJSONURL est l’URL du JSON hébergé sur ton site statique (à personnaliser).
const RemoteJSONURL = "https://example.com/static/redirects.json"

const (
	HostsHostname = "go"
	// ListenPort : 80 permet d’utiliser http://go/sonar sans :port (nécessite droits admin).
	// Sinon utilise 8080 et ouvre http://go:8080/sonar
	DefaultListenPort = "80"
)

func DataDir() string {
	if d := os.Getenv("GOSYSTEM_DATA_DIR"); d != "" {
		return d
	}
	home, _ := os.UserHomeDir()
	if home == "" {
		return "."
	}
	switch runtime.GOOS {
	case "windows":
		return filepath.Join(home, "AppData", "Local", "gosystem")
	case "darwin":
		// Préféré sur macOS (souvent inscriptible si ~/.local appartient à root / politique entreprise).
		return filepath.Join(home, "Library", "Application Support", "gosystem")
	default:
		return filepath.Join(home, ".local", "share", "gosystem")
	}
}

func RedirectsPath() string {
	return filepath.Join(DataDir(), "redirects.json")
}
