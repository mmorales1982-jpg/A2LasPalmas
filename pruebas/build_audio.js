// Enumera todas las piezas habladas posibles de la web y escribe pruebas/audio_keys.json
// (después pruebas/synth_audio.py las graba con Piper en docs/audio/).
const A2 = require('../docs/core.js');
const routes = require('../docs/routes.json').routes;
const L = A2.LABEL, texts = [];
const N = (a, b, st = 1) => { const r = []; for (let i = a; i <= b; i += st) r.push(i); return r; };
for (const r of routes) {
  texts.push(`Empezamos. ${r.name}. Señales: 1 STOP y 2 ceda el paso. ${r.steps[0].text}`);
  r.steps.forEach(s => texts.push(s.text, `En 200 metros, ${s.text}`, `Gira. Y a continuación, ${s.text}`));
}
texts.push('Seguimiento reanudado. Se ha perdido un tramo: no dejes que la pantalla se apague.',
  'Te has salido de la ruta. Vuelve al recorrido cuando sea seguro.', 'De nuevo en la ruta.',
  'Han pasado veinticinco minutos de práctica.',
  'Práctica terminada. Señales correctas: 1. Con error: 1. Excesos de velocidad: 1. Salidas de ruta: 1.',
  'Prueba de audio. Si me oyes por el intercomunicador del casco, el sonido está bien configurado.',
  'Prueba de audio. Dirígete al inicio de la ruta.', 'El GPS está bloqueado. Revisa los permisos de localización.', 'Señal de límite: 40 kilómetros por hora.',
  'Exceso de velocidad: 67 kilómetros por hora en vía de 50.',
  'STOP no respetado. No has detenido la moto por completo. Velocidad mínima 7 km/h.',
  'STOP no respetado. No has detenido la moto por completo. Velocidad mínima sin dato.',
  'STOP correcto. Una detención.', 'STOP correcto. 2 detenciones. Si la segunda fue para ganar visibilidad, bien hecho.',
  'STOP correcto. Una detención. Te detuviste unos 25 metros antes de la señal: acércate más a la línea.',
  'Ceda el paso correcto. Te detuviste.', 'Ceda el paso correcto. Redujiste a 12 km/h.', 'Ceda el paso correcto. Redujiste a sin dato.',
  'Ceda el paso mejorable. Pasaste a 20 km/h. Reduce más para poder mirar y ceder.', 'Ceda el paso mal. No has reducido: 30 km/h.',
  'Ceda el paso mal. No has reducido: sin dato.', 'Ceda el paso mejorable. Pasaste a sin dato. Reduce más para poder mirar y ceder.');
for (const k of Object.values(L)) texts.push(`Atención, ${k} en 30 metros.`, `${k} no evaluado: se interrumpió el GPS. Puede que se apagara la pantalla.`);
const keys = new Set();
texts.forEach(t => A2.speechSegments(t).forEach(k => keys.add(k)));
// números: se generan por rangos; quitamos los de ejemplo y añadimos todos
for (const k of [...keys]) if (/^(en )?\d+( metros| kilómetros por hora)?$/.test(k)) keys.delete(k);
N(0, 300).forEach(n => keys.add(String(n)));
N(0, 200).forEach(n => keys.add(`${n} kilómetros por hora`));
N(0, 60).forEach(n => keys.add(`${n} metros`));
[...N(0, 100, 10), 150, 200, 250, ...N(300, 5000, 100)].forEach(n => keys.add(`en ${n} metros`));
const list = [...keys].sort();
const names = new Set(list.map(A2.clipName)); if (names.size !== list.length) throw new Error('colisión de nombres');
require('fs').writeFileSync(__dirname + '/audio_keys.json', JSON.stringify(list, null, 0));
console.log('piezas:', list.length, '· con dígitos:', list.filter(k => /\d/.test(k)).length);
console.log(list.filter(k => !/\d/.test(k)).slice(0, 400).filter((_, i) => i % 25 === 0));
