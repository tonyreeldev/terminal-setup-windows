import tkinter as tk
from tkinter import ttk, scrolledtext, messagebox
from tkinter import font as tkfont
import subprocess
import threading
import sys
import os
import ctypes
import urllib.request
import zipfile
import shutil
import re
import io
import time
from datetime import datetime
from pathlib import Path

# ============================================================
#  AUTO-ELEVACION
# ============================================================
def is_admin():
    try:
        return ctypes.windll.shell32.IsUserAnAdmin()
    except:
        return False

def elevate():
    if not is_admin():
        ctypes.windll.shell32.ShellExecuteW(
            None, "runas", sys.executable,
            '"' + os.path.abspath(sys.argv[0]) + '"',
            None, 1
        )
        sys.exit(0)

# ============================================================
#  PREVIEW ANSI (render local con oh-my-posh print)
# ============================================================
_ANSI16 = [
    "#0c0c0c","#c50f1f","#13a10e","#c19c00","#0037da","#881798","#3a96dd","#cccccc",
    "#767676","#e74856","#16c60c","#f9f1a5","#3b78ff","#b4009e","#61d6d6","#f2f2f2",
]

def _ansi256(n):
    if n < 16:
        return _ANSI16[n]
    if n < 232:
        n -= 16
        v = [0, 95, 135, 175, 215, 255]
        return "#%02x%02x%02x" % (v[n // 36], v[(n // 6) % 6], v[n % 6])
    g = 8 + (n - 232) * 10
    return "#%02x%02x%02x" % (g, g, g)

def parse_ansi(text):
    """Convierte la salida ANSI del prompt en [(texto, fg, bg, bold, rev)].
    fg/bg ya vienen intercambiados si rev; None = color por defecto
    (con rev, un fg None es el fondo del terminal y un bg None el texto)."""
    # OSC (titulo de ventana), guardar/restaurar cursor y otras secuencias no-SGR
    text = re.sub(r'\x1b\][^\x07\x1b]*(\x07|\x1b\\)', '', text)
    text = re.sub(r'\x1b[78=>]', '', text)
    text = re.sub(r'\x1b\[[0-9;?]*[A-Za-ln-z]', '', text)
    text = text.replace("\r", "").replace("\x07", "").replace("⠀", " ")

    out = []
    fg = bg = None
    bold = rev = False
    pos = 0
    for m in re.finditer(r'\x1b\[([0-9;]*)m', text):
        if m.start() > pos:
            s = text[pos:m.start()]
            f, b = (bg, fg) if rev else (fg, bg)
            out.append((s, f, b, bold, rev))
        pos = m.end()
        codes = [int(c) if c else 0 for c in m.group(1).split(";")]
        i = 0
        while i < len(codes):
            c = codes[i]
            if c == 0:
                fg = bg = None; bold = rev = False
            elif c == 1: bold = True
            elif c == 22: bold = False
            elif c == 7: rev = True
            elif c == 27: rev = False
            elif c == 39: fg = None
            elif c == 49: bg = None
            elif 30 <= c <= 37: fg = _ANSI16[c - 30]
            elif 90 <= c <= 97: fg = _ANSI16[c - 90 + 8]
            elif 40 <= c <= 47: bg = _ANSI16[c - 40]
            elif 100 <= c <= 107: bg = _ANSI16[c - 100 + 8]
            elif c in (38, 48) and i + 1 < len(codes):
                col = None
                if codes[i+1] == 2 and i + 4 < len(codes):
                    col = "#%02x%02x%02x" % tuple(max(0, min(255, v)) for v in codes[i+2:i+5])
                    i += 4
                elif codes[i+1] == 5 and i + 2 < len(codes):
                    col = _ansi256(codes[i+2])
                    i += 2
                if c == 38: fg = col
                else:       bg = col
            i += 1
    if pos < len(text):
        f, b = (bg, fg) if rev else (fg, bg)
        out.append((text[pos:], f, b, bold, rev))
    return out

# ============================================================
#  COLORES
# ============================================================
BG      = "#1e1e2e"
BG2     = "#181825"
BG3     = "#313244"
ACCENT  = "#cba6f7"
GREEN   = "#a6e3a1"
YELLOW  = "#f9e2af"
RED     = "#f38ba8"
BLUE    = "#89b4fa"
TEXT    = "#cdd6f4"
SUBTEXT = "#a6adc8"
FONT    = ("Segoe UI", 10)
FONTB   = ("Segoe UI", 10, "bold")
FONTM   = ("Consolas", 9)

# ============================================================
#  UTILIDADES
# ============================================================
def run(cmd):
    try:
        r = subprocess.run(cmd, shell=True, capture_output=True,
                           text=True, encoding="utf-8", errors="ignore", timeout=120)
        return r.returncode == 0, r.stdout + r.stderr
    except Exception as e:
        return False, str(e)

def run_powershell(script, timeout=60):
    try:
        cmd = ['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', script]
        r = subprocess.run(cmd, capture_output=True, text=True, encoding='utf-8', errors='ignore', timeout=timeout)
        return r.returncode == 0, r.stdout.strip(), r.stderr.strip()
    except Exception as e:
        return False, "", str(e)

def ps_quote(s):
    return "'" + str(s).replace("'", "''") + "'"

def replace_ci(text, old, new):
    if not old:
        return text
    return re.sub(re.escape(old), lambda m: new, text, flags=re.IGNORECASE)

_PROFILE_PATHS = None

def profile_paths():
    # Rutas reales de los perfiles (respeta Documentos redirigido a OneDrive)
    global _PROFILE_PATHS
    if _PROFILE_PATHS:
        return _PROFILE_PATHS
    ps5 = None
    ok, out, _ = run_powershell("$PROFILE.CurrentUserCurrentHost", timeout=20)
    if ok and out.strip():
        ps5 = Path(out.strip().splitlines()[-1])
    else:
        ok, out, _ = run_powershell("[Environment]::GetFolderPath('MyDocuments')", timeout=20)
        docs = Path(out.strip().splitlines()[-1]) if ok and out.strip() else Path.home() / "Documents"
        ps5 = docs / "WindowsPowerShell/Microsoft.PowerShell_profile.ps1"
    ps7 = ps5.parent.parent / "PowerShell/Microsoft.PowerShell_profile.ps1"
    _PROFILE_PATHS = [ps5, ps7]
    return _PROFILE_PATHS

def strip_ansi(t):
    return re.sub(r'\x1b\[[0-9;]*[mGKHF]|\x1b\][^\x07]*\x07|\x1b[=>]|\x07|\x08|\r', '', t)

def find_omp():
    paths = [
        Path(os.environ.get("LOCALAPPDATA","")) / "Microsoft/WindowsApps/oh-my-posh.exe",
        Path(os.environ.get("PROGRAMFILES","")) / "oh-my-posh/bin/oh-my-posh.exe",
        Path(os.environ.get("LOCALAPPDATA","")) / "Programs/oh-my-posh/oh-my-posh.exe",
        Path(os.environ.get("LOCALAPPDATA","")) / "Programs/oh-my-posh/bin/oh-my-posh.exe",
    ]
    for p in paths:
        if p.exists():
            return str(p)
    ok, out = run("where oh-my-posh")
    if ok and out.strip():
        return out.strip().splitlines()[0]
    return None

def find_themes():
    ev = os.environ.get("POSH_THEMES_PATH","")
    if ev and Path(ev).exists():
        return ev
    omp = find_omp()
    if omp:
        c = Path(omp).parent / "themes"
        if c.exists():
            return str(c)
    for p in [
        Path(os.environ.get("LOCALAPPDATA","")) / "Programs/oh-my-posh/themes",
        Path(os.environ.get("LOCALAPPDATA","")) / "oh-my-posh/themes",
        Path(os.environ.get("PROGRAMFILES","")) / "oh-my-posh/themes",
    ]:
        if p.exists():
            return str(p)
    hit = next(Path(os.environ.get("LOCALAPPDATA","")).rglob("jandedobbeleer.omp.json"), None)
    if hit:
        return str(hit.parent)
    return None

# ============================================================
#  APLICACION
# ============================================================
class App:
    def __init__(self, root):
        self.root       = root
        self.omp_exe    = None
        self.themes_dir = None
        self.theme_list = []
        self.idx        = 0
        self.done       = False
        self._cache     = {}
        self._req       = 0

        self.root.title("Terminal Setup")
        self.root.geometry("860x640")
        self.root.resizable(False, False)
        self.root.configure(bg=BG)
        self.root.protocol("WM_DELETE_WINDOW", self._close)

        self._ui()
        self.root.after(400, lambda: threading.Thread(
            target=self._run_all, daemon=True).start())

    def _ui(self):
        h = tk.Frame(self.root, bg=ACCENT, height=52)
        h.pack(fill="x")
        h.pack_propagate(False)
        tk.Label(h, text="  Terminal Setup - Windows + PowerShell",
                 font=("Segoe UI",13,"bold"), bg=ACCENT, fg=BG2).pack(side="left", pady=10)

        body = tk.Frame(self.root, bg=BG)
        body.pack(fill="both", expand=True)

        left = tk.Frame(body, bg=BG2, width=200)
        left.pack(side="left", fill="y")
        left.pack_propagate(False)
        tk.Label(left, text="Pasos", font=FONTB, bg=BG2, fg=SUBTEXT).pack(
            pady=(16,8), padx=16, anchor="w")

        self.pasos = [
            "Winget","PowerShell 7",
            "Windows Terminal","Oh My Posh",
            "Nerd Font","Modulos PS","Tema"
        ]
        self.paso_lbl = []
        for p in self.pasos:
            l = tk.Label(left, text=f"  ○  {p}", font=FONT,
                         bg=BG2, fg=SUBTEXT, anchor="w")
            l.pack(fill="x", padx=8, pady=2)
            self.paso_lbl.append(l)

        right = tk.Frame(body, bg=BG)
        right.pack(side="left", fill="both", expand=True)

        nb = ttk.Notebook(right)
        nb.pack(fill="both", expand=True)
        self.nb = nb

        s = ttk.Style()
        s.theme_use("default")
        s.configure("TNotebook", background=BG, borderwidth=0)
        s.configure("TNotebook.Tab", background=BG3, foreground=TEXT,
                    padding=[12,6], font=FONT)
        s.map("TNotebook.Tab",
              background=[("selected",BG)],
              foreground=[("selected",ACCENT)])

        fl = tk.Frame(nb, bg=BG)
        nb.add(fl, text="  Instalacion  ")
        self.log = scrolledtext.ScrolledText(
            fl, bg=BG2, fg=TEXT, font=FONTM,
            relief="flat", borderwidth=0, wrap="word", state="disabled")
        self.log.pack(fill="both", expand=True, padx=12, pady=12)
        self.log.tag_config("ok",  foreground=GREEN)
        self.log.tag_config("err", foreground=RED)
        self.log.tag_config("wrn", foreground=YELLOW)
        self.log.tag_config("stp", foreground=BLUE)
        self.log.tag_config("hdr", foreground=ACCENT,
                             font=("Consolas",9,"bold"))

        ft = tk.Frame(nb, bg=BG)
        nb.add(ft, text="  Tema  ")
        self._ui_tema(ft)

        bar = tk.Frame(self.root, bg=BG3, height=36)
        bar.pack(fill="x", side="bottom")
        bar.pack_propagate(False)
        self.sv = tk.StringVar(value="Iniciando...")
        tk.Label(bar, textvariable=self.sv, font=FONT,
                 bg=BG3, fg=SUBTEXT).pack(side="left", padx=16)
        tk.Button(bar, text="Cerrar", font=FONT, bg=BG3, fg=SUBTEXT,
                  relief="flat", bd=0, padx=16, cursor="hand2",
                  command=self._close).pack(side="right", padx=8, pady=4)

    def _ui_tema(self, f):
        top = tk.Frame(f, bg=BG)
        top.pack(fill="x", padx=16, pady=(12,4))
        self.cnt_var  = tk.StringVar(value="Esperando instalacion...")
        self.name_var = tk.StringVar(value="")
        tk.Label(top, textvariable=self.cnt_var,
                 font=FONTB, bg=BG, fg=ACCENT).pack(side="left")
        tk.Label(top, textvariable=self.name_var,
                 font=FONTB, bg=BG, fg=TEXT).pack(side="left", padx=10)

        pf = tk.Frame(f, bg=BG2)
        pf.pack(fill="x", padx=16, pady=4)
        self.preview = tk.Text(pf, bg=BG2, fg=TEXT, font=FONTM,
                               relief="flat", bd=0, highlightthickness=0,
                               wrap="none", height=6, padx=12, pady=12,
                               cursor="hand2", state="disabled")
        self.preview.pack(fill="x")
        self.preview.bind("<Button-1>", lambda e: self._web())
        self._preview_font = None
        self._preview_msg("Selecciona un tema para ver el preview")

        tk.Label(f, text="Preview generado localmente con oh-my-posh · Click para ver el tema en ohmyposh.dev",
                 font=("Segoe UI",8), bg=BG, fg=SUBTEXT).pack(padx=16, anchor="w")

        nav = tk.Frame(f, bg=BG)
        nav.pack(fill="x", padx=16, pady=8)
        bc = dict(font=FONT, relief="flat", bd=0, padx=12, pady=6,
                  cursor="hand2", bg=BG3, fg=TEXT,
                  activebackground=ACCENT, activeforeground=BG2)
        tk.Button(nav, text="< Anterior",  **bc,
                  command=self._prev).pack(side="left", padx=(0,4))
        tk.Button(nav, text="Siguiente >", **bc,
                  command=self._next).pack(side="left", padx=(0,12))
        tk.Button(nav, text="< -10",       **bc,
                  command=lambda: self._jump(-10)).pack(side="left", padx=(0,4))
        tk.Button(nav, text="+10 >",       **bc,
                  command=lambda: self._jump(10)).pack(side="left")

        act = tk.Frame(f, bg=BG)
        act.pack(fill="x", padx=16, pady=(4,8))
        tk.Button(act, text="Usar este tema", font=FONTB,
                  bg=ACCENT, fg=BG2, relief="flat", bd=0,
                  padx=20, pady=8, cursor="hand2",
                  command=self._elegir).pack(side="left", padx=(0,8))
        b2 = dict(font=FONT, relief="flat", bd=0, padx=12,
                  pady=8, cursor="hand2", bg=BG3, fg=TEXT)
        tk.Button(act, text="Desactivar OMP",    **b2,
                  command=self._desactivar).pack(side="left", padx=(0,4))
        tk.Button(act, text="Restaurar default", **b2,
                  command=self._restaurar).pack(side="left", padx=(0,4))
        tk.Button(act, text="Ver en web", font=FONT, relief="flat", bd=0, padx=12, pady=8, cursor="hand2", bg=BG3, fg=BLUE,
                  command=self._web).pack(side="left")

        tk.Frame(f, bg=BG3, height=1).pack(fill="x", padx=16, pady=4)
        mf = tk.Frame(f, bg=BG)
        mf.pack(fill="x", padx=16, pady=6)
        tk.Label(mf, text="Nombre manual:", font=FONT,
                 bg=BG, fg=SUBTEXT).pack(side="left")
        self.entry = tk.Entry(mf, font=FONT, bg=BG3, fg=TEXT,
                              insertbackground=ACCENT,
                              relief="flat", bd=0, width=26)
        self.entry.pack(side="left", padx=8, ipady=4)
        tk.Button(mf, text="Aplicar", font=FONT, bg=BG3, fg=ACCENT,
                  relief="flat", bd=0, padx=10, cursor="hand2",
                  command=self._manual).pack(side="left")

    def _log(self, msg, tag="normal"):
        def d():
            self.log.config(state="normal")
            self.log.insert("end", msg+"\n", tag)
            self.log.see("end")
            self.log.config(state="disabled")
        self.root.after(0, d)

    def lok(self, m):  self._log(f"  [OK]  {m}", "ok")
    def lstp(self, m): self._log(f"  >>   {m}", "stp")
    def lwrn(self, m): self._log(f"  [!]  {m}", "wrn")
    def lskp(self, m): self._log(f"  [--] {m}")
    def lhdr(self, m):
        self._log("")
        self._log(f"  {'='*46}", "hdr")
        self._log(f"  {m}", "hdr")
        self._log(f"  {'='*46}", "hdr")

    def st(self, m): self.root.after(0, lambda: self.sv.set(m))

    def _paso(self, i, estado="activo"):
        c = {"activo":ACCENT,"ok":GREEN,"err":RED,"skip":SUBTEXT}
        s = {"activo":"●","ok":"✓","err":"✗","skip":"–"}
        def d():
            self.paso_lbl[i].config(
                fg=c.get(estado,SUBTEXT),
                text=f"  {s.get(estado,'○')}  {self.pasos[i]}")
        self.root.after(0, d)

    def _run_all(self):
        profile_paths()
        self._inst_winget()
        self._inst_ps7()
        self._inst_wt()
        self._inst_omp()
        self._inst_font()
        self._inst_modules()
        self._load_themes()

    def _winget(self, pkg, name):
        self.lstp(f"Instalando {name}...")
        ok, out = run(
            f"winget install --id {pkg} -e --silent --scope user "
            f"--accept-source-agreements --accept-package-agreements")
        if not ok:
            ok, out = run(
                f"winget install --id {pkg} -e --silent "
                f"--accept-source-agreements --accept-package-agreements")
        if ok: self.lok(f"{name} instalado")
        else:  self.lwrn(f"Error instalando {name}")

    def _inst_winget(self):
        self._paso(0,"activo"); self.lhdr("Winget"); self.st("Verificando winget...")
        ok, out = run("winget --version")
        if ok: self.lok(f"winget {out.strip()}"); self._paso(0,"ok")
        else:
            self.lwrn("winget no encontrado")
            self._paso(0,"err")

    def _inst_ps7(self):
        self._paso(1,"activo"); self.lhdr("PowerShell 7"); self.st("PowerShell 7...")
        ok, _ = run("pwsh -Command exit")
        if ok: 
            self.lskp("PowerShell 7 ya instalado")
            self._paso(1,"ok")
        else:  
            self._winget("Microsoft.PowerShell","PowerShell 7")
            self._paso(1,"ok")

    def _inst_wt(self):
        self._paso(2,"activo"); self.lhdr("Windows Terminal"); self.st("Windows Terminal...")
        wt = Path(os.environ.get("LOCALAPPDATA","")) / "Microsoft/WindowsApps/wt.exe"
        if wt.exists(): self.lskp("Windows Terminal ya instalado"); self._paso(2,"ok")
        else:           self._winget("Microsoft.WindowsTerminal","Windows Terminal"); self._paso(2,"ok")

    def _inst_omp(self):
        self._paso(3,"activo"); self.lhdr("Oh My Posh"); self.st("Oh My Posh...")
        self.omp_exe = find_omp()
        if self.omp_exe:
            self.lskp("Oh My Posh ya instalado"); self._paso(3,"ok"); return

        self.lstp("Instalando Oh My Posh...")
        ok, _ = run(
            "winget install --id JanDeDobbeleer.OhMyPosh -e --silent --scope user "
            "--accept-source-agreements --accept-package-agreements")

        if not ok or not find_omp():
            self.lstp("winget fallo, usando script oficial de ohmyposh.dev...")
            run_powershell(
                "Set-ExecutionPolicy Bypass -Scope Process -Force; "
                "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; "
                "Invoke-Expression ((New-Object System.Net.WebClient).DownloadString('https://ohmyposh.dev/install.ps1'))",
                timeout=300)

        self.omp_exe = find_omp()
        if self.omp_exe:
            self.lok("Oh My Posh instalado")
            self._paso(3,"ok")
        else:
            self.lwrn("No se pudo instalar Oh My Posh")
            self._paso(3,"err")

    def _inst_font(self):
        self._paso(4,"activo"); self.lhdr("JetBrainsMono Nerd Font"); self.st("Fuente...")
        fname = "JetBrainsMonoNerdFont-Regular.ttf"
        def found():
            return any([
                (Path(os.environ.get("SystemRoot","C:/Windows")) / f"Fonts/{fname}").exists(),
                (Path(os.environ.get("LOCALAPPDATA","")) / f"Microsoft/Windows/Fonts/{fname}").exists(),
            ])
        if found():
            self.lskp("Fuente ya instalada")
            self._wt_font(); self._paso(4,"ok"); return

        self.lstp("Descargando fuente...")
        zp = Path(os.environ.get("TEMP","")) / "JetBrainsMono.zip"
        ud = Path(os.environ.get("TEMP","")) / "JetBrainsMonoNF"
        try:
            urllib.request.urlretrieve(
                "https://github.com/ryanoasis/nerd-fonts/releases/download/v3.2.1/JetBrainsMono.zip",
                zp)
            if ud.exists(): shutil.rmtree(ud)
            with zipfile.ZipFile(zp,"r") as z: z.extractall(ud)
            ttfs = list(ud.rglob("*NerdFont-Regular.ttf"))
            if not ttfs:
                raise RuntimeError("no se encontraron .ttf en el zip")
            ps = "$f=(New-Object -ComObject Shell.Application).Namespace(0x14);"
            for t in ttfs:
                ps += f"$f.CopyHere({ps_quote(t)},0x14);"
            ok, _, err = run_powershell(ps, timeout=120)
            # CopyHere puede terminar de copiar un poco despues de volver
            for _ in range(10):
                if found(): break
                time.sleep(0.5)
            zp.unlink(missing_ok=True)
            shutil.rmtree(ud, ignore_errors=True)
            if found():
                self.lok("Fuente instalada")
                self._wt_font()
                self._paso(4,"ok")
            else:
                self.lwrn(f"No se pudo instalar la fuente {err[:200] if err else ''}")
                self._paso(4,"err")
        except Exception as e:
            self.lwrn(f"Error fuente: {e}"); self._paso(4,"err")

    def _wt_font(self):
        paths = [
            Path(os.environ.get("LOCALAPPDATA","")) / "Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState/settings.json",
            Path(os.environ.get("APPDATA","")) / "Microsoft/Windows Terminal/settings.json",
        ]
        for p in paths:
            if not p.exists(): continue
            try:
                raw = p.read_text(encoding="utf-8")
                if "JetBrainsMono Nerd Font" in raw:
                    return
                snip = '"font": { "face": "JetBrainsMono Nerd Font" },'
                if '"defaults"' in raw:
                    raw = re.sub(r'("defaults"\s*:\s*\{)', r'\1\n            '+snip, raw)
                else:
                    raw = re.sub(r'("profiles"\s*:\s*\{)',
                                 r'\1\n        "defaults": { '+snip+' },', raw)
                p.write_text(raw, encoding="utf-8")
                self.lok("Fuente configurada en Windows Terminal")
                return
            except:
                pass

    def _inst_modules(self):
        self._paso(5,"activo"); self.lhdr("Modulos PowerShell"); self.st("Modulos...")
        run_powershell("Set-PSRepository -Name PSGallery -InstallationPolicy Trusted")
        
        for m in ["PSReadLine","Terminal-Icons","z"]:
            ok, out, _ = run_powershell(f"Get-Module -ListAvailable -Name {m}")
            need_update = False
            if m == "PSReadLine" and out:
                v_match = re.search(r'(\d+\.\d+\.\d+)', out)
                if v_match:
                    v_parts = [int(p) for p in v_match.group(1).split(".")]
                    if v_parts < [2,2,0]:
                        need_update = True

            if out and "Version" in out and not need_update:
                self.lskp(f"{m} ya instalado")
            else:
                self.lstp(f"Instalando/Actualizando {m}...")
                run_powershell(f"Install-Module -Name {m} -Scope CurrentUser -Force -AllowClobber -SkipPublisherCheck")
                self.lok(f"{m} instalado/actualizado")
        self._paso(5,"ok")

    def _load_themes(self):
        self._paso(6,"activo"); self.lhdr("Temas"); self.st("Cargando temas...")
        self.themes_dir = find_themes()
        if not self.themes_dir:
            dest = Path(os.environ.get("LOCALAPPDATA","")) / "oh-my-posh/themes"
            self.lstp("Descargando temas...")
            try:
                zp = Path(os.environ.get("TEMP","")) / "omp-themes.zip"
                urllib.request.urlretrieve(
                    "https://github.com/jandedobbeleer/oh-my-posh/releases/latest/download/themes.zip", zp)
                dest.mkdir(parents=True, exist_ok=True)
                with zipfile.ZipFile(zp,"r") as z: z.extractall(dest)
                zp.unlink(missing_ok=True)
                self.themes_dir = str(dest)
                self.lok(f"Temas descargados")
            except Exception as e:
                self.lwrn(f"Error temas: {e}"); return

        self.theme_list = sorted([
            f.name.replace(".omp.json","")
            for f in Path(self.themes_dir).glob("*.omp.json")
        ])
        self.lok(f"{len(self.theme_list)} temas disponibles")
        self._paso(6,"ok")
        self.done = True
        self.st("Instalacion completa - Selecciona un tema")
        self.root.after(0, lambda: self.nb.select(1))
        self.root.after(300, self._mostrar)

    def _mostrar(self):
        if not self.theme_list: return
        name  = self.theme_list[self.idx]
        total = len(self.theme_list)
        self.cnt_var.set(f"Tema {self.idx+1} de {total}")
        self.name_var.set(f"  {name}")
        self._req += 1
        req = self._req
        if name in self._cache:
            self._render(self._cache[name])
            return
        self._preview_msg("Generando preview...")
        fnt = self._get_preview_font()
        cols = max(40, (self.preview.winfo_width() - 24) // max(1, fnt.measure("0")))
        threading.Thread(target=self._preview, args=(name, req, cols), daemon=True).start()

    def _get_preview_font(self):
        # La Nerd Font puede aparecer recien despues de instalarla, asi que se busca al usarla
        if self._preview_font is None or self._preview_font.actual("family") != "JetBrainsMono Nerd Font":
            fams = set(tkfont.families(self.root))
            fam = next((f for f in ("JetBrainsMono Nerd Font", "JetBrainsMono NF",
                                    "CaskaydiaCove Nerd Font", "Cascadia Code NF")
                        if f in fams), "Consolas")
            self._preview_font = tkfont.Font(root=self.root, family=fam, size=10)
            self.preview.config(font=self._preview_font)
        return self._preview_font

    def _preview(self, name, req, cols):
        exe = self.omp_exe or find_omp()
        if not exe:
            self.root.after(0, lambda: self._preview_msg("Oh My Posh no esta instalado: no se puede generar el preview"))
            return
        cfg = str(Path(self.themes_dir) / f"{name}.omp.json")
        try:
            r = subprocess.run(
                [exe, "print", "primary", "--config", cfg, "--shell", "pwsh",
                 "--terminal-width", str(cols), "--pwd", str(Path.home())],
                capture_output=True, text=True, encoding="utf-8", errors="replace",
                timeout=15, cwd=str(Path.home()),
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            if r.returncode != 0 or not r.stdout.strip():
                raise RuntimeError(strip_ansi(r.stderr).strip()[:200] or "sin salida")
            segs = parse_ansi(r.stdout)
        except Exception as e:
            msg = f"Preview no disponible: {e}"
            self.root.after(0, lambda: req == self._req and self._preview_msg(msg))
            return
        self._cache[name] = segs
        self.root.after(0, lambda: req == self._req and self._render(segs))

    def _render(self, segs):
        t = self.preview
        self._get_preview_font()
        t.config(state="normal")
        t.delete("1.0", "end")
        for tag in t.tag_names():
            if tag.startswith("a_"): t.tag_delete(tag)
        for s, fg, bg, bold, rev in segs:
            if rev:
                fg = fg or BG2
                bg = bg or TEXT
            tag = f"a_{fg}_{bg}_{int(bold)}"
            if tag not in t.tag_names():
                opts = {"foreground": fg or TEXT}
                if bg: opts["background"] = bg
                t.tag_config(tag, **opts)
            t.insert("end", s, tag)
        lines = int(t.index("end-1c").split(".")[0])
        t.config(height=max(3, min(lines, 8)), state="disabled")

    def _preview_msg(self, msg):
        t = self.preview
        t.config(state="normal")
        t.delete("1.0", "end")
        t.insert("end", msg)
        t.config(height=3, fg=SUBTEXT, state="disabled")

    def _next(self):
        if self.theme_list:
            self.idx = (self.idx + 1) % len(self.theme_list)
            self._mostrar()

    def _prev(self):
        if self.theme_list:
            self.idx = (self.idx - 1) % len(self.theme_list)
            self._mostrar()

    def _jump(self, d):
        if self.theme_list:
            self.idx = (self.idx + d) % len(self.theme_list)
            self._mostrar()

    def _elegir(self):
        if self.theme_list:
            self._apply(self.theme_list[self.idx])

    def _manual(self):
        n = self.entry.get().strip()
        if n: self._apply(n)

    def _desactivar(self):
        self._write("", "sin-tema", disable=True, restore=False)

    def _restaurar(self):
        self._write("", "default", disable=False, restore=True)

    def _web(self):
        if self.theme_list:
            import webbrowser
            webbrowser.open(f"https://ohmyposh.dev/docs/themes#{self.theme_list[self.idx]}")

    def _apply(self, name):
        if not self.themes_dir:
            messagebox.showwarning("Sin temas","No hay temas disponibles.")
            return
        tf = str(Path(self.themes_dir) / f"{name}.omp.json")
        self._write(tf, name, disable=False, restore=False)

    def _write(self, theme_file, label, disable, restore):
        local = os.environ.get("LOCALAPPDATA","")
        dyn = replace_ci(theme_file, local, "$env:LOCALAPPDATA") if theme_file else ""

        lines = [
            "# ================================================================",
            "#  Terminal personalizado - Terminal Setup",
            f"#  Tema: {label}",
            "# ================================================================",
            "",
            "# SILENCIAR MENSAJES MOLESTOS",
            "$ProgressPreference = 'SilentlyContinue'",
            "$WarningPreference = 'SilentlyContinue'",
            "$VerbosePreference = 'SilentlyContinue'",
            "$DebugPreference = 'SilentlyContinue'",
            "$InformationPreference = 'SilentlyContinue'",
            "",
        ]

        if not restore:
            exe = self.omp_exe or "oh-my-posh"
            if local and exe.lower().startswith(local.lower()):
                exe = replace_ci(exe, local, "$env:LOCALAPPDATA").replace("\\","/")

            if disable:
                omp = "    # Oh My Posh desactivado"
            else:
                omp = f'    & "{exe}" init pwsh --config "{dyn}" | Invoke-Expression'

            lines += [
                "# --- Oh My Posh ---",
                f'if (Test-Path "{exe}" -ErrorAction SilentlyContinue) {{',
                omp,
                "} elseif (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {",
                f'    oh-my-posh init pwsh --config "{dyn}" | Invoke-Expression',
                "}","",
                "# --- Terminal-Icons ---",
                "if (Get-Module -ListAvailable -Name Terminal-Icons) {",
                "    Import-Module Terminal-Icons -ErrorAction SilentlyContinue", "}",
            ]
            
        lines += [
            "","# --- PSReadLine ---",
            "if (Get-Module -ListAvailable -Name PSReadLine) {",
            "    Import-Module PSReadLine -ErrorAction SilentlyContinue",
            '    $v = (Get-Module -ListAvailable PSReadLine | Sort-Object Version -Descending | Select-Object -First 1).Version',
            '    if ($v -ge [version]"2.2.0") {',
            "        Set-PSReadLineOption -PredictionSource History",
            "        Set-PSReadLineOption -PredictionViewStyle ListView",
            "    }",
            "    Set-PSReadLineKeyHandler -Key Tab       -Function MenuComplete",
            "    Set-PSReadLineKeyHandler -Key UpArrow   -Function HistorySearchBackward",
            "    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward",
            "    Set-PSReadLineOption -BellStyle None","}","",
            "# --- z ---",
            "if (Get-Module -ListAvailable -Name z) { Import-Module z -ErrorAction SilentlyContinue }","",
            "# --- Aliases ---",
            "Set-Alias -Name ll -Value Get-ChildItem",
            "Set-Alias -Name la -Value Get-ChildItem",
            "function lsl   { Get-ChildItem -Force | Format-Table -AutoSize }",
            "function which { param($cmd) (Get-Command $cmd -ErrorAction SilentlyContinue).Source }",
            "",
            "# LIMPIAR PANTALLA AL INICIAR",
            "Clear-Host",
        ]
        
        txt = "\n".join(lines)

        for t in profile_paths():
            try:
                t.parent.mkdir(parents=True, exist_ok=True)
                # Respaldar perfiles del usuario que no fueron generados por este instalador
                if t.exists():
                    old = t.read_text(encoding="utf-8", errors="ignore")
                    if "Terminal personalizado - Terminal Setup" not in old:
                        bak = t.with_name(f"{t.stem}.backup-{datetime.now():%Y%m%d-%H%M%S}.ps1")
                        shutil.copy2(t, bak)
                        self.lok(f"Respaldo del perfil anterior: {bak}")
                t.write_text(txt, encoding="utf-8")
                self.lok(f"Perfil creado: {t}")
            except Exception as e:
                self.lwrn(f"Error: {e}")
                
        messagebox.showinfo("Listo", f"Tema '{label}' aplicado.\n\nAbre UNA NUEVA VENTANA de PowerShell para ver los cambios.\n\nLos mensajes de carga lenta ya no aparecerán.")
        self.st(f"Tema: {label}")

    def _close(self):
        if not self.done:
            if not messagebox.askyesno("Salir","¿Salir de todas formas?"):
                return
        self.root.destroy()

# ============================================================
#  MAIN
# ============================================================
if __name__ == "__main__":
    try:
        elevate()
        root = tk.Tk()
        App(root)
        root.mainloop()
    except Exception as e:
        try:
            r = tk.Tk()
            r.title("Error")
            r.geometry("600x300")
            tk.Label(r, text="Error:", font=("Segoe UI",11,"bold")).pack(pady=10)
            t = tk.Text(r, font=("Consolas",9), wrap="word")
            t.insert("end", str(e))
            t.pack(fill="both", expand=True, padx=10)
            tk.Button(r, text="Cerrar", command=r.destroy).pack(pady=8)
            r.mainloop()
        except:
            pass