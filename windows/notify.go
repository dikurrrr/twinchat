//go:build windows

package main

import (
	"net/url"
	"strings"
	"unsafe"

	"github.com/go-toast/toast"
)

func showToast(title, body string) {
	n := toast.Notification{
		AppID:   "TwinChat",
		Title:   title,
		Message: body,
	}
	_ = n.Push()
}

func notifyFor(key, title, body string) {
	if !cfg.Notify[key] {
		return
	}
	if locked.Load() {
		title = "TwinChat"
		body = "Ada pesan baru."
	}
	showToast(title, body)
}

func openExternal(raw string) {
	if raw == "" {
		return
	}
	u, err := url.Parse(raw)
	if err != nil || u.Host == "" {
		return
	}
	scheme := strings.ToLower(u.Scheme)
	if scheme != "http" && scheme != "https" {
		return
	}
	// SW_SHOWNORMAL; memakai asosiasi browser bawaan Windows.
	procShellExecute.Call(0, uintptr(unsafe.Pointer(ptr("open"))),
		uintptr(unsafe.Pointer(ptr(u.String()))), 0, 0, 1)
}
