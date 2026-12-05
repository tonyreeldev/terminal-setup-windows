# Terminal Setup — Instalador WinUI 3

Instalador gráfico (WinUI 3 / Windows App SDK) que configura el terminal de Windows con Oh My Posh, JetBrainsMono Nerd Font, PSReadLine, Terminal-Icons y z.

### [⬇ Descargar la última versión](https://github.com/tonyreeldev/terminal-setup-windows/releases/latest)

Descarga `TerminalSetup-win-x64.zip` (PCs Intel/AMD) o `TerminalSetup-win-arm64.zip` (PCs ARM, como Snapdragon), descomprímelo y ejecuta `TerminalSetup\TerminalSetup.exe`. No hace falta instalar nada más. Como el ejecutable no está firmado, Windows SmartScreen puede avisar la primera vez: **Más información → Ejecutar de todas formas**.

La versión anterior en Python (`instalar_terminal.pyw`) se mantiene en la carpeta raíz, pero la versión actual es la de `TerminalSetup/`.

| Selección de tema | Instalación |
|---|---|
| ![Pestaña Tema con preview del prompt](docs/tema.png) | ![Pestaña Instalación con el log](docs/instalacion.png) |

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
dotnet publish -c Release -r win-x64 -p:Platform=x64 -o publish  # carpeta distribuible (~230 MB)
```

Para ARM64: `-r win-arm64 -p:Platform=ARM64`.

La carpeta `publish/` se copia tal cual a otro equipo y se ejecuta `TerminalSetup.exe`.

---

## Uso

1. Ejecuta `TerminalSetup.exe`. **No pide permisos de administrador al inicio**: corre como tu usuario, y solo si winget necesita instalar algo para todo el equipo (p. ej. PowerShell 7) aparece la ventana UAC.
2. Los 7 pasos se ejecutan automáticamente; el progreso se ve en el panel izquierdo y el detalle en la pestaña **Instalación**.
3. Al terminar se abre la pestaña **Tema** para elegir el prompt.

Opcional: `TerminalSetup.exe --theme <nombre>` abre la pestaña Tema directamente en ese tema.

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

# --- Terminal-Icons ---
if (Get-Module -ListAvailable -Name Terminal-Icons) {
    Import-Module Terminal-Icons -ErrorAction SilentlyContinue
}

# --- PSReadLine ---
if (Get-Module -ListAvailable -Name PSReadLine) {
    Import-Module PSReadLine -ErrorAction SilentlyContinue
    if ((Get-Module PSReadLine).Version -ge [version]'2.2.0') {
        Set-PSReadLineOption -PredictionSource History
        Set-PSReadLineOption -PredictionViewStyle ListView
    }
    Set-PSReadLineKeyHandler -Key Tab       -Function MenuComplete
    Set-PSReadLineKeyHandler -Key UpArrow   -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
    Set-PSReadLineOption -BellStyle None
}

# --- z ---
if (Get-Module -ListAvailable -Name z) { Import-Module z -ErrorAction SilentlyContinue }

# --- Aliases ---
Set-Alias -Name ll -Value Get-ChildItem
Set-Alias -Name la -Value Get-ChildItem
function lsl   { Get-ChildItem -Force | Format-Table -AutoSize }
function which { param($cmd) (Get-Command $cmd -ErrorAction SilentlyContinue).Source }

# LIMPIAR PANTALLA AL INICIAR
Clear-Host
```

"Desactivar OMP" genera lo mismo sin el bloque de Oh My Posh; "Restaurar default" quita también Terminal-Icons.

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
    ├── Setup.cs                  # detección, fuente, settings.json de WT, módulos, perfiles
    ├── Ansi.cs                   # intérprete de colores ANSI para el preview
    └── Shell.cs                  # procesos, PowerShell, PATH
```
