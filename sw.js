// Bavard : service worker (installation, démarrage rapide, notifications push)
const CACHE = "bavard-v2";
const SHELL = ["./", "index.html", "manifest.webmanifest", "icon-512.png"];
self.addEventListener("install", e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL))); self.skipWaiting(); });
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))));
  self.clients.claim();
});
// Réseau d'abord pour les fichiers de l'appli, cache si hors ligne
self.addEventListener("fetch", e => {
  const u = new URL(e.request.url);
  if (e.request.method !== "GET" || u.origin !== location.origin) return;
  e.respondWith(fetch(e.request).then(r => {
    const copy = r.clone(); caches.open(CACHE).then(c => c.put(e.request, copy)); return r;
  }).catch(() => caches.match(e.request).then(r => r || caches.match("index.html"))));
});

// ---------- Notifications push ----------
self.addEventListener("push", e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch { d = { body: e.data && e.data.text() }; }
  e.waitUntil((async () => {
    await self.registration.showNotification(d.title || "Bavard", {
      body: d.body || "Nouveau message",
      icon: "icon-512.png",
      badge: "icon-512.png",
      tag: d.conv || "bavard",
      renotify: true,
      data: { conv: d.conv }
    });
    if (self.navigator.setAppBadge) {
      const n = (await self.registration.getNotifications()).length;
      self.navigator.setAppBadge(n).catch(() => {});
    }
  })());
});

self.addEventListener("notificationclick", e => {
  e.notification.close();
  const conv = e.notification.data && e.notification.data.conv;
  e.waitUntil((async () => {
    const wins = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    for (const w of wins) {
      if (new URL(w.url).origin === location.origin) {
        await w.focus();
        if (conv) w.postMessage({ open: conv });
        return;
      }
    }
    await self.clients.openWindow(conv ? `./?conv=${conv}` : "./");
  })());
});
