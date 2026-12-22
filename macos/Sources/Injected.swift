// Skrip yang disuntikkan ke setiap halaman WhatsApp / Telegram sebelum kode
// halaman itu sendiri berjalan.

import Foundation

enum Injected {
  // Jembatan ke WKScriptMessageHandler "twinc".
  static let bridge = "window.twinBridge={postMessage:function(s){window.webkit.messageHandlers.twinc.postMessage(String(s));}};"

  static func service(_ id: String, active: Bool = true) -> String {
    script
      .replacingOccurrences(of: "__SVC__", with: id)
      .replacingOccurrences(of: "__ACTIVE__", with: active ? "true" : "false")
  }

  private static let script = """
  (function () {
    var SVC = '__SVC__';
    var bridge = (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.twinc) || null;
    function post(o) { try { if (bridge) bridge.postMessage(JSON.stringify(o)); } catch (e) {} }

    // ---- notifikasi lewat macOS -------------------------------------------
    function NativeNotification(title, options) {
      options = options || {};
      var body = options.body == null ? '' : String(options.body);
      post({ type: 'notify', title: String(title == null ? '' : title), body: body });
      this.title = title;
      this.body = body;
      this.tag = options.tag || '';
      this.data = options.data;
      this.onclick = this.onclose = this.onerror = this.onshow = null;
      var self = this;
      setTimeout(function () { if (typeof self.onshow === 'function') self.onshow(); }, 0);
    }
    NativeNotification.permission = 'granted';
    NativeNotification.maxActions = 0;
    NativeNotification.requestPermission = function (cb) {
      if (typeof cb === 'function') cb('granted');
      return Promise.resolve('granted');
    };
    NativeNotification.prototype.close = function () {};
    NativeNotification.prototype.addEventListener = function () {};
    NativeNotification.prototype.removeEventListener = function () {};
    NativeNotification.prototype.dispatchEvent = function () { return true; };
    try {
      Object.defineProperty(window, 'Notification', { value: NativeNotification, writable: true, configurable: true });
    } catch (e) {
      try { window.Notification = NativeNotification; } catch (e2) {}
    }
    if (window.ServiceWorkerRegistration) {
      ServiceWorkerRegistration.prototype.showNotification = function (title, options) {
        post({ type: 'notify', title: String(title || ''), body: String((options && options.body) || '') });
        return Promise.resolve();
      };
      ServiceWorkerRegistration.prototype.getNotifications = function () { return Promise.resolve([]); };
    }
    if (navigator.permissions && navigator.permissions.query) {
      var query = navigator.permissions.query.bind(navigator.permissions);
      navigator.permissions.query = function (desc) {
        if (desc && desc.name === 'notifications') {
          return Promise.resolve({
            state: 'granted', status: 'granted', onchange: null,
            addEventListener: function () {}, removeEventListener: function () {}
          });
        }
        return query(desc);
      };
    }

    if (window.top !== window) return;

    // ---- hemat baterai: halaman tahu kapan tab-nya tidak terlihat --------
    // WKWebView yang dilepas dari jendela tidak selalu mengirim
    // visibilitychange sendiri, jadi host memberi tahu lewat twinActive().
    // WhatsApp/Telegram lalu berhenti menganimasikan dan polling yang tidak
    // perlu, sementara WebSocket tetap hidup untuk notifikasi.
    var hostVisible = __ACTIVE__;
    try {
      Object.defineProperty(document, 'hidden', {
        configurable: true,
        get: function () { return !hostVisible; }
      });
      Object.defineProperty(document, 'visibilityState', {
        configurable: true,
        get: function () { return hostVisible ? 'visible' : 'hidden'; }
      });
    } catch (e) {}
    window.twinActive = function (on) {
      on = on !== false;
      if (on === hostVisible) return;
      hostVisible = on;
      try { document.dispatchEvent(new Event('visibilitychange')); } catch (e) {}
    };

    // ---- blur privasi ------------------------------------------------------
    // Host memanggil window.twinPrivacy({...}) setiap selesai memuat dan setiap
    // pengaturan berubah. Nilai terakhir disimpan di localStorage situs ini,
    // jadi blur sudah aktif sejak paint pertama pada muat berikutnya.
    var BLUR = {
      wa: {
        blurMessages: '#main .copyable-text, #main .selectable-text, #main .quoted-mention',
        blurPreviews: '#pane-side span[title]:not([dir="auto"]), #pane-side span[dir="ltr"]',
        blurNames: '#pane-side span[dir="auto"][title], #main header span[dir="auto"], #main .message-in span[aria-label][dir="auto"]',
        blurPhotos: 'img[src*="pps.whatsapp.net"], #pane-side [role="gridcell"] img, #main header img',
        blurMedia: '#main img[src^="blob:"], #main img[src^="data:"], #main video, #main [data-testid*="media"], #main canvas'
      },
      tg: {
        blurMessages: '.Message .text-content, .Message .message-content .text, .bubble .message, .bubble .reply-subtitle',
        blurPreviews: '.ListItem .last-message, .ListItem .subtitle, .chatlist-chat .row-subtitle, .chatlist-chat .dialog-subtitle',
        blurNames: '.ListItem .fullName, .ListItem .title h3, .MiddleHeader .fullName, .chatlist-chat .peer-title, .chat-info .peer-title, .message-title-name',
        blurPhotos: '.Avatar, .avatar, .avatar-like, .chat-info .avatar',
        blurMedia: '.Message .media-inner, .Message .Photo, .Message .Video, .Message video, .bubble .media-container, .bubble .media-photo, .bubble video, .bubble .media-video'
      }
    }[SVC === 'wb' ? 'wa' : SVC] || {};

    var style = null;
    var lastCss = null;
    var privacyObserver = null;
    function ensurePrivacyStyle() {
      if (!style) {
        style = document.createElement('style');
        style.id = 'twin-privacy';
      }
      var parent = document.head || document.documentElement;
      if (parent && style.parentNode !== parent) parent.appendChild(style);
      if (!privacyObserver && document.documentElement) {
        privacyObserver = new MutationObserver(function () {
          if (style && !style.isConnected) {
            (document.head || document.documentElement).appendChild(style);
          }
        });
        privacyObserver.observe(document.documentElement, { childList: true });
      }
    }
    function paintPrivacy(p) {
      p = p || {};
      var parts = [];
      Object.keys(BLUR).forEach(function (k) {
        if (!p[k]) return;
        parts.push(BLUR[k].split(',').map(function (s) {
          return s.trim() + ':not(:hover)';
        }).join(',') + ' { filter: blur(7px) !important; }');
      });
      var css = parts.join('\\n');
      if (!css) {
        if (style) { style.textContent = ''; lastCss = ''; }
        return;
      }
      ensurePrivacyStyle();
      if (css === lastCss) return;
      style.textContent = css;
      lastCss = css;
    }
    function savedPrivacy() {
      try { return JSON.parse(localStorage.getItem('twin-privacy') || '{}'); } catch (e) { return {}; }
    }
    window.twinPrivacy = function (p) {
      try { localStorage.setItem('twin-privacy', JSON.stringify(p || {})); } catch (e) {}
      paintPrivacy(p);
    };
    paintPrivacy(savedPrivacy());
    document.addEventListener('DOMContentLoaded', function () {
      paintPrivacy(savedPrivacy());
    });

    // ---- panggilan tetap di jendela utama ----------------------------------
    // WhatsApp membuka jendela panggilan begitu panggilan dimulai. Di TwinChat
    // panggilan tetap di jendela utama; jendela terpisah hanya kalau kamu
    // menekan tombol "buka di jendela baru".
    if (SVC === 'wa' || SVC === 'wb') {
      var popoutUntil = 0;
      var lastLabel = '';
      var WORDS = ['new window', 'jendela baru', 'nueva ventana', 'nova janela', 'neues fenster', 'nouvelle fen'];
      function asksPopout(label) {
        var l = label.toLowerCase();
        for (var i = 0; i < WORDS.length; i++) { if (l.indexOf(WORDS[i]) >= 0) return true; }
        return false;
      }
      function noteClick(e) {
        var el = e.target && e.target.closest && e.target.closest('button,[role="button"],a,[aria-label],[title]');
        if (!el) return;
        lastLabel = (String(el.getAttribute('aria-label') || '') + ' ' +
          String(el.getAttribute('title') || '') + ' ' +
          String(el.textContent || '')).trim().slice(0, 80);
        popoutUntil = asksPopout(lastLabel) ? Date.now() + 3000 : 0;
      }
      document.addEventListener('pointerdown', noteClick, true);
      document.addEventListener('click', noteClick, true);
      var nativeOpen = window.open;
      window.open = function (url) {
        var u = url == null ? '' : String(url);
        var internal = u === '' || u.indexOf('about:') === 0 || u.charAt(0) === '/' ||
          u.indexOf(location.origin) === 0;
        if (internal && Date.now() > popoutUntil) {
          post({ type: 'popupBlocked', label: lastLabel });
          return null;
        }
        return nativeOpen.apply(window, arguments);
      };
    }
  })();
  """
}
