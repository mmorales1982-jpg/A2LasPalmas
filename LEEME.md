# A2 Las Palmas — app de prácticas de circulación (iPhone)

> **Dos versiones con la misma lógica:**
> - **Web** (carpeta `docs/`): se abre desde un enlace y se añade a la pantalla de inicio. Sin PC y sin caducidad.
>   **Requiere la pantalla encendida** (una web no funciona con el iPhone bloqueado). iOS 18.4 o posterior.
> - **App nativa** (carpeta `A2LasPalmas/`): funciona con el iPhone bloqueado; se instala con Sideloadly y caduca cada 7 días.
>
> ### Publicar la web (una vez)
> 1. Repositorio en **público**: Settings → General → Danger Zone → Change visibility → Public.
> 2. Settings → **Pages** → Source: *Deploy from a branch* → Branch: `main`, carpeta `/docs` → Save.
> 3. En 1–2 minutos estará en `https://mmorales1982-jpg.github.io/A2LasPalmas/`.
> 4. Ábrela en **Safari** del iPhone → Compartir → **Añadir a pantalla de inicio**.
> 5. Ajustes → Pantalla y brillo → Bloqueo automático → **Nunca** mientras practiques.

App nativa iOS (SwiftUI, iOS 17+) para practicar la prueba de circulación del permiso A2
en Las Palmas de Gran Canaria. Da las indicaciones **por voz** (salen por el intercomunicador
Bluetooth del casco), sigue la ruta por GPS **con el iPhone bloqueado** y evalúa los
**STOP** (cuántas detenciones) y los **Ceda el paso** (velocidad al llegar).

## Rutas incluidas (≈ 23–28 min cada una, estimación OSRM)
| Ruta | Recorrido | km |
|---|---|---|
| R1 | Siete Palmas · Lomo Los Frailes · Tamaraceite · Las Torres (incluye tramo GC-3) | 11,9 |
| R2 | La Feria · Schamann · Las Torres · Siete Palmas | 13,6 |
| R3 | Circunvalación desde Guanarteme (GC-23 → GC-3) hasta Piletas (rotondas GC-21) · Tamaraceite · Lomo Los Frailes · Siete Palmas | 18,0 |
| R4 | Schamann · La Feria · Siete Palmas · Tamaraceite · Piletas · vuelta por GC-3 | 16,9 |

Rutas calculadas con OSRM sobre datos © OpenStreetMap contributors (ODbL). Sin cambios de
sentido salvo dentro de rotondas. **Revísalas con tu profesor**: los límites de cada barrio
son aproximados y el examinador puede llevarte por otras calles.

## Qué necesitas para instalarla
Una app nativa de iPhone solo se puede compilar con **Xcode en un Mac**. Opciones:
1. **Mac + Apple ID gratuito**: instalas en tu iPhone por cable. La firma gratuita caduca
   a los 7 días (vuelves a darle a ▶︎ en Xcode).
2. **Apple Developer Program (99 €/año)**: sin caducidad, TestFlight, y se puede compilar
   en la nube (Xcode Cloud / Codemagic) sin tener Mac propio.

### Pasos (opción 1)
1. Instala Xcode (Mac App Store) y XcodeGen: `brew install xcodegen`.
2. En esta carpeta: `xcodegen generate` → abre `A2LasPalmas.xcodeproj`.
3. Target A2LasPalmas → Signing & Capabilities → Team: tu Apple ID. Cambia el Bundle
   Identifier si te lo pide (p. ej. `com.tunombre.a2laspalmas`).
4. Conecta el iPhone, actívale el **Modo desarrollador** (Ajustes › Privacidad y seguridad),
   elige el iPhone como destino y pulsa ▶︎.
5. En el iPhone: Ajustes › General › VPN y gestión de dispositivos › confía en tu Apple ID.

Sin XcodeGen: crea un proyecto nuevo *iOS App* (SwiftUI) llamado A2LasPalmas, arrastra la
carpeta `A2LasPalmas/` (con `Resources/routes.json`), añade la capability **Background Modes**
marcando *Location updates* y *Audio, AirPlay and Picture in Picture*, y en Info añade
`NSLocationWhenInUseUsageDescription`. Swift Language Version: 5.

## Uso
1. Abre una ruta: descarga de OpenStreetMap las señales STOP/Ceda y los límites de velocidad
   de la zona (necesita datos móviles; se guarda en caché).
2. **Revisa el mapa**: rojo = señal que se evaluará; atenuada = descartada (de la calle que
   cruza o del otro sentido). Desliza para ocultar falsas; activa "Añadir señal" y toca el
   mapa para añadir las que falten. Exporta/importa tus señales en JSON.
3. Prueba primero con **Simular ruta** (x4/x10) en casa: oirás las indicaciones y verás
   resultados (el simulador se salta a propósito uno de cada tres STOP).
4. En la moto: conecta el intercomunicador por Bluetooth, pulsa **Empezar práctica con GPS**,
   bloquea el iPhone. Verás el indicador azul de ubicación: la app sigue funcionando.
5. Al terminar: resumen, mapa con cada señal (✅ / ⚠️ / ❌) y exportación GPX.

## Cómo evalúa (y sus límites)
- **STOP**: analiza desde 40 m antes hasta 20 m después de la señal. Cuenta una detención
  cuando la velocidad GPS es < 1,5 km/h durante ≥ 1 s; para contar otra, antes debe volver a
  superar 2,5 km/h. Avisa si la primera parada fue > 20 m antes de la señal.
  No puede saber si la rueda está en la línea (error de posición GPS 5–15 m).
- **Ceda el paso**: velocidad mínima en la aproximación. ≤ 15 km/h correcto; 15–25 mejorable;
  > 25 mal. Son umbrales **pedagógicos propios**, no un criterio oficial de la DGT, y la app
  no sabe si había tráfico al que ceder.
- **Velocidad**: solo donde OpenStreetMap tiene `maxspeed`; si no, no evalúa (no inventa).
- **Señales**: OpenStreetMap puede tener señales que faltan, sobran o están mal situadas.
- Reenganche tras salirte de la ruta: probado en 226 desvíos simulados; 97 % recolocado < 100 m tras volver, peor caso ~1,2 km.
- Pruebas de la lógica (simulación con 120 recorridos y ruido GPS ~5–6 m): 960/960 evaluaciones
  correctas, 0 falsas salidas de ruta. Con GPS malo (±10 m): 98 % (fallos al distinguir 1 vs 2
  paradas). Es una simulación: valídala en la calle contra lo que observe tu profesor.

## Aviso
Herramienta de práctica orientativa; no sustituye a la autoescuela ni al criterio del examinador.
Lleva el móvil en soporte fijo y no lo manipules en marcha. Comprueba con tu autoescuela el uso
de intercomunicador en el casco durante las clases.

## Instalar SIN Mac (gratis): GitHub Actions + Sideloadly
1. Crea una cuenta en github.com y un repositorio **público** (en repos públicos los
   ejecutores macOS de GitHub Actions son gratuitos). Sube esta carpeta.
2. El flujo `.github/workflows/build-ipa.yml` compila la app en un Mac de GitHub y deja
   `A2LasPalmas.ipa` (sin firmar) en la pestaña *Actions* → ejecución → *Artifacts*.
3. En tu PC con Windows instala **iTunes desde la web de Apple** (no la de Microsoft Store)
   y **Sideloadly** (sideloadly.io).
4. Conecta el iPhone por cable, arrastra el .ipa a Sideloadly, pon tu Apple ID gratuito → Start.
5. En el iPhone: Ajustes › General › VPN y gestión de dispositivos → confiar en tu Apple ID;
   y activa el *Modo desarrollador* (Ajustes › Privacidad y seguridad).
6. Con Apple ID gratuito la app **caduca a los 7 días**: repite el paso 4 (máx. 3 apps así).

## Señales de Mapillary (web)

`docs/mapillary.json` contiene 123 detecciones automáticas de Mapillary (STOP, Ceda el paso y límites de velocidad) en la zona, descargadas una vez con la API v4. No se guarda ningún token en el repositorio.

- STOP y Ceda de Mapillary se evalúan solo si están a ≤15 m de la ruta y su orientación indica que miran hacia el tráfico de la ruta. Muchas fotos son de 2018: la app las marca como «antigua, compruébala».
- Los límites de velocidad de Mapillary solo se anuncian por voz al pasar; la evaluación de exceso de velocidad sigue usando OpenStreetMap.
- Cobertura real en las rutas (comprobada): R1 0 STOP / 1 Ceda, R2 0 / 0, R3 2 / 3, R4 0 / 3. Recomendación: revisa el mapa de cada ruta y añade a mano las señales que falten en un recorrido de reconocimiento.

## Voz de la web (frases grabadas)

En iPhone la voz del sistema (`speechSynthesis`) no suena en la web añadida a la pantalla de inicio, aunque un sonido normal sí (comprobado por el usuario con el pitido de control). Por eso la web reproduce frases **grabadas** en `docs/audio/` con un único elemento `<audio>`:

- Voz: Piper `es_ES-davefx-medium` (dataset con licencia CC0), generada sin conexión.
- `A2.speechSegments(texto)` (en `core.js`) parte cualquier frase en piezas fijas y números con unidad; `A2.clipName` da el nombre del archivo. Se usa igual al generar y al reproducir.
- Regenerar tras cambiar rutas o textos: `node pruebas/build_audio.js` y después `python pruebas/synth_audio.py es_ES-davefx-medium.onnx` (necesita `piper-tts` y `ffmpeg`).
- La web descarga todas las frases al teléfono la primera vez (caché `a2lp-audio`) para que suenen sin cobertura.
- La app nativa no cambia: usa la voz de iOS, que sí funciona en apps nativas.
