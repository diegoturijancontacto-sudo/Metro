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

## Cuenta, perfiles y reportes (Supabase)

1. Crea un proyecto en Supabase y ejecuta [`supabase/schema.sql`](supabase/schema.sql) desde SQL Editor.
2. En `ios/project.yml`, reemplaza `SUPABASE_URL` y `SUPABASE_ANON_KEY` con la URL del proyecto y la clave pública anon/publishable. No incluyas la `service_role` en la app.
3. En Authentication → URL Configuration, agrega `maparuta://login-callback` como Redirect URL.
4. En Authentication → Providers, habilita Email, Google y Apple. Configura ahí las credenciales OAuth de Google y Apple siguiendo los valores de callback que indique el panel de Supabase. Para Apple configura también el App ID `com.diegoturijan.maparuta` en Apple Developer y conserva el entitlement `Default` de Sign in with Apple.
5. Regenera/compila el proyecto con XcodeGen. El flujo exige sesión y perfil antes de mostrar las pestañas. Email/contraseña, Apple nativo y Google OAuth se validan contra Supabase.

El perfil guarda nombre, edad, género, estado civil, ciudad y ocupación; se puede editar en Perfil. Los reportes se asocian a una estación, se dibujan en el mapa y se vuelven a consultar periódicamente. La consulta pública solo selecciona tipo, descripción, estación y fecha; el nombre y correo no se exponen. `user_id` permanece privado en la base para aplicar RLS.

El aviso de privacidad dentro de la app describe los datos recopilados y señala que el perfil se puede cambiar más adelante. Antes de distribuir públicamente, completa el contacto real para solicitudes de eliminación y revisa el aviso con los datos legales del responsable del servicio.
