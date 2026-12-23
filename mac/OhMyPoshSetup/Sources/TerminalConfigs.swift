import Foundation

/// Copias de seguridad: una por archivo y por ejecución de la app, antes del primer cambio.
enum Backup {
    @MainActor private static var done: Set<String> = []

    static let stamp: String = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMddHHmmss"
        return f.string(from: Date())
    }()

    /// Copia `<archivo>.backup_omp_<fecha>` si el archivo existe y aún no se copió. Devuelve la ruta.
    @MainActor static func once(_ path: String) throws -> String? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path), !done.contains(path) else { return nil }
        var backup = path + ".backup_omp_" + stamp
        var n = 2
        while fm.fileExists(atPath: backup) {
            backup = path + ".backup_omp_" + stamp + "-\(n)"
            n += 1
        }
        try fm.copyItem(atPath: path, toPath: backup)
        done.insert(path)
        return backup
    }
}

// MARK: - WezTerm (Lua)

/// Edita el archivo de configuración de WezTerm sin reescribirlo entero:
/// cambia, agrega o quita sentencias `config.<clave> = <valor>`.
enum WezTerm {
    static var home: String { NSHomeDirectory() }

    static var installed: Bool {
        Shell.which("wezterm") != nil
            || FileManager.default.fileExists(atPath: "/Applications/WezTerm.app")
            || FileManager.default.fileExists(atPath: home + "/Applications/WezTerm.app")
    }

    /// Archivo que lee WezTerm: $WEZTERM_CONFIG_FILE, ~/.wezterm.lua o ~/.config/wezterm/wezterm.lua.
    /// Para escribir, si no existe ninguno: ~/.wezterm.lua.
    static func configPath(forWrite: Bool) -> String? {
        if let env = ProcessInfo.processInfo.environment["WEZTERM_CONFIG_FILE"], !env.isEmpty { return env }
        let dot = home + "/.wezterm.lua"
        let xdg = home + "/.config/wezterm/wezterm.lua"
        let fm = FileManager.default
        if fm.fileExists(atPath: dot) { return dot }
        if fm.fileExists(atPath: xdg) { return xdg }
        return forWrite ? dot : nil
    }

    static func luaString(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
    }

    static func luaNumber(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }

    /// Ubicación de una sentencia `<var>.clave = valor` (o `clave = valor,` dentro de `return { … }`).
    struct Statement {
        var lineStart: Int      // inicio de la línea
        var valueStart: Int
        var valueEnd: Int       // fin del valor (sin coma, comentario ni espacios)
        var end: Int            // después del salto de línea
    }

    /// Busca la primera sentencia que asigna `key`. El valor puede ocupar varias líneas (tablas).
    static func find(_ key: String, in text: String) -> Statement? {
        let ns = text as NSString
        let pattern = #"^[ \t]*(?:[A-Za-z_]\w*\.)?"# + NSRegularExpression.escapedPattern(for: key) + #"[ \t]*=[ \t]*"#
        guard let rx = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]),
              let m = rx.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))
        else { return nil }

        // Recorre el valor respetando cadenas, comentarios y llaves hasta el fin de línea con profundidad 0
        let start = m.range.location + m.range.length
        var i = start, depth = 0, valueEnd = start
        let len = ns.length
        func ch(_ k: Int) -> unichar { k < len ? ns.character(at: k) : 0 }
        let nl: unichar = 10, quote1: unichar = 39, quote2: unichar = 34, backslash: unichar = 92
        while i < len {
            let c = ch(i)
            if c == quote1 || c == quote2 {
                var j = i + 1
                while j < len, ch(j) != c, ch(j) != nl { j += ch(j) == backslash ? 2 : 1 }
                i = min(j + 1, len); valueEnd = i; continue
            }
            if c == 91, ch(i + 1) == 91 {   // [[ cadena larga ]]
                let close = ns.range(of: "]]", options: [], range: NSRange(location: i + 2, length: len - i - 2))
                i = close.location == NSNotFound ? len : close.location + 2; valueEnd = i; continue
            }
            if c == 45, ch(i + 1) == 45 {   // -- comentario hasta fin de línea
                while i < len, ch(i) != nl { i += 1 }
                continue
            }
            if c == nl {
                if depth <= 0 { break }
                i += 1; continue
            }
            if c == 123 || c == 40 || c == 91 { depth += 1 }       // { ( [
            if c == 125 || c == 41 || c == 93 { depth -= 1 }       // } ) ]
            if c != 32 && c != 9 && c != 13 { valueEnd = i + 1 }
            i += 1
        }
        // sin la coma final (forma de tabla)
        var ve = valueEnd
        while ve > start, [44, 32, 9].contains(ch(ve - 1)) { ve -= 1 }
        let end = i < len ? i + 1 : len
        let lineStart = ns.lineRange(for: NSRange(location: m.range.location, length: 0)).location
        return Statement(lineStart: lineStart, valueStart: start, valueEnd: ve, end: end)
    }

    /// Valor (texto Lua) de una clave, si está asignada.
    static func value(_ key: String, in text: String) -> String? {
        guard let s = find(key, in: text) else { return nil }
        return (text as NSString).substring(with: NSRange(location: s.valueStart, length: s.valueEnd - s.valueStart))
    }

    /// Cadena Lua '…' o "…" sin comillas.
    static func unquote(_ lua: String?) -> String? {
        guard let lua, lua.count >= 2, let f = lua.first, f == "'" || f == "\"", lua.last == f else { return nil }
        return String(lua.dropFirst().dropLast())
            .replacingOccurrences(of: "\\'", with: "'").replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    enum EditError: LocalizedError {
        case unknownFormat(String)
        var errorDescription: String? {
            switch self { case .unknownFormat(let p): return "no se reconoce el formato de \(p)" }
        }
    }

    /// Pone (valor) o quita (nil) cada clave. Devuelve el texto nuevo.
    static func edit(_ text: String, _ changes: [(key: String, value: String?)], path: String) throws -> String {
        var text = text
        for (key, value) in changes {
            // quitar todas las asignaciones repetidas salvo la primera (o todas si se quita)
            while let s = find(key, in: text) {
                let ns = text as NSString
                if let value {
                    text = ns.replacingCharacters(in: NSRange(location: s.valueStart, length: s.valueEnd - s.valueStart), with: value)
                    // ¿queda otra más abajo? quitarla
                    let base = s.valueStart + (value as NSString).length
                    let after = (text as NSString).substring(from: base)
                    if let dup = find(key, in: after) {
                        text = (text as NSString).replacingCharacters(
                            in: NSRange(location: base + dup.lineStart, length: dup.end - dup.lineStart), with: "")
                        continue
                    }
                    break
                } else {
                    text = ns.replacingCharacters(in: NSRange(location: s.lineStart, length: s.end - s.lineStart), with: "")
                }
            }
            guard let value, find(key, in: text) == nil else { continue }
            text = try insert(key, value, into: text, path: path)
        }
        // no dejar varias líneas en blanco seguidas
        return text.replacingOccurrences(of: #"\n(?:[ \t]*\n){2,}"#, with: "\n\n", options: .regularExpression)
    }

    private static func insert(_ key: String, _ value: String, into text: String, path: String) throws -> String {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        // antes del último "return config"
        if let rx = try? NSRegularExpression(pattern: #"^[ \t]*return[ \t]+([A-Za-z_]\w*)[ \t]*$"#, options: .anchorsMatchLines),
           let m = rx.matches(in: text, range: all).last {
            let v = ns.substring(with: m.range(at: 1))
            // si hay una línea en blanco antes del return, insertar encima de ella
            var at = m.range.location
            if at >= 2, ns.substring(with: NSRange(location: at - 2, length: 2)) == "\n\n" { at -= 1 }
            return ns.replacingCharacters(in: NSRange(location: at, length: 0), with: "\(v).\(key) = \(value)\n")
        }
        // configuración como tabla: "return {"
        if let rx = try? NSRegularExpression(pattern: #"^[ \t]*return[ \t]*\{[ \t]*\n"#, options: .anchorsMatchLines),
           let m = rx.firstMatch(in: text, range: all) {
            return ns.replacingCharacters(in: NSRange(location: m.range.location + m.range.length, length: 0),
                                          with: "  \(key) = \(value),\n")
        }
        throw EditError.unknownFormat(path)
    }

    /// Expresión Lua para la fuente, usando `wezterm` si el archivo ya lo define.
    static func fontExpr(_ family: String, in text: String) -> String {
        let hasLocal = text.range(of: #"local[ \t]+wezterm[ \t]*=[ \t]*require"#, options: .regularExpression) != nil
        return (hasLocal ? "wezterm" : "require('wezterm')") + ".font(\(luaString(family)))"
    }

    static func newConfig(font: String?) -> String {
        var lines = ["local wezterm = require 'wezterm'", "local config = wezterm.config_builder()", ""]
        if let font { lines.append("config.font = wezterm.font(\(luaString(font)))") }
        lines += ["", "return config", ""]
        return lines.joined(separator: "\n")
    }

    /// Aplica los cambios al archivo (lo crea si no existe). Mensajes con "!" al inicio son avisos.
    @MainActor
    static func apply(_ changes: [(key: String, value: String?)], what: String, font: String?) -> [String] {
        guard let path = configPath(forWrite: true) else { return ["!WezTerm: sin ruta de configuración"] }
        let fm = FileManager.default
        do {
            var created = false
            var text: String
            if fm.fileExists(atPath: path) {
                text = try String(contentsOfFile: path, encoding: .utf8)
            } else {
                if changes.allSatisfy({ $0.value == nil }) { return ["WezTerm: no hay configuración, ya usa los valores por defecto"] }
                try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                text = newConfig(font: font)
                created = true
            }
            let updated = try edit(text, changes, path: path)
            if updated == text && !created { return ["WezTerm: sin cambios (\(what))"] }
            let backup = try Backup.once(path)
            try updated.write(toFile: path, atomically: true, encoding: .utf8)
            var msg = "WezTerm: \(what)"
            if created { msg += " (configuración nueva: \(path))" }
            if let backup { msg += " (copia: \((backup as NSString).lastPathComponent))" }
            if created {
                // WezTerm solo vigila el archivo que cargó al abrirse: uno nuevo no se recarga solo
                return [msg, "!WezTerm: es su primera configuración; si ya estaba abierto, pulsa ⌘R en WezTerm (o ciérralo y ábrelo) para cargarla."]
            }
            return [msg]
        } catch {
            return ["!WezTerm: no se pudo editar \(path): \(error.localizedDescription)"]
        }
    }
}

// MARK: - Ghostty y Kitty (clave valor por línea)

/// Terminal cuyo archivo de configuración tiene una opción por línea:
/// Ghostty `clave = valor`, Kitty `clave valor`.
struct LineConfigTerminal {
    let id: String
    let name: String
    let appNames: [String]
    let binary: String
    let separator: String      // " = " (Ghostty) o " " (Kitty)
    let candidates: [String]   // rutas posibles, la primera existente gana; si no, la primera

    /// Encabezado del bloque que escribe la app: "# ── Fondo (Oh My Posh Setup)", "# ── Colores (Oh My Posh Setup): Nord".
    static func marker(_ section: String) -> String { "# ── \(section) (Oh My Posh Setup)" }

    var installed: Bool {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        return Shell.which(binary) != nil
            || appNames.contains { fm.fileExists(atPath: "/Applications/\($0)") || fm.fileExists(atPath: home + "/Applications/\($0)") }
    }

    var configPath: String {
        candidates.first { FileManager.default.fileExists(atPath: $0) } ?? candidates[0]
    }

    static var ghostty: LineConfigTerminal {
        let home = NSHomeDirectory()
        let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] ?? home + "/.config"
        return LineConfigTerminal(
            id: "ghostty", name: "Ghostty", appNames: ["Ghostty.app"], binary: "ghostty", separator: " = ",
            candidates: [xdg + "/ghostty/config",
                         xdg + "/ghostty/config.ghostty",
                         home + "/Library/Application Support/com.mitchellh.ghostty/config",
                         home + "/Library/Application Support/com.mitchellh.ghostty/config.ghostty"])
    }

    static var kitty: LineConfigTerminal {
        let home = NSHomeDirectory()
        let env = ProcessInfo.processInfo.environment
        let dir = env["KITTY_CONFIG_DIRECTORY"] ?? (env["XDG_CONFIG_HOME"] ?? home + "/.config") + "/kitty"
        return LineConfigTerminal(
            id: "kitty", name: "Kitty", appNames: ["kitty.app"], binary: "kitty", separator: " ",
            candidates: [dir + "/kitty.conf"])
    }

    private func keyRegex(_ key: String) -> NSRegularExpression {
        let sep = separator.contains("=") ? #"[ \t]*="# : #"[ \t]"#
        return try! NSRegularExpression(pattern: #"^[ \t]*"# + NSRegularExpression.escapedPattern(for: key) + sep + #".*$"#,
                                        options: .anchorsMatchLines)
    }

    /// Valor actual de una opción (la última asignación manda).
    func value(_ key: String, in text: String) -> String? {
        let ns = text as NSString
        guard let m = keyRegex(key).matches(in: text, range: NSRange(location: 0, length: ns.length)).last else { return nil }
        let line = ns.substring(with: m.range).trimmingCharacters(in: .whitespaces)
        let rest = line.dropFirst(key.count).drop { $0 == " " || $0 == "\t" || $0 == "=" }
        return String(rest).trimmingCharacters(in: .whitespaces)
    }

    /// Quita todas las líneas de cada opción y agrega las nuevas en un bloque marcado al final.
    /// `title` se agrega al encabezado (p. ej. el nombre del esquema).
    func edit(_ text: String, _ changes: [(key: String, value: String?)], section: String, title: String? = nil) -> String {
        var lines = text.components(separatedBy: "\n")
        for (key, _) in changes {
            let rx = keyRegex(key)
            lines.removeAll { rx.firstMatch(in: $0, range: NSRange(location: 0, length: ($0 as NSString).length)) != nil }
        }
        let marker = Self.marker(section)
        lines.removeAll { $0.trimmingCharacters(in: .whitespaces).hasPrefix(marker) }
        // sin líneas en blanco repetidas ni al final
        lines = lines.enumerated().filter { i, l in
            !(l.trimmingCharacters(in: .whitespaces).isEmpty && i > 0 && lines[i - 1].trimmingCharacters(in: .whitespaces).isEmpty)
        }.map(\.element)
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        let set = changes.compactMap { c in c.value.map { "\(c.key)\(separator)\($0)" } }
        if !set.isEmpty {
            if !lines.isEmpty { lines.append("") }
            lines.append(marker + (title.map { ": \($0)" } ?? ""))
            lines += set
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Título del bloque de una sección (p. ej. el esquema aplicado), si existe.
    func sectionTitle(_ section: String) -> String? {
        guard let text = try? String(contentsOfFile: configPath, encoding: .utf8) else { return nil }
        let marker = Self.marker(section) + ": "
        return text.components(separatedBy: "\n").lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix(marker) }
            .map { String($0.dropFirst(marker.count)) }
    }

    @MainActor
    func apply(_ changes: [(key: String, value: String?)], what: String, section: String, title: String? = nil) -> [String] {
        let path = configPath
        let fm = FileManager.default
        do {
            let exists = fm.fileExists(atPath: path)
            if !exists && changes.allSatisfy({ $0.value == nil }) { return ["\(name): no hay configuración, ya usa los valores por defecto"] }
            let text = exists ? try String(contentsOfFile: path, encoding: .utf8) : ""
            let updated = edit(text, changes, section: section, title: title)
            if updated == text { return ["\(name): sin cambios (\(what))"] }
            try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            let backup = try Backup.once(path)
            try updated.write(toFile: path, atomically: true, encoding: .utf8)
            var msg = "\(name): \(what)"
            if let backup { msg += " (copia: \((backup as NSString).lastPathComponent))" }
            return [msg]
        } catch {
            return ["!\(name): no se pudo editar \(path): \(error.localizedDescription)"]
        }
    }
}
