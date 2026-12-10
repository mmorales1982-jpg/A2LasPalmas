// Núcleo de seguimiento y evaluación. Port 1:1 de Core/*.swift (app nativa) y pruebas/core.py.
(function (root) {
  'use strict';
  const angleDiff = (a, b) => { const d = Math.abs((a - b) % 360); return d > 180 ? 360 - d : d; };
  const R = 6371000;
  function haversine(a, b) {
    const la1 = a.lat * Math.PI / 180, la2 = b.lat * Math.PI / 180;
    const dLa = la2 - la1, dLo = (b.lon - a.lon) * Math.PI / 180;
    const x = Math.sin(dLa / 2) ** 2 + Math.cos(la1) * Math.cos(la2) * Math.sin(dLo / 2) ** 2;
    return 2 * R * Math.asin(Math.min(1, Math.sqrt(x)));
  }
  function bearingLL(a, b) {
    const la1 = a.lat * Math.PI / 180, la2 = b.lat * Math.PI / 180, dLo = (b.lon - a.lon) * Math.PI / 180;
    const y = Math.sin(dLo) * Math.cos(la2), x = Math.cos(la1) * Math.sin(la2) - Math.sin(la1) * Math.cos(la2) * Math.cos(dLo);
    return (Math.atan2(y, x) * 180 / Math.PI + 360) % 360;
  }

  class Geo {
    constructor(route) {
      this.route = route;
      const pts = route.coords;
      this.lat0 = pts[0][0]; this.lon0 = pts[0][1];
      this.ky = 111132.0; this.kx = 111320.0 * Math.cos(this.lat0 * Math.PI / 180);
      this.xs = pts.map(p => (p[1] - this.lon0) * this.kx);
      this.ys = pts.map(p => (p[0] - this.lat0) * this.ky);
      this.cum = [0];
      for (let i = 1; i < pts.length; i++) this.cum.push(this.cum[i - 1] + Math.hypot(this.xs[i] - this.xs[i - 1], this.ys[i] - this.ys[i - 1]));
      this.total = this.cum[this.cum.length - 1];
      this.n = pts.length - 1;
    }
    xy(lat, lon) { return [(lon - this.lon0) * this.kx, (lat - this.lat0) * this.ky]; }
    ll(x, y) { return { lat: this.lat0 + y / this.ky, lon: this.lon0 + x / this.kx }; }
    segBearing(i) { return (Math.atan2(this.xs[i + 1] - this.xs[i], this.ys[i + 1] - this.ys[i]) * 180 / Math.PI + 360) % 360; }
    lowerBound(v) { let lo = 0, hi = this.cum.length; while (lo < hi) { const m = (lo + hi) >> 1; if (this.cum[m] < v) lo = m + 1; else hi = m; } return lo; }
    seg(i, x, y) {
      const ax = this.xs[i], ay = this.ys[i], dx = this.xs[i + 1] - ax, dy = this.ys[i + 1] - ay, l2 = dx * dx + dy * dy;
      let t = l2 > 0 ? ((x - ax) * dx + (y - ay) * dy) / l2 : 0; t = Math.min(1, Math.max(0, t));
      return { s: this.cum[i] + t * (this.cum[i + 1] - this.cum[i]), dist: Math.hypot(x - ax - t * dx, y - ay - t * dy), seg: i, bearing: this.segBearing(i) };
    }
    project(lat, lon, sMin = -Infinity, sMax = Infinity, heading = null, maxHd = 75) {
      if (this.n < 1) return null;
      const [x, y] = this.xy(lat, lon);
      const i0 = isFinite(sMin) ? Math.max(0, this.lowerBound(sMin) - 1) : 0;
      const i1 = isFinite(sMax) ? Math.min(this.n - 1, this.lowerBound(sMax)) : this.n - 1;
      let best = null;
      for (let i = i0; i <= i1; i++) {
        const r = this.seg(i, x, y);
        if (heading != null && angleDiff(heading, r.bearing) > maxHd) continue;
        if (!best || r.dist < best.dist) best = r;
      }
      return best;
    }
    passes(lat, lon, maxD, minSep = 60) {
      const [x, y] = this.xy(lat, lon); const c = [];
      for (let i = 0; i < this.n; i++) { const r = this.seg(i, x, y); if (r.dist <= maxD) c.push(r); }
      c.sort((a, b) => a.s - b.s); const g = [];
      for (const r of c) {
        if (g.length && r.s - g[g.length - 1].s < minSep) { if (r.dist < g[g.length - 1].dist) g[g.length - 1] = r; }
        else g.push(r);
      }
      return g;
    }
    point(v) {
      if (this.n < 1) return { lat: this.lat0, lon: this.lon0 };
      v = Math.min(Math.max(0, v), this.total);
      let i = Math.min(Math.max(0, this.lowerBound(v) - 1), this.n - 1);
      const sg = this.cum[i + 1] - this.cum[i], t = sg > 0 ? (v - this.cum[i]) / sg : 0;
      return this.ll(this.xs[i] + t * (this.xs[i + 1] - this.xs[i]), this.ys[i] + t * (this.ys[i + 1] - this.ys[i]));
    }
    bearing(v) {
      if (this.n < 1) return 0;
      const i = Math.min(Math.max(0, this.lowerBound(Math.min(Math.max(0, v), this.total)) - 1), this.n - 1);
      return this.segBearing(i);
    }
  }

  // Sigue la posición sobre la ruta. Tolerancia lateral 35 m; 4 fijos fuera = fuera de ruta.
  class Tracker {
    constructor(geo) { this.g = geo; this.s = 0; this.located = false; this.off = false; this.cnt = 0; this.tol = 35; this.fixes = 4; this.lastT = null; this.goodT = 0; this.cand = null; }
    update(lat, lon, acc, heading, ms, t) {
      const g = this.g;
      const dt = this.lastT != null ? Math.max(1, t - this.lastT) : 1; this.lastT = t;
      if (acc > 60) return null;
      if (!this.located) {
        const w = g.project(lat, lon, 0, 400, heading), gl = g.project(lat, lon, -Infinity, Infinity, heading);
        const pick = (w && w.dist <= this.tol) ? w : gl;
        if (pick && pick.dist <= this.tol + 15) { this.s = pick.s; this.located = true; this.goodT = t; }
        return null;
      }
      const adv = 40 + Math.max(ms, 8) * dt * 2;
      const loc = g.project(lat, lon, this.s - 60, this.s + adv, heading, 100);
      if (loc && loc.dist <= this.tol + (this.off ? -10 : 0)) {
        this.s = Math.max(this.s - 20, loc.s); this.cnt = 0; this.cand = null; this.goodT = t;
        if (this.off) { this.off = false; return 'back'; }
        return null;
      }
      // Reenganche: solo hasta donde ha podido llegar desde el último fijo bueno, y confirmado con 2 fijos seguidos.
      const reach = this.s + 60 + Math.max(ms, 10) * Math.max(1, t - this.goodT) * 1.5;
      // Más de 45 s perdido: buscar en toda la ruta (con rumbo compatible y confirmación).
      const lost = this.off && t - this.goodT > 45 && heading != null;
      const gg = lost ? g.project(lat, lon, -Infinity, Infinity, heading, 45) : g.project(lat, lon, this.s - 100, reach, heading, 60);
      if (gg && gg.dist <= 25) {
        const c = this.cand, ok = c && Math.abs(gg.s - (c.s + Math.max(ms, 0) * dt)) < 40;
        this.cand = { s: gg.s };
        if (ok) {
          this.s = gg.s; this.cnt = 0; this.cand = null; this.goodT = t;
          if (this.off) { this.off = false; return 'back'; }
          return null;
        }
      } else this.cand = null;
      this.cnt++;
      if (!this.off && this.cnt >= this.fixes) { this.off = true; return 'off'; }
      return null;
    }
    get finished() { return this.located && this.s >= this.g.total - 25; }
  }

  const lowerFirst = t => t ? t[0].toLowerCase() + t.slice(1) : t;
  class Announcer {
    constructor(steps) { this.st = steps; this.far = new Set(); this.near = new Set(); this.ni = 1; }
    next(v) {
      let i = Math.max(1, this.ni);
      while (i < this.st.length && this.st[i].s < v - 5) i++;
      this.ni = i; return i < this.st.length ? { i, step: this.st[i] } : null;
    }
    update(v, ms) {
      const n = this.next(v); if (!n) return null;
      const { i, step } = n, d = step.s - v, sp = Math.max(ms, 5), far = Math.max(150, sp * 12), near = Math.max(35, sp * 4);
      if (d <= near && !this.near.has(i)) {
        this.near.add(i); this.far.add(i); let t = step.text;
        const nx = this.st[i + 1];
        if (nx && nx.s - step.s < 70 && nx.type !== 'arrive') { t += ' Y a continuación, ' + lowerFirst(nx.text); this.far.add(i + 1); }
        return t;
      }
      if (d <= far && d > near + 20 && !this.far.has(i)) {
        this.far.add(i);
        const r = d >= 300 ? Math.round(d / 100) * 100 : Math.round(d / 50) * 50;
        return `En ${r} metros, ` + lowerFirst(step.text);
      }
      return null;
    }
  }

  const LABEL = { stop: 'STOP', giveWay: 'Ceda el paso' };
  // STOP: parado <1,5 km/h ≥1 s; nueva parada tras superar 2,5 km/h. Zona: 40 m antes, 20 m después.
  class Evaluator {
    constructor(signs, cfg = {}) {
      this.c = Object.assign({ zoneBefore: 40, zoneAfter: 20, stopKmh: 1.5, stopSec: 1.0, moveKmh: 2.5, gwOk: 15, gwWarn: 25, preWarn: true }, cfg);
      this.t = signs.slice().sort((a, b) => a.s - b.s).map(rs => ({ rs, active: false, done: false, warned: false, stops: 0, since: null, counted: false, mink: Infinity, first: null }));
    }
    // gap=true: el seguimiento se interrumpió (pantalla apagada); las señales afectadas quedan "no evaluadas".
    update(v, kmh, t, onRoute, gap = false) {
      const ev = [], c = this.c;
      for (const tr of this.t) {
        if (tr.done) continue;
        const d = tr.rs.s - v;
        if (d > 600) break;
        if (c.preWarn && !tr.warned && d > 20 && d <= Math.max(70, kmh / 3.6 * 8)) {
          tr.warned = true; ev.push({ type: 'warn', text: `Atención, ${LABEL[tr.rs.kind]} en ${Math.round(d / 10) * 10} metros.` });
        }
        if (gap && tr.active) tr.gap = true;
        if (d <= c.zoneBefore && d >= -c.zoneAfter && onRoute) {
          tr.active = true; tr.mink = Math.min(tr.mink, kmh);
          if (kmh < c.stopKmh) {
            if (tr.since == null) tr.since = t;
            if (!tr.counted && t - tr.since >= c.stopSec) { tr.stops++; tr.counted = true; if (tr.first == null) tr.first = v; }
          } else { tr.since = null; if (kmh >= c.moveKmh) tr.counted = false; }
        }
        if (d < -c.zoneAfter) {
          tr.done = true;
          if (tr.active || gap) ev.push({ type: 'result', result: this.evaluate(tr, t, gap) });
        }
      }
      return ev;
    }
    evaluate(tr, t, gap) {
      const m = isFinite(tr.mink) ? tr.mink : -1, mt = m >= 0 ? `${Math.round(m)} km/h` : 'sin dato';
      let verdict, msg;
      const base = { signId: tr.rs.sign.id, kind: tr.rs.kind, s: tr.rs.s, lat: tr.rs.sign.lat, lon: tr.rs.sign.lon, stops: tr.stops, minKmh: m, time: t };
      if (gap || tr.gap) return Object.assign(base, { verdict: 'unknown', message: `${LABEL[tr.rs.kind]} no evaluado: se interrumpió el GPS. Puede que se apagara la pantalla.` });
      if (tr.rs.kind === 'stop') {
        if (tr.stops === 0) { verdict = 'bad'; msg = `STOP no respetado. No has detenido la moto por completo. Velocidad mínima ${mt}.`; }
        else if (tr.stops === 1) { verdict = 'ok'; msg = 'STOP correcto. Una detención.'; }
        else { verdict = 'ok'; msg = `STOP correcto. ${tr.stops} detenciones. Si la segunda fue para ganar visibilidad, bien hecho.`; }
        if (tr.first != null && tr.rs.s - tr.first > 20) {
          msg += ` Te detuviste unos ${Math.round(tr.rs.s - tr.first)} metros antes de la señal: acércate más a la línea.`;
          if (verdict === 'ok') verdict = 'warn';
        }
      } else {
        if (tr.stops > 0 || m <= this.c.gwOk) { verdict = 'ok'; msg = tr.stops > 0 ? 'Ceda el paso correcto. Te detuviste.' : `Ceda el paso correcto. Redujiste a ${mt}.`; }
        else if (m <= this.c.gwWarn) { verdict = 'warn'; msg = `Ceda el paso mejorable. Pasaste a ${mt}. Reduce más para poder mirar y ceder.`; }
        else { verdict = 'bad'; msg = `Ceda el paso mal. No has reducido: ${mt}.`; }
      }
      return Object.assign(base, { verdict, message: msg });
    }
  }

  class SpeedChecker {
    constructor(segs) { this.sg = segs.slice().sort((a, b) => a.s0 - b.s0); this.tol = 3; this.minSec = 3; this.since = null; this.maxK = 0; this.rep = false; this.cur = undefined; }
    limit(v) { let lo = 0, hi = this.sg.length - 1; while (lo <= hi) { const m = (lo + hi) >> 1, g = this.sg[m]; if (v < g.s0) hi = m - 1; else if (v > g.s1) lo = m + 1; else return g.kmh; } return null; }
    update(v, kmh, t) {
      const lim = this.limit(v);
      if (lim !== this.cur) { this.cur = lim; this.since = null; this.rep = false; this.maxK = 0; }
      if (lim == null) return null;
      if (kmh > lim + this.tol) {
        if (this.since == null) { this.since = t; this.maxK = kmh; }
        this.maxK = Math.max(this.maxK, kmh);
        if (!this.rep && t - this.since >= this.minSec) {
          this.rep = true;
          return { s: v, limit: lim, maxKmh: this.maxK, time: t, message: `Exceso de velocidad: ${Math.round(kmh)} kilómetros por hora en vía de ${lim}.` };
        }
      } else if (kmh < lim) { this.since = null; this.rep = false; this.maxK = 0; }
      return null;
    }
  }

  // Qué señales afectan a la ruta (criterios documentados en SignMatcher.swift).
  function signApplies(sign, pass, ints) {
    if (sign.origin === 'user') return sign.appliesBearing == null ? true : angleDiff(sign.appliesBearing, pass.bearing) <= 60;
    // Mapillary: "aligned" = hacia dónde mira la señal. Debe mirar hacia quien llega (≥120° respecto al rumbo).
    if (sign.origin === 'mapillary' && angleDiff(sign.aligned, pass.bearing) < 120) return false;
    let tw = null;
    if (sign.wayBearings && sign.wayBearings.length) {
      let al = false;
      for (const wb of sign.wayBearings) {
        const d = angleDiff(wb, pass.bearing);
        if (d <= 40) { al = true; tw = true; break; }
        if (d >= 140) { al = true; tw = false; break; }
      }
      if (!al) return false;
    }
    if (sign.direction && tw != null) return sign.direction === 'forward' ? tw : !tw;
    let ahead = Infinity, behind = Infinity;
    for (const x of ints) { if (x >= pass.s - 3) { ahead = x - pass.s; break; } }
    for (let k = ints.length - 1; k >= 0; k--) { if (ints[k] < pass.s - 3) { behind = pass.s - ints[k]; break; } }
    if (ahead > 45) return false;
    if (behind < 15 && behind < ahead) return false;
    return true;
  }
  function matchSigns(signs, hidden, geo) {
    const ints = geo.route.intersections.slice().sort((a, b) => a - b), out = [];
    for (const sign of signs) {
      if (hidden.has(sign.id)) continue;
      if (sign.kind !== 'stop' && sign.kind !== 'giveWay') continue;
      const maxD = sign.origin === 'user' ? 18 : sign.origin === 'mapillary' ? 15 : 12;
      for (const p of geo.passes(sign.lat, sign.lon, maxD)) if (signApplies(sign, p, ints)) out.push({ sign, kind: sign.kind, s: p.s, lateral: p.dist, id: sign.id + '@' + Math.round(p.s), sources: [sign.origin] });
    }
    out.sort((a, b) => a.s - b.s);
    // Misma señal vista por varias fuentes (< 20 m, mismo tipo): se fusiona y se anota quién la confirma.
    const dd = [];
    for (const r of out) {
      const l = dd[dd.length - 1];
      if (l && l.kind === r.kind && r.s - l.s < 20) { if (!l.sources.includes(r.sign.origin)) l.sources.push(r.sign.origin); continue; }
      dd.push(r);
    }
    return dd;
  }
  // Señales de límite de velocidad (Mapillary): solo informativas; se anuncian al pasar.
  function matchSpeedSigns(signs, geo) {
    const out = [];
    for (const sign of signs) {
      if (sign.kind !== 'speed') continue;
      for (const p of geo.passes(sign.lat, sign.lon, 15)) if (angleDiff(sign.aligned, p.bearing) >= 120) out.push({ sign, kmh: sign.kmh, s: p.s });
    }
    out.sort((a, b) => a.s - b.s);
    return out.filter((r, i) => !(i && out[i - 1].kmh === r.kmh && r.s - out[i - 1].s < 40));
  }

  // OpenStreetMap (Overpass): señales STOP/Ceda y maxspeed.
  function overpassQuery(route) {
    const la = route.coords.map(c => c[0]), lo = route.coords.map(c => c[1]), p = 0.002;
    const bb = [Math.min(...la) - p, Math.min(...lo) - p, Math.max(...la) + p, Math.max(...lo) + p].map(x => x.toFixed(5)).join(',');
    return `[out:json][timeout:90];
(
  node["highway"~"^(stop|give_way)$"](${bb});
  node["traffic_sign"~"ES:R[12]"](${bb});
)->.signs;
.signs out body;
way(bn.signs)["highway"];
out body geom;
way["highway"]["maxspeed"](${bb});
out body geom;`;
  }
  function signKind(tags) {
    if (tags.highway === 'stop') return 'stop';
    if (tags.highway === 'give_way') return 'giveWay';
    if (tags.traffic_sign) {
      const tk = tags.traffic_sign.split(/[;,]/).map(x => x.trim().toUpperCase());
      if (tk.some(x => x === 'ES:R2' || x.startsWith('ES:R2['))) return 'stop';
      if (tk.some(x => x === 'ES:R1' || x.startsWith('ES:R1['))) return 'giveWay';
    }
    return null;
  }
  function parseMaxspeed(v) {
    const t = String(v).trim().toLowerCase(), m = t.match(/^[0-9.]+/);
    if (!m) return null; const n = parseFloat(m[0]); if (!(n > 0)) return null;
    return t.includes('mph') ? n * 1.609 : n;
  }
  function parseOverpass(json, geo) {
    const els = json.elements || [], nodes = els.filter(e => e.type === 'node'), ways = els.filter(e => e.type === 'way');
    const signs = [];
    for (const n of nodes) {
      const kind = n.tags && signKind(n.tags); if (!kind || n.lat == null) continue;
      const wb = [];
      for (const w of ways) {
        if (!w.nodes || !w.geometry || w.geometry.length !== w.nodes.length || w.geometry.length < 2 || !(w.tags && w.tags.highway)) continue;
        const k = w.nodes.indexOf(n.id); if (k < 0) continue;
        const a = w.geometry[Math.max(0, k - 1)], b = w.geometry[Math.min(w.geometry.length - 1, k + 1)];
        wb.push(bearingLL(a, b));
      }
      const dir = n.tags.direction && ['forward', 'backward'].includes(n.tags.direction.toLowerCase()) ? n.tags.direction.toLowerCase() : null;
      signs.push({ id: 'osm:' + n.id, kind, lat: n.lat, lon: n.lon, origin: 'osm', wayBearings: wb, direction: dir });
    }
    const ws = [];
    for (const w of ways) {
      const k = w.tags && w.tags.maxspeed && parseMaxspeed(w.tags.maxspeed); if (!k || !w.geometry) continue;
      for (let i = 0; i < w.geometry.length - 1; i++) {
        const [ax, ay] = geo.xy(w.geometry[i].lat, w.geometry[i].lon), [bx, by] = geo.xy(w.geometry[i + 1].lat, w.geometry[i + 1].lon);
        ws.push({ ax, ay, bx, by, kmh: k, br: (Math.atan2(bx - ax, by - ay) * 180 / Math.PI + 360) % 360 });
      }
    }
    const speed = [];
    for (let i = 0; i < geo.n; i++) {
      const mx = (geo.xs[i] + geo.xs[i + 1]) / 2, my = (geo.ys[i] + geo.ys[i + 1]) / 2, rb = geo.segBearing(i);
      let best = null;
      for (const w of ws) {
        if (mx < Math.min(w.ax, w.bx) - 10 || mx > Math.max(w.ax, w.bx) + 10 || my < Math.min(w.ay, w.by) - 10 || my > Math.max(w.ay, w.by) + 10) continue;
        const ad = angleDiff(rb, w.br); if (ad > 25 && ad < 155) continue;
        const dx = w.bx - w.ax, dy = w.by - w.ay, l2 = dx * dx + dy * dy;
        const t = l2 > 0 ? Math.min(1, Math.max(0, ((mx - w.ax) * dx + (my - w.ay) * dy) / l2)) : 0;
        const d = Math.hypot(mx - (w.ax + t * dx), my - (w.ay + t * dy));
        if (d <= 8 && (!best || d < best.d)) best = { d, kmh: w.kmh };
      }
      if (!best) continue;
      const l = speed[speed.length - 1];
      if (l && l.kmh === best.kmh && Math.abs(l.s1 - geo.cum[i]) < 1) l.s1 = geo.cum[i + 1];
      else speed.push({ s0: geo.cum[i], s1: geo.cum[i + 1], kmh: best.kmh });
    }
    return { signs, speedSegments: speed };
  }

  // ---------- Frases grabadas ----------
  // Divide cualquier texto hablado en piezas reutilizables (frases fijas y números con su unidad).
  // La misma función se usa al generar los audios (pruebas/build_audio.js) y al reproducirlos.
  function speechSegments(text) {
    const t = String(text).replace(/km\/h/g, 'kilómetros por hora').replace(/\s+/g, ' ').trim();
    const sentences = t.split(/(?<=[.!?])\s+/).flatMap(x => { const m = x.match(/^Y a continuación,\s*(.*)$/); return m ? ['Y a continuación', m[1]] : [x]; });
    const out = [];
    const clean = x => x.replace(/^[\s,.;:!?]+|[\s,.;:!?]+$/g, '').replace(/\s+/g, ' ');
    for (const sen of sentences) {
      const re = /(?<![\p{L}\d-])((?:[Ee]n )?)(\d+)( (?:metros|kilómetros por hora))?(?![\p{L}\d-])/gu; let last = 0, m;
      while ((m = re.exec(sen))) {
        const before = clean(sen.slice(last, m.index)); if (before) out.push(before.toLowerCase());
        out.push(`${m[1].toLowerCase()}${m[2]}${m[3] || ''}`); last = m.index + m[0].length;
      }
      const rest = clean(sen.slice(last)); if (rest) out.push(rest.toLowerCase());
    }
    return out;
  }
  function clipName(key) { let h = 0x811c9dc5; for (const ch of key) { h ^= ch.codePointAt(0); h = Math.imul(h, 0x01000193) >>> 0; } return h.toString(16).padStart(8, '0'); }

  const api = { speechSegments, clipName, angleDiff, haversine, bearingLL, Geo, Tracker, Announcer, Evaluator, SpeedChecker, signApplies, matchSigns, matchSpeedSigns, overpassQuery, parseOverpass, parseMaxspeed, signKind, LABEL };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.A2 = api;
})(typeof window !== 'undefined' ? window : globalThis);
