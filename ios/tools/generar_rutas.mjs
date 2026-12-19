// datos_rutas/{rutaspuebla,alimentadoras}.geojson -> ios/Generado/rutas.json
// Simplifica los trazados (Douglas-Peucker, ~4 m) y los guarda como listas planas lat,lon.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { leerAlimentadoras, simplificarLinea } from './alimentadoras.mjs';

const aqui = path.dirname(fileURLToPath(import.meta.url));
const entrada = path.resolve(aqui, '../../datos_rutas/rutaspuebla.geojson');
const salida = path.resolve(aqui, '../Generado/rutas.json');
const geo = JSON.parse(fs.readFileSync(entrada, 'utf8'));

const campos = d => Object.fromEntries([...d.matchAll(/<td>([^<:]+):<\/td><td>([^<]*)<\/td>/g)].map(m => [m[1], m[2].trim()]));
const limpio = s => s.replace(/\s+/g, ' ').trim();

function hsl(h, s, l) {
  s /= 100; l /= 100;
  const a = s * Math.min(l, 1 - l);
  const f = n => {
    const k = (n + h / 30) % 12;
    return Math.round((l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1))) * 255).toString(16).padStart(2, '0');
  };
  return `#${f(0)}${f(8)}${f(4)}`;
}

const hash = s => [...s].reduce((h, c) => (h * 31 + c.charCodeAt(0)) >>> 0, 7);
let antes = 0, despues = 0;

function trazos(partes) {
  return partes.map(l => {
    antes += l.length;
    const s = simplificarLinea(l);
    despues += s.length;
    return s.flatMap(p => [+p[1].toFixed(5), +p[0].toFixed(5)]); // lat, lon
  }).filter(l => l.length >= 4);
}
const naturalmente = (a, b) => a.nombre.localeCompare(b.nombre, 'es', { numeric: true });

// ---------- Rutas regulares ----------
const cuencas = [...new Set(geo.features.map(f => limpio(campos(f.properties.Description).CUENCA || 'SIN CUENCA')))].sort();
const regulares = geo.features.map((f, i) => {
  const c = campos(f.properties.Description);
  const clave = c.CLAVE || `SIN-CLAVE-${i}`;
  let nombre = limpio(c.NOMBRE || '');
  if (!nombre) nombre = limpio((c.Layer || '').replace(clave, ''));
  if (!nombre) nombre = `Ruta ${clave}`;
  const grupo = cuencas.indexOf(limpio(c.CUENCA || 'SIN CUENCA'));
  const h = hash(clave);
  const color = hsl((grupo * 47 + (h % 36) * 1.2) % 360, 60 + (h >> 3) % 25, 38 + (h >> 5) % 14);
  const partes = f.geometry.type === 'LineString' ? [f.geometry.coordinates] : f.geometry.coordinates;
  return { id: `r${i}`, clave, nombre, grupo, color, km: Math.round((parseFloat(c.Long) || 0) / 100) / 10, lineas: trazos(partes) };
}).filter(r => r.lineas.length);
regulares.sort((a, b) => a.grupo - b.grupo || naturalmente(a, b));

// ---------- Alimentadoras: trazado exacto y color compartido con el mapa esquemático ----------
const ali = leerAlimentadoras(path.resolve(aqui, '../../datos_rutas/alimentadoras.geojson'));
const lineasAli = [...new Set(ali.map(r => r.grupo))].sort();
const alimentadoras = ali.map(r => ({
  id: r.id, clave: r.clave, nombre: r.nombre, grupo: lineasAli.indexOf(r.grupo),
  color: r.color, km: r.km, lineas: trazos(r.trazos)
})).filter(r => r.lineas.length);
alimentadoras.sort((a, b) => a.grupo - b.grupo || naturalmente(a, b));

fs.mkdirSync(path.dirname(salida), { recursive: true });
fs.writeFileSync(salida, JSON.stringify({
  regulares: { grupos: cuencas, rutas: regulares },
  alimentadoras: { grupos: lineasAli, rutas: alimentadoras }
}));
console.log(`Regulares: ${regulares.length} · alimentadoras: ${alimentadoras.length} · puntos ${antes} -> ${despues} · ${(fs.statSync(salida).size / 1024).toFixed(0)} KB`);
