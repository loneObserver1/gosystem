package main

import (
	"flag"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"runtime"

	"script-go/internal/config"
	"script-go/internal/doctor"
	"script-go/internal/hosts"
	"script-go/internal/scheduler"
	"script-go/internal/server"
	"script-go/internal/store"
	"script-go/internal/syncjson"
)

func main() {
	log.SetFlags(0)
	if len(os.Args) < 2 {
		usage()
		os.Exit(2)
	}
	switch os.Args[1] {
	case "serve":
		cmdServe(os.Args[2:])
	case "sync":
		cmdSync(os.Args[2:])
	case "install":
		cmdInstall(os.Args[2:])
	case "uninstall":
		cmdUninstall(os.Args[2:])
	case "doctor":
		cmdDoctor(os.Args[2:])
	default:
		usage()
		os.Exit(2)
	}
}

func usage() {
	fmt.Fprintf(os.Stderr, `gosystem — raccourcis navigateur http://go/<slug>

Commandes:
  serve     démarre le serveur HTTP local (redirections depuis le JSON)
  sync      télécharge le JSON distant et remplace le fichier local
  install   écrit dans le fichier hosts + planifie sync quotidien (souvent root/admin)
  uninstall retire le bloc hosts et la tâche planifiée
  doctor    vérifie l’installation (hosts, JSON, connectivité optionnelle)

Configurer l’URL du JSON : édite RemoteJSONURL dans internal/config/config.go
ou variable d’environnement GOSYSTEM_REMOTE_URL.

Exemple navigateur : http://go/sonar  (nécessite entrée hosts + serveur sur le port 80,
ou http://go:8080/sonar si tu utilises -port 8080)

`)
}

func cmdServe(args []string) {
	fs := flag.NewFlagSet("serve", flag.ExitOnError)
	port := fs.String("port", envOr("GOSYSTEM_PORT", config.DefaultListenPort), "port d’écoute (80 = http://go/slug sans :port, nécessite admin)")
	_ = fs.Parse(args)

	st := store.New(config.RedirectsPath())
	addr := ":" + *port
	if err := server.ListenAndServe(addr, st); err != nil {
		log.Fatal(err)
	}
}

func cmdSync(args []string) {
	fs := flag.NewFlagSet("sync", flag.ExitOnError)
	remote := fs.String("url", envOr("GOSYSTEM_REMOTE_URL", config.RemoteJSONURL), "URL du JSON (override)")
	_ = fs.Parse(args)

	local := config.RedirectsPath()
	log.Printf("sync: %s -> %s", *remote, local)
	if err := syncjson.FetchAndSave(*remote, local); err != nil {
		log.Fatal(err)
	}
	log.Println("sync OK")
}

func cmdInstall(args []string) {
	fs := flag.NewFlagSet("install", flag.ExitOnError)
	skipHosts := fs.Bool("skip-hosts", false, "ne pas modifier le fichier hosts")
	skipCron := fs.Bool("skip-scheduler", false, "ne pas ajouter cron / tâche planifiée")
	_ = fs.Parse(args)

	exe, err := os.Executable()
	if err != nil {
		log.Fatal(err)
	}
	exe, err = filepath.EvalSymlinks(exe)
	if err != nil {
		log.Fatal(err)
	}
	exe, err = filepath.Abs(exe)
	if err != nil {
		log.Fatal(err)
	}

	if !*skipHosts {
		if err := hosts.Apply(config.HostsHostname); err != nil {
			log.Fatalf("hosts: %v\nSur Unix/macOS : sudo gosystem install\nSur Windows : invite en administrateur", err)
		}
		log.Printf("hosts : 127.0.0.1 %s", config.HostsHostname)
	}

	if !*skipCron {
		if err := scheduler.InstallDaily(exe); err != nil {
			log.Fatalf("planificateur: %v", err)
		}
		if runtime.GOOS == "windows" {
			log.Println("tâche planifiée : GoSystemDailySync (chaque jour 8h00)")
		} else {
			log.Println("crontab : sync quotidien 8h00")
		}
	}

	if err := syncjson.FetchAndSave(envOr("GOSYSTEM_REMOTE_URL", config.RemoteJSONURL), config.RedirectsPath()); err != nil {
		log.Printf("premier sync échoué (tu peux relancer : gosystem sync): %v", err)
	} else {
		log.Println("premier sync OK")
	}

	log.Println("install terminé. Lance le serveur : gosystem serve (sudo si port 80)")
}

func cmdUninstall(args []string) {
	fs := flag.NewFlagSet("uninstall", flag.ExitOnError)
	skipHosts := fs.Bool("skip-hosts", false, "ne pas toucher au hosts")
	skipCron := fs.Bool("skip-scheduler", false, "ne pas retirer cron / tâche")
	_ = fs.Parse(args)

	if !*skipHosts {
		if err := hosts.Remove(); err != nil {
			log.Fatalf("hosts: %v", err)
		}
		log.Println("bloc hosts gosystem retiré")
	}
	if !*skipCron {
		_ = scheduler.UninstallDaily()
		log.Println("planificateur retiré")
	}
}

func cmdDoctor(args []string) {
	fs := flag.NewFlagSet("doctor", flag.ExitOnError)
	check := fs.String("check-http", "", "ex. 127.0.0.1:8080 ou http://go:8080/ pour tester le serveur")
	_ = fs.Parse(args)
	fmt.Println(doctor.Report(*check))
}

func envOr(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}
