//go:build windows

package main

// Skrip yang disuntikkan ke WhatsApp/Telegram. Disalin perilakunya dari
// versi macOS: notifikasi, privasi, zoom, badge unread, dan tautan luar.

// bridgeGuard membungkus kanal pesan WebView2 sebelum skrip binding dipasang.
// Binding pustaka tidak memeriksa asal pengirim, jadi penolakan dilakukan di
// sini: hanya frame utama pada origin layanan yang boleh memanggil binding.
const bridgeGuard = `
(function () {
  var allowed = ['https://web.whatsapp.com', 'https://web.telegram.org'];
  function permitted() {
    return window.top === window && allowed.indexOf(location.origin) >= 0;
  }
  function wrap(obj, name) {
    if (!obj || typeof obj[name] !== 'function') return;
    var original = obj[name];
    obj[name] = function () {
      if (!permitted()) return;
      return original.apply(obj, arguments);
    };
  }
  wrap(window.chrome && window.chrome.webview, 'postMessage');
  wrap(window.external, 'invoke');
})();
`

const serviceScript = `
(function () {
  var SVC = '__SVC__';
  if (window.top !== window) return;

  function call(name) {
    var args = [].slice.call(arguments, 1);
    try { if (typeof window[name] === 'function') window[name].apply(null, args); } catch (e) {}
  }

  // ---- notifikasi ---------------------------------------------------------
  function NativeNotification(title, options) {
    options = options || {};
    var body = options.body == null ? '' : String(options.body);
    call('twinNotify', String(title == null ? '' : title), body);
    this.title = title; this.body = body; this.tag = options.tag || '';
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
      call('twinNotify', String(title || ''), String((options && options.body) || ''));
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

  // ---- privasi ------------------------------------------------------------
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
  function paintPrivacy(p) {
    p = p || {};
    var parts = [];
    Object.keys(BLUR).forEach(function (k) {
      if (!p[k]) return;
      parts.push(BLUR[k].split(',').map(function (s) {
        return s.trim() + ':not(:hover)';
      }).join(',') + ' { filter: blur(7px) !important; transition: filter .12s ease !important; }');
    });
    if (!style) { style = document.createElement('style'); style.id = 'twin-privacy'; }
    style.textContent = parts.join('\n');
    var parent = document.head || document.documentElement;
    if (parent && style.parentNode !== parent) parent.appendChild(style);
  }
  function savedPrivacy() {
    try { return JSON.parse(localStorage.getItem('twin-privacy') || '{}'); } catch (e) { return {}; }
  }
  window.twinPrivacy = function (p) {
    try { localStorage.setItem('twin-privacy', JSON.stringify(p || {})); } catch (e) {}
    paintPrivacy(p);
  };
  paintPrivacy(savedPrivacy());

  // ---- tema, zoom, badge --------------------------------------------------
  function applyTheme() {
    var t = localStorage.getItem('twin-theme') || 'system';
    document.documentElement.style.colorScheme = t === 'system' ? 'light dark' : t;
  }
  function applyZoom() {
    var z = parseInt(localStorage.getItem('twin-zoom') || '100', 10);
    if (document.body) document.body.style.zoom = z + '%';
  }
  var lastBadge = -1;
  function checkBadge() {
    var m = document.title.match(/\((\d+)\)/);
    var n = m ? parseInt(m[1], 10) : 0;
    if (n !== lastBadge) {
      lastBadge = n;
      call('twinBadge', n);
    }
  }
  function refresh() { applyTheme(); applyZoom(); checkBadge(); paintPrivacy(savedPrivacy()); }
  document.addEventListener('DOMContentLoaded', refresh);
  setTimeout(refresh, 1200);
  setInterval(refresh, 5000);

  // ---- panggilan tetap di jendela utama -----------------------------------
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
  }

  // ---- tautan luar --------------------------------------------------------
  var nativeOpen = window.open;
  window.open = function (url) {
    var u = url == null ? '' : String(url);
    if (u && u.indexOf('http') === 0 && u.indexOf(location.origin) !== 0) {
      call('twinOpen', u);
      return null;
    }
    var internal = u === '' || u.indexOf('about:') === 0 || u.charAt(0) === '/' ||
      u.indexOf(location.origin) === 0;
    if (internal && (SVC === 'wa' || SVC === 'wb') && Date.now() > (popoutUntil || 0)) {
      call('twinPopup', lastLabel || '');
      return null;
    }
    return nativeOpen.apply(window, arguments);
  };
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest && e.target.closest('a');
    if (!a || !a.href || a.href.indexOf('http') !== 0) return;
    if (a.href.indexOf(location.origin) === 0) return;
    if (a.target === '_blank' || e.ctrlKey || e.metaKey) {
      e.preventDefault();
      call('twinOpen', a.href);
    }
  }, true);
})();
`
