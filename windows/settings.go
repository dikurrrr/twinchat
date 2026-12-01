//go:build windows

package main

import (
	"encoding/json"
	"fmt"
	"path/filepath"

	webview2 "github.com/jchv/go-webview2"
	"golang.org/x/sys/windows"
)

var (
	settingsSubclass uintptr
	settingsOriginal uintptr
	lockSubclass     uintptr
	lockOriginal     uintptr
	pendingUpdate    updateInfo
)

const gwlpWndProc = -4

// Jendela bantuan (Pengaturan/Kunci) memakai wndproc bawaan WebView2 yang
// menghentikan aplikasi saat ditutup. Kita subclass supaya tombol X cukup
// menyembunyikannya.
func subclassHideOnClose(v webview2.WebView, keep, original *uintptr) {
	hwnd := uintptr(v.Window())
	idx := int32(gwlpWndProc)
	r, _, _ := procGetWindowLong.Call(hwnd, uintptr(idx))
	*original = r
	cb := windows.NewCallback(func(hwnd, msg, wp, lp uintptr) uintptr {
		if msg == wmClose {
			procShowWindow.Call(hwnd, swHide)
			return 0
		}
		ret, _, _ := procCallWindowProc.Call(*original, hwnd, msg, wp, lp)
		return ret
	})
	*keep = cb
	procSetWindowLong.Call(hwnd, uintptr(idx), cb)
}

func anyBlur() bool {
	for _, v := range cfg.Blur {
		if v {
			return true
		}
	}
	return false
}

func togglePrivacy() {
	on := !anyBlur()
	for _, k := range blurKeys {
		cfg.Blur[k] = on
	}
	saveConfig()
	applyPrivacy()
}

func openSettings() {
	if settingsView == nil || locked.Load() {
		return
	}
	procShowWindow.Call(uintptr(settingsView.Window()), swShow)
	settingsView.Eval("if (window.refresh) window.refresh();")
}

func initSettings() {
	v := webview2.NewWithOptions(webview2.WebViewOptions{
		DataPath: filepath.Join(baseDir, "ui"),
		WindowOptions: webview2.WindowOptions{
			Title: "Pengaturan TwinChat", Width: 520, Height: 760, Center: true,
		},
	})
	if v == nil {
		return
	}
	settingsView = v
	subclassHideOnClose(v, &settingsSubclass, &settingsOriginal)

	_ = v.Bind("getConfig", func() string {
		safe := cfg
		safe.LockHash = ""
		safe.LockSalt = ""
		b, _ := json.Marshal(safe)
		return string(b)
	})
	_ = v.Bind("setTheme", func(value string) {
		if value != "light" && value != "dark" && value != "system" {
			return
		}
		cfg.Theme = value
		saveConfig()
		applyTheme()
	})
	_ = v.Bind("setZoom", func(key string, value int) {
		if s := serviceByKey(key); s == nil {
			return
		}
		if value < 50 {
			value = 50
		}
		if value > 200 {
			value = 200
		}
		cfg.Zoom[key] = value
		saveConfig()
		applyZoomByKey(key)
	})
	_ = v.Bind("setTelegram", func(value string) {
		if value != "a" && value != "k" {
			return
		}
		cfg.Telegram = value
		saveConfig()
		if s := serviceByKey("tg"); s != nil {
			s.url = fmt.Sprintf("https://web.telegram.org/%s/", value)
			s.view.Navigate(s.url)
		}
	})
	_ = v.Bind("setNotify", func(key string, on bool) {
		if serviceByKey(key) == nil {
			return
		}
		cfg.Notify[key] = on
		saveConfig()
	})
	_ = v.Bind("setBadge", func(on bool) {
		cfg.Badge = on
		saveConfig()
		updateTitle()
	})
	_ = v.Bind("setBlur", func(key string, on bool) {
		if _, ok := cfg.Blur[key]; !ok {
			return
		}
		cfg.Blur[key] = on
		saveConfig()
		applyPrivacy()
	})
	_ = v.Bind("setLockEnabled", func(on bool) {
		if locked.Load() {
			return
		}
		if on && (cfg.LockHash == "" || cfg.LockSalt == "") {
			return
		}
		cfg.LockEnabled = on
		saveConfig()
	})
	_ = v.Bind("setPin", func(pin string) bool {
		if locked.Load() {
			return false
		}
		return setPin(pin)
	})
	_ = v.Bind("setLockAfter", func(value int) {
		if locked.Load() {
			return
		}
		if value != 0 && value != 1 && value != 5 && value != 15 {
			return
		}
		cfg.LockAfter = value
		saveConfig()
	})
	_ = v.Bind("currentVersion", func() string { return appVersion })
	_ = v.Bind("checkForUpdates", func() string {
		info, newer, err := checkUpdate()
		if err != nil {
			return "Gagal cek: " + err.Error()
		}
		if !newer {
			return "Sudah versi terbaru."
		}
		pendingUpdate = info
		return "Versi " + info.Tag + " tersedia."
	})
	_ = v.Bind("installUpdate", func() string {
		if locked.Load() {
			return "Terkunci."
		}
		if pendingUpdate.Tag == "" {
			return "Tidak ada pembaruan."
		}
		if err := downloadAndInstall(pendingUpdate); err != nil {
			return "Gagal: " + err.Error()
		}
		return "Memasang pembaruan…"
	})
	_ = v.Bind("reloadAll", func() {
		if locked.Load() {
			return
		}
		reloadAll()
	})
	_ = v.Bind("logoutAll", func() string {
		if locked.Load() {
			return "Terkunci."
		}
		logoutAll()
		return "Sesi dihapus. Jika file masih terkunci, hapusan otomatis saat aplikasi dibuka ulang."
	})
	_ = v.Bind("closeSettings", func() {
		procShowWindow.Call(uintptr(v.Window()), swHide)
	})

	v.SetHtml(settingsHTML)
	procShowWindow.Call(uintptr(v.Window()), swHide)
}

func applyZoomByKey(key string) {
	for i, s := range services {
		if s.key == key {
			applyZoom(i)
			return
		}
	}
}

const settingsHTML = `<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="theme-color" content="#f2f2f7">
<style>
:root{color-scheme:light;--bg:#f2f2f7;--card:#fff;--line:#dedee3;--text:#1c1c1e;--muted:#6e6e73;--accent:#8e4bb0;--danger:#c0392b;font-family:"Segoe UI",system-ui,sans-serif}
*{box-sizing:border-box}
body{margin:0;padding:22px 26px 30px;background:var(--bg);color:var(--text);font-size:13px;line-height:1.4;overflow-x:hidden}
h1{margin:0 0 16px;font-size:20px;font-weight:600;letter-spacing:-.2px}
h2{margin:20px 0 9px;font-size:12px;font-weight:600;color:var(--muted)}
.card{background:var(--card);border:1px solid var(--line);border-radius:10px;overflow:hidden}
.row{display:flex;align-items:center;gap:12px;min-height:44px;padding:8px 14px;border-bottom:1px solid var(--line)}
.row:last-child{border-bottom:0}
.lab{display:flex;align-items:center;gap:10px;flex:1;min-width:0}
.lab>label,.lab>span{min-width:0;overflow-wrap:break-word}
.ctl{display:flex;align-items:center;justify-content:flex-end;gap:8px;flex:none;max-width:62%}
.ic{width:16px;height:16px;flex:none;color:var(--muted)}
select,.pin-input{background:#fff;color:var(--text);border:1px solid var(--line);border-radius:6px;padding:6px 9px;font:inherit;min-width:0}
.pin-input{width:170px}
input[type=range]{width:180px;accent-color:var(--accent)}
input[type=checkbox]{accent-color:var(--accent);width:16px;height:16px;margin:0;flex:none}
button{background:#fff;color:var(--text);border:1px solid var(--line);border-radius:6px;padding:6px 12px;font:inherit;cursor:pointer}
button:hover:not(:disabled){background:#f2f2f7;border-color:#c8c8ce}
button:active:not(:disabled){background:#e9e9ee}
button.primary{background:var(--accent);border-color:var(--accent);color:#fff}
button.primary:hover:not(:disabled){background:#7c3f9c}
button.danger{color:var(--danger)}
button:disabled{opacity:.55;cursor:default}
:focus-visible{outline:2px solid var(--accent);outline-offset:2px}
.val{min-width:44px;text-align:right;color:var(--muted);font-variant-numeric:tabular-nums}
.note{color:var(--muted);font-size:12px;overflow-wrap:break-word}
.mini{padding:7px 14px;min-height:32px;color:var(--muted);font-size:12px;justify-content:flex-end}
#msg{color:var(--accent);min-height:18px;margin:0 0 10px;overflow-wrap:break-word}
.error{display:block;min-height:16px;color:var(--danger);overflow-wrap:break-word}
.footer{margin-top:20px;font-size:11px;color:var(--muted)}
@media (prefers-reduced-motion:no-preference){button{transition:background-color 120ms,border-color 120ms}}
</style>
</head><body>
<svg width="0" height="0" style="position:absolute" aria-hidden="true">
<symbol id="i-theme" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><circle cx="8" cy="8" r="6"/><path d="M8 2a6 6 0 0 1 0 12z" fill="currentColor" stroke="none"/></g></symbol>
<symbol id="i-chat" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><path d="M14 7.5a5.5 5.5 0 0 1-8 4.9L2.5 13.5l1.1-2.8a5.5 5.5 0 1 1 10.4-3.2z"/><circle cx="5.7" cy="7.5" r=".7" fill="currentColor" stroke="none"/><circle cx="8" cy="7.5" r=".7" fill="currentColor" stroke="none"/><circle cx="10.3" cy="7.5" r=".7" fill="currentColor" stroke="none"/></g></symbol>
<symbol id="i-brief" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><rect x="2" y="5" width="12" height="9" rx="1.5"/><path d="M6 5V3.5h4V5"/></g></symbol>
<symbol id="i-plane" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><path d="M14 2 2.5 7l3.7 1.4L8 13 14 2z"/><path d="M6.2 8.4 14 2"/></g></symbol>
<symbol id="i-refresh" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><path d="M13 6.5a5.3 5.3 0 1 0 .3 3.2"/><path d="M13 2.8v3.7H9.3"/></g></symbol>
<symbol id="i-bell" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><path d="M4 11V7a4 4 0 0 1 8 0v4l1.3 1.5H2.7L4 11z"/><path d="M6.5 14a1.5 1.5 0 0 0 3 0"/></g></symbol>
<symbol id="i-badge" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><rect x="3" y="3" width="10" height="10" rx="2.5"/><circle cx="8" cy="8" r="2.2"/></g></symbol>
<symbol id="i-list" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><path d="M6 4h8M6 8h8M6 12h8"/><circle cx="3" cy="4" r=".7" fill="currentColor" stroke="none"/><circle cx="3" cy="8" r=".7" fill="currentColor" stroke="none"/><circle cx="3" cy="12" r=".7" fill="currentColor" stroke="none"/></g></symbol>
<symbol id="i-person" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><circle cx="8" cy="5.5" r="2.5"/><path d="M3 14c0-2.8 2.2-4.5 5-4.5s5 1.7 5 4.5"/></g></symbol>
<symbol id="i-photo" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><rect x="2" y="3" width="12" height="10" rx="1.5"/><circle cx="5.5" cy="6.5" r="1"/><path d="m3 11 3-2.6 2.4 2.1L11 8l2 3"/></g></symbol>
<symbol id="i-lock" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><rect x="3" y="7" width="10" height="7" rx="1.5"/><path d="M5.5 7V5a2.5 2.5 0 0 1 5 0v2"/></g></symbol>
<symbol id="i-key" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><circle cx="5.5" cy="6" r="2.5"/><path d="m7.2 7.8 5.3 5.3m-2.1-2.1 1.4-1.4m-1.4-1.4 1.4-1.4"/></g></symbol>
<symbol id="i-clock" viewBox="0 0 16 16"><g fill="none" stroke="currentColor" stroke-width="1.4"><circle cx="8" cy="8" r="6"/><path d="M8 4.5V8l2.5 1.5"/></g></symbol>
</svg>
<h1>Pengaturan TwinChat</h1>
<p id="msg" role="status" aria-live="polite"></p>

<h2>Tampilan</h2>
<div class="card">
<div class="row"><span class="lab"><svg class="ic"><use href="#i-theme"/></svg><label for="theme">Tema</label></span><div class="ctl"><select id="theme" name="theme">
<option value="system">Sistem</option><option value="light">Terang</option><option value="dark">Gelap</option>
</select></div></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-plane"/></svg><label for="tg">Versi Telegram</label></span><div class="ctl"><select id="tg" name="telegram">
<option value="a">A</option><option value="k">K</option>
</select></div></div>
</div>

<h2>Layanan</h2>
<div class="card">
<div class="row"><span class="lab"><svg class="ic"><use href="#i-chat"/></svg><label for="zoom-wa">Zoom WhatsApp</label></span><div class="ctl"><input type="range" id="zoom-wa" name="zoom-wa" min="50" max="200" step="10"><span class="val" id="zoom-wa-v"></span></div></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-brief"/></svg><label for="zoom-wb">Zoom Bisnis</label></span><div class="ctl"><input type="range" id="zoom-wb" name="zoom-wb" min="50" max="200" step="10"><span class="val" id="zoom-wb-v"></span></div></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-plane"/></svg><label for="zoom-tg">Zoom Telegram</label></span><div class="ctl"><input type="range" id="zoom-tg" name="zoom-tg" min="50" max="200" step="10"><span class="val" id="zoom-tg-v"></span></div></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-refresh"/></svg><span>Muat ulang & keluar</span></span><div class="ctl">
<button id="reload" type="button">Muat ulang semua</button>
<button id="logout" class="danger" type="button">Keluar dari semua…</button>
<button id="close" type="button">Tutup</button>
</div></div>
</div>

<h2>Notifikasi</h2>
<div class="card">
<div class="row"><span class="lab"><svg class="ic"><use href="#i-chat"/></svg><label for="n-wa">Notifikasi WhatsApp</label></span><input type="checkbox" id="n-wa" name="notify-wa"></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-brief"/></svg><label for="n-wb">Notifikasi Bisnis</label></span><input type="checkbox" id="n-wb" name="notify-wb"></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-plane"/></svg><label for="n-tg">Notifikasi Telegram</label></span><input type="checkbox" id="n-tg" name="notify-tg"></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-badge"/></svg><label for="badge">Angka di judul jendela</label></span><input type="checkbox" id="badge" name="badge"></div>
</div>

<h2>Privasi</h2>
<div class="card">
<div class="row"><span class="lab"><svg class="ic"><use href="#i-chat"/></svg><label for="b-blurMessages">Pesan</label></span><input type="checkbox" id="b-blurMessages" name="blur-messages"></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-list"/></svg><label for="b-blurPreviews">Pratinjau chat</label></span><input type="checkbox" id="b-blurPreviews" name="blur-previews"></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-person"/></svg><label for="b-blurNames">Nama</label></span><input type="checkbox" id="b-blurNames" name="blur-names"></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-person"/></svg><label for="b-blurPhotos">Foto profil</label></span><input type="checkbox" id="b-blurPhotos" name="blur-photos"></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-photo"/></svg><label for="b-blurMedia">Foto dan video</label></span><input type="checkbox" id="b-blurMedia" name="blur-media"></div>
<div class="row mini"><span>Samarkan sampai kursor diarahkan.</span></div>
</div>

<h2>Kunci aplikasi</h2>
<div class="card">
<div class="row"><span class="lab"><svg class="ic"><use href="#i-lock"/></svg><label for="lock">Aktifkan PIN</label></span><input type="checkbox" id="lock" name="lock"></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-key"/></svg><label for="pin">PIN baru</label></span><div class="ctl">
<input type="password" id="pin" name="pin" class="pin-input" inputmode="numeric" pattern="[0-9]*" maxlength="8" autocomplete="off" spellcheck="false" placeholder="4–8 digit angka…">
<button id="save-pin" type="button">Simpan</button></div></div>
<div class="row mini"><span id="pin-error" class="error" role="status" aria-live="polite"></span></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-clock"/></svg><label for="lockAfter">Kunci setelah</label></span><div class="ctl"><select id="lockAfter" name="lockAfter">
<option value="0">Hanya saat mulai</option><option value="1">1 menit</option>
<option value="5">5 menit</option><option value="15">15 menit</option>
</select></div></div>
<div class="row mini"><span>Windows Hello belum didukung di build ini.</span></div>
</div>

<h2>Pembaruan</h2>
<div class="card">
<div class="row"><span class="lab"><svg class="ic"><use href="#i-refresh"/></svg><span>Versi <span id="version" class="note" style="font-variant-numeric:tabular-nums"></span></span></span><div class="ctl"><button id="check-update" type="button">Periksa Pembaruan</button></div></div>
<div class="row"><span class="lab"><svg class="ic"><use href="#i-clock"/></svg><span id="update-status" class="note" role="status" aria-live="polite"></span></span><div class="ctl"><button id="install-update" class="primary" type="button" hidden>Pasang Sekarang</button></div></div>
</div>

<p class="footer">Pengaturan tersimpan otomatis.</p>

<script>
var blurKeys = ['blurMessages','blurPreviews','blurNames','blurPhotos','blurMedia'];
var keys = ['wa','wb','tg'];
function checked(id, v) { document.getElementById(id).checked = !!v; }
async function refresh() {
  var c = JSON.parse(await window.getConfig());
  document.getElementById('theme').value = c.theme || 'system';
  document.getElementById('tg').value = c.telegram || 'a';
  keys.forEach(function (k) {
    var s = document.getElementById('zoom-' + k);
    s.value = c.zoom[k] || 100;
    document.getElementById('zoom-' + k + '-v').textContent = s.value + '%';
    checked('n-' + k, c.notify[k]);
  });
  checked('badge', c.badge);
  blurKeys.forEach(function (k) { checked('b-' + k, c.blur[k]); });
  checked('lock', c.lockEnabled);
  document.getElementById('lockAfter').value = String(c.lockAfter == null ? 5 : c.lockAfter);
  document.getElementById('msg').textContent = c.lockEnabled ? 'PIN aktif.' : '';
  document.getElementById('pin-error').textContent = '';
}
document.addEventListener('DOMContentLoaded', refresh);
setTimeout(refresh, 300);
document.getElementById('theme').onchange = function (e) { window.setTheme(e.target.value); };
document.getElementById('tg').onchange = function (e) { window.setTelegram(e.target.value); };
keys.forEach(function (k) {
  var s = document.getElementById('zoom-' + k);
  s.oninput = function () {
    document.getElementById('zoom-' + k + '-v').textContent = s.value + '%';
    window.setZoom(k, parseInt(s.value, 10));
  };
  document.getElementById('n-' + k).onchange = function (e) { window.setNotify(k, e.target.checked); };
});
document.getElementById('badge').onchange = function (e) { window.setBadge(e.target.checked); };
blurKeys.forEach(function (k) {
  document.getElementById('b-' + k).onchange = function (e) { window.setBlur(k, e.target.checked); };
});
document.getElementById('lock').onchange = function (e) {
  if (!e.target.checked) window.setLockEnabled(false);
  else document.getElementById('msg').textContent = 'Simpan PIN dulu sebelum mengaktifkan kunci.';
};
document.getElementById('save-pin').onclick = async function () {
  var err = document.getElementById('pin-error');
  var ok = await window.setPin(document.getElementById('pin').value);
  if (!ok) {
    err.textContent = 'PIN harus 4–8 digit angka.';
    document.getElementById('pin').focus();
    return;
  }
  err.textContent = '';
  document.getElementById('pin').value = '';
  document.getElementById('msg').textContent = 'PIN tersimpan. Centang Aktifkan PIN.';
  await refresh();
};
document.getElementById('lockAfter').onchange = function (e) { window.setLockAfter(parseInt(e.target.value, 10)); };
(async function () {
  try { document.getElementById('version').textContent = await window.currentVersion(); } catch (e) {}
})();
document.getElementById('check-update').onclick = async function () {
  var b = this;
  var s = document.getElementById('update-status');
  b.disabled = true;
  s.textContent = 'Memeriksa…';
  document.getElementById('install-update').hidden = true;
  try {
    var msg = await window.checkForUpdates();
    s.textContent = msg;
    document.getElementById('install-update').hidden = msg.indexOf('tersedia') < 0;
  } catch (e) {
    s.textContent = 'Gagal cek: ' + e.message + '. Periksa koneksi lalu coba lagi.';
  } finally {
    b.disabled = false;
  }
};
document.getElementById('install-update').onclick = async function () {
  var b = this;
  var s = document.getElementById('update-status');
  b.disabled = true;
  s.textContent = 'Memasang pembaruan…';
  try {
    s.textContent = await window.installUpdate();
  } catch (e) {
    s.textContent = 'Gagal: ' + e.message + '. Coba lagi dari Pengaturan.';
  } finally {
    b.disabled = false;
  }
};
document.getElementById('reload').onclick = function () { window.reloadAll(); };
document.getElementById('logout').onclick = async function () {
  var yakin = window.confirm('Keluar dari semua layanan? Sesi WhatsApp, Bisnis, dan Telegram akan dihapus dan kamu perlu login lagi.');
  if (!yakin) return;
  document.getElementById('msg').textContent = await window.logoutAll();
};
document.getElementById('close').onclick = function () { window.closeSettings(); };
</script></body></html>`
