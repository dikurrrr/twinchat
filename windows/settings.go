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
	if settingsView == nil {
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
		b, _ := json.Marshal(cfg)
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
		if on && (cfg.LockHash == "" || cfg.LockSalt == "") {
			return
		}
		cfg.LockEnabled = on
		saveConfig()
	})
	_ = v.Bind("setPin", func(pin string) bool {
		return setPin(pin)
	})
	_ = v.Bind("setLockAfter", func(value int) {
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
		if pendingUpdate.Tag == "" {
			return "Tidak ada pembaruan."
		}
		if err := downloadAndInstall(pendingUpdate); err != nil {
			return "Gagal: " + err.Error()
		}
		return "Memasang pembaruan…"
	})
	_ = v.Bind("reloadAll", func() { reloadAll() })
	_ = v.Bind("logoutAll", func() string {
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
<meta name="theme-color" content="#171819">
<style>
:root {
  color-scheme: dark;
  --bg:#171819; --surface:#232529; --line:#34363b;
  --text:#f2f2f3; --muted:#a1a3a9; --accent:#8fd3c4; --danger:#ef9a9a;
  font-family:"Segoe UI",system-ui,sans-serif;
}
*{box-sizing:border-box}
body{margin:0;padding:20px 24px 28px;background:var(--bg);color:var(--text);font-size:13px;line-height:1.45;overflow-x:hidden}
h1{margin:0 0 16px;font-size:19px;font-weight:600;text-wrap:balance}
h2{margin:22px 0 10px;font-size:12px;font-weight:600;color:var(--muted);text-wrap:balance}
.row{display:grid;grid-template-columns:minmax(0,1fr) auto;align-items:center;gap:8px 14px;margin:7px 0}
.row>label,.row>.label{min-width:0;overflow-wrap:break-word}
.controls{display:flex;align-items:center;gap:8px;min-width:0}
select,.pin-input{background:var(--surface);color:var(--text);border:1px solid var(--line);border-radius:6px;padding:6px 9px;font:inherit;min-width:0}
.pin-input{width:170px}
input[type=range]{width:190px;accent-color:var(--accent)}
input[type=checkbox]{accent-color:var(--accent);width:15px;height:15px;margin:0}
button{background:var(--surface);color:var(--text);border:1px solid var(--line);border-radius:6px;padding:7px 13px;font:inherit;cursor:pointer}
button:hover:not(:disabled){background:#2d3035;border-color:#4b4e55}
button:active:not(:disabled){background:#282b2f}
button.primary{background:#2f6f62;border-color:#2f6f62;color:#fff}
button.primary:hover:not(:disabled){background:#3a8273}
button.danger{color:var(--danger)}
button:disabled{opacity:.55;cursor:default}
:focus-visible{outline:2px solid var(--accent);outline-offset:2px}
.checks{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px 14px}
.checks label{display:flex;align-items:center;gap:8px;min-width:0;cursor:pointer}
.val{min-width:44px;text-align:right;color:var(--muted);font-variant-numeric:tabular-nums}
.num{font-variant-numeric:tabular-nums}
.note,.status{color:var(--muted);overflow-wrap:break-word}
.status{min-height:18px}
.hint{margin:0 0 8px}
#msg{color:var(--accent);min-height:18px;overflow-wrap:break-word}
.error{display:block;min-height:16px;color:var(--danger);overflow-wrap:break-word}
.actions{display:flex;flex-wrap:wrap;gap:8px}
.footer{margin-top:22px;font-size:11px;color:#74767d}
@media (prefers-reduced-motion:no-preference){button{transition:background-color 120ms,border-color 120ms}}
</style>
</head><body>
<h1>Pengaturan TwinChat</h1>
<div id="msg" role="status" aria-live="polite"></div>

<h2>Tampilan</h2>
<div class="row"><label for="theme">Tema</label><select id="theme" name="theme">
<option value="system">Sistem</option><option value="light">Terang</option><option value="dark">Gelap</option>
</select></div>
<div class="row"><label for="tg">Telegram Web</label><select id="tg" name="telegram">
<option value="a">A</option><option value="k">K</option>
</select></div>

<h2>Zoom per layanan</h2>
<div class="row"><label for="zoom-wa">WhatsApp</label><div class="controls">
<input type="range" id="zoom-wa" name="zoom-wa" min="50" max="200" step="10"><span class="val" id="zoom-wa-v"></span></div></div>
<div class="row"><label for="zoom-wb">Bisnis</label><div class="controls">
<input type="range" id="zoom-wb" name="zoom-wb" min="50" max="200" step="10"><span class="val" id="zoom-wb-v"></span></div></div>
<div class="row"><label for="zoom-tg">Telegram</label><div class="controls">
<input type="range" id="zoom-tg" name="zoom-tg" min="50" max="200" step="10"><span class="val" id="zoom-tg-v"></span></div></div>

<h2>Notifikasi & badge</h2>
<div class="checks">
<label><input type="checkbox" id="n-wa" name="notify-wa"> WhatsApp</label>
<label><input type="checkbox" id="n-wb" name="notify-wb"> Bisnis</label>
<label><input type="checkbox" id="n-tg" name="notify-tg"> Telegram</label>
<label><input type="checkbox" id="badge" name="badge"> Badge di judul</label>
</div>

<h2>Privasi</h2>
<p class="note hint">Samarkan sampai kursor diarahkan.</p>
<div class="checks">
<label><input type="checkbox" id="b-blurMessages" name="blur-messages"> Pesan</label>
<label><input type="checkbox" id="b-blurPreviews" name="blur-previews"> Pratinjau</label>
<label><input type="checkbox" id="b-blurNames" name="blur-names"> Nama</label>
<label><input type="checkbox" id="b-blurPhotos" name="blur-photos"> Foto</label>
<label><input type="checkbox" id="b-blurMedia" name="blur-media"> Media</label>
</div>

<h2>Kunci aplikasi</h2>
<div class="checks"><label><input type="checkbox" id="lock" name="lock"> Aktifkan PIN</label></div>
<div class="row"><label for="pin">PIN baru</label><div class="controls">
<input type="password" id="pin" name="pin" class="pin-input" inputmode="numeric" pattern="[0-9]*" autocomplete="off" spellcheck="false" placeholder="4 digit angka…">
<button id="save-pin" type="button">Simpan</button></div></div>
<span id="pin-error" class="error" role="status" aria-live="polite"></span>
<div class="row"><label for="lockAfter">Kunci setelah</label><select id="lockAfter" name="lockAfter">
<option value="0">Hanya saat mulai</option><option value="1">1 menit</option>
<option value="5">5 menit</option><option value="15">15 menit</option>
</select></div>
<p class="note">Windows Hello belum didukung di build ini. Tombol X pada jendela ini hanya menyembunyikannya.</p>

<h2>Pembaruan</h2>
<div class="row"><div class="label">Versi saat ini: <span id="version" class="num"></span></div>
<button id="check-update" type="button">Periksa Pembaruan</button></div>
<div class="row"><div id="update-status" class="status" role="status" aria-live="polite"></div>
<button id="install-update" class="primary" type="button" hidden>Pasang Sekarang</button></div>

<h2>Layanan</h2>
<div class="actions">
<button id="reload" type="button">Muat ulang semua</button>
<button id="logout" class="danger" type="button">Keluar dari semua layanan…</button>
<button id="close" type="button">Tutup</button>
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
    err.textContent = 'PIN minimal 4 digit angka.';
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
