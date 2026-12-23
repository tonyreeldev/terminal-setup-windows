import AppKit
import Foundation
import SwiftUI

enum Step: String, CaseIterable, Identifiable {
    case requisitos = "Requisitos"
    case tema = "Elegir tema"
    case aplicar = "Aplicar"
    case colores = "Colores"
    case fondo = "Fondo"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .requisitos: return "shippingbox"
        case .tema: return "paintpalette"
        case .aplicar: return "checkmark.seal"
        case .colores: return "swatchpalette"
        case .fondo: return "photo.on.rectangle"
        }
    }
}

struct Dependency: Identifiable {
    let id: String
    let name: String
    let purpose: String
    var installed: Bool
    var detail: String
}

struct ShellTarget: Identifiable {
    let id: String          // zsh, bash, fish
    let name: String
    let configPath: String
    var enabled: Bool
}

enum NerdFontChoice: String, CaseIterable, Identifiable {
    case jetbrains = "JetBrainsMono Nerd Font"
    case meslo = "MesloLGS Nerd Font"
    var id: String { rawValue }
    var cask: String {
        switch self {
        case .jetbrains: return "font-jetbrains-mono-nerd-font"
        case .meslo: return "font-meslo-lg-nerd-font"
        }
    }
}

@MainActor
final class SetupModel: ObservableObject {
    // Navegación
    @Published var step: Step = .requisitos

    // Paso 1: requisitos
    @Published var deps: [Dependency] = []
    @Published var installing: String?
    @Published var cancelling = false
    @Published var lastInstalled: String?      // terminal recién instalado
    private var installPID: Int32?
    @Published var log = ""
    @Published var fontChoice: NerdFontChoice = .jetbrains

    // Paso 2: temas
    @Published var themes: [String] = []
    @Published var previews: [String: String] = [:]   // tema → SVG
    @Published var selected: String?
    @Published var search = ""
    @Published var themesStatus: String?
    @Published var loadingThemes = false
    @Published var galleryHTML = ""
    @Published var currentTheme: String?

    // Paso 3: aplicar
    @Published var shells: [ShellTarget] = []
    @Published var applyLog: [String] = []
    @Published var applied = false
    @Published var setWezTermFont = WezTerm.installed

    let home = NSHomeDirectory()
    var themesDir: String { home + "/.config/oh-my-posh/themes" }
    var cacheDir: String { home + "/.cache/oh-my-posh/previews" }

    static let themesZipURL = URL(string: "https://github.com/JanDeDobbeleer/oh-my-posh/releases/latest/download/themes.zip")!
    static let themesPageURL = URL(string: "https://ohmyposh.dev/docs/themes")!

    init() {
        refreshDeps()
        detectShells()
        currentTheme = readCurrentTheme()
        // --step colores|fondo|…: abre directamente en ese paso
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--step"), i + 1 < args.count,
           let s = Step.allCases.first(where: { $0.rawValue.lowercased() == args[i + 1].lowercased() || "\($0)" == args[i + 1] }) {
            step = s
        }
    }

    var brewInstalled: Bool { deps.first { $0.id == "brew" }?.installed ?? false }

    var allRequiredOK: Bool {
        deps.filter { $0.id != "eza" }.allSatisfy(\.installed)
    }

    // MARK: - Requisitos

    func refreshDeps() {
        let brew = Shell.which("brew")
        let omp = Shell.which("oh-my-posh")
        let eza = Shell.which("eza")
        let fonts = installedNerdFonts()

        deps = [
            Dependency(id: "brew", name: "Homebrew",
                       purpose: "Gestor de paquetes para instalar lo demás",
                       installed: brew != nil,
                       detail: brew.map { _ in Shell.capture("brew --version | head -1") } ?? "No instalado"),
            Dependency(id: "omp", name: "Oh My Posh",
                       purpose: "Motor del prompt",
                       installed: omp != nil,
                       detail: omp.map { _ in "v" + Shell.capture("oh-my-posh version") } ?? "No instalado"),
            Dependency(id: "font", name: "Nerd Font",
                       purpose: "Fuente con los iconos del prompt",
                       installed: !fonts.isEmpty,
                       detail: fonts.isEmpty ? "Ninguna instalada" : Self.fontSummary(fonts)),
            Dependency(id: "eza", name: "eza (opcional)",
                       purpose: "ls moderno con iconos y colores",
                       installed: eza != nil,
                       detail: eza.map { _ in Shell.capture("eza --version | sed -n 2p") } ?? "No instalado"),
        ]
    }

    /// Familias Nerd Font disponibles en el sistema.
    func installedNerdFonts() -> [String] {
        NSFontManager.shared.availableFontFamilies
            .filter { $0.localizedCaseInsensitiveContains("Nerd Font") }
            .sorted()
    }

    /// "JetBrainsMono, MesloLGS (24 variantes)" en lugar de la lista completa.
    static func fontSummary(_ fonts: [String]) -> String {
        let main = NerdFontChoice.allCases.map(\.rawValue).filter(fonts.contains)
            .map { $0.replacingOccurrences(of: " Nerd Font", with: "") }
        let names = main.isEmpty ? [fonts[0]] : main
        return names.joined(separator: ", ") + " (\(fonts.count) variantes)"
    }

    /// Fuente con la que se dibujan las vistas previas.
    var previewFontFamily: String {
        let fonts = installedNerdFonts()
        for preferred in NerdFontChoice.allCases.map(\.rawValue) where fonts.contains(preferred) {
            return preferred
        }
        return fonts.first ?? "Menlo"
    }

    /// En Intel, Homebrew compila eza junto con LLVM, Rust y GHC (horas). Aquí se compila solo eza:
    /// con el Cargo del usuario o, si no hay, con un Rust temporal que se borra al terminar
    /// (no toca ~/.cargo, ~/.rustup ni los archivos del shell). El ejecutable queda junto a los de Homebrew.
    static let ezaIntelScript = #"""
    set -euo pipefail
    W="$(mktemp -d "${TMPDIR:-/tmp}/omp-eza.XXXXXX")"
    trap 'rm -rf "$W"' EXIT
    trap 'exit 143' TERM INT
    BIN="$(brew --prefix)/bin"
    if ! command -v cargo >/dev/null; then
        echo "▶ Descargando Rust (temporal, se borra al terminar)…"
        URL="https://static.rust-lang.org/rustup/dist/x86_64-apple-darwin/rustup-init"
        curl -fsSL --retry 2 "$URL" -o "$W/rustup-init"
        SUM="$(curl -fsSL --retry 2 "$URL.sha256" | cut -d' ' -f1)"
        echo "$SUM  $W/rustup-init" | shasum -a 256 -c - >/dev/null || { echo "La descarga de Rust no coincide con su SHA-256."; exit 1; }
        chmod +x "$W/rustup-init"
        export RUSTUP_HOME="$W/rustup" CARGO_HOME="$W/cargo"
        "$W/rustup-init" -y --quiet --no-modify-path --profile minimal
        export PATH="$W/cargo/bin:$PATH"
    fi
    echo "▶ Compilando eza (unos minutos)…"
    CARGO_TARGET_DIR="$W/target" cargo install eza --locked --root "$W/out"
    install -m 755 "$W/out/bin/eza" "$BIN/eza"
    echo "eza instalado en $BIN/eza"
    """#

    func installCommand(for id: String) -> String? {
        if id.hasPrefix("term:") {
            return Terminals.cask(String(id.dropFirst(5))).map { "brew install --cask \($0)" }
        }
        switch id {
        case "omp":
            // El cask no está en el catálogo de Homebrew: vive en el tap del autor
            return "brew tap jandedobbeleer/oh-my-posh && brew install --cask jandedobbeleer/oh-my-posh/oh-my-posh"
        case "font":
            return "brew install --cask \(fontChoice.cask)"
        case "eza":
            #if arch(x86_64)
            return Self.ezaIntelScript
            #else
            return "brew install eza"
            #endif
        default:
            return nil
        }
    }

    func install(_ id: String) {
        guard installing == nil, let command = installCommand(for: id) else { return }
        installing = id
        log += command.contains("\n") ? "▶ Instalando \(id)…\n" : "$ \(command)\n"
        Task {
            let status = await Shell.run(command, onStart: { pid in
                Task { @MainActor in if self.installing == id { self.installPID = pid } }
            }) { text in
                Task { @MainActor in self.log += text }
            }
            log += cancelling ? "■ Instalación cancelada.\n\n"
                : status == 0 ? "✔ Listo.\n\n" : "✖ Terminó con error (\(status)).\n\n"
            if status == 0, id.hasPrefix("term:") {
                lastInstalled = nil
                lastInstalled = String(id.dropFirst(5))
                setWezTermFont = setWezTermFont || id == "term:wezterm"
            }
            installing = nil
            installPID = nil
            cancelling = false
            refreshDeps()
            if id == "font" { galleryHTML = "" }   // regenerar con la fuente nueva
        }
    }

    /// Detiene la instalación en curso, con todo lo que haya lanzado.
    func cancelInstall() {
        guard let pid = installPID, !cancelling else { return }
        cancelling = true
        log += "Cancelando…\n"
        Task.detached { await Shell.terminateTree(pid) }
    }

    // MARK: - Temas

    func loadThemesIfNeeded() {
        guard themes.isEmpty, !loadingThemes else { return }
        loadingThemes = true
        Task {
            await loadThemes()
            loadingThemes = false
        }
    }

    private func countThemes(in dir: String) -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: dir))?
            .filter { $0.hasSuffix(".omp.json") }.count ?? 0
    }

    private func loadThemes() async {
        let fm = FileManager.default

        // 1. Catálogo de temas (.omp.json)
        if countThemes(in: themesDir) < 10 {
            themesStatus = "Descargando el catálogo de temas desde GitHub…"
            do {
                let (tmp, _) = try await URLSession.shared.download(from: Self.themesZipURL)
                try fm.createDirectory(atPath: themesDir, withIntermediateDirectories: true)
                let zip = tmp.path + ".zip"
                try? fm.removeItem(atPath: zip)
                try fm.moveItem(atPath: tmp.path, toPath: zip)
                _ = await Shell.run("/usr/bin/unzip -o -q '\(zip)' -d '\(themesDir)'") { _ in }
                try? fm.removeItem(atPath: zip)
            } catch {
                themesStatus = "No se pudo descargar el catálogo: \(error.localizedDescription)"
                return
            }
        }
        themes = ((try? fm.contentsOfDirectory(atPath: themesDir)) ?? [])
            .filter { $0.hasSuffix(".omp.json") }
            .map { String($0.dropLast(".omp.json".count)) }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        // 2. Imágenes oficiales (SVG incrustados en la página de temas)
        let page = cacheDir + "/themes.html"
        let stale: Bool = {
            guard let attrs = try? fm.attributesOfItem(atPath: page),
                  let date = attrs[.modificationDate] as? Date else { return true }
            return Date().timeIntervalSince(date) > 7 * 24 * 3600
        }()
        if stale {
            themesStatus = "Descargando las imágenes de los temas desde ohmyposh.dev…"
            do {
                let (data, _) = try await URLSession.shared.data(from: Self.themesPageURL)
                try fm.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)
                try data.write(to: URL(fileURLWithPath: page))
            } catch {
                if !fm.fileExists(atPath: page) {
                    themesStatus = "Sin imágenes: \(error.localizedDescription)"
                }
            }
        }
        if let html = try? String(contentsOfFile: page, encoding: .utf8) {
            previews = await Task.detached { Self.extractSVGs(from: html) }.value
        }
        themesStatus = nil
        if selected == nil { selected = currentTheme ?? themes.first }
        buildGallery()
    }

    nonisolated static func extractSVGs(from html: String) -> [String: String] {
        let pattern = #"/themes/([^"/]+)\.omp\.json"[^>]*class="render[^"]*"><span class="svgWrapper[^"]*omp-dark-only">(<svg.*?</svg>)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [:] }
        let ns = html as NSString
        var result: [String: String] = [:]
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            result[ns.substring(with: match.range(at: 1))] = ns.substring(with: match.range(at: 2))
        }
        return result
    }

    /// SVG del tema listo para incrustar en la página, con la Nerd Font local.
    /// Se incrusta directamente (no como <img>): un SVG cargado como imagen
    /// no puede usar las fuentes que instaló el usuario.
    func previewSVG(_ theme: String) -> String? {
        guard let svg = previews[theme] else { return nil }
        return svg.replacingOccurrences(of: #"font-family="[^"]*""#,
                                        with: "font-family=\"\(previewFontFamily), monospace\"",
                                        options: .regularExpression)
    }

    func buildGallery() {
        var cards = ""
        for theme in themes {
            let image = previewSVG(theme)
                ?? "<div class=\"noimg\">Sin imagen</div>"
            let badge = theme == currentTheme ? "<span class=\"badge\">en uso</span>" : ""
            cards += "<div class=\"card\" data-name=\"\(theme)\" onclick=\"pick(this)\">\(image)<div class=\"name\">\(theme)\(badge)</div></div>\n"
        }
        galleryHTML = Self.galleryTemplate.replacingOccurrences(of: "%CARDS%", with: cards)
    }

    static let galleryTemplate = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    :root { color-scheme: dark; }
    body { margin: 0; padding: 14px; background: #1c1c1e; color: #e5e5e7;
           font: 12px -apple-system, BlinkMacSystemFont, sans-serif; }
    .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); gap: 12px; }
    .card { background: #2c2c2e; border-radius: 10px; padding: 8px; cursor: pointer;
            border: 2px solid transparent; transition: border-color .12s, transform .12s; }
    .card:hover { border-color: #48484a; transform: translateY(-1px); }
    .card.sel { border-color: #0a84ff; background: #1f2d3d; }
    .card svg { width: 100%; height: auto; display: block; border-radius: 5px; }
    .noimg { height: 54px; display: flex; align-items: center; justify-content: center;
             color: #8e8e93; background: #151515; border-radius: 5px; }
    .name { margin-top: 6px; font-weight: 600; display: flex; gap: 6px; align-items: center; }
    .badge { font-size: 10px; font-weight: 600; color: #30d158; border: 1px solid #30d158;
             border-radius: 4px; padding: 0 4px; }
    .hidden { display: none; }
    </style></head><body><div class="grid">
    %CARDS%
    </div><script>
    function pick(el) {
      document.querySelectorAll('.card.sel').forEach(c => c.classList.remove('sel'));
      el.classList.add('sel');
      window.webkit.messageHandlers.select.postMessage(el.dataset.name);
    }
    function mark(name) {
      document.querySelectorAll('.card').forEach(c => c.classList.toggle('sel', c.dataset.name === name));
      const el = document.querySelector('.card.sel');
      if (el) el.scrollIntoView({ block: 'nearest' });
    }
    function filter(q) {
      q = q.toLowerCase();
      document.querySelectorAll('.card').forEach(c =>
        c.classList.toggle('hidden', !c.dataset.name.toLowerCase().includes(q)));
    }
    </script></body></html>
    """

    func previewHTML(for theme: String?) -> String {
        let body: String
        if let theme, let svg = previewSVG(theme) {
            body = svg
        } else if theme != nil {
            body = "<div class=\"msg\">Este tema no tiene imagen en ohmyposh.dev</div>"
        } else {
            body = "<div class=\"msg\">Elige un tema de la galería</div>"
        }
        return """
        <!doctype html><html><head><meta charset="utf-8"><style>
        :root { color-scheme: dark; }
        html, body { margin: 0; height: 100%; background: #1c1c1e; }
        body { display: flex; align-items: center; justify-content: center; padding: 10px; box-sizing: border-box; }
        svg { max-width: 100%; max-height: 100%; width: auto; height: auto; display: block; }
        .msg { color: #8e8e93; font: 13px -apple-system, sans-serif; }
        </style></head><body>\(body)</body></html>
        """
    }

    // MARK: - Aplicar

    func detectShells() {
        var list: [ShellTarget] = []
        let login = (ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh") as NSString
        let loginName = login.lastPathComponent
        if Shell.which("zsh") != nil {
            list.append(ShellTarget(id: "zsh", name: "Zsh", configPath: home + "/.zshrc", enabled: loginName == "zsh"))
        }
        if Shell.which("bash") != nil {
            list.append(ShellTarget(id: "bash", name: "Bash", configPath: home + "/.bash_profile", enabled: loginName == "bash"))
        }
        if Shell.which("fish") != nil {
            list.append(ShellTarget(id: "fish", name: "Fish", configPath: home + "/.config/fish/config.fish", enabled: loginName == "fish"))
        }
        if !list.contains(where: \.enabled), !list.isEmpty { list[0].enabled = true }
        shells = list
    }

    /// Tema configurado hoy en ~/.zshrc (nombre sin .omp.json).
    func readCurrentTheme() -> String? {
        guard let text = try? String(contentsOfFile: home + "/.zshrc", encoding: .utf8),
              let range = text.range(of: #"oh-my-posh init \w+ --config '([^']+)'"#, options: .regularExpression)
        else { return nil }
        let line = String(text[range])
        guard let start = line.range(of: "'"), let end = line.range(of: "'", options: .backwards),
              start.upperBound < end.lowerBound else { return nil }
        let path = String(line[start.upperBound..<end.lowerBound]) as NSString
        return path.lastPathComponent.replacingOccurrences(of: ".omp.json", with: "")
    }

    private static let ezaAliases = """
    alias ls='eza --icons --group-directories-first --color=always'
    alias ll='eza --icons --long --group-directories-first --color=always --git --header'
    alias la='eza --icons --long --all --group-directories-first --color=always --git --header'
    alias lt='eza --icons --tree --level=2 --group-directories-first --color=always'
    alias lS='eza --icons --long --sort=size --color=always'
    alias lm='eza --icons --long --sort=modified --color=always'
    alias l.='eza --icons -d .* --color=always'
    alias tree='eza --icons --tree --group-directories-first --color=always'
    """

    /// Quita la configuración anterior de Oh My Posh y de eza.
    private func cleaned(_ text: String) -> String {
        let aliasRegex = try! NSRegularExpression(pattern: #"^alias (ls|ll|la|lt|lS|lm|l\.|tree)='eza "#)
        var lines = text.components(separatedBy: "\n").filter { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("# ── Oh My Posh") || t.hasPrefix("# ── eza") { return false }
            if t.contains("oh-my-posh init") { return false }
            let ns = t as NSString
            if aliasRegex.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)) != nil { return false }
            return true
        }
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    func apply() {
        guard let theme = selected else { return }
        applyLog = []
        applied = false
        let fm = FileManager.default
        let themePath = themesDir + "/\(theme).omp.json"
        let withEza = Shell.which("eza") != nil
        let stamp: String = {
            let f = DateFormatter()
            f.dateFormat = "yyyyMMddHHmmss"
            return f.string(from: Date())
        }()

        var anyOK = false
        for target in shells where target.enabled {
            do {
                let dir = (target.configPath as NSString).deletingLastPathComponent
                try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
                if !fm.fileExists(atPath: target.configPath) {
                    fm.createFile(atPath: target.configPath, contents: nil)
                }
                var backup = target.configPath + ".backup_omp_" + stamp
                var n = 2
                while fm.fileExists(atPath: backup) {
                    backup = target.configPath + ".backup_omp_" + stamp + "-\(n)"
                    n += 1
                }
                try fm.copyItem(atPath: target.configPath, toPath: backup)

                var text = cleaned(try String(contentsOfFile: target.configPath, encoding: .utf8))
                let initLine: String
                switch target.id {
                case "fish": initLine = "oh-my-posh init fish --config '\(themePath)' | source"
                default: initLine = "eval \"$(oh-my-posh init \(target.id) --config '\(themePath)')\""
                }
                text += "\n\n# ── Oh My Posh — tema: \(theme) ──────────────────\n\(initLine)\n"
                if withEza {
                    text += "\n# ── eza — listado moderno ──────────────────────────────\n\(Self.ezaAliases)\n"
                }
                try text.write(toFile: target.configPath, atomically: true, encoding: .utf8)
                applyLog.append("✔ \(target.name): \(target.configPath)  (copia: \((backup as NSString).lastPathComponent))")
                anyOK = true
            } catch {
                applyLog.append("✖ \(target.name): \(error.localizedDescription)")
            }
        }
        if withEza && anyOK { applyLog.append("✔ Alias de eza: ls · ll · la · lt · lS · lm · l. · tree") }
        if setWezTermFont && WezTerm.installed && !installedNerdFonts().isEmpty {
            let family = previewFontFamily
            let text = WezTerm.configPath(forWrite: false).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
            for m in WezTerm.apply([("font", WezTerm.fontExpr(family, in: text))], what: "fuente \"\(family)\"", font: family) {
                applyLog.append(m.hasPrefix("!") ? "✖ " + m.dropFirst() : "✔ " + m)
            }
        }
        applied = anyOK
        if anyOK {
            currentTheme = theme
            buildGallery()
        }
    }
}
