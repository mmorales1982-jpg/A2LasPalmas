// Caché de la app para que abra rápido y funcione con mala cobertura (los mapas de fondo sí necesitan red).
const CACHE = 'a2lp-v6';
const FILES = ['./', 'index.html', 'style.css', 'core.js', 'app.js', 'routes.json', 'mapillary.json', 'vendor/leaflet.js', 'vendor/leaflet.css', 'icon-180.png', 'manifest.webmanifest'];
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES)).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE && k !== 'a2lp-audio').map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (u.origin !== location.origin || e.request.method !== 'GET' || u.pathname.includes('/audio/')) return; // el audio lo gestiona la app (caché a2lp-audio)
  // Red primero (para recibir actualizaciones), caché si no hay red.
  e.respondWith(fetch(e.request, { cache: 'no-cache' }).then(r => { const cp = r.clone(); caches.open(CACHE).then(c => c.put(e.request, cp)); return r; }).catch(() => caches.match(e.request)));
});
