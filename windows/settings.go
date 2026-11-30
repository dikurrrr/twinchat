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

const settingsHTML = `<!doctype html><html lang="id"><head><meta charset="utf-8">
<style>
:root { color-scheme: dark; font-family: -apple-system,"Segoe UI",sans-serif; }
body { margin:0; padding:18px 22px 30px; background:#1e1e1e; color:#eee; font-size:13px; }
h2 { margin:0 0 14px; font-size:18px; }
h3 { margin:18px 0 8px; font-size:13px; color:#8fd3c4; border-bottom:1px solid #333; padding-bottom:5px; }
.row { display:flex; align-items:center; justify-content:space-between; gap:12px; margin:8px 0; }
.row label { flex:1; }
select,input[type=password],input[type=number] { background:#2c2c2c; color:#eee; border:1px solid #444; border-radius:5px; padding:5px 8px; }
input[type=range] { width:230px; }
button { background:#2f6f62; color:white; border:0; border-radius:6px; padding:7px 14px; cursor:pointer; }
button.secondary { background:#3a3a3a; }
button.danger { background:#7d3535; }
.val { width:48px; text-align:right; color:#9dd; }
.note { color:#aaa; line-height:1.5; }
#msg { color:#8fd3c4; min-height:18px; }
.grid { display:grid; grid-template-columns:1fr 1fr; gap:6px 16px; }
</style></head><body>
<h2>Pengaturan TwinChat</h2>
<div id="msg"></div>

<h3>Tampilan</h3>
<div class="row"><label for="theme">Tema</label><select id="theme">
<option value="system">Sistem</option><option value="light">Terang</option><option value="dark">Gelap</option>
</select></div>
<div class="row"><label for="tg">Telegram Web</label><select id="tg">
<option value="a">A</option><option value="k">K</option>
</select></div>

<h3>Zoom per layanan</h3>
<div class="row"><label>WhatsApp</label><input type="range" id="zoom-wa" min="50" max="200" step="10"><span class="val" id="zoom-wa-v"></span></div>
<div class="row"><label>Bisnis</label><input type="range" id="zoom-wb" min="50" max="200" step="10"><span class="val" id="zoom-wb-v"></span></div>
<div class="row"><label>Telegram</label><input type="range" id="zoom-tg" min="50" max="200" step="10"><span class="val" id="zoom-tg-v"></span></div>

<h3>Notifikasi & badge</h3>
<div class="grid">
<div><label><input type="checkbox" id="n-wa"> WhatsApp</label></div>
<div><label><input type="checkbox" id="n-wb"> Bisnis</label></div>
<div><label><input type="checkbox" id="n-tg"> Telegram</label></div>
<div><label><input type="checkbox" id="badge"> Badge di judul</label></div>
</div>

<h3>Privasi: samarkan sampai di-hover</h3>
<div class="grid">
<div><label><input type="checkbox" id="b-blurMessages"> Pesan</label></div>
<div><label><input type="checkbox" id="b-blurPreviews"> Pratinjau</label></div>
<div><label><input type="checkbox" id="b-blurNames"> Nama</label></div>
<div><label><input type="checkbox" id="b-blurPhotos"> Foto</label></div>
<div><label><input type="checkbox" id="b-blurMedia"> Media</label></div>
</div>

<h3>Kunci aplikasi</h3>
<div class="row"><label><input type="checkbox" id="lock"> Aktifkan PIN</label>
<input type="password" id="pin" placeholder="PIN minimal 4 digit" style="width:170px"></div>
<div class="row"><label>Simpan PIN baru</label><button id="save-pin" class="secondary">Simpan</button></div>
<div class="row"><label for="lockAfter">Kunci setelah</label><select id="lockAfter">
<option value="0">Hanya saat mulai</option><option value="1">1 menit</option>
<option value="5">5 menit</option><option value="15">15 menit</option>
</select></div>
<p class="note">Windows Hello belum didukung di build ini. Tombol X pada jendela ini hanya menyembunyikannya.</p>

<h3>Pembaruan</h3>
<div class="row"><label>Versi saat ini: <span id="version"></span></label>
<button id="check-update" class="secondary">Periksa Pembaruan</button></div>
<div class="row"><label id="update-status" class="note"></label>
<button id="install-update" style="display:none">Pasang Sekarang</button></div>

<h3>Layanan</h3>
<div class="row"><button id="reload" class="secondary">Muat ulang semua</button>
<button id="logout" class="danger">Keluar dari semua layanan…</button></div>
<div class="row"><label></label><button id="close">Tutup</button></div>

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
  var ok = await window.setPin(document.getElementById('pin').value);
  document.getElementById('msg').textContent = ok ? 'PIN tersimpan. Centang Aktifkan PIN.' : 'PIN minimal 4 digit.';
  if (ok) { document.getElementById('pin').value = ''; await refresh(); }
};
document.getElementById('lockAfter').onchange = function (e) { window.setLockAfter(parseInt(e.target.value, 10)); };
(async function () {
  try { document.getElementById('version').textContent = await window.currentVersion(); } catch (e) {}
})();
document.getElementById('check-update').onclick = async function () {
  var s = document.getElementById('update-status');
  s.textContent = 'Memeriksa…';
  document.getElementById('install-update').style.display = 'none';
  s.textContent = await window.checkForUpdates();
  if (s.textContent.indexOf('tersedia') >= 0) document.getElementById('install-update').style.display = '';
};
document.getElementById('install-update').onclick = async function () {
  document.getElementById('update-status').textContent = await window.installUpdate();
};
document.getElementById('reload').onclick = function () { window.reloadAll(); };
document.getElementById('logout').onclick = async function () {
  document.getElementById('msg').textContent = await window.logoutAll();
};
document.getElementById('close').onclick = function () { window.closeSettings(); };
</script></body></html>`
