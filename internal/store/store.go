package store

import (
	"encoding/json"
	"os"
	"strings"
	"sync"
)

// Redirects charge le fichier JSON : objet { "slug": "https://..." }.
type Redirects struct {
	mu   sync.RWMutex
	path string
	m    map[string]string
}

func New(path string) *Redirects {
	return &Redirects{path: path, m: make(map[string]string)}
}

func (r *Redirects) Path() string { return r.path }

func (r *Redirects) Load() error {
	data, err := os.ReadFile(r.path)
	if err != nil {
		if os.IsNotExist(err) {
			r.mu.Lock()
			r.m = make(map[string]string)
			r.mu.Unlock()
			return nil
		}
		return err
	}
	var raw map[string]string
	if err := json.Unmarshal(data, &raw); err != nil {
		return err
	}
	norm := make(map[string]string, len(raw))
	for k, v := range raw {
		k = strings.TrimSpace(strings.ToLower(k))
		if k == "" {
			continue
		}
		norm[k] = strings.TrimSpace(v)
	}
	r.mu.Lock()
	r.m = norm
	r.mu.Unlock()
	return nil
}

func (r *Redirects) Lookup(slug string) (url string, ok bool) {
	slug = strings.TrimSpace(strings.ToLower(slug))
	if slug == "" {
		return "", false
	}
	r.mu.RLock()
	defer r.mu.RUnlock()
	url, ok = r.m[slug]
	return url, ok
}

func (r *Redirects) List() map[string]string {
	r.mu.RLock()
	defer r.mu.RUnlock()
	out := make(map[string]string, len(r.m))
	for k, v := range r.m {
		out[k] = v
	}
	return out
}
