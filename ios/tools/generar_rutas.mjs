// datos_rutas/rutaspuebla.geojson -> ios/Generado/rutas.json
// Simplifica los trazados (Douglas-Peucker, ~4 m) y los guarda como listas planas lat,lon.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const aqui = path.dirname(fileURLToPath(import.meta.url));
const entrada = path.resolve(aqui, '../../datos_rutas/rutaspuebla.geojson');
const salida = path.resolve(aqui, '../Generado/rutas.json');
const TOLERANCIA = 0.00004; // grados
const geo = JSON.parse(fs.readFileSync(entrada, 'utf8'));

function simplificar(p) {
  if (p.length < 3) return p;
  const conservar = new Uint8Array(p.length);
  conservar[0] = conservar[p.length - 1] = 1;
  const pila = [[0, p.length - 1]];
  while (pila.length) {
    const [a, b] = pila.pop();
    let max = 0, idx = -1;
    const [ax, ay] = p[a], [bx, by] = p[b];
    const vx = bx - ax, vy = by - ay, l2 = vx * vx + vy * vy;
    for (let i = a + 1; i < b; i++) {
      const t = l2 ? Math.max(0, Math.min(1, ((p[i][0] - ax) * vx + (p[i][1] - ay) * vy) / l2)) : 0;
      const d = Math.hypot(p[i][0] - (ax + vx * t), p[i][1] - (ay + vy * t));
      if (d > max) { max = d; idx = i; }
    }
    if (max > TOLERANCIA && idx > 0) { conservar[idx] = 1; pila.push([a, idx], [idx, b]); }
  }
  return p.filter((_, i) => conservar[i]);
}

const campos = d => Object.fromEntries([...d.matchAll(/<td>([^<:]+):<\/td><td>([^<]*)<\/td>/g)].map(m => [m[1], m[2].trim()]));
const limpio = s => s.replace(/\s+/g, ' ').trim();

function hsl(h, s, l) {
  s /= 100; l /= 100;
  const a = s * Math.min(l, 1 - l);
  const f = n => { const k = (n + h / 30) % 12; return Math.round((l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1))) * 255).toString(16).padStart(2, '0'); };
  return `#${f(0)}${f(8)}${f(4)}`;
}
const hash = s => [...s].reduce((h, c) => (h * 31 + c.charCodeAt(0)) >>> 0, 7);

const cuencas = [...new Set(geo.features.map(f => limpio(campos(f.properties.Description).CUENCA || 'SIN CUENCA')))].sort();
let antes = 0, despues = 0;

const rutas = geo.features.map((f, i) => {
  const c = campos(f.properties.Description);
  const clave = c.CLAVE || `SIN-CLAVE-${i}`;
  let nombre = limpio(c.NOMBRE || '');
  if (!nombre) nombre = limpio((c.Layer || '').replace(clave, ''));
  if (!nombre) nombre = `Ruta ${clave}`;
  const partes = f.geometry.type === 'LineString' ? [f.geometry.coordinates] : f.geometry.coordinates;
  const lineas = partes.map(l => {
    antes += l.length;
    const s = simplificar(l.map(p => [p[0], p[1]]));
    despues += s.length;
    return s.flatMap(p => [+p[1].toFixed(5), +p[0].toFixed(5)]); // lat, lon
  }).filter(l => l.length >= 4);
  const cuenca = cuencas.indexOf(limpio(c.CUENCA || 'SIN CUENCA'));
  const h = hash(clave);
  const color = hsl((cuenca * 47 + (h % 36) * 1.2) % 360, 60 + (h >> 3) % 25, 38 + (h >> 5) % 14);
  return { id: `r${i}`, clave, nombre, cuenca, color, km: Math.round((parseFloat(c.Long) || 0) / 100) / 10, lineas };
}).filter(r => r.lineas.length);

rutas.sort((a, b) => a.cuenca - b.cuenca || a.nombre.localeCompare(b.nombre, 'es', { numeric: true }));
fs.mkdirSync(path.dirname(salida), { recursive: true });
fs.writeFileSync(salida, JSON.stringify({ cuencas, rutas }));
console.log(`Rutas: ${rutas.length} · cuencas: ${cuencas.length} · puntos ${antes} -> ${despues} · ${(fs.statSync(salida).size / 1024).toFixed(0)} KB`);
