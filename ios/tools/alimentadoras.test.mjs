import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  crearProyectorEsquematico, leerAlimentadoras, octilinearizarLinea, simplificarLinea
} from './alimentadoras.mjs';

const raiz = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');

test('lee y mantiene separadas las rutas válidas del GeoJSON de alimentadoras', () => {
  const rutas = leerAlimentadoras(path.join(raiz, 'datos_rutas/alimentadoras.geojson'));
  assert.equal(rutas.length, 30);
  assert.ok(rutas.every(r => r.trazos.length && r.trazos.every(t => t.length >= 2)));
  assert.ok(rutas.some(r => r.nombre.includes('Regreso')));
  assert.ok(rutas.every(r => /^L[1-4]$/.test(r.linea) && /^#[\da-f]{6}$/i.test(r.color)));
  const variantesR3 = rutas.filter(r => r.nombre === 'Alimentadora R3');
  assert.equal(variantesR3.length, 3);
  assert.equal(new Set(variantesR3.map(r => r.id)).size, 3);
  assert.ok(variantesR3.every(r => r.color === variantesR3[0].color));
  assert.ok(variantesR3.some(r => r.km === 0.05));
});

test('la proyección esquemática conserva las posiciones de sus estaciones ancla', () => {
  const proyectar = crearProyectorEsquematico([
    { geo: [19, -98], punto: [10, 20] },
    { geo: [19, -97.99], punto: [110, 30] },
    { geo: [19.01, -98], punto: [20, 120] },
    { geo: [19.01, -97.99], punto: [120, 130] }
  ]);
  const esperado = [
    { coord: [-98, 19], punto: [10, 20] },
    { coord: [-97.99, 19], punto: [110, 30] },
    { coord: [-98, 19.01], punto: [20, 120] },
    { coord: [-97.99, 19.01], punto: [120, 130] }
  ];
  for (const ancla of esperado) {
    const obtenido = proyectar(ancla.coord);
    assert.ok(Math.hypot(obtenido[0] - ancla.punto[0], obtenido[1] - ancla.punto[1]) < 0.1);
  }
});

test('simplifica una traza sin perder sus extremos', () => {
  const entrada = [[0, 0], [1, 0.001], [2, 0], [3, 0]];
  const salida = simplificarLinea(entrada, 0.01);
  assert.deepEqual(salida, [entrada[0], entrada.at(-1)]);
});

test('convierte las alimentadoras a segmentos horizontales, verticales o de 45 grados', () => {
  const salida = octilinearizarLinea([
    [0, 0], [22, 3], [41, 5], [60, 8], [66, 36], [72, 64]
  ], 8);
  assert.deepEqual(salida[0], [0, 0]);
  assert.deepEqual(salida.at(-1), [72, 64]);
  for (const [a, b] of salida.slice(1).map((p, i) => [salida[i], p])) {
    const dx = Math.abs(b[0] - a[0]);
    const dy = Math.abs(b[1] - a[1]);
    assert.ok(dx < 0.1 || dy < 0.1 || Math.abs(dx - dy) < 0.1);
  }
});
