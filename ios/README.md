# Mapa RUTA para iOS

App nativa (SwiftUI + Core Animation), iOS 16 o superior.

## Modo 3D
Botón **3D**. Un dedo mueve, pellizco acerca, dos dedos giran (rotar) e inclinan (arrastrar arriba/abajo).
La decoración está en `Fuentes/Ciudad.swift`; es ilustrativa, no representa edificios reales en su posición.

## Rutas de transporte público
Pestaña **Rutas**: elige entre **Alimentadoras** (trazado real de las alimentadoras de RUTA) y **Regulares** (por cuenca); marca las que quieras y abre **Mapa** para verlas sobre un mapa real.
Datos en `datos_rutas/rutaspuebla.geojson` (datos abiertos de Puebla) y `datos_rutas/alimentadoras.geojson`; `tools/generar_rutas.mjs` los simplifica al compilar.
El mapa de la pestaña **Metrobús** muestra solo RUTA.

## Obtener el IPA
1. Sube `ios/` y `.github/` a la raíz del repositorio.
2. En GitHub: Actions → "IPA sin firmar" → Run workflow (también corre solo al hacer push).
3. Descarga el artefacto `MapaRUTA-ipa`, descomprímelo e instala `MapaRUTA.ipa` con AltStore.

## Cambiar el mapa
Los datos salen de `mapa.html` y los iconos de `iconos_ruta_puebla_fa/`.
Edítalos y vuelve a compilar; `tools/generar_datos.mjs` hace la conversión.
Si cambias los comentarios que separan las secciones del script, el generador avisará qué bloque no encontró.
