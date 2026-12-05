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
Los perfiles de PowerShell solo se cargan al iniciar. **Cierra la terminal y ábrela de nuevo** para aplicar cualquier cambio de tema o alias.

---

*Guía generada para la configuración personalizada de Terminal Windows.*
