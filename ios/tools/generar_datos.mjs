// Genera ios/Generado/{mapa.json,iconos/} a partir del mapa, sus iconos y las alimentadoras GeoJSON.
// La app no calcula geometría al arrancar: todo sale ya resuelto de aquí.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
import {
  crearProyectorEsquematico, leerAlimentadoras, octilinearizarLinea, simplificarLinea
} from './alimentadoras.mjs';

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

const geoAlimentadoras = leerAlimentadoras(path.join(raiz, 'datos_rutas/alimentadoras.geojson'));
const anclas = m.STATIONS
  .filter(st => !st.isFeederNode && st.geo?.length === 2)
  .map(st => ({ geo: st.geo, punto: [st.x, st.y] }));
const proyectar = crearProyectorEsquematico(anclas);

const prioridadTipo = { regular: 0, terminal: 1, interchange: 2 };
const tiposTroncales = new Map();
for (const ruta of m.TRONCAL_ROUTES) {
  ruta.seq.forEach((parada, indice) => {
    if (!parada.node) return;
    const tipo = parada.type || (indice === 0 || indice === ruta.seq.length - 1 ? 'terminal' : 'regular');
    const actual = tiposTroncales.get(parada.node.id);
    if (!actual || prioridadTipo[tipo] > prioridadTipo[actual]) tiposTroncales.set(parada.node.id, tipo);
  });
}

const estacionesBase = m.STATIONS.filter(st => !st.isFeederNode).map(st => ({
  ...st,
  lines: [...st.troncalLines],
  feeders: [],
  type: tiposTroncales.get(st.id) ?? st.type
}));

function recortarLinea(trazo) {
  const limites = { izquierda: 12, derecha: 1908, arriba: 12, abajo: 1468 };
  const partes = [];
  let actual = [];

  for (const [a, b] of trazo.slice(1).map((p, i) => [trazo[i], p])) {
    const dx = b[0] - a[0], dy = b[1] - a[1];
    let inicio = 0, fin = 1;
    for (const [p, q] of [
      [-dx, a[0] - limites.izquierda], [dx, limites.derecha - a[0]],
      [-dy, a[1] - limites.arriba], [dy, limites.abajo - a[1]]
    ]) {
      if (p === 0) {
        if (q < 0) { inicio = 1; fin = 0; break; }
        continue;
      }
      const t = q / p;
      if (p < 0) inicio = Math.max(inicio, t);
      else fin = Math.min(fin, t);
      if (inicio > fin) break;
    }

    if (inicio > fin) {
      if (actual.length > 1) partes.push(actual);
      actual = [];
      continue;
    }
    const ajustar = (x, y) => [
      +Math.min(Math.max(x, limites.izquierda), limites.derecha).toFixed(1),
      +Math.min(Math.max(y, limites.arriba), limites.abajo).toFixed(1)
    ];
    const desde = ajustar(a[0] + dx * inicio, a[1] + dy * inicio);
    const hasta = ajustar(a[0] + dx * fin, a[1] + dy * fin);
    if (actual.length && Math.hypot(actual.at(-1)[0] - desde[0], actual.at(-1)[1] - desde[1]) < 0.1) {
      actual.push(hasta);
    } else {
      if (actual.length > 1) partes.push(actual);
      actual = [desde, hasta];
    }
  }
  if (actual.length > 1) partes.push(actual);
  return partes;
}

const alimentadoras = geoAlimentadoras.map(r => {
  const proyectados = r.trazos.map(trazo => simplificarLinea(trazo).map(p => {
    const [x, y] = proyectar(p);
    return [+x.toFixed(1), +y.toFixed(1)];
  }));
  const extremosProyectados = [proyectados[0]?.[0], proyectados.at(-1)?.at(-1)].filter(Boolean);
  for (const extremo of extremosProyectados) {
    const estacion = estacionesBase
      .map(st => [st, Math.hypot(st.x - extremo[0], st.y - extremo[1])])
      .filter(([, distancia]) => distancia <= 34)
      .sort((a, b) => a[1] - b[1])[0]?.[0];
    if (estacion) {
      extremo[0] = estacion.x;
      extremo[1] = estacion.y;
    }
  }
  const trazos = proyectados.flatMap(trazo => recortarLinea(octilinearizarLinea(trazo)));
  const paradas = [];
  const extremos = [trazos[0]?.[0], trazos.at(-1)?.at(-1)].filter(Boolean);
  for (const [indice, extremo] of extremos.entries()) {
    const estacion = estacionesBase
      .filter(st => !st.isFeederNode)
      .map(st => [st, Math.hypot(st.x - extremo[0], st.y - extremo[1])])
      .filter(([, distancia]) => distancia <= 34)
      .sort((a, b) => a[1] - b[1])[0]?.[0];

    let nodo = estacion;
    if (nodo) {
      extremo[0] = nodo.x;
      extremo[1] = nodo.y;
      if (!nodo.feeders.some(f => f.id === r.id)) {
        nodo.feeders.push({ id: r.id, line: r.linea, name: r.nombre });
      }
      if (!nodo.lines.includes(r.linea)) nodo.lines.push(r.linea);
      if (nodo.type === 'regular') nodo.type = 'feeder-transfer';
    } else {
      nodo = estacionesBase.find(st => st.isFeederNode
        && Math.hypot(st.x - extremo[0], st.y - extremo[1]) <= 18);
      if (!nodo) {
        const codigo = r.clave || `Ruta ${r.id}`;
        nodo = {
          id: `fd-${r.id}-${indice}`,
          name: `${codigo} · ${indice === 0 ? 'Inicio' : 'Fin'}`,
          rawName: r.nombre,
          x: extremo[0], y: extremo[1], dir: [1, 0], side: 1,
          type: 'feeder-terminal', lp: indice === 0 ? 'l' : 'r',
          note: `Punto de conexión de ${r.nombre}.`,
          lines: [], troncalLines: [], info: [], feeders: [], isFeederNode: true
        };
        estacionesBase.push(nodo);
      } else {
        nodo.type = 'feeder-hub';
        nodo.name = 'Nodo alimentador';
      }
      if (!nodo.feeders.some(f => f.id === r.id)) {
        nodo.feeders.push({ id: r.id, line: r.linea, name: r.nombre });
      }
      if (!nodo.lines.includes(r.linea)) nodo.lines.push(r.linea);
      nodo.info.push(`Ruta ${r.nombre}`);
    }

    if (!paradas.some(p => p.nombre === nodo.name)) {
      paradas.push({ nombre: nodo.name, transbordo: !nodo.isFeederNode });
    }
  }

  return {
    id: r.id, linea: r.linea, nombre: r.nombre,
    nota: `Trazado GeoJSON simplificado al estilo octolineal del diagrama.`,
    color: r.color, trazos, paradas
  };
});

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

const estaciones = estacionesBase.map(st => {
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
  alimentadoras,
  estaciones
};

fs.writeFileSync(path.join(salida, 'mapa.json'), JSON.stringify(datos));
console.log(`Estaciones y nodos: ${estaciones.length} · alimentadoras: ${datos.alimentadoras.length} · iconos usados: ${usados.size}/${disponibles.size}`);
if (sinIcono.length) console.log('Sin icono:', sinIcono.join(' | '));
const sobran = [...disponibles.values()].filter(f => !usados.has(f));
if (sobran.length) console.log('Iconos sin estación:', sobran.join(' | '));
