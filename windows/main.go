//go:build windows

// TwinChat untuk Windows: satu jendela dengan tiga WebView2 (WhatsApp,
// WhatsApp Business, Telegram), masing-masing dengan data store sendiri.
// Dibangun dari macOS dengan GOOS=windows; tidak memakai cgo.

package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"unsafe"

	webview2 "github.com/jchv/go-webview2"
	"golang.org/x/sys/windows"
)

const (
	wsChild        = 0x40000000
	wsClipSiblings = 0x00000004
	wsVisible      = 0x10000000
	wsOverlapped   = 0x00CF0000

	wmClose       = 0x0010
	wmSize        = 0x0005
	wmPaint       = 0x000F
	wmLButtonDown = 0x0201
	wmKeyDown     = 0x0100

	swHide   = 0
	swShow   = 5
	gwlStyle = -16

	vkControl  = 0x11
	vkOemPlus  = 0xBB
	vkOemMinus = 0xBD
	vkAdd      = 0x6B
	vkSubtract = 0x6D
	dtCenter   = 0x0001
	dtVCenter  = 0x0004
	dtSingleLn = 0x0020
	barHeight  = 38
	tabGap     = 6
	tabLeftPad = 10
	tabWidthWa = 150
	tabWidthWb = 206
	tabWidthTg = 126
)

var (
	user32   = windows.NewLazySystemDLL("user32.dll")
	gdi32    = windows.NewLazySystemDLL("gdi32.dll")
	kernel32 = windows.NewLazySystemDLL("kernel32.dll")

	procRegisterClass  = user32.NewProc("RegisterClassExW")
	procCreateWindow   = user32.NewProc("CreateWindowExW")
	procDefWindowProc  = user32.NewProc("DefWindowProcW")
	procShowWindow     = user32.NewProc("ShowWindow")
	procSetWindowPos   = user32.NewProc("SetWindowPos")
	procSetParent      = user32.NewProc("SetParent")
	procSetWindowLong  = user32.NewProc("SetWindowLongPtrW")
	procGetClientRect  = user32.NewProc("GetClientRect")
	procInvalidate     = user32.NewProc("InvalidateRect")
	procBeginPaint     = user32.NewProc("BeginPaint")
	procEndPaint       = user32.NewProc("EndPaint")
	procFillRect       = user32.NewProc("FillRect")
	procDrawText       = user32.NewProc("DrawTextW")
	procSetBkMode      = gdi32.NewProc("SetBkMode")
	procSetTextColor   = gdi32.NewProc("SetTextColor")
	procSelectObject   = gdi32.NewProc("SelectObject")
	procCreateBrush    = gdi32.NewProc("CreateSolidBrush")
	procDeleteObject   = gdi32.NewProc("DeleteObject")
	procStockObject    = gdi32.NewProc("GetStockObject")
	procGetKeyState    = user32.NewProc("GetKeyState")
	procModuleHandle   = kernel32.NewProc("GetModuleHandleW")
	procGetWindowLong  = user32.NewProc("GetWindowLongPtrW")
	procCallWindowProc = user32.NewProc("CallWindowProcW")
	procEnableWindow   = user32.NewProc("EnableWindow")
	procGetWindowRect  = user32.NewProc("GetWindowRect")
	procLastInput      = user32.NewProc("GetLastInputInfo")
	procTickCount      = kernel32.NewProc("GetTickCount")
	procShellExecute   = shell32.NewProc("ShellExecuteW")
	procSetWindowText  = user32.NewProc("SetWindowTextW")
)

var (
	shell32 = windows.NewLazySystemDLL("shell32.dll")
)

var blurKeys = []string{
	"blurMessages", "blurPreviews", "blurNames", "blurPhotos", "blurMedia",
}

type rect struct {
	Left, Top, Right, Bottom int32
}

type wndClassExW struct {
	CbSize        uint32
	Style         uint32
	LpfnWndProc   uintptr
	CbClsExtra    int32
	CbWndExtra    int32
	HInstance     windows.Handle
	HIcon         windows.Handle
	HCursor       windows.Handle
	HbrBackground windows.Handle
	LpszMenuName  *uint16
	LpszClassName *uint16
	HIconSm       windows.Handle
}

type paintStruct struct {
	Hdc         windows.Handle
	Erase       uint32
	RcPaint     rect
	Restore     uint32
	IncUpdate   uint32
	RgbReserved [32]byte
}

type config struct {
	Active      string          `json:"active"`
	Theme       string          `json:"theme"`
	Zoom        map[string]int  `json:"zoom"`
	Telegram    string          `json:"telegram"`
	Notify      map[string]bool `json:"notify"`
	Badge       bool            `json:"badge"`
	Blur        map[string]bool `json:"blur"`
	LockEnabled bool            `json:"lockEnabled"`
	LockHash    string          `json:"lockHash"`
	LockSalt    string          `json:"lockSalt"`
	LockAfter   int             `json:"lockAfter"`
}

type service struct {
	key   string
	title string
	url   string
	view  webview2.WebView
	hwnd  uintptr
	badge int
	zoom  int
}

var (
	host         uintptr
	services     []*service
	active       int
	cfg          config
	baseDir      string
	cfgFile      string
	mainView     webview2.WebView
	settingsView webview2.WebView
	lockView     webview2.WebView
	locked       atomic.Bool
)

var definitions = []struct {
	key, title, url string
}{
	{"wa", "WhatsApp", "https://web.whatsapp.com/"},
	{"wb", "WhatsApp Business", "https://web.whatsapp.com/"},
	{"tg", "Telegram", "https://web.telegram.org/a/"},
}

const badgeScript = `
(function () {
  var last = -1;
  function applyZoom() {
    var z = parseInt(localStorage.getItem('twin-zoom') || '100', 10);
    if (document.body) document.body.style.zoom = z + '%';
  }
  applyZoom();
  document.addEventListener('DOMContentLoaded', applyZoom);
  setTimeout(applyZoom, 1200);
  setInterval(applyZoom, 5000);
  function check() {
    var m = document.title.match(/\((\d+)\)/);
    var n = m ? parseInt(m[1], 10) : 0;
    if (n !== last) {
      last = n;
      try { window.twinBadge(n); } catch (e) {}
    }
  }
  setInterval(check, 1000);
  document.addEventListener('DOMContentLoaded', check);
  setTimeout(check, 1500);
})();
`

func ptr(s string) *uint16 { return windows.StringToUTF16Ptr(s) }

func loadConfig() {
	cfg = config{
		Theme: "system", Telegram: "a", Badge: true,
		Zoom: map[string]int{}, Notify: map[string]bool{}, Blur: map[string]bool{},
		LockAfter: 5,
	}
	for _, d := range definitions {
		cfg.Zoom[d.key] = 100
		cfg.Notify[d.key] = true
	}
	for _, k := range blurKeys {
		cfg.Blur[k] = false
	}
	if b, err := os.ReadFile(cfgFile); err == nil {
		_ = json.Unmarshal(b, &cfg)
	}
	if cfg.Zoom == nil {
		cfg.Zoom = map[string]int{}
	}
	if cfg.Notify == nil {
		cfg.Notify = map[string]bool{}
	}
	if cfg.Blur == nil {
		cfg.Blur = map[string]bool{}
	}
	for _, d := range definitions {
		if z := cfg.Zoom[d.key]; z < 50 || z > 200 {
			cfg.Zoom[d.key] = 100
		}
	}
	if cfg.Theme != "light" && cfg.Theme != "dark" && cfg.Theme != "system" {
		cfg.Theme = "system"
	}
	if cfg.Telegram != "a" && cfg.Telegram != "k" {
		cfg.Telegram = "a"
	}
	if cfg.LockAfter != 0 && cfg.LockAfter != 1 && cfg.LockAfter != 5 && cfg.LockAfter != 15 {
		cfg.LockAfter = 5
	}
	if cfg.LockEnabled && (cfg.LockHash == "" || cfg.LockSalt == "") {
		cfg.LockEnabled = false
	}
}

func saveConfig() {
	b, err := json.MarshalIndent(cfg, "", "  ")
	if err == nil {
		_ = os.WriteFile(cfgFile, b, 0o600)
	}
}

func blurJSON() string {
	b, _ := json.Marshal(cfg.Blur)
	return string(b)
}

func serviceByKey(key string) *service {
	for _, s := range services {
		if s.key == key {
			return s
		}
	}
	return nil
}

func updateTitle() {
	if host == 0 {
		return
	}
	total := 0
	if cfg.Badge {
		for _, s := range services {
			total += s.badge
		}
	}
	title := "TwinChat"
	if total > 0 {
		title = fmt.Sprintf("(%d) TwinChat", total)
	}
	procSetWindowText.Call(host, uintptr(unsafe.Pointer(ptr(title))))
}

func applyPrivacy() {
	js := fmt.Sprintf("localStorage.setItem('twin-privacy',%q); window.twinPrivacy && window.twinPrivacy(JSON.parse(%q));",
		blurJSON(), blurJSON())
	for _, s := range services {
		s.view.Eval(js)
	}
	procInvalidate.Call(host, 0, 1)
}

func applyTheme() {
	for _, s := range services {
		s.view.Eval(fmt.Sprintf("localStorage.setItem('twin-theme',%q); document.documentElement.style.colorScheme=%q;",
			cfg.Theme, map[string]string{"light": "light", "dark": "dark", "system": "light dark"}[cfg.Theme]))
	}
	procInvalidate.Call(host, 0, 1)
}

func applyZoomAll() {
	for i := range services {
		applyZoom(i)
	}
}

func reloadAll() {
	for _, s := range services {
		s.view.Navigate(s.url)
	}
}

func logoutAll() {
	// WebView2 memegang file saat jendela hidup, jadi tandai juga untuk
	// dihapus saat aplikasi berikutnya dibuka.
	marker := filepath.Join(baseDir, "logout.pending")
	_ = os.WriteFile(marker, []byte("1"), 0o600)
	for _, s := range services {
		s.view.Navigate("about:blank")
		_ = os.RemoveAll(filepath.Join(baseDir, s.key))
	}
	for _, s := range services {
		s.view.Navigate(s.url)
	}
	procInvalidate.Call(host, 0, 1)
}

func processPendingLogout() {
	marker := filepath.Join(baseDir, "logout.pending")
	if _, err := os.Stat(marker); err != nil {
		return
	}
	clean := true
	for _, d := range definitions {
		if err := os.RemoveAll(filepath.Join(baseDir, d.key)); err != nil {
			clean = false
		}
	}
	if clean {
		_ = os.Remove(marker)
	}
}

func tabRect(i int, client rect) rect {
	width := []int32{tabWidthWa, tabWidthWb, tabWidthTg}[i]
	x := int32(tabLeftPad)
	for j := 0; j < i; j++ {
		x += []int32{tabWidthWa, tabWidthWb, tabWidthTg}[j] + tabGap
	}
	return rect{x, 4, x + width, barHeight - 4}
}

func selectTab(i int) {
	if i < 0 || i >= len(services) || i == active {
		return
	}
	active = i
	cfg.Active = services[i].key
	saveConfig()
	for j, s := range services {
		if j == i {
			procShowWindow.Call(s.hwnd, swShow)
		} else {
			procShowWindow.Call(s.hwnd, swHide)
		}
	}
	procInvalidate.Call(host, 0, 1)
}

func resizeChildren() {
	var client rect
	procGetClientRect.Call(host, uintptr(unsafe.Pointer(&client)))
	h := client.Bottom - barHeight
	if h < 0 {
		h = 0
	}
	for _, s := range services {
		procSetWindowPos.Call(s.hwnd, 0, 0, barHeight,
			uintptr(client.Right), uintptr(h), 0x0004|0x0020) // NOZORDER | FRAMECHANGED
	}
	procInvalidate.Call(host, 0, 1)
}

func applyZoom(i int) {
	s := services[i]
	z := cfg.Zoom[s.key]
	s.view.Eval(fmt.Sprintf(
		"localStorage.setItem('twin-zoom','%d'); document.body.style.zoom='%d%%';", z, z))
	saveConfig()
}

func iconRects(client rect) (rect, rect) {
	gear := rect{client.Right - 34, 5, client.Right - 6, barHeight - 5}
	eye := rect{gear.Left - 38, 5, gear.Left - 10, barHeight - 5}
	return eye, gear
}

func barColors() (uint32, uint32, uint32) {
	if cfg.Theme == "light" {
		return 0xF3F3F3, 0xE4E4E4, 0x1A1A1A
	}
	return 0x2B2B2B, 0x3C3C3C, 0xFFFFFF
}

func drawIcon(hdc uintptr, r rect, glyph string, color uint32) {
	text := windows.StringToUTF16(glyph)
	procSetTextColor.Call(hdc, uintptr(color))
	procDrawText.Call(hdc, uintptr(unsafe.Pointer(&text[0])), uintptr(len(text)),
		uintptr(unsafe.Pointer(&r)), dtCenter|dtVCenter|dtSingleLn)
}

func hostWndProc(hwnd, msg, wp, lp uintptr) uintptr {
	switch msg {
	case wmSize:
		resizeChildren()
		return 0

	case wmPaint:
		var ps paintStruct
		hdc, _, _ := procBeginPaint.Call(hwnd, uintptr(unsafe.Pointer(&ps)))
		var client rect
		procGetClientRect.Call(hwnd, uintptr(unsafe.Pointer(&client)))

		barColor, activeColor, textColor := barColors()
		brush, _, _ := procCreateBrush.Call(uintptr(barColor))
		bar := rect{0, 0, client.Right, barHeight}
		procFillRect.Call(hdc, uintptr(unsafe.Pointer(&bar)), brush)
		procDeleteObject.Call(brush)

		brush, _, _ = procCreateBrush.Call(uintptr(activeColor))
		line := rect{0, barHeight - 1, client.Right, barHeight}
		procFillRect.Call(hdc, uintptr(unsafe.Pointer(&line)), brush)
		procDeleteObject.Call(brush)

		procSetBkMode.Call(hdc, 1)
		font, _, _ := procStockObject.Call(17)
		old, _, _ := procSelectObject.Call(hdc, font)

		procSetTextColor.Call(hdc, uintptr(textColor))
		for i, s := range services {
			r := tabRect(i, client)
			if i == active {
				b, _, _ := procCreateBrush.Call(uintptr(activeColor))
				procFillRect.Call(hdc, uintptr(unsafe.Pointer(&r)), b)
				procDeleteObject.Call(b)
			}
			label := s.title
			if s.badge > 0 {
				label = fmt.Sprintf("%s  (%d)", s.title, s.badge)
			}
			text := windows.StringToUTF16(label)
			procDrawText.Call(hdc, uintptr(unsafe.Pointer(&text[0])), uintptr(len(text)),
				uintptr(unsafe.Pointer(&r)), dtCenter|dtVCenter|dtSingleLn)
		}
		eye, gear := iconRects(client)
		privacyGlyph := "◎"
		if anyBlur() {
			privacyGlyph = "◉"
		}
		drawIcon(hdc, eye, privacyGlyph, textColor)
		drawIcon(hdc, gear, "⚙", textColor)

		procSelectObject.Call(hdc, old)
		procEndPaint.Call(hwnd, uintptr(unsafe.Pointer(&ps)))
		return 0

	case wmLButtonDown:
		x := int32(int64(lp) & 0xFFFF)
		y := int32((int64(lp) >> 16) & 0xFFFF)
		var client rect
		procGetClientRect.Call(hwnd, uintptr(unsafe.Pointer(&client)))
		if y < barHeight {
			eye, gear := iconRects(client)
			if x >= gear.Left && x < gear.Right {
				openSettings()
				return 0
			}
			if x >= eye.Left && x < eye.Right {
				togglePrivacy()
				return 0
			}
			for i := range services {
				r := tabRect(i, client)
				if x >= r.Left && x < r.Right {
					selectTab(i)
					return 0
				}
			}
		}
		return 0

	case wmKeyDown:
		key, _, _ := procGetKeyState.Call(vkControl)
		ctrl := uint16(key)&0x8000 != 0
		if !ctrl {
			break
		}
		switch wp {
		case '1', '2', '3':
			selectTab(int(wp - '1'))
			return 0
		case 'R', 'r':
			services[active].view.Navigate(services[active].url)
			return 0
		case vkOemPlus, vkAdd:
			cfg.Zoom[services[active].key] = min(200, cfg.Zoom[services[active].key]+10)
			applyZoom(active)
			return 0
		case vkOemMinus, vkSubtract:
			cfg.Zoom[services[active].key] = max(50, cfg.Zoom[services[active].key]-10)
			applyZoom(active)
			return 0
		case '0':
			cfg.Zoom[services[active].key] = 100
			applyZoom(active)
			return 0
		case 0xBC, ',': // Ctrl+, membuka Pengaturan
			openSettings()
			return 0
		case 'U', 'u': // Ctrl+U langsung memeriksa pembaruan
			openSettings()
			if settingsView != nil {
				settingsView.Eval("var b=document.getElementById('check-update'); if(b) b.click();")
			}
			return 0
		case 'L', 'l':
			if cfg.LockEnabled {
				showLock()
			}
			return 0
		}

	case wmClose:
		if len(services) > 0 {
			services[0].view.Terminate()
		}
		return 0
	}
	r, _, _ := procDefWindowProc.Call(hwnd, msg, wp, lp)
	return r
}

func min(a, b int) int {
	if a < b {
		return a
	}
	return b
}

func max(a, b int) int {
	if a > b {
		return a
	}
	return b
}

func main() {
	appData := os.Getenv("LOCALAPPDATA")
	if appData == "" {
		appData = os.Getenv("APPDATA")
	}
	baseDir = filepath.Join(appData, "TwinChat")
	cfgFile = filepath.Join(baseDir, "config.json")
	_ = os.MkdirAll(baseDir, 0o755)
	processPendingLogout()
	loadConfig()

	hInstance, _, _ := procModuleHandle.Call(0)
	className := ptr("TwinChatHost")
	wc := wndClassExW{
		CbSize:        uint32(unsafe.Sizeof(wndClassExW{})),
		HInstance:     windows.Handle(hInstance),
		LpfnWndProc:   windows.NewCallback(hostWndProc),
		LpszClassName: className,
	}
	procRegisterClass.Call(uintptr(unsafe.Pointer(&wc)))

	h, _, _ := procCreateWindow.Call(0,
		uintptr(unsafe.Pointer(className)),
		uintptr(unsafe.Pointer(ptr("TwinChat"))),
		wsOverlapped, 80, 80, 1240, 820, 0, 0, uintptr(hInstance), 0)
	if h == 0 {
		fmt.Fprintln(os.Stderr, "gagal membuat jendela utama")
		os.Exit(1)
	}
	host = h

	for _, d := range definitions {
		url := d.url
		if d.key == "tg" && cfg.Telegram == "k" {
			url = "https://web.telegram.org/k/"
		}
		dataDir := filepath.Join(baseDir, d.key)
		_ = os.MkdirAll(dataDir, 0o755)
		v := webview2.NewWithOptions(webview2.WebViewOptions{
			DataPath: dataDir,
			WindowOptions: webview2.WindowOptions{
				Title: "TwinChat", Width: 1240, Height: 820, Center: true,
			},
		})
		if v == nil {
			fmt.Fprintf(os.Stderr, "gagal membuat WebView2 untuk %s\n", d.title)
			os.Exit(1)
		}
		s := &service{key: d.key, title: d.title, url: url, view: v,
			hwnd: uintptr(v.Window()), zoom: cfg.Zoom[d.key]}
		// Jadikan WebView anak jendela utama agar terlihat seperti satu jendela.
		gwl := int32(gwlStyle)
		procSetWindowLong.Call(s.hwnd, uintptr(gwl), wsChild|wsClipSiblings)
		procSetParent.Call(s.hwnd, host)

		key := d.key
		v.Init(bridgeGuard)
		_ = v.Bind("twinBadge", func(n int) {
			s.badge = n
			updateTitle()
			procInvalidate.Call(host, 0, 1)
		})
		_ = v.Bind("twinNotify", func(title, body string) { notifyFor(key, title, body) })
		_ = v.Bind("twinOpen", func(url string) { openExternal(url) })
		_ = v.Bind("twinPopup", func(label string) {})
		prefix := fmt.Sprintf(
			"try{localStorage.setItem('twin-zoom','%d');localStorage.setItem('twin-theme',%q);localStorage.setItem('twin-privacy',%q);}catch(e){}",
			cfg.Zoom[key], cfg.Theme, blurJSON())
		v.Init(prefix)
		v.Init(strings.ReplaceAll(serviceScript, "__SVC__", key))

		v.Navigate(url)
		services = append(services, s)
	}

	idx := 0
	for i, s := range services {
		if s.key == cfg.Active {
			idx = i
			break
		}
	}
	active = -1 // paksa selectTab menjalankanShowWindow
	selectTab(idx)
	resizeChildren()
	updateTitle()
	procShowWindow.Call(host, swShow)

	mainView = services[0].view
	initSettings()
	initLock()
	beginUpdateCheckOnLaunch()
	go watchIdle()
	if cfg.LockEnabled {
		showLock()
	}
	mainView.Run()
}
