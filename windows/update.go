//go:build windows

package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"
)

// appVersion bisa ditimpa lewat -ldflags "-X main.appVersion=..."
var appVersion = "0.1.0"

const ghLatestURL = "https://api.github.com/repos/dikurrrr/twinchat/releases/latest"

type ghRelease struct {
	TagName string `json:"tag_name"`
	Assets  []struct {
		Name string `json:"name"`
		URL  string `json:"browser_download_url"`
	} `json:"assets"`
}

type updateInfo struct {
	Tag      string
	AssetURL string
}

func versionParts(s string) []int {
	s = strings.TrimPrefix(strings.ToLower(strings.TrimSpace(s)), "v")
	parts := strings.Split(s, ".")
	out := make([]int, 0, len(parts))
	for _, p := range parts {
		n, _ := strconv.Atoi(p)
		out = append(out, n)
	}
	return out
}

func isNewer(tag string) bool {
	a, b := versionParts(tag), versionParts(appVersion)
	for i := 0; i < len(a) || i < len(b); i++ {
		var x, y int
		if i < len(a) {
			x = a[i]
		}
		if i < len(b) {
			y = b[i]
		}
		if x != y {
			return x > y
		}
	}
	return false
}

func checkUpdate() (updateInfo, bool, error) {
	client := &http.Client{Timeout: 15 * time.Second}
	req, _ := http.NewRequest(http.MethodGet, ghLatestURL, nil)
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "TwinChat/"+appVersion)
	resp, err := client.Do(req)
	if err != nil {
		return updateInfo{}, false, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return updateInfo{}, false, fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	var rel ghRelease
	if err := json.NewDecoder(resp.Body).Decode(&rel); err != nil {
		return updateInfo{}, false, err
	}
	name := "TwinChat-Windows-x64.exe"
	if runtime.GOARCH == "arm64" {
		name = "TwinChat-Windows-arm64.exe"
	}
	var url string
	for _, a := range rel.Assets {
		if a.Name == name {
			url = a.URL
			break
		}
	}
	return updateInfo{Tag: rel.TagName, AssetURL: url}, isNewer(rel.TagName), nil
}

func psQuote(s string) string {
	return strings.ReplaceAll(s, "'", "''")
}

// downloadAndInstall menyimpan exe baru ke temp, lalu menjalankan skrip
// PowerShell yang menunggu proses ini keluar, menimpa exe, dan menjalankan
// ulang aplikasi. File yang sedang dipakai Windows tidak bisa ditimpa langsung.
func downloadAndInstall(info updateInfo) error {
	if info.AssetURL == "" {
		return fmt.Errorf("file pembaruan tidak ditemukan di release")
	}
	client := &http.Client{Timeout: 5 * time.Minute}
	resp, err := client.Get(info.AssetURL)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	target, err := os.Executable()
	if err != nil {
		return err
	}
	dir, err := os.MkdirTemp("", "twinchat-update-")
	if err != nil {
		return err
	}
	newExe := filepath.Join(dir, "TwinChat-new.exe")
	f, err := os.Create(newExe)
	if err != nil {
		return err
	}
	if _, err := io.Copy(f, resp.Body); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}

	script := filepath.Join(dir, "update.ps1")
	body := fmt.Sprintf(`$waitPid = %d
$target = '%s'
$new = '%s'
$work = '%s'
$deadline = (Get-Date).AddMinutes(3)
while ((Get-Process -Id $waitPid -ErrorAction SilentlyContinue) -and (Get-Date) -lt $deadline) {
  Start-Sleep -Milliseconds 300
}
Start-Sleep -Milliseconds 500
$backup = "$target.old"
Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue
try {
  Move-Item -LiteralPath $target -Destination $backup -Force -ErrorAction Stop
  Copy-Item -LiteralPath $new -Destination $target -Force -ErrorAction Stop
  Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue
  Start-Process -FilePath $target
} catch {
  if (Test-Path -LiteralPath $backup) {
    Move-Item -LiteralPath $backup -Destination $target -Force -ErrorAction SilentlyContinue
  }
}
Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
`, os.Getpid(), psQuote(target), psQuote(newExe), psQuote(dir))
	if err := os.WriteFile(script, []byte(body), 0o600); err != nil {
		return err
	}

	cmd := exec.Command("powershell.exe", "-NoProfile", "-WindowStyle", "Hidden",
		"-ExecutionPolicy", "Bypass", "-File", script)
	if err := cmd.Start(); err != nil {
		return err
	}
	if mainView != nil {
		mainView.Dispatch(func() { mainView.Terminate() })
	}
	return nil
}

func beginUpdateCheckOnLaunch() {
	go func() {
		info, newer, err := checkUpdate()
		if err == nil && newer {
			showToast("Pembaruan TwinChat",
				fmt.Sprintf("Versi %s tersedia. Buka Pengaturan (Ctrl+,) untuk memasang.", info.Tag))
		}
	}()
}
