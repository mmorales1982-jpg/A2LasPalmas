/* Prácticas A2 Las Palmas — interfaz web. Lógica en core.js (probada en pruebas/test_web.js). */
(() => {
'use strict';
const $ = id => document.getElementById(id);
const LS = {
  get: (k, d) => { try { const v = localStorage.getItem(k); return v ? JSON.parse(v) : d; } catch { return d; } },
  set: (k, v) => { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) { console.warn(e); } }
};
const esc = t => String(t).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const fmtTime = s => { s = Math.max(0, Math.floor(s)); return String(Math.floor(s / 60)).padStart(2, '0') + ':' + String(s % 60).padStart(2, '0'); };
const TILE = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', ATTR = '© OpenStreetMap contributors';

let ROUTES = [], route = null, geo = null, osm = null, MLY = [];
let userSigns = LS.get('userSigns', []), hidden = new Set(LS.get('hidden', []));
const saveSigns = () => { LS.set('userSigns', userSigns); LS.set('hidden', [...hidden]); };

// ---------- Navegación ----------
function show(v) { document.querySelectorAll('.view').forEach(e => e.classList.toggle('on', e.id === v)); window.scrollTo(0, 0); }
document.querySelectorAll('[data-go]').forEach(b => b.onclick = () => { show(b.dataset.go); if (b.dataset.go === 'home') renderHome(); });

function modal(text, buttons) {
  return new Promise(res => {
    $('modalText').innerHTML = text; const box = $('modalBtns'); box.innerHTML = '';
    buttons.forEach(([label, val, cls]) => { const b = document.createElement('button'); b.textContent = label; if (cls) b.className = cls; b.onclick = () => { $('modal').classList.remove('on'); res(val); }; box.appendChild(b); });
    $('modal').classList.add('on');
  });
}

// ---------- Voz ----------
// iOS: la voz del sistema solo suena si (1) la primera locución nace de un toque del usuario,
// (2) la sesión de audio de la página no es "ambient" (que obedece al interruptor de silencio).
// Por eso: navigator.audioSession = 'playback' (Safari 17+) + un <audio> silencioso en bucle
// que mantiene la sesión de reproducción, y nunca cancel() seguido de speak() en el mismo instante.
function wavDataURI(seconds, freq, vol) {
  const sr = 8000, n = Math.floor(sr * seconds), buf = new ArrayBuffer(44 + n * 2), v = new DataView(buf);
  const w = (o, t) => { for (let i = 0; i < t.length; i++) v.setUint8(o + i, t.charCodeAt(i)); };
  w(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); w(8, 'WAVEfmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true);
  v.setUint16(22, 1, true); v.setUint32(24, sr, true); v.setUint32(28, sr * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true);
  w(36, 'data'); v.setUint32(40, n * 2, true);
  for (let i = 0; i < n; i++) { const env = Math.min(1, i / 400, (n - i) / 400); v.setInt16(44 + i * 2, freq ? Math.sin(2 * Math.PI * freq * i / sr) * 32767 * vol * env : 0, true); }
  let bin = ''; const u8 = new Uint8Array(buf); for (let i = 0; i < u8.length; i++) bin += String.fromCharCode(u8[i]);
  return 'data:audio/wav;base64,' + btoa(bin);
}
const Voice = {
  ok: 'speechSynthesis' in window, unlocked: false, keep: null, log: [], lastStart: 0, pendingTimer: null,
  unlock() { // llamar SIEMPRE dentro de un toque del usuario
    try { if (navigator.audioSession) navigator.audioSession.type = 'playback'; } catch (e) { this.note('audioSession: ' + e.message); }
    try {
      if (!this.keep) { this.keep = new Audio(wavDataURI(2, 0, 0)); this.keep.loop = true; this.keep.setAttribute('playsinline', ''); }
      const p = this.keep.play(); if (p) p.catch(e => this.note('audio silencioso: ' + e.name));
    } catch (e) { this.note('audio silencioso: ' + e.message); }
    if (this.ok && !this.unlocked) { const u = new SpeechSynthesisUtterance(' '); u.volume = 0; u.lang = 'es-ES'; speechSynthesis.speak(u); this.unlocked = true; }
  },
  release() { try { this.keep && this.keep.pause(); } catch {} },
  note(t) { this.log.push(new Date().toLocaleTimeString() + ' ' + t); if (this.log.length > 12) this.log.shift(); },
  beep() { try { const a = new Audio(wavDataURI(0.35, 880, 0.6)); a.setAttribute('playsinline', ''); return a.play().then(() => 'sonó', e => 'bloqueado (' + e.name + ')'); } catch (e) { return Promise.resolve('error ' + e.message); } },
  say(text, important = false, cb) {
    if (!this.ok || !text) { cb && cb({ error: 'sin speechSynthesis' }); return; }
    const go = () => {
      const u = new SpeechSynthesisUtterance(text); u.lang = 'es-ES'; u.rate = 1.0; u.volume = 1;
      let started = false, failed = false;
      u.onstart = () => { started = true; this.lastStart = Date.now(); cb && cb({ start: true }); };
      u.onerror = e => { failed = true; this.note('error voz: ' + (e.error || '?')); cb && cb({ error: e.error || '?' }); };
      try { speechSynthesis.resume(); } catch {}
      speechSynthesis.speak(u);
      setTimeout(() => { if (!started && !failed && !speechSynthesis.speaking) { this.note('la voz no arrancó; reintento'); try { speechSynthesis.cancel(); } catch {} setTimeout(() => speechSynthesis.speak(u), 150); } }, 2500);
    };
    if (important && (speechSynthesis.speaking || speechSynthesis.pending)) { speechSynthesis.cancel(); setTimeout(go, 150); }
    else go();
  }
};
async function audioTest(text, out) {
  Voice.unlock();
  const t0 = Date.now(); const lines = [];
  const show = () => { if (out) out.innerHTML = lines.map(esc).join('<br>'); };
  const vs = Voice.ok ? speechSynthesis.getVoices() : [];
  lines.push('Voz del sistema: ' + (Voice.ok ? 'disponible' : 'NO disponible'));
  lines.push(`Voces: ${vs.length} (español: ${vs.filter(v => (v.lang || '').startsWith('es')).length})`);
  lines.push('Sesión de audio: ' + (navigator.audioSession ? navigator.audioSession.type : 'no soportada en este navegador'));
  show();
  Voice.say(text, true, r => { lines.push(r.start ? `✅ La voz empezó a hablar (${Date.now() - t0} ms)` : `❌ Error de voz: ${r.error}`); show(); });
  setTimeout(async () => {
    if (!lines.some(l => l.includes('voz empezó') || l.includes('Error de voz'))) lines.push('❌ La voz no ha arrancado en 4 s');
    lines.push('Pitido de control: ' + await Voice.beep() + ' (si oyes el pitido pero no la voz, el problema es la voz del sistema)');
    Voice.log.forEach(l => lines.push('· ' + l)); show();
  }, 4000);
}

// ---------- Pantalla encendida ----------
const Wake = {
  lock: null,
  async on() { try { if ('wakeLock' in navigator) { this.lock = await navigator.wakeLock.request('screen'); } } catch (e) { console.warn('wakeLock', e); } },
  off() { try { this.lock && this.lock.release(); } catch {} this.lock = null; }
};

// ---------- Inicio ----------
function renderHome() {
  const standalone = window.navigator.standalone || matchMedia('(display-mode: standalone)').matches;
  $('installHint').style.display = standalone ? 'none' : 'block';
  $('routeList').innerHTML = ROUTES.map(r => `<div class="card link" data-r="${r.id}"><b>${esc(r.id)} · ${esc(r.name)}</b><div class="sub">${(r.distance / 1000).toFixed(1)} km · ≈ ${Math.round(r.durationMin)} min (estimación OSRM)</div></div>`).join('');
  document.querySelectorAll('[data-r]').forEach(e => e.onclick = () => openRoute(e.dataset.r));
  const reps = LS.get('reports', []);
  $('history').innerHTML = reps.length ? reps.map((r, i) => {
    const ok = r.signResults.filter(x => x.verdict === 'ok').length, bad = r.signResults.filter(x => x.verdict === 'bad').length;
    return `<div class="card link" data-h="${i}"><b>${esc(r.routeId)}</b> ${new Date(r.start).toLocaleString('es-ES', { dateStyle: 'short', timeStyle: 'short' })}${r.simulated ? ' · simulada' : ''}<div class="sub">✅ ${ok} · ❌ ${bad} · velocidad ${r.speedEvents.length} · fuera de ruta ${r.offRouteCount}</div></div>`;
  }).join('') : '<div class="note">Aún no hay prácticas.</div>';
  document.querySelectorAll('[data-h]').forEach(e => e.onclick = () => showResults(LS.get('reports', [])[+e.dataset.h]));
}

// ---------- Ruta ----------
let rMap, rLayer;
function signIcon(kind, dim) {
  return L.divIcon({ className: '', iconSize: [28, 28], iconAnchor: [14, 14],
    html: `<div class="${kind === 'stop' ? 'badge-stop' : 'badge-gw'}${dim ? ' dim' : ''}">${kind === 'stop' ? 'STOP' : ''}</div>` });
}
function allSigns() { return (osm ? osm.signs : []).concat(MLY.filter(s => s.kind !== 'speed'), userSigns); }
function routeSigns() { return geo ? A2.matchSigns(allSigns(), hidden, geo) : []; }

async function openRoute(id) {
  route = ROUTES.find(r => r.id === id); geo = new A2.Geo(route); osm = LS.get('osm_' + id, null);
  $('rTitle').textContent = route.id + ' · ' + route.name;
  $('rSub').textContent = `${(route.distance / 1000).toFixed(1)} km · ≈ ${Math.round(route.durationMin)} min`;
  $('preWarn').checked = LS.get('preWarn', true);
  show('route');
  if (!rMap) {
    rMap = L.map('rMap', { zoomControl: true }); L.tileLayer(TILE, { maxZoom: 19, attribution: ATTR }).addTo(rMap);
    rLayer = L.layerGroup().addTo(rMap);
    rMap.on('click', onMapClick);
  }
  setTimeout(() => { rMap.invalidateSize(); rMap.fitBounds(L.latLngBounds(route.coords)); }, 50);
  renderRoute();
  if (!osm) await loadOSM(false);
}

function renderRoute() {
  rLayer.clearLayers();
  L.polyline(route.coords, { color: '#3b82f6', weight: 5 }).addTo(rLayer);
  L.circleMarker(route.coords[0], { radius: 8, color: '#fff', fillColor: '#22c55e', fillOpacity: 1 }).bindTooltip('Salida').addTo(rLayer);
  const rs = routeSigns(), used = new Set(rs.map(r => r.sign.id));
  allSigns().forEach(s => {
    if (used.has(s.id)) return;
    if (!geo.passes(s.lat, s.lon, 25).length) return;
    L.marker([s.lat, s.lon], { icon: signIcon(s.kind, true) }).addTo(rLayer);
  });
  rs.forEach(r => L.marker([r.sign.lat, r.sign.lon], { icon: signIcon(r.kind, false) }).addTo(rLayer));
  const st = rs.filter(r => r.kind === 'stop').length, gw = rs.length - st;
  const spd = A2.matchSpeedSigns(MLY, geo);
  $('signCount').innerHTML = `<b>${st} STOP · ${gw} Ceda el paso</b> se evaluarán en esta ruta<div class="sub">${spd.length} señales de límite de velocidad (Mapillary): se anuncian al pasar, no se usan para evaluar.</div>`;
  spd.forEach(r => L.marker([r.sign.lat, r.sign.lon], { icon: L.divIcon({ className: '', iconSize: [26, 26], iconAnchor: [13, 13], html: `<div style="width:26px;height:26px;border-radius:50%;background:#fff;border:4px solid #d00;color:#000;font:800 10px sans-serif;display:flex;align-items:center;justify-content:center">${r.kmh}</div>` }) }).addTo(rLayer));
  $('osmStatus').textContent = osm ? `OpenStreetMap: ${osm.signs.length} señales en la zona · ${osm.speedSegments.length} tramos con límite · descargado ${new Date(osm.at).toLocaleString('es-ES')}` : 'Sin datos de OpenStreetMap todavía.';
  $('signList').innerHTML = rs.map((r, i) => `<div class="card sign"><div class="${r.kind === 'stop' ? 'badge-stop' : 'badge-gw'}">${r.kind === 'stop' ? 'STOP' : ''}</div>
    <div style="flex:1" data-z="${i}">${A2.LABEL[r.kind]} · km ${(r.s / 1000).toFixed(2)}<div class="sub">${srcText(r)}</div></div>
    <button class="small" data-x="${esc(r.sign.id)}">${r.sign.origin === 'user' ? 'Borrar' : 'Ocultar'}</button></div>`).join('')
    + (hidden.size ? `<div class="card note">Ocultadas: ${hidden.size} <button class="small" id="btnUnhide">Restaurar todas</button></div>` : '');
  document.querySelectorAll('[data-z]').forEach(e => e.onclick = () => { const r = rs[+e.dataset.z]; rMap.setView([r.sign.lat, r.sign.lon], 18); window.scrollTo(0, 0); });
  document.querySelectorAll('[data-x]').forEach(b => b.onclick = () => {
    const id = b.dataset.x;
    if (id.startsWith('user:')) userSigns = userSigns.filter(s => s.id !== id); else hidden.add(id);
    saveSigns(); renderRoute();
  });
  if ($('btnUnhide')) $('btnUnhide').onclick = () => { hidden.clear(); saveSigns(); renderRoute(); };
}

function srcText(r) {
  const n = { osm: 'OpenStreetMap', mapillary: 'Mapillary', user: 'Añadida por ti' };
  let t = (r.sources || [r.sign.origin]).map(o => n[o]).join(' + ');
  if (r.sign.origin === 'mapillary') t += ` (foto ${r.sign.lastSeen.slice(0, 4)}${r.sign.lastSeen < '2023' ? ' · antigua, compruébala' : ''})`;
  return t;
}
async function onMapClick(e) {
  if (!$('addMode').checked) return;
  const k = await modal('¿Qué señal hay aquí?<div class="note">Se aplicará en el sentido de circulación de la ruta en ese punto.</div>',
    [['STOP', 'stop', 'pri'], ['Ceda el paso', 'giveWay', 'pri'], ['Cancelar', null]]);
  if (!k) return;
  const p = geo.project(e.latlng.lat, e.latlng.lng);
  userSigns.push({ id: 'user:' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6), kind: k, lat: e.latlng.lat, lon: e.latlng.lng, origin: 'user', appliesBearing: p && p.dist <= 30 ? p.bearing : null });
  saveSigns(); renderRoute();
}

async function loadOSM(force) {
  $('osmStatus').textContent = 'Descargando señales y límites de OpenStreetMap…';
  try {
    const body = 'data=' + encodeURIComponent(A2.overpassQuery(route));
    const r = await fetch('https://overpass-api.de/api/interpreter', { method: 'POST', body, headers: { 'Content-Type': 'application/x-www-form-urlencoded' } });
    if (!r.ok) throw new Error('Overpass respondió ' + r.status + (r.status === 429 || r.status === 504 ? ' (saturado; prueba en unos minutos)' : ''));
    const parsed = A2.parseOverpass(await r.json(), geo);
    osm = { signs: parsed.signs, speedSegments: parsed.speedSegments, at: Date.now() };
    LS.set('osm_' + route.id, osm);
  } catch (e) {
    $('osmStatus').textContent = 'No se pudo descargar de OpenStreetMap: ' + e.message + (osm ? ' (se usan los datos guardados)' : '. Puedes añadir las señales a mano.');
    if (!osm) return;
  }
  renderRoute();
}
$('btnRefresh').onclick = () => loadOSM(true);
$('btnExport').onclick = () => download('mis_senales.json', JSON.stringify({ signs: userSigns, hidden: [...hidden] }, null, 1), 'application/json');
$('btnImport').onclick = () => $('fileImport').click();
$('fileImport').onchange = async ev => {
  const f = ev.target.files[0]; if (!f) return;
  try { const m = JSON.parse(await f.text()); const ex = new Set(userSigns.map(s => s.id)); userSigns = userSigns.concat((m.signs || []).filter(s => !ex.has(s.id))); (m.hidden || []).forEach(h => hidden.add(h)); saveSigns(); renderRoute(); }
  catch (e) { alert('No se pudo importar: ' + e.message); }
  ev.target.value = '';
};
$('preWarn').onchange = e => LS.set('preWarn', e.target.checked);
function download(name, text, type) {
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([text], { type })); a.download = name; document.body.appendChild(a); a.click();
  setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
}

// ---------- Práctica ----------
let S = null, dMap, dLayer, dDot, watchId = null, simTimer = null;

function startPractice(simulate) {
  const signs = routeSigns();
  S = {
    tracker: new A2.Tracker(geo), announcer: new A2.Announcer(route.steps),
    evaluator: new A2.Evaluator(signs, { preWarn: $('preWarn').checked }),
    speed: new A2.SpeedChecker(osm ? osm.speedSegments : []),
    speedSigns: A2.matchSpeedSigns(MLY, geo), speedIdx: 0, signLimit: null,
    t0: null, lastFix: null, announced25: false, gapPending: false, hiddenAt: null,
    report: { routeId: route.id, routeName: route.name, start: Date.now(), end: Date.now(), distanceDone: 0, signResults: [], speedEvents: [], offRouteCount: 0, gaps: 0, simulated: simulate, track: [] }
  };
  show('drive');
  if (!dMap) { dMap = L.map('dMap', { zoomControl: false, attributionControl: false }); L.tileLayer(TILE, { maxZoom: 19 }).addTo(dMap); dLayer = L.layerGroup().addTo(dMap); }
  dLayer.clearLayers();
  L.polyline(route.coords, { color: '#3b82f6', weight: 6 }).addTo(dLayer);
  dDot = L.circleMarker(route.coords[0], { radius: 9, color: '#fff', weight: 3, fillColor: '#f97316', fillOpacity: 1 }).addTo(dLayer);
  setTimeout(() => { dMap.invalidateSize(); dMap.setView(route.coords[0], 17); }, 50);
  $('dFeed').innerHTML = ''; $('offBanner').style.display = 'none';
  $('dInstr').textContent = route.steps[0].text;
  // La primera locución debe ir dentro del toque del usuario (requisito de iOS).
  Voice.say(`Empezamos. ${route.name}. Señales: ${signs.filter(s => s.kind === 'stop').length} STOP y ${signs.filter(s => s.kind !== 'stop').length} ceda el paso. ${route.steps[0].text}`, true);
  Wake.on();
  if (simulate) startSim(signs, +$('simSpeed').value);
  else {
    if (!('geolocation' in navigator)) { alert('Este navegador no ofrece GPS.'); return; }
    watchId = navigator.geolocation.watchPosition(onPos, err => feed('GPS: ' + err.message, 'bad'), { enableHighAccuracy: true, maximumAge: 0, timeout: 20000 });
  }
}

function onPos(pos) {
  const c = pos.coords, t = pos.timestamp / 1000;
  let kmh;
  if (c.speed != null && c.speed >= 0) kmh = c.speed * 3.6;
  else if (S.lastFix) { const dt = t - S.lastFix.t; kmh = dt > 0 ? A2.haversine(S.lastFix, { lat: c.latitude, lon: c.longitude }) / dt * 3.6 : 0; }
  else kmh = 0;
  const heading = (c.heading != null && !isNaN(c.heading) && kmh > 8) ? c.heading : null;
  processFix(c.latitude, c.longitude, kmh, heading, c.accuracy || 30, t);
}

function processFix(lat, lon, kmh, heading, acc, t) {
  if (!S) return;
  if (S.t0 == null) S.t0 = t;
  // Hueco: pantalla apagada o GPS sin datos > 8 s → no se evalúan las señales afectadas.
  const gap = S.gapPending || (S.lastFix && t - S.lastFix.t > 8);
  if (gap && S.lastFix) { S.report.gaps++; say('Seguimiento reanudado. Se ha perdido un tramo: no dejes que la pantalla se apague.', true); }
  S.gapPending = false;
  S.lastFix = { lat, lon, t };
  const r = S.report;
  r.track.push([+lat.toFixed(6), +lon.toFixed(6), Math.round(kmh * 10) / 10, Math.round(t)]);
  dDot.setLatLng([lat, lon]); dMap.panTo([lat, lon], { animate: false });
  $('dSpeed').textContent = Math.round(kmh);
  $('dAcc').textContent = `GPS ±${Math.round(acc)} m`; $('dAcc').className = acc > 20 ? 'v-bad' : '';
  $('dTime').textContent = fmtTime(t - S.t0);

  const e = S.tracker.update(lat, lon, acc, heading, kmh / 3.6, t);
  if (e === 'off') { r.offRouteCount++; $('offBanner').style.display = 'block'; say('Te has salido de la ruta. Vuelve al recorrido cuando sea seguro.', true); }
  if (e === 'back') { $('offBanner').style.display = 'none'; say('De nuevo en la ruta.'); }
  if (!S.tracker.located) { $('dInstr').textContent = 'Dirígete al inicio de la ruta'; return; }
  const s = S.tracker.s, off = S.tracker.off;
  r.distanceDone = s;
  $('dBar').style.width = (100 * s / geo.total).toFixed(1) + '%';
  if (!off) { const a = S.announcer.update(s, kmh / 3.6); if (a) say(a); }
  const nx = S.announcer.next(s);
  if (nx) { $('dInstr').textContent = nx.step.text; $('dDist').textContent = Math.max(0, Math.round(nx.step.s - s)) + ' m'; }
  for (const ev of S.evaluator.update(s, kmh, t, !off, gap)) {
    if (ev.type === 'warn') say(ev.text);
    else { r.signResults.push(ev.result); feed(ev.result.message, ev.result.verdict); say(ev.result.message, ev.result.verdict === 'bad'); }
  }
  while (S.speedSigns[S.speedIdx] && S.speedSigns[S.speedIdx].s < s + 15) {
    const sp = S.speedSigns[S.speedIdx++];
    if (!off && sp.s > s - 40) { S.signLimit = sp.kmh; say(`Señal de límite: ${sp.kmh} kilómetros por hora.`); }
  }
  const lim = S.speed.limit(s);
  $('dLim').textContent = (lim ? `Límite OSM: ${lim}` : 'Límite: sin dato OSM') + (S.signLimit ? ` · última señal: ${S.signLimit}` : '');
  const se = S.speed.update(s, kmh, t);
  if (se) { r.speedEvents.push(se); feed(se.message, 'bad'); say(se.message, true); }
  if (!S.announced25 && t - S.t0 >= 25 * 60) { S.announced25 = true; say('Han pasado veinticinco minutos de práctica.'); }
  if (S.tracker.finished) finish();
}

function say(t, imp) { Voice.say(t, imp); }
function feed(text, v) { const d = document.createElement('div'); d.className = 'v-' + (v || 'ok'); d.textContent = text; $('dFeed').prepend(d); while ($('dFeed').children.length > 8) $('dFeed').lastChild.remove(); }

document.addEventListener('visibilitychange', () => {
  if (!S) return;
  if (document.visibilityState === 'hidden') S.hiddenAt = Date.now();
  else { if (S.hiddenAt) S.gapPending = true; S.hiddenAt = null; Wake.on(); }
});

function stopSources() {
  if (watchId != null) { navigator.geolocation.clearWatch(watchId); watchId = null; }
  if (simTimer) { clearInterval(simTimer); simTimer = null; }
  Wake.off();
}
function finish() {
  setTimeout(() => Voice.release(), 8000);
  if (!S) return;
  stopSources();
  const r = S.report; r.end = Date.now(); S = null;
  const ok = r.signResults.filter(x => x.verdict === 'ok').length, bad = r.signResults.filter(x => x.verdict === 'bad').length;
  Voice.say(`Práctica terminada. Señales correctas: ${ok}. Con error: ${bad}. Excesos de velocidad: ${r.speedEvents.length}. Salidas de ruta: ${r.offRouteCount}.`);
  const reps = LS.get('reports', []); reps.unshift(r); while (reps.length > 15) reps.pop();
  LS.set('reports', reps);
  showResults(r);
}
$('btnStart').onclick = () => { Voice.unlock(); startPractice(false); };
$('btnAudioTest').onclick = () => audioTest('Prueba de audio. Si me oyes por el intercomunicador del casco, el sonido está bien configurado.', $('audioDiag'));
$('btnAudioDrive').onclick = () => {
  let t = 'Prueba de audio.';
  if (S && S.tracker.located) { const nx = S.announcer.next(S.tracker.s); if (nx) t += ` En ${Math.max(0, Math.round((nx.step.s - S.tracker.s) / 10) * 10)} metros, ${nx.step.text}`; }
  else if (S) t += ' Dirígete al inicio de la ruta.';
  Voice.unlock(); Voice.say(t, true);
};
$('btnSim').onclick = () => { Voice.unlock(); startPractice(true); };
$('btnStop').onclick = async () => { if (await modal('¿Terminar la práctica?', [['Terminar y ver resultados', true, 'danger'], ['Seguir', false]])) finish(); };

// ---------- Simulador (para probar en casa) ----------
function startSim(signs, factor) {
  let s = 0, v = 0, clock = Date.now() / 1000, hold = null, stopCount = 0; const handled = new Set();
  simTimer = setInterval(() => {
    clock += 1; let target = 9;
    const nx = signs.find(r => r.s > s - 5 && !handled.has(r.id));
    if (nx) {
      const d = nx.s - s;
      if (nx.kind === 'stop') {
        const rolling = stopCount % 3 === 2;   // error intencionado: uno de cada tres STOP sin parar
        if (d < 40) target = rolling ? 2.5 : Math.min(target, Math.sqrt(Math.max(0, 4 * (d - 2))));
        if (!rolling && d <= 3) { if (hold == null) hold = clock + 3; if (clock < hold) { target = 0; v = 0; } else { handled.add(nx.id); hold = null; stopCount++; } }
        if (rolling && d < 0.5) { handled.add(nx.id); stopCount++; }
      } else { if (d < 35) target = 3.3; if (d < 0.5) handled.add(nx.id); }
    }
    if (!(hold != null && target === 0)) v = target > v ? Math.min(target, v + 1.5) : Math.max(target, v - 2.5);
    s += v;
    const p = geo.point(s);
    processFix(p.lat + (Math.random() - .5) * 4 / 111132, p.lon + (Math.random() - .5) * 4 / 98000, v * 3.6, v * 3.6 > 8 ? geo.bearing(s) : null, 5, clock);
    if (s >= geo.total && S) finish();
  }, 1000 / factor);
}

// ---------- Resultados ----------
let resMap, resLayer, lastReport = null;
function showResults(r) {
  lastReport = r; show('results');
  const dur = r.track.length > 1 ? r.track[r.track.length - 1][3] - r.track[0][3] : 0;
  $('resSub').textContent = `${r.routeId} · ${r.routeName} · ${new Date(r.start).toLocaleString('es-ES')}${r.simulated ? ' · simulada' : ''}`;
  const cnt = v => r.signResults.filter(x => x.verdict === v).length;
  $('resKpi').innerHTML = `<div><b>${fmtTime(dur)}</b>Duración</div><div><b>${(r.distanceDone / 1000).toFixed(1)} km</b>En ruta</div>
    <div><b class="v-ok">${cnt('ok')}</b>Señales bien</div><div><b class="v-warn">${cnt('warn')}</b>Mejorables</div>
    <div><b class="v-bad">${cnt('bad')}</b>Con error</div><div><b class="v-unknown">${cnt('unknown')}</b>No evaluadas</div>
    <div><b>${r.speedEvents.length}</b>Excesos velocidad</div><div><b>${r.offRouteCount}</b>Salidas de ruta</div>`;
  const ic = { ok: '✅', warn: '⚠️', bad: '❌', unknown: '❔' };
  $('resSigns').innerHTML = r.signResults.length ? r.signResults.map(x => `<div class="card"><span class="v-${x.verdict}">${ic[x.verdict]}</span> ${esc(x.message)}<div class="sub">km ${(x.s / 1000).toFixed(2)} · detenciones ${x.stops} · mínima ${x.minKmh >= 0 ? Math.round(x.minKmh) : '–'} km/h</div></div>`).join('') : '<div class="note">Ninguna señal evaluada.</div>';
  $('resSpeed').innerHTML = r.speedEvents.length ? '<h2>Velocidad</h2>' + r.speedEvents.map(x => `<div class="card v-bad">${esc(x.message)}</div>`).join('') : '';
  if (!resMap) { resMap = L.map('resMap'); L.tileLayer(TILE, { maxZoom: 19, attribution: ATTR }).addTo(resMap); resLayer = L.layerGroup().addTo(resMap); }
  resLayer.clearLayers();
  const pts = r.track.map(p => [p[0], p[1]]);
  setTimeout(() => {
    resMap.invalidateSize();
    if (pts.length > 1) { L.polyline(pts, { color: '#a855f7', weight: 4 }).addTo(resLayer); resMap.fitBounds(L.latLngBounds(pts)); }
    const col = { ok: '#22c55e', warn: '#f59e0b', bad: '#ef4444', unknown: '#9aa6c0' };
    r.signResults.forEach(x => L.circleMarker([x.lat, x.lon], { radius: 8, color: '#fff', fillColor: col[x.verdict], fillOpacity: 1 }).bindPopup(esc(x.message)).addTo(resLayer));
  }, 50);
}
$('btnGpx').onclick = () => {
  const r = lastReport; if (!r) return;
  let g = '<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="A2 Las Palmas" xmlns="http://www.topografix.com/GPX/1/1">\n';
  r.signResults.forEach(x => g += `<wpt lat="${x.lat}" lon="${x.lon}"><name>${A2.LABEL[x.kind]} ${x.verdict}</name><desc>${esc(x.message)}</desc></wpt>\n`);
  g += `<trk><name>${esc(r.routeName)}</name><trkseg>\n` + r.track.map(p => `<trkpt lat="${p[0]}" lon="${p[1]}"><time>${new Date(p[3] * 1000).toISOString()}</time></trkpt>`).join('\n') + '\n</trkseg></trk></gpx>\n';
  download(`practica_${r.routeId}.gpx`, g, 'application/gpx+xml');
};

// ---------- Arranque ----------
fetch('routes.json').then(r => r.json()).then(d => { ROUTES = d.routes; renderHome(); });
fetch('mapillary.json').then(r => r.json()).then(d => { MLY = d.signs || []; }).catch(() => {});
if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {});
})();
