import Foundation

/// Qué admite un terminal por sí mismo (no lo que hace la app).
enum Support: String {
    case si = "sí", no = "no", plugins = "con plugins", temas = "con temas"
    var ok: Bool { self != .no }
}

/// Terminal conocido, con lo que admite y si está instalado.
struct TerminalInfo: Identifiable {
    let id: String
    let name: String
    let colors: Support
    let image: Support
    let transparency: Support
    let managed: Bool          // la app aplica colores y fondo en este terminal
    let howTo: String          // dónde cambiarlo a mano (lo que la app no toca)
    var cask: String? = nil    // para instalarlo con Homebrew (nil = no se ofrece)
    var installed = false
    var version: String?
    var path: String?

    /// La app aplica colores en este terminal (en Terminal y Tabby, solo colores).
    var colorsManaged: Bool { managed || Terminals.colorsOnly.contains(id) }

    /// Versión mínima de una función: nil = no se sabe la versión instalada.
    func atLeast(_ minimum: String) -> Bool? {
        guard let version else { return nil }
        return Terminals.compare(version, minimum) >= 0
    }
}

enum Terminals {
    // Requisitos de versión de lo que escribe la app
    static let ghosttyImage = "1.2.0"      // background-image
    static let kittyBlur = "0.29.0"        // background_blur
    static let kittyCScaled = "0.29.1"     // background_image_layout cscaled

    /// Terminales donde la app cambia los colores pero no el fondo.
    static let colorsOnly: Set<String> = ["terminal", "tabby"]

    /// Qué hace la app en un terminal (lista para instalar).
    static func appSupport(_ t: TerminalInfo) -> String {
        if t.managed { return "colores y fondo desde la app" }
        return t.colorsManaged ? "colores desde la app" : "solo el prompt (colores y fondo en sus ajustes)"
    }

    private struct Known {
        let info: TerminalInfo
        let apps: [String]
        let binary: String?
    }

    private static let known: [Known] = [
        Known(info: TerminalInfo(id: "wezterm", name: "WezTerm", colors: .si, image: .si, transparency: .si, managed: true,
                                 howTo: "~/.wezterm.lua", cask: "wezterm"),
              apps: ["WezTerm.app"], binary: "wezterm"),
        Known(info: TerminalInfo(id: "ghostty", name: "Ghostty", colors: .si, image: .si, transparency: .si, managed: true,
                                 howTo: "~/.config/ghostty/config", cask: "ghostty"),
              apps: ["Ghostty.app"], binary: "ghostty"),
        Known(info: TerminalInfo(id: "kitty", name: "Kitty", colors: .si, image: .si, transparency: .si, managed: true,
                                 howTo: "~/.config/kitty/kitty.conf", cask: "kitty"),
              apps: ["kitty.app"], binary: "kitty"),
        Known(info: TerminalInfo(id: "terminal", name: "Terminal", colors: .si, image: .no, transparency: .si, managed: false,
                                 howTo: "Ajustes › Perfiles (opacidad y desenfoque)"),
              apps: ["Utilities/Terminal.app", "Terminal.app"], binary: nil),
        Known(info: TerminalInfo(id: "iterm2", name: "iTerm2", colors: .si, image: .si, transparency: .si, managed: false,
                                 howTo: "Ajustes › Profiles › Colors y Window", cask: "iterm2"),
              apps: ["iTerm.app"], binary: nil),
        Known(info: TerminalInfo(id: "alacritty", name: "Alacritty", colors: .si, image: .no, transparency: .si, managed: false,
                                 howTo: "~/.config/alacritty/alacritty.toml ([colors], [window] opacity y blur)"),
              apps: ["Alacritty.app"], binary: "alacritty"),
        Known(info: TerminalInfo(id: "warp", name: "Warp", colors: .temas, image: .temas, transparency: .si, managed: false,
                                 howTo: "Settings › Appearance › Themes (un tema propio puede llevar imagen)", cask: "warp"),
              apps: ["Warp.app"], binary: nil),
        Known(info: TerminalInfo(id: "tabby", name: "Tabby", colors: .si, image: .no, transparency: .si, managed: false,
                                 howTo: "Ajustes › Window (opacidad y vibrancy)", cask: "tabby"),
              apps: ["Tabby.app"], binary: nil),
        Known(info: TerminalInfo(id: "hyper", name: "Hyper", colors: .si, image: .plugins, transparency: .si, managed: false,
                                 howTo: "~/.hyper.js (colores y CSS; imagen con plugins)"),
              apps: ["Hyper.app"], binary: nil),
        Known(info: TerminalInfo(id: "rio", name: "Rio", colors: .si, image: .si, transparency: .si, managed: false,
                                 howTo: "~/.config/rio/config.toml", cask: "rio"),
              apps: ["Rio.app"], binary: "rio"),
    ]

    static func cask(_ id: String) -> String? { known.first { $0.info.id == id }?.info.cask }

    /// Todos los terminales conocidos, con su estado de instalación y versión.
    static func detect() -> [TerminalInfo] {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let roots = ["/Applications", home + "/Applications", "/System/Applications"]
        return known.map { k in
            var info = k.info
            let app = k.apps.lazy.flatMap { a in roots.map { "\($0)/\(a)" } }.first { fm.fileExists(atPath: $0) }
            let bin = k.binary.flatMap { Shell.which($0) }
            info.installed = app != nil || bin != nil
            info.path = app ?? bin
            // Primero el comando (WezTerm.app dice "0.1.0" en su Info.plist), luego la app
            if let bin {
                let out = Shell.capture("'\(bin)' --version 2>/dev/null | head -1")
                if let r = out.range(of: #"\d+(?:[.-][0-9A-Za-z]+)+"#, options: .regularExpression) {
                    info.version = String(out[r])
                }
            }
            if info.version == nil, let app,
               let v = Bundle(path: app)?.infoDictionary?["CFBundleShortVersionString"] as? String {
                info.version = v
            }
            return info
        }
    }

    /// Compara versiones "1.2.10" con "1.2.3" por números. Devuelve -1, 0 o 1.
    static func compare(_ a: String, _ b: String) -> Int {
        func nums(_ s: String) -> [Int] {
            s.split(whereSeparator: { !$0.isNumber && $0 != "." }).first.map { $0.split(separator: ".").map { Int($0) ?? 0 } } ?? []
        }
        let x = nums(a), y = nums(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p < q ? -1 : 1 }
        }
        return 0
    }
}
