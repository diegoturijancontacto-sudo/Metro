# Mapa RUTA para iOS

App nativa (SwiftUI + Core Animation), iOS 16 o superior.

## Modo 3D
Botón **3D**. Un dedo mueve, pellizco acerca, dos dedos giran (rotar) e inclinan (arrastrar arriba/abajo).
La decoración está en `Fuentes/Ciudad.swift`; es ilustrativa, no representa edificios reales en su posición.

## Rutas de transporte público
Pestaña **Rutas**: elige entre **Alimentadoras** (trazado real de las alimentadoras de RUTA) y **Regulares** (por cuenca); marca las que quieras y abre **Mapa** para verlas sobre un mapa real.
Datos en `datos_rutas/rutaspuebla.geojson` (datos abiertos de Puebla) y `datos_rutas/alimentadoras.geojson`; `tools/generar_rutas.mjs` los simplifica al compilar. Las alimentadoras conservan allí la geometría geográfica exacta.
El mapa de **Metrobús** muestra las alimentadoras por separado del troncal, con sus rutas de GeoJSON simplificadas al estilo octolineal de Harry Beck para el diagrama esquemático y la vista 3D. El botón **ALI**, debajo del control 3D, permite mostrar u ocultar esta capa; las rutas regulares no aparecen en este mapa.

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
4. En Authentication → Providers, habilita Email, Google y Apple. Para Google, registra el ID de cliente de iOS `1013455938385-88vqfcluga4t4lj2gqgmf3qiit824a5s.apps.googleusercontent.com` y el ID de cliente web, separados por coma, en **Client IDs** del proveedor Google en Supabase; habilita **Skip nonce check** como requiere el flujo nativo documentado por Supabase. Registra el mismo cliente de iOS en Google Cloud con el bundle ID `com.diegoturijan.maparuta` y configura la pantalla de consentimiento. Para Apple configura también el App ID en Apple Developer y conserva el entitlement `Default` de Sign in with Apple.
5. Regenera/compila el proyecto con XcodeGen. El flujo exige sesión y perfil antes de mostrar las pestañas. Email/contraseña, Apple nativo y Google OAuth se validan contra Supabase.

El perfil guarda nombre, fecha de nacimiento, género, estado civil, ciudad y ocupación; se puede editar en Perfil. Los reportes se asocian a una estación, se dibujan en el mapa y se vuelven a consultar periódicamente. La consulta pública solo selecciona tipo, descripción, estación y fecha; el nombre y correo no se exponen. `user_id` permanece privado en la base para aplicar RLS.

### Migrar `edad` a `fecha_nacimiento`

Para una base ya creada con `profiles.edad`, ejecuta primero [`supabase/migrar_fecha_nacimiento.sql`](supabase/migrar_fecha_nacimiento.sql) hasta agregar `fecha_nacimiento`. Publica la versión nueva y pide la fecha a cada usuario al entrar; las edades existentes no permiten reconstruir una fecha exacta, así que no las conviertas automáticamente. Cuando `select count(*) from public.profiles where fecha_nacimiento is null` devuelva 0, ejecuta los dos comandos comentados del archivo para hacer el campo obligatorio y eliminar `edad`. Para una base nueva, `schema.sql` ya crea `fecha_nacimiento`.

El aviso de privacidad dentro de la app describe los datos recopilados y señala que el perfil se puede cambiar más adelante. Antes de distribuir públicamente, completa el contacto real para solicitudes de eliminación y revisa el aviso con los datos legales del responsable del servicio.
