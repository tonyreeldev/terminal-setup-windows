# Terminal Setup — Instalador WinUI 3

Instalador gráfico (WinUI 3 / Windows App SDK) que configura el terminal de Windows con Oh My Posh, JetBrainsMono Nerd Font, PSReadLine, Terminal-Icons y z.

### Descarga directa

- [⬇ **TerminalSetup-win-x64.exe**](https://github.com/tonyreeldev/terminal-setup-windows/releases/latest/download/TerminalSetup-win-x64.exe): la mayoría de PCs (Intel / AMD)
- [⬇ **TerminalSetup-win-arm64.exe**](https://github.com/tonyreeldev/terminal-setup-windows/releases/latest/download/TerminalSetup-win-arm64.exe): PCs ARM (Snapdragon / Copilot+ PC)
- [⬇ **OhMyPoshSetup-mac-universal.zip**](https://github.com/tonyreeldev/terminal-setup-windows/releases/latest/download/OhMyPoshSetup-mac-universal.zip): versión para **macOS** 13 o posterior (Intel y Apple Silicon). Descomprime, mueve la app a *Aplicaciones* y la primera vez permítela en *Configuración del Sistema → Privacidad y seguridad → Abrir igualmente*

Los enlaces descargan siempre la última versión ([notas de las versiones](https://github.com/tonyreeldev/terminal-setup-windows/releases)). Si no sabes cuál es tu equipo, míralo en *Configuración → Sistema → Información → Tipo de sistema*.

Descárgalo y ejecútalo: es un solo archivo (~90 MB), no hace falta descomprimir ni instalar nada más. La primera vez tarda unos segundos más en abrir porque extrae sus bibliotecas en `%TEMP%\.net\TerminalSetup`. Como el ejecutable no está firmado, Windows SmartScreen puede avisar la primera vez: **Más información → Ejecutar de todas formas**.

La versión anterior en Python (`instalar_terminal.pyw`) se mantiene en la carpeta raíz, pero la versión actual es la de `TerminalSetup/`.

| Selección de tema | Instalación |
|---|---|
| ![Pestaña Tema con preview del prompt](docs/tema.png) | ![Pestaña Instalación con el log](docs/instalacion.png) |

| Colores | Fondo |
|---|---|
| ![Pestaña Colores con el catálogo de esquemas y el preview](docs/colores.png) | ![Pestaña Fondo con imagen, brillo, opacidad y acrílico](docs/fondo.png) |

| Terminales |
|---|
| ![Pestaña Terminales con los terminales que se pueden instalar con winget](docs/terminales.png) |

### Versión para macOS

Código y documentación técnica: [`mac/OhMyPoshSetup`](mac/OhMyPoshSetup/README.md).

App nativa (SwiftUI) que hace lo mismo en la Mac con zsh, bash o fish: instala Oh My Posh, una Nerd Font y eza con Homebrew, muestra la galería de temas y aplica el tema. También cambia los colores del terminal (WezTerm, Ghostty, Kitty, Terminal y Tabby), pone un fondo con imagen, transparencia y desenfoque (WezTerm, Ghostty y Kitty) y puede instalar el terminal que quieras.

| Requisitos y terminales | Elegir tema |
|---|---|
| ![Paso Requisitos con la lista de terminales para instalar](docs/mac-requisitos.png) | ![Paso Elegir tema con la galería y la vista previa](docs/mac-tema.png) |

| Colores | Fondo |
|---|---|
| ![Paso Colores con el catálogo de esquemas y la vista previa](docs/mac-colores.png) | ![Paso Fondo con imagen, opacidad y desenfoque](docs/mac-fondo.png) |

---

## Requisitos

| Para | Requisito |
|------|-----------|
| Ejecutar | Windows 10 1809 o superior / Windows 11, x64 o ARM64 |
| Ejecutar | winget (App Installer) — Microsoft Store → "App Installer" |
| Compilar | .NET 9 SDK (`winget install Microsoft.DotNet.SDK.9`) |

No hace falta instalar Python, .NET ni el Windows App SDK para **ejecutar**: la [versión publicada](https://github.com/tonyreeldev/terminal-setup-windows/releases/latest) es autocontenida.

---

## Compilar y publicar

```powershell
cd TerminalSetup
dotnet build   -c Debug   -p:Platform=x64                       # desarrollo
dotnet publish -c Release -r win-x64 -p:Platform=x64 -o publish  # un solo TerminalSetup.exe (~90 MB)
```

Para ARM64: `-r win-arm64 -p:Platform=ARM64`.

`publish/TerminalSetup.exe` es un solo archivo comprimido y autocontenido (`PublishSingleFile` en el `.csproj`): se copia a otro equipo y se ejecuta. El `.pdb` que aparece al lado solo sirve para depurar.

---

## Uso

1. Ejecuta `TerminalSetup.exe`. **No pide permisos de administrador al inicio**: corre como tu usuario, y solo si winget necesita instalar algo para todo el equipo (p. ej. PowerShell 7) aparece la ventana UAC.
2. Los 7 pasos se ejecutan automáticamente; el progreso se ve en el panel izquierdo y el detalle en la pestaña **Instalación**.
3. Al terminar se abre la pestaña **Tema** para elegir el prompt.
4. En la pestaña **Colores** se elige, aparte, el esquema de colores de Windows Terminal y WezTerm.
5. En la pestaña **Fondo** se pone una imagen de fondo, la opacidad de la ventana y el acrílico en Windows Terminal y WezTerm.
6. En la pestaña **Terminales** (opcional) se instala, con winget, el terminal que quieras: Windows Terminal, WezTerm, Alacritty, Tabby, Warp, Hyper, ConEmu o Rio.

Opcional: `TerminalSetup.exe --theme <nombre>` abre la pestaña Tema directamente en ese tema, y `--tab colores`, `--tab fondo` o `--tab terminales` abre esa pestaña al terminar la instalación.

### Panel izquierdo — Pasos

Winget, PowerShell 7, Windows Terminal, Oh My Posh, Nerd Font, Módulos PS y Tema.

| Indicador | Significado |
|-----------|------------|
| `○` | Pendiente |
| anillo de progreso | En curso |
| `✓` | Completado (verificado tras instalar) |
| `✗` | Error |

### Pestaña Instalación

| Prefijo | Color | Significado |
|---------|-------|-------------|
| `[OK]` | verde | Paso exitoso |
| `>>` | azul | Acción en curso |
| `[--]` | gris | Ya instalado, se omite |
| `[!]` | amarillo | Advertencia |
| `[X]` | rojo | Error |

El texto del log se puede seleccionar y copiar. Las rutas se muestran abreviadas (`%LOCALAPPDATA%\...`, `%USERPROFILE%\...`).

### Pestaña Tema

| Control | Acción |
|---------|--------|
| Anterior / Siguiente | Tema anterior / siguiente (circular) |
| −10 / +10 | Saltar 10 temas |
| Buscar tema... | Busca por nombre con sugerencias; Enter salta al tema |
| Usar este tema | Escribe el perfil con el tema |
| Desactivar OMP | Quita Oh My Posh; mantiene iconos, PSReadLine y aliases |
| Restaurar default | Perfil mínimo sin Oh My Posh ni iconos |
| Ver en web / click en el preview | Abre el tema en `ohmyposh.dev` |

El preview se genera en local con `oh-my-posh print primary` y se pinta con sus colores ANSI y la Nerd Font, así que no necesita internet. Si el prompt tiene una parte derecha que no cabe en el ancho del preview, Oh My Posh la oculta, igual que en un terminal así de estrecho; al redimensionar la ventana se regenera.

Al abrir el instalador de nuevo, la pestaña Tema empieza en el tema que ya usa tu perfil.

### Pestaña Colores

El tema de Oh My Posh (pestaña Tema) es el prompt y va en el perfil de PowerShell. El **esquema de colores** es otra cosa: es de la ventana del terminal (fondo, texto, cursor y los 16 colores ANSI) y se configura en cada terminal. Esta pestaña lo cambia en **Windows Terminal** y en **WezTerm**.

| Control | Acción |
|---------|--------|
| Anterior / Siguiente, −10 / +10 | Recorre los esquemas |
| Todos / Oscuros / Claros | Filtra por la luminosidad del fondo |
| Buscar esquema... | Busca por nombre con sugerencias |
| Aplicar en: Windows Terminal / WezTerm | Dónde se aplica, con la versión instalada (se desactiva el que no esté instalado) |
| Usar estos colores | Escribe el esquema en los terminales marcados |
| Colores por defecto | Quita el esquema: cada terminal vuelve a sus colores de fábrica |
| Ver en web | Abre el esquema en `wezterm.org/colorschemes` |

El preview pinta el prompt del tema elegido en la pestaña Tema con la paleta del esquema, junto con una salida de ejemplo y los 16 colores, para ver cómo quedan juntos.

**De dónde salen los esquemas:** del catálogo de WezTerm (~1000 esquemas, los mismos nombres que acepta `config.color_scheme`). Se descarga de `raw.githubusercontent.com/wezterm/wezterm/main/docs/colorschemes/data.json` y se guarda en `%LOCALAPPDATA%\TerminalSetup\colorschemes.json` (se renueva cada 30 días). Sin conexión se usa la caché o la copia incluida en la app (`TerminalSetup/Assets/colorschemes.json`).

**Qué escribe:**

| Terminal | Cambio |
|----------|--------|
| Windows Terminal | Agrega el esquema a `schemes` y pone `profiles.defaults.colorScheme` en `settings.json` (estable y Preview). Avisa si algún perfil tiene su propio `colorScheme`, porque ese no cambia |
| WezTerm | Pone `config.color_scheme = '...'` en `~/.wezterm.lua` (o `$WEZTERM_CONFIG_FILE`, o `~/.config/wezterm/wezterm.lua`). Si ya hay una línea `color_scheme` la reemplaza; si no, la agrega antes del `return config`. Si no hay configuración, crea una con el esquema y la Nerd Font |

Antes del primer cambio de cada ejecución se guarda una copia `*.backup-AAAAMMDD-HHMMSS` junto al archivo. Los dos terminales recargan su configuración solos: las ventanas abiertas cambian al momento. **Excepción:** si WezTerm estaba abierto antes de que existiera su configuración, no la vigila; la app lo avisa y hay que pulsar **Ctrl+Shift+R** en WezTerm (o cerrarlo y abrirlo).

Debajo de las casillas, una lista desplegable muestra los **demás terminales instalados** (consola de Windows, Alacritty, Tabby, Warp, Hyper, ConEmu, Rio) con lo que admite cada uno y dónde cambiarlo a mano.

### Pestaña Fondo

| Control | Acción |
|---------|--------|
| Elegir imagen... / Sin imagen | Imagen de fondo (PNG, JPEG, GIF o BMP) |
| Brillo de la imagen | Oscurece la imagen para que el texto se lea |
| Opacidad de la ventana | Por debajo de 100 % se ve el escritorio detrás |
| Desenfoque acrílico | Efecto acrílico de Windows detrás de la ventana |
| Aplicar en: Windows Terminal / WezTerm | Dónde se aplica, con la versión instalada |
| Aplicar fondo / Quitar fondo | Escribe o quita esas opciones |

El preview pinta la imagen con su brillo y la ventana con su opacidad sobre un escritorio de ejemplo, con los colores del esquema elegido en la pestaña Colores y el prompt del tema (el acrílico no se ve en el preview). Al abrir la pestaña se cargan los valores que ya tiene WezTerm (o, si no, Windows Terminal).

**Qué escribe:**

| Opción | Windows Terminal (`profiles.defaults`) | WezTerm |
|---|---|---|
| Imagen | `backgroundImage` + `backgroundImageStretchMode: "uniformToFill"` | `config.window_background_image` |
| Brillo | `backgroundImageOpacity` | `config.window_background_image_hsb = { brightness = … }` |
| Opacidad | `opacity` (0–100) | `config.window_background_opacity` |
| Acrílico | `useAcrylic: true` | `config.win32_system_backdrop = 'Acrylic'` |

- La imagen se copia a `%LOCALAPPDATA%\TerminalSetup\fondos\`, así el fondo sigue aunque se borre la original.
- La opacidad y el acrílico solo se escriben si la opacidad es menor que 100 %.
- En WezTerm cada opción se edita en su sitio (también si ocupa varias líneas); si no existe, se agrega antes del `return config`.
- **Quitar fondo** borra esas cinco opciones de Windows Terminal y las cuatro de WezTerm.
- Avisa si algún perfil de Windows Terminal tiene su propio fondo u opacidad (ese no cambia) y si WezTerm usa `config.background` (capas), que reemplaza a `window_background_image`.

### Pestaña Terminales

Opcional. Lista los terminales que se pueden instalar con winget, si ya están instalados y su versión. Cada uno tiene su propio botón **Instalar**: solo se instala el que pulses. Los botones se activan cuando termina la instalación inicial.

| Terminal | Paquete de winget | ¿Lo configura la app? |
|---|---|---|
| Windows Terminal | `Microsoft.WindowsTerminal` | Sí |
| WezTerm | `wez.wezterm` | Sí |
| Alacritty | `Alacritty.Alacritty` | No |
| Tabby | `Eugeny.Tabby` | No |
| Warp | `Warp.Warp` | No |
| Hyper | `Vercel.Hyper` | No |
| ConEmu | `Maximus5.ConEmu` | No |
| Rio | `raphamorim.rio` | No |

Si falta Windows Terminal o WezTerm, en las pestañas Colores y Fondo aparece también un botón **Instalar** junto a su casilla. Al terminar, la casilla se marca sola (Windows Terminal solo cuando ya existe su `settings.json`, es decir, después de abrirlo una vez).

**Versiones:** la app detecta la versión de cada terminal (Windows Terminal con `Get-AppxPackage`, WezTerm con `wezterm --version`, los demás por las propiedades del `.exe`) y avisa antes de aplicar:

| Caso | Qué hace |
|---|---|
| Windows 10, opacidad < 100 % sin acrílico | Activa el acrílico (en Windows 10 la transparencia de Windows Terminal solo funciona con acrílico) |
| Windows Terminal anterior a 1.12, opacidad < 100 % sin acrílico | Activa el acrílico |
| WezTerm anterior a 20230712 con acrílico | Aplica solo la opacidad |
| Acrílico con opacidad 100 % en WezTerm | No lo escribe: no se vería |

---

## Lo que instala

| Componente | Cómo |
|-----------|------|
| PowerShell 7 | winget (`Microsoft.PowerShell`) |
| Windows Terminal | winget (`Microsoft.WindowsTerminal`) |
| Oh My Posh | winget (`JanDeDobbeleer.OhMyPosh`, por usuario); si falla, script oficial de ohmyposh.dev |
| JetBrainsMono Nerd Font 3.2.1 | Descarga de GitHub; se instala **para el usuario** (todos los estilos) en `%LOCALAPPDATA%\Microsoft\Windows\Fonts` y se registra en HKCU |
| PSReadLine, Terminal-Icons, z | PSGallery, `-Scope CurrentUser`, **en PowerShell 5.1 y en PowerShell 7** (cada versión tiene su propia carpeta de módulos) |

winget se intenta primero con `--scope user`; si el paquete no lo admite, se instala para el equipo.

### Fuente en Windows Terminal

Se escribe `profiles.defaults.font.face = "JetBrainsMono Nerd Font"` en el `settings.json` de Windows Terminal (estable y Preview), conservando el resto de opciones de fuente. Antes se guarda una copia `settings.json.backup-AAAAMMDD-HHMMSS`, porque al reescribir el JSON se pierden los comentarios. Si Windows Terminal nunca se ha abierto, el archivo aún no existe: ábrelo una vez y vuelve a ejecutar el instalador.

---

## Perfiles

Se escriben en los dos perfiles (la carpeta Documentos se resuelve aunque esté redirigida a OneDrive):

| PowerShell | Ruta |
|-----------|------|
| PS 5.1 | `Documentos\WindowsPowerShell\Microsoft.PowerShell_profile.ps1` |
| PS 7 | `Documentos\PowerShell\Microsoft.PowerShell_profile.ps1` |

Si ya existía un perfil que no generó este instalador, se guarda antes una copia junto al original: `Microsoft.PowerShell_profile.backup-AAAAMMDD-HHMMSS.ps1`.

Los perfiles se guardan en UTF-8 con BOM para que PowerShell 5.1 lea bien rutas con tildes o ñ.

### Contenido generado (modo "Usar este tema")

```powershell
# SILENCIAR MENSAJES MOLESTOS
$ProgressPreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
$VerbosePreference = 'SilentlyContinue'
$DebugPreference = 'SilentlyContinue'
$InformationPreference = 'SilentlyContinue'

# --- Oh My Posh ---
$ompExe = "$env:LOCALAPPDATA\...\oh-my-posh.exe"
if (-not (Test-Path $ompExe)) { $ompExe = (Get-Command oh-my-posh -ErrorAction SilentlyContinue).Source }
if ($ompExe) { & $ompExe init pwsh --config "$env:LOCALAPPDATA\...\tema.omp.json" | Invoke-Expression }

# --- PSReadLine (PowerShell ya lo carga; en 5.1 puede ser la 2.0 del sistema) ---
$psrl = Get-Module PSReadLine
if (-not $psrl) { $psrl = Import-Module PSReadLine -PassThru -ErrorAction SilentlyContinue }
if ($psrl) {
    if ($psrl.Version -ge [version]'2.2.0') {
        Set-PSReadLineOption -PredictionSource History -PredictionViewStyle ListView -ErrorAction SilentlyContinue
    }
    Set-PSReadLineOption -BellStyle None
    Set-PSReadLineKeyHandler -Key Tab       -Function MenuComplete
    Set-PSReadLineKeyHandler -Key UpArrow   -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
}
Remove-Variable psrl

# --- Terminal-Icons y z: se cargan cuando el prompt ya está visible ---
$null = Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -Action {
    Import-Module Terminal-Icons -Global -ErrorAction SilentlyContinue
    Import-Module z -Global -ErrorAction SilentlyContinue
}

# --- Aliases ---
Set-Alias -Name ll -Value Get-ChildItem
Set-Alias -Name la -Value Get-ChildItem
function lsl   { Get-ChildItem -Force | Format-Table -AutoSize }
function which { param($cmd) (Get-Command $cmd -ErrorAction SilentlyContinue).Source }

# LIMPIAR PANTALLA AL INICIAR
Clear-Host
```

"Desactivar OMP" genera lo mismo sin el bloque de Oh My Posh; "Restaurar default" quita también Terminal-Icons.

El perfil no usa `Get-Module -ListAvailable` (recorre todas las carpetas de módulos en cada arranque, ~0,5 s por llamada) y carga Terminal-Icons (~1,5 s) y z con el evento `PowerShell.OnIdle`, cuando el prompt ya está en pantalla. Así el perfil pasa de ~3 s a ~1 s. Si escribes `ls` en el primer segundo, puede salir sin iconos esa vez.

| Comando | Equivalente |
|---------|------------|
| `ll`, `la` | `Get-ChildItem` |
| `lsl` | `Get-ChildItem -Force` en tabla |
| `which comando` | Ruta del ejecutable |
| `z carpeta` | Saltar a una carpeta frecuente |

---

## Solución de problemas

**Los iconos del prompt se ven como cuadros.** Windows Terminal no usa la Nerd Font: *Configuración → Perfiles → Valores predeterminados → Apariencia → Fuente → JetBrainsMono Nerd Font*. Si el preview del instalador también muestra cuadros justo después de instalar la fuente, cierra y abre el instalador.

**El preview no aparece.** Necesita Oh My Posh. Si ese paso terminó con `✗`, instálalo con `winget install JanDeDobbeleer.OhMyPosh` y vuelve a abrir el instalador.

**Un módulo aparece con error.** El log indica en qué versión de PowerShell falló y por qué (normalmente falta de conexión con PSGallery). Vuelve a ejecutar el instalador.

**Error de winget.** Instala App Installer: <https://aka.ms/getwinget>

---

## Estructura

```
Personalizar Terminal Windows/
├── README.md
├── GUIA_DE_USO.md
├── instalar_terminal.pyw         # versión anterior (Python/Tkinter)
├── docs/                         # capturas de pantalla
└── TerminalSetup/                # versión WinUI 3
    ├── TerminalSetup.csproj      # net9.0, Windows App SDK, sin empaquetar, autocontenido
    ├── app.manifest              # asInvoker, PerMonitorV2
    ├── App.xaml(.cs)
    ├── MainWindow.xaml(.cs)      # interfaz, pasos de instalación y preview
    ├── MainWindow.Colors.cs      # pestaña Colores
    ├── MainWindow.Background.cs  # pestaña Fondo y detección de terminales
    ├── Background.cs             # fondo en Windows Terminal y WezTerm; edición de .wezterm.lua (WezLua)
    ├── Terminals.cs              # terminales conocidos: instalación, versión y qué admite cada uno
    ├── Setup.cs                  # detección, fuente, settings.json de WT, módulos, perfiles
    ├── Colors.cs                 # catálogo de esquemas, aplicar en Windows Terminal y WezTerm
    ├── Ansi.cs                   # intérprete de colores ANSI para el preview
    ├── Assets/colorschemes.json  # copia del catálogo de esquemas de WezTerm (sin conexión)
    └── Shell.cs                  # procesos, PowerShell, PATH
```
