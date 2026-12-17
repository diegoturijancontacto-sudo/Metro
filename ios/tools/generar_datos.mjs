// Genera ios/Generado/{mapa.json,iconos/} a partir de mapa.html e iconos_ruta_puebla_fa/.
// La app no calcula geometría al arrancar: todo sale ya resuelto de aquí.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const aqui = path.dirname(fileURLToPath(import.meta.url));
const raiz = path.resolve(aqui, '../..');
const salida = path.resolve(aqui, '../Generado');
const html = fs.readFileSync(path.join(raiz, 'mapa.html'), 'utf8').replace(/\r\n/g, '\n');

function trozo(desde, hasta) {
  const a = html.indexOf(desde), b = html.indexOf(hasta, a);
  if (a < 0 || b < 0) throw new Error(`mapa.html: no encontré el bloque "${desde}" … "${hasta}"`);
  return html.slice(a, b);
}

const codigo = [
  trozo('const LINE_CONFIG', '// ================= GESTIÓN DE ICONOS'),
  trozo('function formatStationIconSlug', '// Caché para verificar'),
  trozo('const GEO_OVERRIDES', '// Inicialización de capas SVG'),
  trozo('const NAMED_POS', 'function renderLabel'),
  `buildNetwork();
   resultado = { LINE_CONFIG, TRONCAL_ROUTES, FEEDER_ROUTES, STATIONS, NAMED_POS,
                 autoLabelPos, offsetPath, formatRawStationSlug, formatStationIconSlug };`
].join('\n');

const ctx = { resultado: null };
vm.runInNewContext(codigo, ctx);
const m = ctx.resultado;

function hslAHex(txt) {
  const [h, s, l] = txt.match(/[\d.]+/g).map(Number);
  const a = (s / 100) * Math.min(l / 100, 1 - l / 100);
  const f = n => {
    const k = (n + h / 30) % 12;
    const c = l / 100 - a * Math.max(-1, Math.min(k - 3, 9 - k, 1));
    return Math.round(c * 255).toString(16).padStart(2, '0');
  };
  return `#${f(0)}${f(8)}${f(4)}`;
}

// ---------- Iconos (nombres ASCII para evitar problemas de acentos en el paquete) ----------
fs.rmSync(salida, { recursive: true, force: true });
fs.mkdirSync(path.join(salida, 'iconos'), { recursive: true });
const carpeta = path.join(raiz, 'iconos_ruta_puebla_fa');
const disponibles = new Map(fs.readdirSync(carpeta)
  .filter(f => f.toLowerCase().endsWith('.png'))
  .map(f => [f.slice(0, -4).normalize('NFC'), f]));
const ascii = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Za-z0-9_]/g, '_');
const sinIcono = [];
const usados = new Set();

function icono(linea, nombre) {
  // La tercera variante cubre siglas: "C.U. BUAP" -> "CU_BUAP"
  for (const slug of [m.formatRawStationSlug(nombre), m.formatStationIconSlug(nombre), m.formatRawStationSlug(nombre.replace(/\./g, ''))]) {
    const clave = `${linea}_${slug}`.normalize('NFC');
    const archivo = disponibles.get(clave);
    if (archivo) {
      const destino = ascii(clave);
      fs.copyFileSync(path.join(carpeta, archivo), path.join(salida, 'iconos', `${destino}.png`));
      usados.add(archivo);
      return { linea, archivo: destino };
    }
  }
  return null;
}

const OPUESTO = { l: [20, 0], r: [-20, 0], t: [0, 20], b: [0, -20], tl: [16, 16], tr: [-16, 16], bl: [16, -16], br: [-16, -16] };

const estaciones = m.STATIONS.map(st => {
  const nombreBase = st.rawName || st.name;
  let iconos = [];
  if (!st.isFeederNode) {
    const lineas = st.troncalLines.length ? st.troncalLines : st.lines;
    iconos = lineas.map(l => icono(l, nombreBase)).filter(Boolean);
    if (!iconos.length) sinIcono.push(`${lineas.join('/')} ${nombreBase}`);
  }

  let [iconoDX, iconoDY] = [-st.dir[1] * st.side * 19, st.dir[0] * st.side * 19];
  if (st.lp && OPUESTO[st.lp]) [iconoDX, iconoDY] = OPUESTO[st.lp];

  let etiqueta;
  if (st.type === 'terminal' || st.isFeederNode) {
    const [dx, dy, ancla] = m.NAMED_POS[st.lp || (st.isFeederNode ? 'r' : 'b')];
    const estilo = st.type === 'terminal' ? 'terminal' : (st.type === 'feeder-hub' ? 'nodo' : 'alimentadora');
    etiqueta = { dx, dy, ancla, rotacion: 0, estilo };
  } else {
    let p;
    if (st.lp) { const [ox, oy, anchor] = m.NAMED_POS[st.lp]; p = { ox, oy, anchor, rot: 0 }; }
    else p = m.autoLabelPos(st);
    const mayor = st.type === 'interchange' || st.type === 'feeder-transfer';
    etiqueta = { dx: p.ox, dy: p.oy, ancla: p.anchor, rotacion: p.rot, estilo: mayor ? 'mayor' : 'normal' };
  }

  return {
    id: st.id, nombre: st.name, nombreBase, x: st.x, y: st.y, tipo: st.type,
    lineas: st.lines, nota: st.note ?? null, info: st.info,
    alimentadoras: st.feeders.map(f => f.id), geo: st.geo ?? null, esAlimentadora: !!st.isFeederNode,
    marcaDX: st.dir[1] * st.side * 10, marcaDY: -st.dir[0] * st.side * 10,
    iconoDX, iconoDY, iconos, etiqueta
  };
});

const RECORRIDOS = {
  L1: 'Tlaxcalancingo — Chachapa', L2: 'Diagonal 11 Norte — Margaritas',
  L3: 'Valsequillo — CAPU / Alpha', L4: 'FINSA — Periférico — Valsequillo'
};

const datos = {
  lineas: Object.values(m.LINE_CONFIG).map(l => ({
    id: l.id, nombre: l.name, color: l.color, tarifa: l.fare, tarifaAlimentadora: l.feederFare, recorrido: RECORRIDOS[l.id] ?? ''
  })),
  troncales: m.TRONCAL_ROUTES.map(r => ({ linea: r.line, ancho: r.label === 'Ramal Alpha' ? 7.5 : 8.5, puntos: r.path })),
  alimentadoras: m.FEEDER_ROUTES.map(r => ({
    id: r.id, linea: r.line, nombre: r.name, nota: r.note, color: hslAHex(r.color),
    puntos: m.offsetPath(r.path, r.lane),
    paradas: r.stops.map(s => ({ nombre: s.name, transbordo: !!s.hub }))
  })),
  estaciones
};

fs.writeFileSync(path.join(salida, 'mapa.json'), JSON.stringify(datos));
console.log(`Estaciones y nodos: ${estaciones.length} · alimentadoras: ${datos.alimentadoras.length} · iconos usados: ${usados.size}/${disponibles.size}`);
if (sinIcono.length) console.log('Sin icono:', sinIcono.join(' | '));
const sobran = [...disponibles.values()].filter(f => !usados.has(f));
if (sobran.length) console.log('Iconos sin estación:', sobran.join(' | '));
