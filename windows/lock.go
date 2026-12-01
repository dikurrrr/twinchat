//go:build windows

package main

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"fmt"
	"path/filepath"
	"sync"
	"time"
	"unsafe"

	webview2 "github.com/jchv/go-webview2"
	"golang.org/x/crypto/pbkdf2"
)

const pbkdf2Rounds = 210000

type lastInputInfo struct {
	CbSize uint32
	DwTime uint32
}

func hashPIN(pin, saltHex string) string {
	salt, err := hex.DecodeString(saltHex)
	if err != nil {
		return ""
	}
	sum := pbkdf2.Key([]byte(pin), salt, pbkdf2Rounds, 32, sha256.New)
	return hex.EncodeToString(sum)
}

func validPIN(pin string) bool {
	if len(pin) < 4 || len(pin) > 8 {
		return false
	}
	for _, r := range pin {
		if r < '0' || r > '9' {
			return false
		}
	}
	return true
}

func setPin(pin string) bool {
	if !validPIN(pin) {
		return false
	}
	salt := make([]byte, 16)
	if _, err := rand.Read(salt); err != nil {
		return false
	}
	cfg.LockSalt = hex.EncodeToString(salt)
	cfg.LockHash = hashPIN(pin, cfg.LockSalt)
	cfg.LockEnabled = true
	saveConfig()
	return true
}

func verifyPin(pin string) bool {
	if cfg.LockHash == "" || cfg.LockSalt == "" {
		return false
	}
	got := hashPIN(pin, cfg.LockSalt)
	return subtle.ConstantTimeCompare([]byte(got), []byte(cfg.LockHash)) == 1
}

var (
	pinMu        sync.Mutex
	wrongPins    int
	blockedUntil time.Time
)

// tryUnlock mengembalikan pesan kosong saat berhasil, atau pesan galat.
func tryUnlock(pin string) string {
	pinMu.Lock()
	defer pinMu.Unlock()
	now := time.Now()
	if now.Before(blockedUntil) {
		left := int(blockedUntil.Sub(now).Seconds()) + 1
		return fmt.Sprintf("Terlalu banyak percobaan. Tunggu %d detik.", left)
	}
	if verifyPin(pin) {
		wrongPins = 0
		blockedUntil = time.Time{}
		hideLock()
		return ""
	}
	wrongPins++
	if wrongPins >= 5 {
		wrongPins = 0
		blockedUntil = now.Add(30 * time.Second)
		return "5 kali salah. Tunggu 30 detik."
	}
	return "PIN salah."
}

func initLock() {
	v := webview2.NewWithOptions(webview2.WebViewOptions{
		DataPath: filepath.Join(baseDir, "lock-ui"),
		WindowOptions: webview2.WindowOptions{
			Title: "TwinChat terkunci", Width: 460, Height: 300, Center: true,
		},
	})
	if v == nil {
		return
	}
	lockView = v
	subclassHideOnClose(v, &lockSubclass, &lockOriginal)
	_ = v.Bind("unlock", func(pin string) string {
		return tryUnlock(pin)
	})
	v.SetHtml(lockHTML)
	procShowWindow.Call(uintptr(v.Window()), swHide)
}

func showLock() {
	if lockView == nil || locked.Load() {
		return
	}
	var r rect
	procGetWindowRect.Call(host, uintptr(unsafe.Pointer(&r)))
	hwnd := uintptr(lockView.Window())
	// HWND_TOPMOST = -1; SWP_SHOWWINDOW | SWP_NOZORDER
	topmost := int32(-1)
	procSetWindowPos.Call(hwnd, uintptr(topmost),
		uintptr(r.Left), uintptr(r.Top),
		uintptr(r.Right-r.Left), uintptr(r.Bottom-r.Top), 0x0001|0x0004)
	procEnableWindow.Call(host, 0)
	if settingsView != nil {
		procEnableWindow.Call(uintptr(settingsView.Window()), 0)
		procShowWindow.Call(uintptr(settingsView.Window()), swHide)
	}
	procShowWindow.Call(hwnd, swShow)
	lockView.Eval("clearPin()")
	locked.Store(true)
}

func hideLock() {
	if lockView == nil {
		return
	}
	locked.Store(false)
	procEnableWindow.Call(host, 1)
	if settingsView != nil {
		procEnableWindow.Call(uintptr(settingsView.Window()), 1)
	}
	procShowWindow.Call(uintptr(lockView.Window()), swHide)
}

func watchIdle() {
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	for range ticker.C {
		if !cfg.LockEnabled || cfg.LockAfter <= 0 {
			continue
		}
		info := lastInputInfo{CbSize: uint32(unsafe.Sizeof(lastInputInfo{}))}
		procLastInput.Call(uintptr(unsafe.Pointer(&info)))
		now, _, _ := procTickCount.Call()
		idle := uint32(now) - info.DwTime
		if uint64(idle) >= uint64(cfg.LockAfter)*60*1000 && mainView != nil {
			mainView.Dispatch(func() {
				if !locked.Load() {
					showLock()
				}
			})
		}
	}
}

const lockHTML = `<!doctype html><html lang="id"><head><meta charset="utf-8">
<style>
:root { color-scheme: dark; font-family: -apple-system,"Segoe UI",sans-serif; }
body { margin:0; height:100vh; display:flex; flex-direction:column; align-items:center; justify-content:center;
  background:#141414; color:#eee; }
h2 { margin:0 0 6px; font-size:20px; }
p { color:#aaa; margin:0 0 18px; }
input { background:#2c2c2c; color:#eee; border:1px solid #444; border-radius:5px;
  padding:9px 12px; font-size:16px; width:220px; text-align:center; letter-spacing:3px; }
button { margin-top:12px; padding:8px 22px; background:#2f6f62; color:white;
  border:0; border-radius:6px; cursor:pointer; }
#err { color:#e88; min-height:20px; margin-top:8px; }
</style></head><body>
<h2>🔒 TwinChat terkunci</h2>
<p>Masukkan PIN untuk melanjutkan.</p>
<input id="pin" type="password" inputmode="numeric" autofocus>
<button id="go">Buka</button>
<div id="err"></div>
<script>
function clearPin() { document.getElementById('pin').value=''; document.getElementById('err').textContent=''; }
async function tryUnlock() {
  var msg = await window.unlock(document.getElementById('pin').value);
  if (msg) document.getElementById('err').textContent = msg;
}
document.getElementById('go').onclick = tryUnlock;
document.getElementById('pin').onkeydown = function (e) { if (e.key === 'Enter') tryUnlock(); };
setTimeout(function () { document.getElementById('pin').focus(); }, 200);
</script></body></html>`
