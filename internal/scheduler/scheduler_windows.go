//go:build windows

package scheduler

import (
	"fmt"
	"os/exec"
	"path/filepath"
)

const taskName = `GoSystemDailySync`

// InstallDaily crée une tâche planifiée quotidienne à 8h00.
func InstallDaily(exe string) error {
	exe, _ = filepath.Abs(exe)
	tr := `"` + exe + `" sync`
	cmd := exec.Command("schtasks",
		"/Create",
		"/TN", taskName,
		"/TR", tr,
		"/SC", "DAILY",
		"/ST", "08:00",
		"/F",
	)
	out, err := cmd.CombinedOutput()
	if err != nil {
		return fmt.Errorf("schtasks: %w\n%s", err, out)
	}
	return nil
}

func UninstallDaily() error {
	exec.Command("schtasks", "/Delete", "/TN", taskName, "/F").Run()
	return nil
}
