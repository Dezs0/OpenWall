# OpenWall

**Fondos de pantalla de video en bucle para macOS. Libre, gratis y de código abierto.**
*Live video wallpapers for macOS. Free and open source.* ([English below](#english))

OpenWall vive en la barra de menús y reproduce tus propios videos como fondo de escritorio, por debajo de los iconos, en todas las pantallas y en todos los Espacios.

## Funciones

- Videos propios (`.mp4`, `.mov`, H.264 y HEVC) como fondo, en bucle sin cortes (`AVPlayerLooper`)
- Decodificación por hardware y optimizado para Apple Silicon
- Varias pantallas: un video distinto en cada monitor, o el mismo en todos
- Se pausa sola con batería, al dormir el Mac o cuando una app cubre toda la pantalla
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
4. Busca el icono en la barra de menús, pulsa **Add Videos…** y luego toca un video para ponerlo de fondo.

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
| `WallpaperWindow.swift` | Ventana sin bordes al nivel del escritorio con un `AVPlayerLayer` |
| `WallpaperController.swift` | Biblioteca, asignación por pantalla, ajustes y pausas automáticas |
| `Monitors.swift` | Detección de batería (IOKit) y de apps que cubren la pantalla |
| `MenuView.swift` | Interfaz de la barra de menús (SwiftUI) |

## Contribuir

Los issues y pull requests son bienvenidos. Ideas pendientes: traducciones, salvapantallas, fondos de pantalla de bloqueo, sincronización con la música.

## Aviso

OpenWall es un proyecto independiente escrito desde cero. No está afiliado a ninguna otra app de fondos de pantalla ni contiene código, recursos o marcas de terceros.

## Licencia

[MIT](LICENSE)

---

## English

OpenWall is a menu bar app that plays your own videos as a looping desktop wallpaper, below the desktop icons, on every display and Space.

**Features:** seamless looping of your own H.264/HEVC videos, hardware decoding on Apple Silicon, per-display wallpapers, automatic pause on battery, sleep or when an app covers the screen, shuffle mode, mute/fill/speed options, launch at login. No accounts, no servers, no telemetry.

**Requirements:** macOS 14+ on Apple Silicon.

**Install:** download the DMG from [Releases](../../releases), drag OpenWall to Applications, then right-click → Open on first launch (the app is ad-hoc signed, not notarized).

**Build:** `swift run` for development, `scripts/build-app.sh --dmg <version>` for an app bundle and DMG.

Licensed under the [MIT License](LICENSE). OpenWall is an independent project written from scratch and is not affiliated with any other wallpaper app.
