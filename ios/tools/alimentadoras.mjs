import fs from 'node:fs';

const limpio = s => String(s ?? '').replace(/\s+/g, ' ').trim();
const celdas = d => [...String(d ?? '').matchAll(/<td>\s*([^<]*?)\s*<\/td>/g)].map(m => m[1]);
const hash = s => [...s].reduce((h, c) => (h * 31 + c.charCodeAt(0)) >>> 0, 7);

function hsl(h, s, l) {
  s /= 100;
  l /= 100;
  const a = s * Math.min(l, 1 - l);
  const f = n => {
    const k = (n + h / 30) % 12;
    return Math.round((l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1))) * 255)
      .toString(16).padStart(2, '0');
  };
  return `#${f(0)}${f(8)}${f(4)}`;
}

export function leerAlimentadoras(entrada) {
  const geojson = JSON.parse(fs.readFileSync(entrada, 'utf8'));
  if (!Array.isArray(geojson.features)) throw new Error(`${entrada}: falta la lista de features`);

  return geojson.features.map((feature, index) => {
    const c = celdas(feature.properties?.description);
    const dato = key => {
      const i = c.indexOf(key);
      return i < 0 ? '' : limpio(c[i + 1]);
    };
    const nombre = limpio(feature.properties?.Name || dato('NOMBRE'));
    const lineaTexto = dato('LÍNEA');
    const lineaNumero = lineaTexto.match(/L[ií]nea\s*(\d+)/i)?.[1];
    if (!nombre) throw new Error(`${entrada}: feature ${index} no tiene nombre`);
    if (!lineaNumero) throw new Error(`${entrada}: ${nombre} no tiene una línea RUTA reconocible`);

    const partes = feature.geometry?.type === 'LineString'
      ? [feature.geometry.coordinates]
      : feature.geometry?.type === 'MultiLineString' ? feature.geometry.coordinates : null;
    if (!partes) throw new Error(`${entrada}: geometría no compatible para ${nombre}`);
    const trazos = partes
      .filter(parte => Array.isArray(parte) && parte.length >= 2)
      .map(parte => parte.map(p => {
        if (!Array.isArray(p) || !Number.isFinite(p[0]) || !Number.isFinite(p[1])) {
          throw new Error(`${entrada}: coordenada inválida en ${nombre}`);
        }
        return [p[0], p[1]];
      }));
    const km = parseFloat(dato('LONGITUD')) || 0;
    const clave = nombre.match(/^(?:Alimentadora\s+)?(R\d+[A-Z]?|A-?\d+[A-Z]?|32B)\b/i)?.[1] ?? '';

    return {
      id: `a${index}`,
      clave: clave.toUpperCase(),
      nombre,
      grupo: lineaTexto || 'Sin línea',
      linea: `L${lineaNumero}`,
      color: hsl(hash(nombre) % 360, 70, 42),
      km,
      trazos,
    };
  }).filter(r => r.trazos.length);
}

function resolver(a, b) {
  const n = b.length;
  for (let col = 0; col < n; col++) {
    let pivote = col;
    for (let fila = col + 1; fila < n; fila++) {
      if (Math.abs(a[fila][col]) > Math.abs(a[pivote][col])) pivote = fila;
    }
    if (Math.abs(a[pivote][col]) < 1e-12) throw new Error('No se pudo ajustar la proyección esquemática');
    [a[col], a[pivote]] = [a[pivote], a[col]];
    [b[col], b[pivote]] = [b[pivote], b[col]];

    const escala = a[col][col];
    for (let k = col; k < n; k++) a[col][k] /= escala;
    b[col] /= escala;
    for (let fila = 0; fila < n; fila++) {
      if (fila === col) continue;
      const factor = a[fila][col];
      for (let k = col; k < n; k++) a[fila][k] -= factor * a[col][k];
      b[fila] -= factor * b[col];
    }
  }
  return b;
}

export function crearProyectorEsquematico(anclas) {
  // Ajuste TPS: conserva las estaciones ancla y adapta los recorridos geográficos al diagrama.
  if (anclas.length < 3) throw new Error('Se requieren al menos tres anclas para proyectar alimentadoras');

  const centro = anclas.reduce((acc, a) => [acc[0] + a.geo[1], acc[1] + a.geo[0]], [0, 0])
    .map(v => v / anclas.length);
  const cosLat = Math.cos(centro[1] * Math.PI / 180);
  const convertir = ([lon, lat]) => [
    (lon - centro[0]) * 111.32 * cosLat,
    (lat - centro[1]) * 111.32
  ];

  const unicas = new Map();
  for (const ancla of anclas) {
    const clave = ancla.geo.map(v => v.toFixed(7)).join(',');
    const actual = unicas.get(clave);
    if (actual) {
      actual.cuenta++;
      actual.punto[0] += (ancla.punto[0] - actual.punto[0]) / actual.cuenta;
      actual.punto[1] += (ancla.punto[1] - actual.punto[1]) / actual.cuenta;
    } else {
      unicas.set(clave, { geo: convertir([ancla.geo[1], ancla.geo[0]]), punto: [...ancla.punto], cuenta: 1 });
    }
  }
  const puntos = [...unicas.values()];
  const n = puntos.length;
  if (n < 3) throw new Error('No hay suficientes anclas geográficas distintas');
  const tamano = n + 3;
  const matriz = Array.from({ length: tamano }, () => Array(tamano).fill(0));
  const rhs = [Array(tamano).fill(0), Array(tamano).fill(0)];
  const kernel = (a, b) => {
    const d2 = (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2;
    return d2 === 0 ? 0 : d2 * Math.log(d2);
  };

  for (let i = 0; i < n; i++) {
    for (let j = 0; j < n; j++) matriz[i][j] = kernel(puntos[i].geo, puntos[j].geo);
    matriz[i][i] += 1e-8;
    matriz[i][n] = matriz[n][i] = 1;
    matriz[i][n + 1] = matriz[n + 1][i] = puntos[i].geo[0];
    matriz[i][n + 2] = matriz[n + 2][i] = puntos[i].geo[1];
    rhs[0][i] = puntos[i].punto[0];
    rhs[1][i] = puntos[i].punto[1];
  }
  const coeficientes = rhs.map(valores => resolver(matriz.map(fila => [...fila]), [...valores]));

  return coordenada => {
    const punto = convertir(coordenada);
    return coeficientes.map(c => {
      let valor = c[n] + c[n + 1] * punto[0] + c[n + 2] * punto[1];
      for (let i = 0; i < n; i++) valor += c[i] * kernel(punto, puntos[i].geo);
      return valor;
    });
  };
}

export function simplificarLinea(p, tolerancia = 0.00004) {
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
    if (max > tolerancia && idx > 0) { conservar[idx] = 1; pila.push([a, idx], [idx, b]); }
  }
  return p.filter((_, i) => conservar[i]);
}

export function octilinearizarLinea(p, tolerancia = 26) {
  const puntos = simplificarLinea(p, tolerancia);
  if (puntos.length < 2) return puntos;

  const salida = [puntos[0]];
  const agregar = punto => {
    const anterior = salida.at(-1);
    if (Math.hypot(punto[0] - anterior[0], punto[1] - anterior[1]) > 0.1) salida.push(punto);
  };

  for (let i = 1; i < puntos.length; i++) {
    const a = puntos[i - 1], b = puntos[i];
    const dx = b[0] - a[0], dy = b[1] - a[1];
    const diagonal = Math.min(Math.abs(dx), Math.abs(dy));
    if (diagonal > 0.1) {
      agregar([
        a[0] + Math.sign(dx) * diagonal,
        a[1] + Math.sign(dy) * diagonal
      ]);
    }
    agregar(b);
  }
  return salida;
}
