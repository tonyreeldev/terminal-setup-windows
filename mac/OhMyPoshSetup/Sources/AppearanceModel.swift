import AppKit
import Foundation

enum SchemeFilter: String, CaseIterable, Identifiable {
    case todos = "Todos", oscuros = "Oscuros", claros = "Claros"
    var id: String { rawValue }
}

/// Estado y lógica de los pasos Colores y Fondo.
@MainActor
final class AppearanceModel: ObservableObject {
    // Colores
    @Published var schemes: [TermScheme] = []
    @Published var catalogSource = ""
    @Published var loadingSchemes = false
    @Published var schemeSearch = ""
    @Published var schemeFilter: SchemeFilter = .todos
    @Published var selectedScheme: String?
    @Published var currentScheme: String?
    @Published var colorLog: [String] = []
    @Published var prompts: [String: String] = [:]      // tema → salida ANSI de oh-my-posh
    private var pendingPrompts: Set<String> = []

    // Fondo
    @Published var imagePath: String?          // imagen elegida (original)
    @Published var imageBrightness = 0.25      // 0.05–1
    @Published var windowOpacity = 1.0        // 0.5–1
    @Published var blur = 20.0                 // 0–60
    @Published var backgroundLog: [String] = []
    @Published var imageDataURL: String?       // miniatura para la vista previa

    // Terminales: detectados y casillas de cada paso
    @Published var terminals: [TerminalInfo] = []
    @Published var colorOn: Set<String> = []
    @Published var backgroundOn: Set<String> = []
    @Published var schemeIn: [String: String] = [:]     // terminal → esquema aplicado

    let ghostty = LineConfigTerminal.ghostty
    let kitty = LineConfigTerminal.kitty

    /// Carpeta estable donde se copian las imágenes elegidas.
    var backgroundsDir: String { NSHomeDirectory() + "/.config/oh-my-posh-setup/fondos" }

    init() {
        detectTerminals()
        let ready = Set(managedTerminals.filter(\.installed).map(\.id))
        // Terminal y Tabby se marcan solos si ya usan un esquema o si no hay otro terminal
        let extra = colorTerminals.filter { !$0.managed && $0.installed && (ready.isEmpty || schemeIn[$0.id] != nil) }
        colorOn = ready.union(extra.map(\.id))
        backgroundOn = ready
        selectedScheme = currentScheme
        readCurrentBackground()
    }

    // MARK: - Terminales

    func detectTerminals() {
        terminals = Terminals.detect()
        readSchemes()
    }

    /// WezTerm, Ghostty y Kitty: donde la app aplica colores y fondo.
    var managedTerminals: [TerminalInfo] { terminals.filter(\.managed) }
    /// Los anteriores más Terminal y Tabby: donde la app aplica colores.
    var colorTerminals: [TerminalInfo] { terminals.filter(\.colorsManaged) }
    /// Los demás terminales instalados (solo informativo).
    func otherInstalled(colors: Bool) -> [TerminalInfo] {
        terminals.filter { $0.installed && !(colors ? $0.colorsManaged : $0.managed) }
    }

    /// Tras instalar un terminal desde la app: volver a detectar y marcar sus casillas.
    func terminalInstalled(_ id: String) {
        detectTerminals()
        guard let t = info(id), t.installed else { return }
        if t.colorsManaged { colorOn.insert(id) }
        if t.managed { backgroundOn.insert(id) }
    }

    func info(_ id: String) -> TerminalInfo? { terminals.first { $0.id == id } }

    /// Esquema aplicado en cada terminal; el "actual" es el del primero que tenga uno.
    func readSchemes() {
        var map: [String: String] = [:]
        if let s = readCurrentScheme() { map["wezterm"] = s }
        if let s = ghostty.sectionTitle("Colores") { map["ghostty"] = s }
        if let s = kitty.sectionTitle("Colores") { map["kitty"] = s }
        if let s = TerminalApp.currentScheme() { map["terminal"] = s }
        if let s = Tabby.currentScheme() { map["tabby"] = s }
        schemeIn = map
        currentScheme = ["wezterm", "ghostty", "kitty", "terminal", "tabby"].lazy.compactMap { map[$0] }.first
    }

    /// Avisos de versión del fondo para un terminal (vacío si todo se puede aplicar).
    func backgroundLimits(_ t: TerminalInfo) -> [String] {
        switch t.id {
        case "ghostty":
            if t.atLeast(Terminals.ghosttyImage) == false {
                return ["la imagen necesita Ghostty \(Terminals.ghosttyImage) o posterior (tienes \(t.version ?? "?")): solo se aplican la opacidad y el desenfoque"]
            }
        case "kitty":
            var out: [String] = []
            if t.atLeast(Terminals.kittyBlur) == false {
                out.append("el desenfoque necesita Kitty \(Terminals.kittyBlur) o posterior (tienes \(t.version ?? "?"))")
            }
            if t.atLeast(Terminals.kittyCScaled) == false {
                out.append("la imagen se estira (sin conservar la proporción) antes de Kitty \(Terminals.kittyCScaled)")
            }
            return out
        default: break
        }
        return []
    }

    // MARK: - Colores

    var filteredSchemes: [TermScheme] {
        let q = schemeSearch.trimmingCharacters(in: .whitespaces)
        return schemes.filter { s in
            (schemeFilter == .todos || (schemeFilter == .oscuros) == s.isDark)
                && (q.isEmpty || s.name.localizedCaseInsensitiveContains(q))
        }
    }

    var scheme: TermScheme? { schemes.first { $0.name == selectedScheme } }

    func loadSchemesIfNeeded() {
        guard schemes.isEmpty, !loadingSchemes else { return }
        loadingSchemes = true
        Task {
            let (list, source) = await ColorCatalog.load()
            // la selección primero, luego la lista: así la tabla se carga una sola vez ya con la fila elegida
            if list.first(where: { $0.name == selectedScheme }) == nil {
                selectedScheme = list.first(where: { $0.name.caseInsensitiveCompare(currentScheme ?? "") == .orderedSame })?.name ?? list.first?.name
            }
            catalogSource = source
            schemes = list
            loadingSchemes = false
        }
    }

    /// Mueve la selección dentro de la lista filtrada (circular).
    func move(_ delta: Int) {
        let list = filteredSchemes
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.name == selectedScheme } ?? 0
        selectedScheme = list[((i + delta) % list.count + list.count) % list.count].name
    }

    /// Esquema configurado hoy en WezTerm.
    func readCurrentScheme() -> String? {
        guard let path = WezTerm.configPath(forWrite: false),
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        return WezTerm.unquote(WezTerm.value("color_scheme", in: text))
    }

    /// Genera (una vez por tema) el prompt con `oh-my-posh print primary`.
    func loadPrompt(theme: String?, themesDir: String) {
        guard let theme, prompts[theme] == nil, !pendingPrompts.contains(theme),
              Shell.which("oh-my-posh") != nil else { return }
        pendingPrompts.insert(theme)
        let config = themesDir + "/\(theme).omp.json"
        let home = NSHomeDirectory()
        Task {
            let raw = await Task.detached {
                Shell.capture("oh-my-posh print primary --config '\(config)' --shell pwsh --escape=false --terminal-width 92 --pwd '\(home)/Documents'")
            }.value
            pendingPrompts.remove(theme)
            prompts[theme] = raw
        }
    }

    func colorPreviewHTML(theme: String?, font: String) -> String {
        guard let s = scheme else {
            return Self.page(body: "<div class=\"msg\">\(loadingSchemes ? "Cargando esquemas…" : "Elige un esquema")</div>",
                             bg: RGB(28, 28, 30), fg: RGB(142, 142, 147), font: font)
        }
        let prompt = theme.flatMap { prompts[$0] }
        let body = "<pre>" + Ansi.html(Ansi.sample(prompt: prompt, scheme: s), palette: s.palette, fg: s.foreground, bg: s.background) + "</pre>"
        return Self.page(body: body, bg: s.background, fg: s.foreground, font: font)
    }

    static func page(body: String, bg: RGB, fg: RGB, font: String, extraCSS: String = "") -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; height: 100%; background: \(bg.hex); color: \(fg.hex); overflow: hidden; }
        pre { margin: 0; padding: 14px 16px; font: 13px/1.35 '\(font)', Menlo, monospace; white-space: pre; }
        .msg { color: \(fg.hex); font: 13px -apple-system, sans-serif; display: flex; height: 100%;
               align-items: center; justify-content: center; }
        \(extraCSS)
        </style></head><body>\(body)</body></html>
        """
    }

    /// Escribe (o quita, con nil) el esquema en los terminales marcados.
    func applyScheme(_ scheme: TermScheme?, font: String?) {
        let targets = colorTerminals.filter { $0.installed && colorOn.contains($0.id) }
        guard !targets.isEmpty else { colorLog = ["!Marca al menos un terminal instalado."]; return }
        let what = scheme.map { "esquema \"\($0.name)\"" } ?? "colores por defecto"
        var msgs: [String] = []
        for t in targets {
            switch t.id {
            case "wezterm":
                msgs += WezTerm.apply([("color_scheme", scheme.map { WezTerm.luaString($0.name) })], what: what, font: font)
                if scheme != nil, let path = WezTerm.configPath(forWrite: false),
                   let text = try? String(contentsOfFile: path, encoding: .utf8),
                   WezTerm.find("colors", in: text) != nil {
                    msgs.append("!WezTerm: la configuración también define config.colors, que cambia algunos colores encima del esquema.")
                }
            case "ghostty":
                // colores explícitos: mandan sobre un "theme =" que haya en la configuración
                var c: [(key: String, value: String?)] = [
                    ("background", scheme?.background.hex), ("foreground", scheme?.foreground.hex),
                    ("cursor-color", scheme?.cursor.hex), ("selection-background", scheme?.selection.hex),
                ]
                c += scheme.map { s in (0..<16).map { (key: "palette", value: "\($0)=\(s.palette[$0].hex)" as String?) } }
                    ?? [(key: "palette", value: nil)]
                msgs += ghostty.apply(c, what: what + " (recarga con ⌘⇧,)", section: "Colores", title: scheme?.name)
            case "kitty":
                var c: [(key: String, value: String?)] = [
                    ("background", scheme?.background.hex), ("foreground", scheme?.foreground.hex),
                    ("cursor", scheme?.cursor.hex), ("selection_background", scheme?.selection.hex),
                ]
                c += (0..<16).map { i in (key: "color\(i)", value: scheme?.palette[i].hex) }
                msgs += kitty.apply(c, what: what, section: "Colores", title: scheme?.name)
                _ = Shell.capture("pkill -USR1 -x kitty")
            case "terminal": msgs += TerminalApp.apply(scheme)
            case "tabby": msgs += Tabby.apply(scheme)
            default: break
            }
        }
        colorLog = msgs
        readSchemes()
    }

    // MARK: - Fondo

    /// Lee la configuración de fondo actual de WezTerm para empezar desde ahí.
    func readCurrentBackground() {
        guard let path = WezTerm.configPath(forWrite: false),
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        if let img = WezTerm.unquote(WezTerm.value("window_background_image", in: text)) {
            imagePath = img
            makeThumbnail()
        }
        if let hsb = WezTerm.value("window_background_image_hsb", in: text),
           let r = hsb.range(of: #"brightness\s*=\s*([0-9.]+)"#, options: .regularExpression) {
            let num = hsb[r].split(separator: "=").last.map { $0.trimmingCharacters(in: .whitespaces) }
            if let v = num.flatMap(Double.init) { imageBrightness = min(1, max(0.05, v)) }
        }
        if let v = WezTerm.value("window_background_opacity", in: text).flatMap(Double.init) {
            windowOpacity = min(1, max(0.5, v))
        }
        if let v = WezTerm.value("macos_window_background_blur", in: text).flatMap(Double.init) {
            blur = min(60, max(0, v))
        }
    }

    func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Elige la imagen de fondo del terminal"
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory() + "/Pictures")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        imagePath = url.path
        makeThumbnail()
    }

    func clearImage() {
        imagePath = nil
        imageDataURL = nil
    }

    /// Miniatura JPEG en base64 para la vista previa (la WKWebView no lee archivos locales).
    func makeThumbnail() {
        guard let path = imagePath, let image = NSImage(contentsOfFile: path) else { imageDataURL = nil; return }
        let maxSide: CGFloat = 1200
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height, 1))
        let target = NSSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(target.width), pixelsHigh: Int(target.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: target))
        NSGraphicsContext.restoreGraphicsState()
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return }
        imageDataURL = "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }

    func backgroundPreviewHTML(prompt: String?, font: String) -> String {
        let s = scheme ?? schemes.first { $0.name == currentScheme }
        let bg = s?.background ?? RGB(0, 0, 0)
        let fg = s?.foreground ?? RGB(178, 178, 178)
        let pal = s?.palette ?? Ansi.defaultPalette
        let sampleScheme = s ?? TermScheme(name: "", prefix: "", background: bg, foreground: fg, cursor: fg, selection: fg, palette: pal)
        let text = Ansi.html(Ansi.sample(prompt: prompt, scheme: sampleScheme), palette: pal, fg: fg, bg: bg)
        let image = imageDataURL.map {
            "<div class=\"img\" style=\"background-image:url('\($0)'); filter: brightness(\(imageBrightness));\"></div>"
        } ?? ""
        let css = """
        body { background: linear-gradient(135deg, #3a6186 0%, #89253e 50%, #e2a140 100%); }
        .desk { position: absolute; inset: 0; display: grid; grid-template-columns: repeat(6, 1fr); opacity: .55; }
        .desk div { margin: 18px; border-radius: 10px; background: rgba(255,255,255,.35); }
        .win { position: absolute; inset: 18px 26px; border-radius: 10px; overflow: hidden;
               box-shadow: 0 10px 30px rgba(0,0,0,.45);
               backdrop-filter: blur(\(Int(windowOpacity < 1 ? blur : 0))px); -webkit-backdrop-filter: blur(\(Int(windowOpacity < 1 ? blur : 0))px); }
        .layer { position: absolute; inset: 0; opacity: \(windowOpacity); background: \(bg.hex); }
        .img { position: absolute; inset: 0; background-size: cover; background-position: center; }
        .win pre { position: relative; }
        """
        let desk = "<div class=\"desk\">" + String(repeating: "<div></div>", count: 12) + "</div>"
        let body = "\(desk)<div class=\"win\"><div class=\"layer\">\(image)</div><pre>\(text)</pre></div>"
        return Self.page(body: body, bg: bg, fg: fg, font: font, extraCSS: css)
    }

    /// Copia la imagen a una carpeta estable (si se borra la original, el fondo sigue).
    /// Si su formato no está en `allowed`, la convierte con sips (p. ej. HEIC → JPEG).
    private func storedImage(allowed: Set<String>, convertTo format: String) throws -> String {
        guard let src = imagePath else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(atPath: backgroundsDir, withIntermediateDirectories: true)
        let name = (src as NSString).lastPathComponent
        let ext = (name as NSString).pathExtension.lowercased()
        if allowed.contains(ext) { return try copy(src, to: backgroundsDir + "/\(name)") }

        let dest = backgroundsDir + "/\((name as NSString).deletingPathExtension).\(format == "jpeg" ? "jpg" : format)"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
        p.arguments = ["-s", "format", format, src, "--out", dest]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        return dest
    }

    private func copy(_ src: String, to dest: String) throws -> String {
        let fm = FileManager.default
        if src == dest { return dest }
        if fm.fileExists(atPath: dest) { try fm.removeItem(atPath: dest) }
        try fm.copyItem(atPath: src, toPath: dest)
        return dest
    }

    /// Aplica (o quita, con remove) el fondo en los terminales marcados.
    func applyBackground(remove: Bool, font: String?) {
        var msgs: [String] = []
        let targets = managedTerminals.filter { $0.installed && backgroundOn.contains($0.id) }
        if targets.isEmpty {
            backgroundLog = ["!Marca al menos un terminal instalado."]
            return
        }
        let withImage = !remove && imagePath != nil
        let opacity = remove ? nil : (windowOpacity < 0.995 ? windowOpacity : nil)
        let blurValue = (opacity != nil && blur >= 1) ? blur : nil
        let what = remove ? "fondo quitado" : (withImage ? "fondo con imagen" : "fondo sin imagen")

        for t in targets {
            do {
                switch t.id {
                case "wezterm":
                    let img = withImage ? try storedImage(allowed: ["png", "jpg", "jpeg", "gif", "webp", "bmp"], convertTo: "jpeg") : nil
                    msgs += WezTerm.apply([
                        ("window_background_image", img.map(WezTerm.luaString)),
                        ("window_background_image_hsb", img.map { _ in "{ brightness = \(WezTerm.luaNumber(imageBrightness)), hue = 1.0, saturation = 1.0 }" }),
                        ("window_background_opacity", opacity.map(WezTerm.luaNumber)),
                        ("macos_window_background_blur", blurValue.map { String(Int($0)) }),
                    ], what: what, font: font)
                    if withImage, let path = WezTerm.configPath(forWrite: false),
                       let text = try? String(contentsOfFile: path, encoding: .utf8),
                       WezTerm.find("background", in: text) != nil {
                        msgs.append("!WezTerm: la configuración define config.background (capas), que reemplaza a window_background_image.")
                    }
                case "ghostty":
                    let imageOK = t.atLeast(Terminals.ghosttyImage) != false
                    let img = withImage && imageOK ? try storedImage(allowed: ["png", "jpg", "jpeg"], convertTo: "jpeg") : nil
                    msgs += ghostty.apply([
                        ("background-image", img),
                        ("background-image-fit", img.map { _ in "cover" }),
                        ("background-image-opacity", img.map { _ in WezTerm.luaNumber(imageBrightness) }),
                        ("background-opacity", opacity.map(WezTerm.luaNumber)),
                        ("background-blur", blurValue.map { String(Int($0)) }),
                    ], what: what + " (recarga con ⌘⇧,)", section: "Fondo")
                case "kitty":
                    let blurOK = t.atLeast(Terminals.kittyBlur) != false
                    let layout = t.atLeast(Terminals.kittyCScaled) == false ? "scaled" : "cscaled"
                    let img = withImage ? try storedImage(allowed: ["png"], convertTo: "png") : nil
                    msgs += kitty.apply([
                        ("background_image", img),
                        ("background_image_layout", img.map { _ in layout }),
                        ("background_tint", img.map { _ in WezTerm.luaNumber(1 - imageBrightness) }),
                        ("background_opacity", opacity.map(WezTerm.luaNumber)),
                        ("background_blur", blurOK ? blurValue.map { String(Int($0)) } : nil),
                    ], what: what, section: "Fondo")
                    // Kitty recarga la configuración con SIGUSR1
                    _ = Shell.capture("pkill -USR1 -x kitty")
                default: break
                }
                if !remove {
                    for limit in backgroundLimits(t) where withImage || !limit.contains("imagen") {
                        msgs.append("!\(t.name): \(limit)")
                    }
                    if t.version == nil && t.id != "wezterm" {
                        msgs.append("!\(t.name): no se pudo leer su versión; si no muestra la imagen, actualízalo")
                    }
                }
            } catch {
                msgs.append("!\(t.name): no se pudo preparar la imagen: \(error.localizedDescription)")
            }
        }
        backgroundLog = msgs
    }

    // MARK: - Fuente

    /// Pone la Nerd Font en WezTerm.
    func applyFont(_ family: String) -> [String] {
        let path = WezTerm.configPath(forWrite: true) ?? ""
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        return WezTerm.apply([("font", WezTerm.fontExpr(family, in: text))], what: "fuente \"\(family)\"", font: family)
    }

    /// Fuente configurada hoy en WezTerm (texto Lua), si hay.
    func currentWezTermFont() -> String? {
        guard let path = WezTerm.configPath(forWrite: false),
              let text = try? String(contentsOfFile: path, encoding: .utf8),
              let v = WezTerm.value("font", in: text),
              let r = v.range(of: #"['"]([^'"]+)['"]"#, options: .regularExpression) else { return nil }
        return String(v[r].dropFirst().dropLast())
    }
}
