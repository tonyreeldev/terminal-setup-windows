# Oh My Posh Setup — documentación técnica

App nativa de macOS que instala Oh My Posh y sus dependencias, muestra la galería oficial de temas con vista previa dentro de la ventana y aplica el tema elegido a los shells del usuario. Desde la versión 1.1 también cambia los **colores** de la ventana del terminal (catálogo de esquemas de WezTerm, como la pestaña Colores de la versión de Windows) y pone un **fondo** (imagen, transparencia y desenfoque) en WezTerm, Ghostty y Kitty. Detecta los terminales instalados y su versión, y avisa de lo que cada uno no admite.

Es la versión gráfica de `../ohmyposh-setup.command`, que sigue disponible para quien prefiera la terminal.

---

## Plataforma y tecnologías

| Elemento | Detalle |
|---|---|
| Tipo de app | App nativa de macOS (`.app`), sin sandbox |
| Lenguaje | Swift (compilador Swift 6.1, en modo de lenguaje Swift 5) |
| Interfaz | **SwiftUI**: ventana, barra lateral (`NavigationSplitView`), formularios, botones |
| Integración con el sistema | **AppKit**: `NSFontManager` para detectar las Nerd Fonts instaladas |
| Galería y vista previa | **WebKit** (`WKWebView`): dibuja los SVG oficiales de cada tema |
| Red | `URLSession` (Foundation) |
| Comandos externos | `Process` (Foundation) con `/bin/bash -c` |
| Compilación | `swiftc` de las **Command Line Tools**. No hace falta Xcode |
| Arquitecturas | Binario universal: Intel (`x86_64`) y Apple Silicon (`arm64`) |
| macOS mínimo | 13 Ventura |
| Firma | Ad hoc (`codesign -s -`), válida solo en el equipo donde se compila |

---

## Estructura del proyecto

```
OhMyPoshSetup/
├── Sources/
│   ├── Views.swift        ← punto de entrada (@main) y las pantallas SwiftUI
│   ├── SetupModel.swift   ← estado y lógica: requisitos, temas, aplicar
│   ├── WebViews.swift     ← WKWebView de la galería y de la vista previa
│   ├── Shell.swift        ← ejecución de comandos con un PATH completo
│   ├── ColorSchemes.swift ← catálogo de esquemas de color y ANSI → HTML para la vista previa
│   ├── TerminalConfigs.swift ← edición de la configuración de WezTerm (Lua), Ghostty y Kitty
│   ├── Terminals.swift    ← terminales conocidos: instalación, versión y qué admite cada uno
│   ├── AppearanceModel.swift ← estado y lógica de los pasos Colores y Fondo
│   ├── AppearanceViews.swift ← pantallas de los pasos Colores y Fondo
│   ├── MacTerminals.swift ← colores en Terminal (perfil) y Tabby (YAML)
│   └── Layout.swift       ← tamaño de la ventana y diseño adaptable
├── Resources/
│   └── colorschemes.json  ← copia del catálogo de esquemas de WezTerm (sin conexión)
├── Tools/
│   └── MakeIcon.swift     ← dibuja el icono con CoreGraphics (PNG 1024×1024)
├── AppIcon.icns / .png    ← icono generado (se regenera si cambia MakeIcon.swift)
├── Info.plist             ← metadatos del bundle (nombre, id, versión, macOS mínimo)
├── build.sh               ← compila y arma el .app
├── README.md              ← este documento
└── Oh My Posh Setup.app   ← resultado de la compilación
```

---

## Arquitectura

La app sigue el patrón **modelo y vistas** de SwiftUI:

- **`SetupModel`** es un `ObservableObject` marcado como `@MainActor`. Contiene todo el estado (`@Published`) y la lógica.
- **Las vistas** (`RequirementsView`, `ThemesView`, `ApplyView`) leen el modelo con `@EnvironmentObject` y se redibujan solas cuando el estado cambia.
- **El trabajo lento** (descargas, instalaciones con Homebrew, análisis del HTML) corre con `async/await`, sin bloquear la interfaz.

```
┌─────────────────────────── OhMyPoshSetupApp (@main) ───────────────────────────┐
│ ContentView ─ NavigationSplitView                                              │
│   ├── Barra lateral: pasos + tema actual                                       │
│   └── Detalle: RequirementsView | ThemesView | ApplyView                       │
│                       │               │             │                          │
│                       ▼               ▼             ▼                          │
│                 ┌──────────────── SetupModel ────────────────┐                 │
│                 │ deps · log · themes · previews · selected  │                 │
│                 │ shells · applyLog · currentTheme           │                 │
│                 └──────┬───────────────┬───────────────┬─────┘                 │
│                        ▼               ▼               ▼                       │
│                  Shell (Process)   URLSession     FileManager                  │
│                  brew / cargo      GitHub,        ~/.zshrc, backups,           │
│                                    ohmyposh.dev   ~/.config, ~/.cache          │
└────────────────────────────────────────────────────────────────────────────────┘
```

---

## Ventana adaptable

`Layout.swift` calcula el tamaño inicial según la pantalla y permite reducir la ventana hasta 640×420. `StepPage` da a cada paso desplazamiento vertical y deja los botones siempre visibles abajo. Colores y Fondo usan dos columnas desde 700 puntos de ancho y una sola por debajo.

---

## Paso 1 — Requisitos

`SetupModel.refreshDeps()` comprueba cada dependencia:

| Dependencia | Cómo se detecta | Cómo se instala |
|---|---|---|
| Homebrew | `Shell.which("brew")` | No se instala desde la app porque pide contraseña. Hay un enlace a brew.sh |
| Oh My Posh | `Shell.which("oh-my-posh")` | `brew tap jandedobbeleer/oh-my-posh` y `brew install --cask jandedobbeleer/oh-my-posh/oh-my-posh` (no está en el catálogo de Homebrew) |
| Nerd Font | `NSFontManager.availableFontFamilies` contiene "Nerd Font" | `brew install --cask font-jetbrains-mono-nerd-font` o `font-meslo-lg-nerd-font` |
| eza (opcional) | `Shell.which("eza")` | Intel: se compila solo eza con Cargo; si no hay, con un Rust temporal (rustup oficial, SHA-256 verificado) que se borra al terminar. No se usa Homebrew porque compilaría también LLVM, Rust y GHC (horas). Apple Silicon: `brew install eza` |

**Por qué existe `Shell.swift`:** una app abierta desde Finder no hereda el PATH de la terminal, así que no encontraría `brew` ni `cargo`. `Shell` fija un PATH con `/opt/homebrew/bin`, `/usr/local/bin` y `~/.cargo/bin` y además:

- `run()` transmite la salida línea a línea al registro de la app (`readabilityHandler`).
- `capture()` devuelve la salida completa de comandos cortos, como `oh-my-posh version`.
- Fija `NONINTERACTIVE=1` y `HOMEBREW_NO_AUTO_UPDATE=1`, para que Homebrew no espere respuestas ni se actualice en cada instalación.

---

Mientras se instala algo aparece **Cancelar**, que detiene el comando y todo lo que haya lanzado (`Shell.terminateTree`: TERM y, a los 5 s, KILL).

La sección **Terminal (opcional)** instala WezTerm, Ghostty, Kitty, Tabby, iTerm2, Warp o Rio con `brew install --cask`. Al terminar, la app lo detecta y marca sus casillas en Colores y Fondo.

---

## Paso 2 — Galería de temas

### De dónde salen los temas

1. **Catálogo (`.omp.json`):** si `~/.config/oh-my-posh/themes` tiene menos de 10 temas, se descarga `themes.zip` del último release de GitHub y se descomprime ahí con `/usr/bin/unzip`. El cask de Homebrew no incluye los temas, por eso se descargan.
2. **Imágenes:** la página `https://ohmyposh.dev/docs/themes` no tiene archivos PNG. Cada captura está incrustada como **SVG**. La app descarga la página en `~/.cache/oh-my-posh/previews/themes.html` (la renueva cada 7 días) y extrae el SVG de la variante oscura de cada tema con una expresión regular (`extractSVGs`).

### Cómo se dibujan

- Los SVG usan texto con la fuente "Victor Mono". La app la reemplaza por la Nerd Font instalada (`previewFontFamily`), así los iconos se ven bien.
- Los SVG se **incrustan directamente en el HTML**, no como `<img>`: un SVG cargado como imagen no puede usar las fuentes que instaló el usuario y mostraría □.
- **Galería (`GalleryWebView`):** una sola `WKWebView` con una cuadrícula de tarjetas. La comunicación es en los dos sentidos:
  - **Web → Swift:** al hacer clic, `window.webkit.messageHandlers.select.postMessage(nombre)` llega al `Coordinator` (`WKScriptMessageHandler`) y actualiza `selected`.
  - **Swift → Web:** el buscador llama a `filter(texto)` y la selección a `mark(nombre)` con `evaluateJavaScript`.
- **Vista previa (`PreviewWebView`):** otra `WKWebView` con el SVG del tema elegido a tamaño grande.

---

## Paso 3 — Aplicar

`SetupModel.apply()` hace lo siguiente para cada shell marcado:

1. Crea el archivo de configuración si no existe (`~/.zshrc`, `~/.bash_profile` o `~/.config/fish/config.fish`).
2. Guarda una copia: `<archivo>.backup_omp_AAAAMMDDhhmmss`. Si ya existe una con ese nombre, agrega `-2`, `-3`, etc.
3. Quita la configuración anterior (`cleaned()`):
   - líneas que empiezan con `# ── Oh My Posh` o `# ── eza`,
   - líneas que contienen `oh-my-posh init`,
   - alias de eza (`ls`, `ll`, `la`, `lt`, `lS`, `lm`, `l.`, `tree`) que llaman a `eza`.

   El resto del archivo no se toca.
4. Agrega el bloque nuevo:
   - zsh y bash: `eval "$(oh-my-posh init <shell> --config '<ruta>')"`
   - fish: `oh-my-posh init fish --config '<ruta>' | source`
   - y los alias de eza, si eza está instalado.

La ruta del tema apunta a `~/.config/oh-my-posh/themes/<tema>.omp.json`, una carpeta que los limpiadores de caché no borran.

El **tema actual** se lee de la línea `oh-my-posh init … --config '…'` de `~/.zshrc` (`readCurrentTheme`).

También se puede marcar **Poner la Nerd Font en WezTerm**: escribe `config.font = wezterm.font('<Nerd Font>')` en la configuración de WezTerm.

---

## Paso 4 — Colores

El tema de Oh My Posh es el prompt. El **esquema de colores** es de la ventana del terminal: fondo, texto, cursor y los 16 colores ANSI. Es el mismo paso que la pestaña Colores de la versión de Windows.

- **Catálogo:** el de WezTerm (~1000 esquemas, los mismos nombres que acepta `config.color_scheme`). Se descarga de `raw.githubusercontent.com/wezterm/wezterm/main/docs/colorschemes/data.json` y se guarda en `~/.cache/oh-my-posh/colorschemes.json` (se renueva cada 30 días). Sin conexión se usa la caché o la copia incluida en la app (`Resources/colorschemes.json`).
- **Lista:** buscador, filtro Todos / Oscuros / Claros, −10 / anterior / siguiente / +10 y "Ver en web" (galería de wezterm.org).
- **Vista previa:** el prompt del tema elegido (`oh-my-posh print primary --shell pwsh --escape=false`, convertido de ANSI a HTML en `Ansi.html`) con la paleta del esquema, una salida de ejemplo y los 16 colores.
- **Aplicar en:** casillas de WezTerm, Ghostty, Kitty, Terminal y Tabby con su versión; los no instalados aparecen desactivados y con un botón Instalar.
- **WezTerm:** pone `config.color_scheme = '<nombre>'` en la configuración de WezTerm (`$WEZTERM_CONFIG_FILE`, `~/.wezterm.lua` o `~/.config/wezterm/wezterm.lua`). Si ya hay una línea `color_scheme` la reemplaza (y quita las repetidas); si no, la agrega antes del `return config` (o dentro de `return { … }`). Si no hay configuración, crea una con el esquema y la Nerd Font. **Colores por defecto** quita la línea. WezTerm recarga el archivo solo.
- Avisa si la configuración también tiene `config.colors`, que cambia colores encima del esquema.

- **Ghostty y Kitty** no conocen los nombres del catálogo de WezTerm, así que se escriben los colores explícitos en un bloque `# ── Colores (Oh My Posh Setup): <esquema>` al final del archivo (de ahí se lee el esquema en uso):
  - Ghostty: `background`, `foreground`, `cursor-color`, `selection-background` y `palette = N=#rrggbb` (16). Mandan sobre un `theme =` que haya en el archivo. Se recarga con ⌘⇧,.
  - Kitty: `background`, `foreground`, `cursor`, `selection_background` y `color0`…`color15`. La app le envía `SIGUSR1` para que recargue.
  - **Colores por defecto** quita esas opciones (también las que hubiera fuera del bloque).

- **Terminal** (`Sources/MacTerminals.swift`): crea el perfil «Oh My Posh Setup», copia del que se usaba, y lo deja por defecto. Si Terminal está cerrado escribe sus preferencias; si está abierto importa un `.terminal` con AppleScript (macOS pide permiso de Automatización). **Colores por defecto** vuelve al perfil anterior.
- **Tabby:** cambia solo `terminal.colorScheme` en `config.yaml` (y `lightColorScheme` si usa el modo claro o automático). Hay que cerrarlo y abrirlo.

Los demás terminales instalados aparecen en una lista desplegable con lo que admiten por sí mismos y dónde cambiarlo a mano (ver *Terminales detectados*).

---

## Paso 5 — Fondo

| Opción | WezTerm | Ghostty | Kitty |
|---|---|---|---|
| Imagen | `window_background_image` | `background-image` + `background-image-fit = cover` | `background_image` + `background_image_layout cscaled` |
| Brillo de la imagen | `window_background_image_hsb = { brightness = … }` | `background-image-opacity` | `background_tint` (= 1 − brillo) |
| Opacidad de la ventana | `window_background_opacity` | `background-opacity` | `background_opacity` |
| Desenfoque | `macos_window_background_blur` | `background-blur` | `background_blur` |
| Formatos de imagen | PNG, JPEG, GIF, WebP, BMP | PNG, JPEG | PNG |
| Versión mínima | — | imagen: 1.2.0 | desenfoque: 0.29.0 · `cscaled`: 0.29.1 (antes se usa `scaled`, que estira la imagen) |
| Recarga | sola | ⌘⇧, | sola (la app envía `SIGUSR1`) |

- La imagen se copia a `~/.config/oh-my-posh-setup/fondos/`, así el fondo sigue aunque se borre la original. Si el terminal no lee su formato (p. ej. HEIC, el de los fondos de macOS), se convierte con `sips`: a JPEG para WezTerm y Ghostty, a PNG para Kitty.
- La opacidad y el desenfoque solo se escriben si la opacidad es menor que 100 %.
- En Ghostty y Kitty, las opciones se quitan de donde estén y se escriben juntas al final, bajo `# ── Fondo (Oh My Posh Setup)`. En WezTerm se editan en su sitio, como el esquema.
- **Quitar fondo** borra esas opciones en los terminales marcados (también la opacidad).
- Avisa si WezTerm tiene `config.background` (capas), que reemplaza a `window_background_image`.
- Si la versión instalada no admite algo, la app no lo escribe y lo avisa antes (debajo de las casillas) y después (en el resultado). Si no puede leer la versión, lo escribe igual y avisa.
- Al abrir el paso se leen la imagen, el brillo, la opacidad y el desenfoque que ya tiene WezTerm.

---

## Terminales detectados

`Terminals.detect()` busca cada terminal conocido en `/Applications`, `~/Applications` y `/System/Applications` (y su comando en el PATH). La versión se lee de `<comando> --version` y, si no hay comando, de `CFBundleShortVersionString` de la app (WezTerm.app dice `0.1.0` ahí, por eso el comando va primero).

| Terminal | Colores | Imagen | Transparencia | La app lo configura |
|---|---|---|---|---|
| WezTerm, Ghostty, Kitty | sí | sí | sí | sí |
| Terminal | sí | no | sí | no: Ajustes › Perfiles |
| iTerm2 | sí | sí | sí | no: Ajustes › Profiles |
| Alacritty | sí | no | sí | no: `alacritty.toml` |
| Warp | con temas | con temas | sí | no: Settings › Appearance › Themes |
| Tabby | sí | no | sí | no: Ajustes › Appearance |
| Hyper | sí | con plugins | sí | no: `~/.hyper.js` |
| Rio | sí | sí | sí | no: `~/.config/rio/config.toml` |

Los pasos Colores y Fondo muestran los instalados que la app no configura en una lista desplegable con esa información.

---

Antes del primer cambio de cada ejecución se guarda una copia `<archivo>.backup_omp_AAAAMMDDhhmmss` de cada archivo de configuración.

---

## Archivos que usa la app

| Ruta | Contenido |
|---|---|
| `~/.config/oh-my-posh/themes/` | Catálogo de temas (`.omp.json`) |
| `~/.cache/oh-my-posh/previews/themes.html` | Copia de la página de temas, con los SVG |
| `~/.zshrc`, `~/.bash_profile`, `~/.config/fish/config.fish` | Configuración de cada shell que se modifica |
| `~/.wezterm.lua` (o `~/.config/wezterm/wezterm.lua`) | Esquema de colores, fuente y fondo de WezTerm |
| `~/.config/ghostty/config`, `~/.config/kitty/kitty.conf` | Colores y fondo de Ghostty y Kitty |
| `~/.cache/oh-my-posh/colorschemes.json` | Catálogo de esquemas de color |
| `~/.config/oh-my-posh-setup/fondos/` | Copia de las imágenes de fondo |
| `<archivo>.backup_omp_*` | Copias de seguridad automáticas |

---

## Icono

Lo dibuja `Tools/MakeIcon.swift` con **CoreGraphics**: el rectángulo redondeado de la retícula de iconos de macOS (824 px dentro de 1024, con sombra), una ventana de terminal con un prompt de tres segmentos *powerline* (carpeta, rama de git y verificación), el símbolo del prompt con cursor y líneas de salida. Para cambiarlo, se edita ese archivo y se ejecuta `./build.sh`.

---

## Compilar

Requisito: Command Line Tools de Xcode (`xcode-select --install`).

```bash
cd "~/Documents/Personalizacion Terminal en Mac/OhMyPoshSetup"
./build.sh
```

`build.sh` hace lo siguiente:

1. Compila `Sources/*.swift` dos veces con `swiftc -O -swift-version 5 -parse-as-library`, una por arquitectura (`x86_64-apple-macos13.0` y `arm64-apple-macos13.0`).
2. Las une en un binario universal con `lipo`.
3. Si `AppIcon.icns` no existe o `Tools/MakeIcon.swift` es más nuevo, compila y ejecuta `MakeIcon.swift`, genera los tamaños 16–1024 px con `sips` y los empaqueta con `iconutil` en `AppIcon.icns`.
4. Arma el bundle: `Contents/MacOS/OhMyPoshSetup`, `Contents/Info.plist`, `Contents/Resources/AppIcon.icns` si existe `AppIcon.icns` y `Contents/Resources/colorschemes.json`.
5. Lo firma de forma ad hoc con `codesign --force --deep --sign -`.

---

## Abrir en un paso concreto

`--step <paso>` abre la app directamente en ese paso (`requisitos`, `tema`, `aplicar`, `colores` o `fondo`):

```bash
"./Oh My Posh Setup.app/Contents/MacOS/OhMyPoshSetup" --step colores
```

Con `CFFIXED_USER_HOME=/tmp/omp-home` delante, la app usa ese HOME y no toca tu configuración real.

---

## Probar la lógica sin tocar tu configuración

La lógica del modelo se puede ejecutar fuera de la interfaz con un HOME temporal. `NSHomeDirectory()` respeta la variable `CFFIXED_USER_HOME`:

```bash
mkdir -p /tmp/omp-home && cp ~/.zshrc /tmp/omp-home/
swiftc -swift-version 5 -parse-as-library \
  Sources/Shell.swift Sources/SetupModel.swift prueba.swift -o /tmp/omp-test
CFFIXED_USER_HOME=/tmp/omp-home /tmp/omp-test
```

En `prueba.swift` se crea un `SetupModel`, se llama a `loadThemesIfNeeded()`, se espera a que `loadingThemes` sea `false` y luego se prueba `apply()`.

---

## Limitaciones conocidas

- **Firma ad hoc:** en otra Mac, Gatekeeper la bloquea la primera vez. Se permite en *Configuración del Sistema → Privacidad y seguridad → Abrir de todas formas*. Para distribuirla sin avisos hace falta un Developer ID de Apple y notarización.
- **Homebrew en Intel:** sin bottles, las fórmulas se compilan desde el código fuente y tardan. Por eso Oh My Posh y las fuentes se instalan como *casks*, y eza con Cargo.
- **Imágenes:** dependen del HTML de ohmyposh.dev. Si cambia la estructura de la página, la expresión regular de `extractSVGs` tendrá que ajustarse. El catálogo y la aplicación del tema siguen funcionando aunque no haya imágenes.
- **Fuente de la terminal:** la app pone la Nerd Font solo en WezTerm. En Tabby, Terminal.app y los demás hay que elegirla en sus preferencias.
- **Ghostty y Kitty:** los colores y el fondo se probaron con archivos de configuración de prueba (y versiones simuladas), no con los terminales instalados.
