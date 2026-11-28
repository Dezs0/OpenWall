import Foundation

/// Tiny built-in localization: English keys, Spanish translations.
/// Kept in code so the app needs no resource bundle.
enum L10n {
    static let isSpanish: Bool = {
        let preferred = Locale.preferredLanguages.first ?? "en"
        return preferred.hasPrefix("es")
    }()

    static func t(_ key: String) -> String {
        guard isSpanish else { return key }
        return spanish[key] ?? key
    }

    /// `t` with `%@` / `%d` placeholders.
    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), arguments: args)
    }

    private static let spanish: [String: String] = [
        // Navigation
        "Library": "Biblioteca",
        "All Videos": "Todos los videos",
        "Favorites": "Favoritos",
        "Animated": "Animados",
        "Folders": "Carpetas",
        "Your Mac": "Tu Mac",
        "Displays": "Pantallas",
        "Settings": "Ajustes",
        "Music Sync": "Música",

        // Library
        "Import…": "Importar…",
        "Import Videos…": "Importar videos…",
        "Add Folder…": "Añadir carpeta…",
        "Search": "Buscar",
        "Sort": "Ordenar",
        "Date Added": "Fecha de importación",
        "Name": "Nombre",
        "Duration": "Duración",
        "Resolution": "Resolución",
        "File Size": "Tamaño",
        "%d videos": "%d videos",
        "%d wallpapers": "%d fondos",
        "Drop videos here": "Suelta tus videos aquí",
        "Drag .mp4 or .mov files or whole folders into this window, or use Import.":
            "Arrastra archivos .mp4 o .mov, o carpetas enteras, a esta ventana, o usa Importar.",
        "No favorites yet": "Aún no hay favoritos",
        "Right-click a wallpaper and choose Favorite.": "Haz clic derecho en un fondo y elige Favorito.",
        "No results": "Sin resultados",
        "Watched folders": "Carpetas vigiladas",
        "Videos added to these folders appear in your library automatically.":
            "Los videos que pongas en estas carpetas aparecen solos en tu biblioteca.",
        "Stop Watching": "Dejar de vigilar",
        "Generated in real time on the GPU. No downloads needed.":
            "Generados en tiempo real en la GPU. Sin descargas.",

        // Actions
        "Set as Wallpaper": "Poner de fondo",
        "Set on All Displays": "Poner en todas las pantallas",
        "Set on": "Poner en",
        "Favorite": "Favorito",
        "Unfavorite": "Quitar de favoritos",
        "Show in Finder": "Mostrar en Finder",
        "Remove from Library": "Quitar de la biblioteca",
        "Remove Wallpaper": "Quitar fondo",
        "Pause": "Pausar",
        "Resume": "Reanudar",
        "Shuffle": "Aleatorio",
        "Open OpenWall": "Abrir OpenWall",
        "Quit OpenWall": "Salir de OpenWall",
        "Now Playing": "En uso",
        "All Displays": "Todas las pantallas",
        "Apply to": "Aplicar en",
        "Change…": "Cambiar…",
        "Nothing set": "Sin fondo",

        // Status
        "Paused": "En pausa",
        "Sleeping": "En reposo",
        "Paused on battery": "En pausa con batería",
        "Paused: Low Power Mode": "En pausa: modo de bajo consumo",
        "Paused: Mac is hot": "En pausa: el Mac está caliente",
        "No wallpaper set": "Sin fondo",
        "Playing %@": "Reproduciendo %@",

        // Settings
        "Power": "Energía",
        "Pause on battery": "Pausar con batería",
        "Pause when an app covers the screen": "Pausar cuando una app cubre la pantalla",
        "Pause in Low Power Mode": "Pausar en modo de bajo consumo",
        "Pause when the Mac gets hot": "Pausar cuando el Mac se calienta",
        "Animation": "Animación",
        "Frame rate": "Fotogramas por segundo",
        "Full-resolution rendering (uses more power)": "Renderizar a resolución completa (gasta más energía)",
        "React to the cursor": "Reaccionar al cursor",
        "Speed": "Velocidad",
        "Videos": "Videos",
        "Mute videos": "Silenciar videos",
        "Fill screen (crop to fit)": "Llenar la pantalla (recortar)",
        "Change wallpaper automatically": "Cambiar el fondo automáticamente",
        "Every %d min": "Cada %d min",
        "Include animated wallpapers": "Incluir fondos animados",
        "Only favorites": "Solo favoritos",
        "General": "General",
        "Launch at login": "Abrir al iniciar sesión",
        "Lock Screen": "Pantalla de bloqueo",
        "Use the current wallpaper as the desktop picture": "Usar el fondo actual como imagen del escritorio",
        "macOS shows the desktop picture behind the login window, so the lock screen matches your wallpaper.":
            "macOS muestra la imagen del escritorio detrás de la ventana de inicio de sesión, así la pantalla de bloqueo combina con tu fondo.",
        "Show the main window at launch": "Mostrar la ventana principal al abrir",
        "Sync with Apple Music and Spotify": "Sincronizar con Apple Music y Spotify",
        "While music plays, the wallpaper turns into a gradient made from the album artwork colors. macOS asks once for permission to read the artwork.":
            "Mientras suena música, el fondo se convierte en un degradado con los colores de la carátula del álbum. macOS pide permiso una vez para leer la carátula.",
        "Not playing": "No suena nada",
    ]
}
