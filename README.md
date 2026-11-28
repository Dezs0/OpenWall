# OpenWall

**Fondos de pantalla animados para macOS. Libres, gratis y de código abierto.**
*Animated wallpapers for macOS. Free and open source.* ([English below](#english))

OpenWall vive en la barra de menús y pone fondos animados en tu escritorio, por debajo de los iconos, en todas las pantallas y en todos los Espacios.

## Funciones

- **Galería de fondos animados incluidos**: Aurora, Gradient, Nebula, Waves, Synthwave, Lava, Silk y Plasma. Se generan en tiempo real con Metal en la GPU, así que no ocupan espacio ni necesitan internet
- **Ventana principal** limpia con barra lateral, galería grande y vista previa en vivo al pasar el ratón
- **Tu biblioteca de videos**: arrastra archivos o carpetas a la ventana, carpetas vigiladas que se importan solas, favoritos, búsqueda y orden por fecha, nombre, duración, resolución o tamaño, con etiquetas de 4K, duración y fps
- **Sincronización con la música**: mientras suena Apple Music o Spotify, el fondo se convierte en un degradado animado con los colores de la carátula, y vuelve a tu fondo cuando paras la música
- Los fondos animados **reaccionan al cursor**
- **Pantalla de bloqueo a juego**: OpenWall pone un fotograma de tu fondo como imagen de escritorio de macOS, que es la que se ve detrás de la pantalla de bloqueo y en Mission Control. Al desactivarlo vuelve tu imagen original. macOS no permite poner un video en la pantalla de bloqueo con funciones públicas, así que ahí se ve como imagen fija
- Página de **Pantallas** para elegir un fondo distinto en cada monitor
- En español o inglés según el idioma del Mac
- Videos propios (`.mp4`, `.mov`, H.264 y HEVC) como fondo, en bucle sin cortes (`AVPlayerLooper`)
- Decodificación por hardware y optimizado para Apple Silicon
- Varias pantallas: un video distinto en cada monitor, o el mismo en todos
- Se pausa sola con batería, en modo de bajo consumo, si el Mac se calienta, con la pantalla bloqueada, al dormir o cuando una app cubre toda la pantalla
- Modo aleatorio que cambia el fondo cada X minutos
- Opciones: silenciar, rellenar o ajustar a la pantalla, velocidad de reproducción
- Inicio automático al encender la sesión
- Sin cuentas, sin servidores, sin telemetría: todo es local

## Requisitos

- macOS 14 Sonoma o posterior
- Mac con Apple Silicon (M1 o posterior)

## Instalar

1. Descarga `OpenWall-x.y.z-arm64.dmg` desde [Releases](../../releases).
2. Arrastra **OpenWall** a Aplicaciones.
3. La app no está notarizada por Apple, así que la primera vez haz clic derecho sobre ella y elige **Abrir**. Si macOS la bloquea, ejecuta:
   ```sh
   xattr -dr com.apple.quarantine /Applications/OpenWall.app
   ```
4. Al abrirla por primera vez verás el fondo animado Aurora y la ventana principal. Arrastra tus videos a la ventana y pasa el ratón por encima de uno para ponerlo de fondo. La app sigue en la barra de menús cuando cierras la ventana.

## Compilar desde el código

Necesitas Xcode 15 o posterior (o las Command Line Tools con Swift 5.9+).

```sh
git clone https://github.com/Dezs0/OpenWall.git
cd OpenWall
swift run                       # ejecutar en modo desarrollo
scripts/build-app.sh            # crea dist/OpenWall.app
scripts/build-app.sh --dmg 0.1.0  # crea también dist/OpenWall-0.1.0-arm64.dmg
```

Cada tag `v*` publica automáticamente un DMG en Releases mediante GitHub Actions.

## Cómo funciona

| Archivo | Qué hace |
|:--|:--|
| `WallpaperWindow.swift` | Ventana sin bordes al nivel del escritorio con un fondo animado o un `AVPlayerLayer` |
| `AnimatedWallpaper.swift` | Lista de fondos animados y render con Metal (`MTKView`) |
| `ShaderSource.swift` | Los shaders Metal de cada fondo animado |
| `MainWindow.swift` | Ventana principal: barra lateral, galerías, pantallas y ajustes |
| `Components.swift` | Tarjetas con vista previa, barra de control y formulario de ajustes |
| `VideoLibrary.swift` | Biblioteca de videos: importación, carpetas vigiladas, metadatos |
| `MusicSync.swift` | Sigue Apple Music y Spotify y saca la paleta de colores de la carátula (k-means++) |
| `DesktopPicture.swift` | Fotograma del fondo como imagen del escritorio y la pantalla de bloqueo |
| `Localization.swift` | Textos en español e inglés |
| `WallpaperController.swift` | Biblioteca, asignación por pantalla, ajustes y pausas automáticas |
| `Monitors.swift` | Detección de batería (IOKit) y de apps que cubren la pantalla |
| `MenuView.swift` | Interfaz de la barra de menús (SwiftUI) |

## Contribuir

Los issues y pull requests son bienvenidos. Para añadir un fondo animado nuevo, escribe una función `ow_<id>` en `ShaderSource.swift` y añádela a `AnimatedWallpaper.all`. Ideas pendientes: traducciones, salvapantallas, fondos de pantalla de bloqueo, sincronización con la música.

## Aviso

OpenWall es un proyecto independiente escrito desde cero. No está afiliado a ninguna otra app de fondos de pantalla ni contiene código, recursos o marcas de terceros.

## Licencia

[MIT](LICENSE)

---

## English

OpenWall is a menu bar app that puts animated wallpapers on your desktop, below the desktop icons, on every display and Space.

**Features:** a built-in gallery of GPU-rendered animated wallpapers (Aurora, Gradient, Nebula, Waves, Synthwave, Lava, Silk, Plasma), a clean main window with live hover previews, a library for your own videos (drag and drop, watched folders, favorites, search, sorting, 4K/duration badges), seamless looping of your own H.264/HEVC videos, hardware decoding on Apple Silicon, per-display wallpapers, automatic pause on battery, Low Power Mode, high temperature, lock, sleep or when an app covers the screen, Music Sync with Apple Music and Spotify (album-artwork colour gradient), cursor-reactive animations, a matching still frame as the desktop/lock-screen picture, English and Spanish UI, shuffle mode, mute/fill/speed options, launch at login. No accounts, no servers, no telemetry.

**Requirements:** macOS 14+ on Apple Silicon.

**Install:** download the DMG from [Releases](../../releases), drag OpenWall to Applications, then right-click → Open on first launch (the app is ad-hoc signed, not notarized).

**Build:** `swift run` for development, `scripts/build-app.sh --dmg <version>` for an app bundle and DMG.

Licensed under the [MIT License](LICENSE). OpenWall is an independent project written from scratch and is not affiliated with any other wallpaper app.
