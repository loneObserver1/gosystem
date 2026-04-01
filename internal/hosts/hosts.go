package hosts

import (
	"fmt"
	"os"
	"runtime"
	"strings"
)

const (
	markerBegin = "# BEGIN gosystem"
	markerEnd   = "# END gosystem"
)

func FilePath() string {
	if runtime.GOOS == "windows" {
		return `C:\Windows\System32\drivers\etc\hosts`
	}
	return "/etc/hosts"
}

func stripGosystemBlock(s string) string {
	for {
		i := strings.Index(s, markerBegin)
		if i < 0 {
			return s
		}
		rest := s[i+len(markerBegin):]
		j := strings.Index(rest, markerEnd)
		if j < 0 {
			return s
		}
		end := i + len(markerBegin) + j + len(markerEnd)
		for end < len(s) && (s[end] == '\n' || s[end] == '\r') {
			end++
		}
		s = s[:i] + s[end:]
	}
}

// Apply insère ou met à jour le bloc gosystem (127.0.0.1 <hostname>).
func Apply(hostname string) error {
	path := FilePath()
	data, err := os.ReadFile(path)
	if err != nil {
		return fmt.Errorf("lecture %s: %w", path, err)
	}
	s := string(data)
	s = stripGosystemBlock(s)
	s = strings.TrimRight(s, "\r\n")
	line := fmt.Sprintf("127.0.0.1 %s", hostname)
	block := markerBegin + "\n" + line + "\n" + markerEnd + "\n"
	if s != "" {
		s += "\n"
	}
	s += block
	return os.WriteFile(path, []byte(s), 0o644)
}

func Remove() error {
	path := FilePath()
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	s := stripGosystemBlock(string(data))
	s = strings.TrimRight(s, "\r\n")
	if s != "" {
		s += "\n"
	}
	return os.WriteFile(path, []byte(s), 0o644)
}
