//go:build darwin || linux || freebsd || openbsd

package scheduler

import (
	"bytes"
	"fmt"
	"os/exec"
	"strings"
)

const cronMarker = "# gosystem-daily-sync"

// InstallDaily ajoute une ligne crontab pour `exe sync` chaque jour à 8h00.
func InstallDaily(exe string) error {
	out, err := exec.Command("crontab", "-l").CombinedOutput()
	existing := string(out)
	if err != nil {
		low := strings.ToLower(existing)
		if strings.Contains(low, "no crontab") {
			existing = ""
		} else {
			return fmt.Errorf("crontab -l: %w\n%s", err, existing)
		}
	}
	var lines []string
	for _, line := range strings.Split(existing, "\n") {
		line = strings.TrimRight(line, "\r")
		if line == "" {
			continue
		}
		if strings.Contains(line, cronMarker) {
			continue
		}
		lines = append(lines, line)
	}
	cronLine := fmt.Sprintf("0 8 * * * %q sync # %s", exe, cronMarker)
	lines = append(lines, cronLine)
	newCrontab := strings.Join(lines, "\n") + "\n"
	cmd := exec.Command("crontab", "-")
	cmd.Stdin = bytes.NewReader([]byte(newCrontab))
	if out, err := cmd.CombinedOutput(); err != nil {
		return fmt.Errorf("crontab -: %w\n%s", err, out)
	}
	return nil
}

func UninstallDaily() error {
	out, err := exec.Command("crontab", "-l").CombinedOutput()
	if err != nil {
		if strings.Contains(strings.ToLower(string(out)), "no crontab") {
			return nil
		}
		return nil
	}
	existing := string(out)
	var lines []string
	for _, line := range strings.Split(existing, "\n") {
		line = strings.TrimRight(line, "\r")
		if line == "" {
			continue
		}
		if strings.Contains(line, cronMarker) {
			continue
		}
		lines = append(lines, line)
	}
	newCrontab := strings.Join(lines, "\n")
	if newCrontab != "" {
		newCrontab += "\n"
	}
	cmd := exec.Command("crontab", "-")
	cmd.Stdin = bytes.NewReader([]byte(newCrontab))
	_, _ = cmd.CombinedOutput()
	return nil
}
