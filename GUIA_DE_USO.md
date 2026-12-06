# 🚀 Guía de Uso: Terminal Personalizado

¡Tu terminal de Windows ahora es una herramienta de productividad avanzada! Esta guía te explica cómo aprovechar todas las funciones que se han instalado y configurado.

---

## 🛠️ Nuevos Comandos (Aliases y Funciones)

Hemos añadido varios atajos para que escribir comandos sea más rápido:

| Comando | Acción | Descripción |
|:--- |:--- |:--- |
| `ll` | `Get-ChildItem` | Lista archivos en formato corto (como en Linux). |
| `la` | `Get-ChildItem` | Alias rápido para listar el contenido actual. |
| `lsl` | `ls -Force` | Lista **todos** los archivos (incluyendo ocultos) en una tabla organizada con iconos. |
| `which <comando>` | `Get-Command` | Te dice la ruta exacta de dónde está instalado un programa (ej: `which python`). |
| `z <carpeta>` | Navegación rápida | Salta directamente a carpetas que visitas frecuentemente sin escribir toda la ruta. |
| `cls` | `Clear-Host` | Limpia la pantalla (estándar en Windows). |

---

## 🧠 Navegación Inteligente

### 1. Sugerencias del historial (PSReadLine)
A medida que escribes, verás debajo una lista de sugerencias sacadas de los comandos que ya usaste:
*   **Flecha Arriba/Abajo** dentro de la lista: elige una sugerencia.
*   **F2**: Cambia entre vista de lista y vista en línea (texto gris).
*   En vista en línea, **Flecha Derecha (→)** acepta la sugerencia completa y **Ctrl + Flecha Derecha** palabra por palabra.

### 2. Búsqueda en el Historial
Si escribes el inicio de un comando y pulsas las flechas:
*   **Flecha Arriba (↑)**: Busca hacia atrás en el historial comandos que empiecen igual.
*   **Flecha Abajo (↓)**: Busca hacia adelante.

---

## 🎨 Personalización Visual

### Iconos en la Terminal
Gracias al módulo `Terminal-Icons`, cuando uses `ls`, `ll` o `lsl`, verás iconos específicos para carpetas (`Documents`, `Downloads`) y tipos de archivos (`.py`, `.md`, `.exe`).

### Cambiar el Tema (Oh My Posh)
Si quieres probar un diseño diferente:
1.  Ejecuta de nuevo el instalador: `TerminalSetup.exe`.
2.  Ve a la pestaña **Tema**.
3.  Navega por los más de 120 temas con **Anterior/Siguiente** o escribe en **Buscar tema...**.
4.  Haz clic en **Usar este tema** y abre una nueva terminal.

### Cambiar los Colores del Terminal (pestaña Colores)
El tema de Oh My Posh cambia el **prompt**. Los **colores** son otra cosa: el fondo, el texto, el cursor y los 16 colores que usan los programas (rojo para errores, verde para lo correcto, etc.). Se eligen por separado, y puedes combinar cualquier tema con cualquier esquema de colores.

1.  Ejecuta el instalador y ve a la pestaña **Colores**.
2.  Recorre los más de 1000 esquemas con **Anterior/Siguiente** (o **−10/+10**), filtra por **Oscuros** o **Claros**, o escribe un nombre en **Buscar esquema...** (por ejemplo `Catppuccin`, `Tokyo Night`, `Dracula`, `Gruvbox` o `Nord`).
3.  El recuadro de vista previa muestra tu prompt (el tema elegido en la pestaña **Tema**) con los colores del esquema, una salida de ejemplo y la paleta completa.
4.  En **Aplicar en:** marca dónde lo quieres: **Windows Terminal**, **WezTerm** o los dos.
5.  Haz clic en **Usar estos colores**.

A diferencia del tema, **no hace falta abrir una terminal nueva**: Windows Terminal y WezTerm cambian de colores al momento, también en las ventanas que ya tienes abiertas.

*   **Colores por defecto**: quita el esquema y cada terminal vuelve a sus colores de fábrica.
*   **Ver en web**: abre el esquema en la galería de WezTerm.
*   Antes del primer cambio se guarda una copia de la configuración del terminal (`settings.json.backup-...` o `.wezterm.lua.backup-...`), junto al archivo original.

---

## ⌨️ Atajos de Teclado Esenciales

| Tecla | Función |
|:--- |:--- |
| **Tab** | Muestra un menú visual de archivos/carpetas para elegir (puedes moverte con las flechas). |
| **Ctrl + L** | Limpia la pantalla rápidamente. |
| **Ctrl + C** | Cancela el comando actual. |

---

## 🔍 Solución de Problemas

### "¿Por qué los iconos se ven como cuadros?"
Asegúrate de que Windows Terminal esté usando la fuente correcta:
1.  Abre **Configuración** en Windows Terminal (`Ctrl + ,`).
2.  Ve a **Perfiles -> Valores predeterminados -> Apariencia**.
3.  En **Fuente**, selecciona: `JetBrainsMono Nerd Font`.

### "No veo los cambios en la terminal actual"
Los perfiles de PowerShell solo se cargan al iniciar. **Cierra la terminal y ábrela de nuevo** para aplicar cualquier cambio de tema o alias. (Los cambios de la pestaña **Colores** sí se ven al momento.)

### "Apliqué un esquema de colores pero una pestaña sigue igual"
*   **Windows Terminal**: ese perfil tiene su propio esquema de colores, que manda sobre el general. El instalador te avisa cuando pasa. Para quitarlo: **Configuración** (`Ctrl + ,`) → el perfil → **Apariencia** → **Combinación de colores** y elige el mismo esquema, o deja la del valor predeterminado.
*   **WezTerm**: si tu `.wezterm.lua` tiene un bloque `config.colors = { ... }`, esos colores se aplican encima del esquema. El instalador también te avisa en este caso.

### "Los iconos de `ls` no aparecen nada más abrir la terminal"
Para que la terminal abra más rápido, los iconos (Terminal-Icons) y `z` se cargan justo después de que aparece el prompt. Si escribes `ls` en el primer segundo, puede salir sin iconos esa vez; a partir de ahí salen siempre.

---

*Guía generada para la configuración personalizada de Terminal Windows.*
