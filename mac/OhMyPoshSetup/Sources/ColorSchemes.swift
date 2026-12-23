import Foundation

struct RGB: Hashable, Sendable {
    var r: Int, g: Int, b: Int

    init(_ r: Int, _ g: Int, _ b: Int) { self.r = r; self.g = g; self.b = b }

    /// "#rrggbb" (o "#rrggbbaa": se ignora el alfa).
    init?(hex: String?) {
        guard let hex, hex.hasPrefix("#"), hex.count >= 7,
              let v = Int(hex.dropFirst().prefix(6), radix: 16) else { return nil }
        self.init((v >> 16) & 255, (v >> 8) & 255, v & 255)
    }

    var hex: String { String(format: "#%02x%02x%02x", r, g, b) }
}

/// Esquema de colores del terminal (formato del catálogo de WezTerm).
struct TermScheme: Identifiable, Hashable, Sendable {
    let name: String
    let prefix: String
    let background: RGB
    let foreground: RGB
    let cursor: RGB
    let selection: RGB
    let palette: [RGB]          // 16: normales y brillantes

    var id: String { name }

    /// Fondo oscuro según su luminancia percibida.
    var isDark: Bool {
        0.299 * Double(background.r) + 0.587 * Double(background.g) + 0.114 * Double(background.b) < 128
    }

    /// Página del esquema en wezterm.org (el ancla es el slug de mkdocs).
    var webURL: URL? {
        var slug = name.lowercased().replacingOccurrences(of: #"[^\w\s-]"#, with: "", options: .regularExpression)
        slug = slug.replacingOccurrences(of: #"\s+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let p = prefix.lowercased().addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? prefix
        return URL(string: "https://wezterm.org/colorschemes/\(p)/index.html#\(slug)")
    }
}

/// Catálogo de esquemas de WezTerm (~1000, los mismos nombres que acepta config.color_scheme).
enum ColorCatalog {
    static let url = URL(string: "https://raw.githubusercontent.com/wezterm/wezterm/main/docs/colorschemes/data.json")!
    static var cacheFile: String { NSHomeDirectory() + "/.cache/oh-my-posh/colorschemes.json" }
    static let maxAge: TimeInterval = 30 * 24 * 3600

    /// Caché reciente; si no, descarga; si falla, caché vieja; y por último la copia incluida en la app.
    static func load() async -> (schemes: [TermScheme], source: String) {
        let fm = FileManager.default
        let cacheURL = URL(fileURLWithPath: cacheFile)
        let age = (try? fm.attributesOfItem(atPath: cacheFile)[.modificationDate] as? Date).map { Date().timeIntervalSince($0) }

        if let age, age < maxAge, let data = try? Data(contentsOf: cacheURL), let list = parse(data) {
            return (list, "caché local")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        if let (data, _) = try? await URLSession.shared.data(for: request), let list = parse(data) {
            try? fm.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cacheURL)
            return (list, "wezterm.org, descargado")
        }
        if let data = try? Data(contentsOf: cacheURL), let list = parse(data) {
            return (list, "caché local, sin conexión")
        }
        if let bundled = Bundle.main.url(forResource: "colorschemes", withExtension: "json"),
           let data = try? Data(contentsOf: bundled), let list = parse(data) {
            return (list, "copia incluida en la app")
        }
        return ([], "ninguna")
    }

    static func parse(_ data: Data) -> [TermScheme]? {
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        var seen = Set<String>()
        var list: [TermScheme] = []
        for entry in array {
            guard let c = entry["colors"] as? [String: Any], let m = entry["metadata"] as? [String: Any],
                  let name = m["name"] as? String, !name.trimmingCharacters(in: .whitespaces).isEmpty,
                  let ansi = c["ansi"] as? [String], let brights = c["brights"] as? [String],
                  let bg = RGB(hex: c["background"] as? String), let fg = RGB(hex: c["foreground"] as? String)
            else { continue }
            let pal = (ansi + brights).compactMap { RGB(hex: $0) }
            guard pal.count == 16, seen.insert(name.lowercased()).inserted else { continue }
            list.append(TermScheme(
                name: name,
                prefix: (m["prefix"] as? String) ?? String(name.prefix(1)).lowercased(),
                background: bg, foreground: fg,
                cursor: RGB(hex: c["cursor_bg"] as? String) ?? fg,
                selection: RGB(hex: c["selection_bg"] as? String) ?? fg,
                palette: pal))
        }
        list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return list.isEmpty ? nil : list
    }
}

// MARK: - ANSI → HTML

/// Convierte la salida ANSI de `oh-my-posh print primary` en HTML con colores.
enum Ansi {
    /// Paleta por defecto de WezTerm, para cuando no hay esquema.
    static let defaultPalette: [RGB] = [
        "#000000", "#cc5555", "#55cc55", "#cdcd55", "#5455cb", "#cc55cc", "#7acaca", "#cccccc",
        "#555555", "#ff5555", "#55ff55", "#ffff55", "#5555ff", "#ff55ff", "#55ffff", "#ffffff",
    ].compactMap { RGB(hex: $0) }

    private static func ansi256(_ n: Int, _ pal: [RGB]) -> RGB {
        if n < 16 { return pal[max(0, n)] }
        if n < 232 {
            let v = [0, 95, 135, 175, 215, 255], k = n - 16
            return RGB(v[k / 36], v[(k / 6) % 6], v[k % 6])
        }
        let g = min(255, 8 + (n - 232) * 10)
        return RGB(g, g, g)
    }

    static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// HTML (spans con estilo en línea) del texto ANSI. Los colores por defecto se dejan sin estilo.
    static func html(_ input: String, palette: [RGB], fg defFg: RGB, bg defBg: RGB) -> String {
        let pal = palette.count == 16 ? palette : defaultPalette
        var text = input
        for pattern in [#"\x1b\][^\x07\x1b]*(\x07|\x1b\\)"#, #"\x1b[78=>]"#, #"\x1b\[[0-9;?]*[A-Za-ln-z]"#] {
            text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\u{07}", with: "")
            .replacingOccurrences(of: "⠀", with: " ")

        var out = ""
        var fg: RGB?, bg: RGB?, bold = false, reverse = false
        func emit(_ s: String) {
            guard !s.isEmpty else { return }
            var f = fg, b = bg
            if reverse { (f, b) = (b ?? defBg, f ?? defFg) }
            var style = ""
            if let f { style += "color:\(f.hex);" }
            if let b { style += "background:\(b.hex);" }
            if bold { style += "font-weight:bold;" }
            out += style.isEmpty ? escapeHTML(s) : "<span style=\"\(style)\">\(escapeHTML(s))</span>"
        }

        let rx = try! NSRegularExpression(pattern: #"\x1b\[([0-9;]*)m"#)
        let ns = text as NSString
        var pos = 0
        for m in rx.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > pos { emit(ns.substring(with: NSRange(location: pos, length: m.range.location - pos))) }
            pos = m.range.location + m.range.length
            let codes = ns.substring(with: m.range(at: 1)).split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
            var i = 0
            while i < codes.count {
                let c = codes[i]
                switch c {
                case 0: fg = nil; bg = nil; bold = false; reverse = false
                case 1: bold = true
                case 22: bold = false
                case 7: reverse = true
                case 27: reverse = false
                case 39: fg = nil
                case 49: bg = nil
                case 30...37: fg = pal[c - 30]
                case 90...97: fg = pal[c - 90 + 8]
                case 40...47: bg = pal[c - 40]
                case 100...107: bg = pal[c - 100 + 8]
                case 38, 48:
                    var col: RGB?
                    if i + 4 < codes.count, codes[i + 1] == 2 {
                        col = RGB(min(255, codes[i + 2]), min(255, codes[i + 3]), min(255, codes[i + 4])); i += 4
                    } else if i + 2 < codes.count, codes[i + 1] == 5 {
                        col = ansi256(codes[i + 2], pal); i += 2
                    }
                    if c == 38 { fg = col } else { bg = col }
                default: break
                }
                i += 1
            }
        }
        if pos < ns.length { emit(ns.substring(from: pos)) }
        return out.trimmingCharacters(in: .newlines)
    }

    /// Prompt de ejemplo, salida de git, mensajes y los 16 colores, con la paleta del esquema.
    static func sample(prompt: String?, scheme s: TermScheme) -> String {
        let e = "\u{1b}["
        var t = ""
        if let prompt, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            t += prompt.trimmingCharacters(in: .newlines)
        } else {
            t += "\(e)32m~/Documents\(e)0m ❯ "
        }
        t += "\(e)0mgit status\n"
        t += "En la rama main\n"
        t += "Cambios no preparados para el commit:\n"
        t += "  \(e)31mmodificado:   README.md\(e)0m\n"
        t += "  \(e)32mnuevo:        Sources/ColorSchemes.swift\(e)0m\n"
        t += "\(e)32m✔ listo\(e)0m  \(e)33m⚠ aviso\(e)0m  \(e)31m✖ error\(e)0m  \(e)34minfo\(e)0m  \(e)35mmagenta\(e)0m  \(e)36mcian\(e)0m  \(e)90m# comentario\(e)0m\n"
        for row in 0..<2 {
            for i in 0..<8 { t += "\(e)\((row == 0 ? 40 : 100) + i)m     \(e)0m " }
            t += "\n"
        }
        t += "\(e)0m❯ \(e)48;2;\(s.cursor.r);\(s.cursor.g);\(s.cursor.b)m \(e)0m"
        return t
    }
}
