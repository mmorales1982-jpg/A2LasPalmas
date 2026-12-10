// Pruebas de docs/core.js con trazas GPS sintéticas (mismo modelo que pruebas/batch.py).
const A = require('../docs/core.js');
const R = require('../docs/routes.json').routes;
let seed = 1; const rnd = () => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648; };
const gauss = (m, s) => { const u = 1 - rnd(), v = rnd(); return m + s * Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * v); };
function sample(arr, k) { const a = arr.slice(); for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; } return a.slice(0, k); }

function drive(geo, signs, behav, noise = 8, detour = null) {
  const tr = new A.Tracker(geo), an = new A.Announcer(geo.route.steps), ev = new A.Evaluator(signs.map(s => ({ ...s, sign: { id: 'x' + s.s, lat: 0, lon: 0 } })));
  let s = 0, v = 0, t = 0; const out = { ann: 0, res: [], off: [] };
  const handled = new Set(); let holds = [], creep = -1, bx = gauss(0, noise / 2), by = gauss(0, noise / 2);
  while (s < geo.total + 20 && t < 4000) {
    let target = 9.0;
    const nx = signs.map((r, i) => [i, r]).filter(([i, r]) => r.s > s - 6 && !handled.has(i))[0];
    if (nx) {
      const [i, r] = nx, d = r.s - s, b = behav[i] || (r.kind === 'stop' ? ['stop', 1, 3] : ['gw', 12]);
      if (b[0] === 'stop') {
        if (d < 40) target = Math.min(target, Math.sqrt(Math.max(0, 2 * 2.0 * (d - 2))));
        if (d <= 3) {
          if (!holds.length) holds = Array(b[1]).fill(t + b[2]);
          if (creep > t) {} else if (t < holds[0]) { target = 0; v = 0; }
          else { holds.shift(); if (holds.length) { holds[0] = t + 2.5 + b[2]; creep = t + 2.5; } else handled.add(i); }
        }
      } else if (b[0] === 'roll') { if (d < 40) target = b[1] / 3.6; if (d < 0.5) handled.add(i); }
      else { if (d < 35) target = b[1] / 3.6; if (d < 0.5) handled.add(i); }
    }
    if (creep > t) { target = 1.0; v = 1.0; }
    if (holds.length && target === 0 && !(creep > t)) v = 0;
    else v = target > v ? Math.min(target, v + 1.5) : Math.max(target, v - 2.5);
    s += v; t += 1;
    let p = geo.point(s); let [x, y] = geo.xy(p.lat, p.lon);
    bx = 0.9 * bx + gauss(0, noise * 0.3); by = 0.9 * by + gauss(0, noise * 0.3); x += bx; y += by;
    if (detour && detour[0] < s && s < detour[1]) x += 80;
    p = geo.ll(x, y);
    const kmh = v > 0 ? Math.abs(v * 3.6 + gauss(0, 0.8)) : Math.abs(gauss(0, 0.45));
    const hd = kmh > 8 ? geo.bearing(s) : null;
    const e = tr.update(p.lat, p.lon, noise, hd, kmh / 3.6, t);
    if (e) out.off.push([e, Math.round(s)]);
    if (!tr.located) continue;
    if (an.update(tr.s, kmh / 3.6)) out.ann++;
    for (const x of ev.update(tr.s, kmh, t, !tr.off)) if (x.type === 'result') out.res.push(x.result);
  }
  out.finalS = tr.s; return out;
}
function pickSigns(r, geo, k) {
  const cand = r.intersections.filter(x => x > 60 && x < geo.total - 60), pick = [];
  for (const x of sample(cand, cand.length)) { if (pick.every(p => Math.abs(x - p) > 120)) pick.push(x); if (pick.length === k) break; }
  return pick.sort((a, b) => a - b);
}
function batch(noise, runs, behav, expect, kinds) {
  let n = 0, offs = 0; const st = {}, fl = {};
  for (let sd = 0; sd < runs; sd++) for (const r of R) {
    seed = 1000 + sd * 7 + r.id.charCodeAt(1); const geo = new A.Geo(r);
    const signs = pickSigns(r, geo, kinds.length).map((p, k) => ({ s: p - 10, kind: kinds[k] }));
    const o = drive(geo, signs, behav, noise); n++; offs += o.off.filter(e => e[0] === 'off').length;
    const got = {}; for (const x of o.res) got[signs.findIndex(sg => Math.abs(sg.s - x.s) < 0.01)] = x;
    for (const [i, [v, sts]] of Object.entries(expect)) {
      const key = `${i}:${behav[i].join(',')}`; st[key] = (st[key] || 0) + 1;
      const g = got[i]; if (!g || g.verdict !== v || (sts != null && g.stops !== sts)) fl[key] = (fl[key] || 0) + 1;
    }
  }
  console.log(`Ruido ${noise} m · ${n} recorridos · falsos fuera-de-ruta: ${offs}`);
  for (const k of Object.keys(st).sort()) console.log(`  ${k.padEnd(14)} aciertos ${st[k] - (fl[k] || 0)}/${st[k]}`);
}
const behav = { 0: ['stop', 1, 3], 2: ['stop', 2, 2], 4: ['roll', 6], 6: ['roll', 12], 1: ['gw', 12], 3: ['gw', 20], 5: ['gw', 35], 7: ['stop', 1, 1.5] };
const expect = { 0: ['ok', 1], 2: ['ok', 2], 4: ['bad', 0], 6: ['bad', 0], 1: ['ok', null], 3: ['warn', null], 5: ['bad', null], 7: ['ok', 1] };
batch(8, 30, behav, expect, ['stop', 'gw', 'stop', 'gw', 'stop', 'gw', 'stop', 'gw']);
batch(10, 20, { 0: ['stop', 1, 3], 1: ['stop', 2, 2], 2: ['roll', 6], 3: ['stop', 1, 1.5] }, { 0: ['ok', 1], 1: ['ok', 2], 2: ['bad', 0], 3: ['ok', 1] }, ['stop', 'stop', 'stop', 'stop']);
// Desvío real
seed = 5; let g = new A.Geo(R[0]); console.log('Desvío R1 3000-3300 m:', JSON.stringify(drive(g, [], {}, 8, [3000, 3300]).off));
// Túnel GC-23 (R3): sin fijos 50 s
g = new A.Geo(R.find(r => r.id === 'R3')); let tr = new A.Tracker(g), s = 0, t = 0; const evs = [];
while (s < 4000) { s += 16; t++; if (s > 1500 && s < 2300) continue; const p = g.point(s); const e = tr.update(p.lat, p.lon, 8, g.bearing(s), 16, t); if (e) evs.push([e, s]); }
console.log('Túnel R3: eventos', JSON.stringify(evs), 'seguimiento', Math.round(tr.s), '/ real', s);
// Matcher
g = new A.Geo(R[0]); const ints = R[0].intersections, xI = ints[20];
let pt = g.point(xI - 10), pas = g.passes(pt.lat, pt.lon, 12)[0], b = pas.bearing;
console.log('Matcher alineada:', A.signApplies({ wayBearings: [b] }, pas, ints), '| transversal:', A.signApplies({ wayBearings: [(b + 90) % 360] }, pas, ints),
  '| backward:', A.signApplies({ wayBearings: [b], direction: 'backward' }, pas, ints));
pt = g.point(xI + 8); pas = g.passes(pt.lat, pt.lon, 12)[0];
console.log('Matcher 8 m tras intersección:', A.signApplies({}, pas, ints));
// Overpass parse: maxspeed y traffic_sign
console.log('maxspeed:', A.parseMaxspeed('50'), A.parseMaxspeed('30 mph').toFixed(1), A.parseMaxspeed('ES:urban'), '| ES:R100 →', A.signKind({ traffic_sign: 'ES:R100' }), '| ES:R2;ES:S13 →', A.signKind({ traffic_sign: 'ES:R2;ES:S13' }));
// Hueco (pantalla apagada) en zona de STOP → no evaluado
const e2 = new A.Evaluator([{ s: 100, kind: 'stop', sign: { id: 'a', lat: 0, lon: 0 } }]);
e2.update(70, 20, 1, true); const r2 = e2.update(130, 20, 30, true, true);
console.log('Hueco en zona:', r2.map(x => x.result && x.result.verdict));
