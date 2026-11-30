//go:build windows

package main

import (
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
	showToast(title, body)
}

func openExternal(url string) {
	if url == "" {
		return
	}
	// SW_SHOWNORMAL; memakai asosiasi browser bawaan Windows.
	procShellExecute.Call(0, uintptr(unsafe.Pointer(ptr("open"))),
		uintptr(unsafe.Pointer(ptr(url))), 0, 0, 1)
}
