package server

import (
	"embed"
	"html/template"
	"log"
	"net/http"
	"sort"
	"strings"

	"script-go/internal/config"
	"script-go/internal/store"
)

//go:embed index.html.tmpl
var indexTemplateFS embed.FS

var indexTmpl = template.Must(template.ParseFS(indexTemplateFS, "index.html.tmpl"))

type indexEntry struct {
	Slug   string
	Target string
}

type indexPage struct {
	Host    string
	Entries []indexEntry
}

func New(st *store.Redirects) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		_ = st.Load()
		path := strings.TrimPrefix(r.URL.Path, "/")
		path = strings.TrimSpace(path)
		if path == "" {
			writeIndex(w, st)
			return
		}
		first := path
		if i := strings.IndexByte(path, '/'); i >= 0 {
			first = path[:i]
		}
		first = strings.ToLower(first)
		target, ok := st.Lookup(first)
		if !ok {
			http.NotFound(w, r)
			return
		}
		http.Redirect(w, r, target, http.StatusFound)
	})
	return mux
}

func writeIndex(w http.ResponseWriter, st *store.Redirects) {
	m := st.List()
	slugs := make([]string, 0, len(m))
	for s := range m {
		slugs = append(slugs, s)
	}
	sort.Strings(slugs)
	entries := make([]indexEntry, 0, len(slugs))
	for _, s := range slugs {
		entries = append(entries, indexEntry{Slug: s, Target: m[s]})
	}
	data := indexPage{
		Host:    config.HostsHostname,
		Entries: entries,
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.WriteHeader(http.StatusOK)
	if err := indexTmpl.Execute(w, data); err != nil {
		log.Printf("template index: %v", err)
	}
}

func ListenAndServe(addr string, st *store.Redirects) error {
	if err := st.Load(); err != nil {
		log.Printf("chargement redirects: %v (démarrage quand même)", err)
	}
	log.Printf("gosystem écoute sur %s — http://%s/&lt;slug&gt;", addr, config.HostsHostname)
	return http.ListenAndServe(addr, New(st))
}
