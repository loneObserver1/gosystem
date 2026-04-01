package doctor

import (
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"time"

	"script-go/internal/config"
	"script-go/internal/hosts"
)

// Report contient le détail des vérifications (texte humain).
func Report(checkHTTP string) string {
	var b strings.Builder
	sep := func() { b.WriteString("\n") }

	remote := os.Getenv("GOSYSTEM_REMOTE_URL")
	if remote == "" {
		remote = config.RemoteJSONURL
	}
	fmt.Fprintf(&b, "URL JSON configurée : %s", remote)
	if strings.Contains(remote, "example.com") {
		b.WriteString("  [ATTENTION] URL d’exemple — configure RemoteJSONURL ou GOSYSTEM_REMOTE_URL.")
	}
	sep()

	dd := config.DataDir()
	fmt.Fprintf(&b, "Répertoire données : %s", dd)
	sep()
	rp := config.RedirectsPath()
	if st, err := os.Stat(rp); err != nil {
		fmt.Fprintf(&b, "Fichier redirects : absent (%v) — lance « gosystem sync » après avoir défini l’URL.", err)
	} else {
		fmt.Fprintf(&b, "Fichier redirects : OK (%d octets)", st.Size())
	}
	sep()

	hpath := hosts.FilePath()
	data, err := os.ReadFile(hpath)
	if err != nil {
		fmt.Fprintf(&b, "Fichier hosts : impossible de lire %s (%v) — droits admin souvent requis pour lecture.", hpath, err)
	} else {
		s := string(data)
		if strings.Contains(s, "127.0.0.1") && strings.Contains(s, config.HostsHostname) && strings.Contains(s, "# BEGIN gosystem") {
			fmt.Fprintf(&b, "Fichier hosts : entrée gosystem pour « %s » détectée.", config.HostsHostname)
		} else {
			fmt.Fprintf(&b, "Fichier hosts : pas de bloc gosystem — lance « sudo gosystem install » (ou admin sous Windows).")
		}
	}
	sep()

	if checkHTTP != "" {
		client := &http.Client{Timeout: 3 * time.Second}
		url := strings.TrimSpace(checkHTTP)
		if !strings.HasPrefix(url, "http://") && !strings.HasPrefix(url, "https://") {
			url = "http://" + url
		}
		resp, err := client.Get(url)
		if err != nil {
			fmt.Fprintf(&b, "Test HTTP %s : échec (%v) — le serveur « gosystem serve » est-il démarré ?", url, err)
		} else {
			_, _ = io.Copy(io.Discard, resp.Body)
			resp.Body.Close()
			fmt.Fprintf(&b, "Test HTTP %s : %s", url, resp.Status)
		}
		sep()
	}

	return strings.TrimRight(b.String(), "\n")
}
