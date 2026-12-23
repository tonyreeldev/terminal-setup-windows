import AppKit
import Foundation

// MARK: - Terminal (la app de macOS)

/// Colores en Terminal: un perfil propio, copia del que se usaba, con los colores del esquema.
/// Terminal cerrado → se escriben sus preferencias. Abierto → se importa un `.terminal` con AppleScript,
/// porque al salir pisaría lo que se escriba en las preferencias.
@MainActor
enum TerminalApp {
    static let bundleID = "com.apple.Terminal"
    static let profile = "Oh My Posh Setup"
    private static let schemeKey = "OhMyPoshSetupScheme"
    private static let previousKey = "OhMyPoshSetupPrevious"
    private static let defaultKey = "Default Window Settings"
    private static let startupKey = "Startup Window Settings"
    private static let windowsKey = "Window Settings"
    private static var backedUp = false

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    static func pref(_ key: String) -> Any? {
        CFPreferencesAppSynchronize(bundleID as CFString)
        return CFPreferencesCopyAppValue(key as CFString, bundleID as CFString)
    }

    private static var profiles: [String: Any] { pref(windowsKey) as? [String: Any] ?? [:] }

    /// Esquema aplicado, si el perfil de la app es el perfil por defecto.
    static func currentScheme() -> String? {
        guard pref(defaultKey) as? String == profile else { return nil }
        return (profiles[profile] as? [String: Any])?[schemeKey] as? String
    }

    private static func color(_ c: RGB) -> Data? {
        let color = NSColor(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
        return try? NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: false)
    }

    /// Copia del perfil por defecto con los colores del esquema; recuerda cuál era para poder volver.
    static func makeProfile(_ s: TermScheme) -> [String: Any] {
        let current = pref(defaultKey) as? String ?? "Basic"
        var p = profiles[current] as? [String: Any] ?? [:]
        if current != profile { p[previousKey] = current }
        p["name"] = profile
        p["type"] = "Window Settings"
        if p["ProfileCurrentVersion"] == nil { p["ProfileCurrentVersion"] = 2.07 }
        p[schemeKey] = s.name
        p["BackgroundColor"] = color(s.background)
        p["TextColor"] = color(s.foreground)
        p["TextBoldColor"] = color(s.foreground)
        p["CursorColor"] = color(s.cursor)
        p["SelectionColor"] = color(s.selection)
        let names = ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"]
        for (i, n) in names.enumerated() {
            p["ANSI\(n)Color"] = color(s.palette[i])
            p["ANSIBright\(n)Color"] = color(s.palette[i + 8])
        }
        return p
    }

    private static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Ejecuta un AppleScript; nil si salió bien, o el mensaje de error.
    private static func osascript(_ source: String) -> String? {
        let p = Process()
        let err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", source]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = err
        do { try p.run() } catch { return error.localizedDescription }
        let data = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus != 0 else { return nil }
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "código \(p.terminationStatus)" : text
    }

    /// Copia de las preferencias, una vez por ejecución. Devuelve la nota para el mensaje.
    private static func backup() -> String {
        guard !backedUp else { return "" }
        let path = NSHomeDirectory() + "/Library/Preferences/com.apple.Terminal.plist.backup_omp_" + Backup.stamp
        _ = Shell.capture("defaults export com.apple.Terminal '\(path)'")
        guard FileManager.default.fileExists(atPath: path) else { return "" }
        backedUp = true
        return " · copia: " + (path as NSString).lastPathComponent
    }

    static func apply(_ scheme: TermScheme?) -> [String] {
        guard let scheme else { return reset() }
        let note = backup()
        let p = makeProfile(scheme)
        let what = "Terminal: esquema \"\(scheme.name)\""

        if !isRunning {
            var all = profiles
            all[profile] = p
            set(all, defaultProfile: profile)
            guard CFPreferencesAppSynchronize(bundleID as CFString) else {
                return ["!Terminal: no se pudieron guardar sus preferencias"]
            }
            return [what + " en el perfil \"\(profile)\", ahora el perfil por defecto" + note]
        }

        let dir = NSHomeDirectory() + "/.config/oh-my-posh-setup/terminal"
        let file = dir + "/\(profile).terminal"
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: p, format: .xml, options: 0)
                .write(to: URL(fileURLWithPath: file))
        } catch {
            return ["!Terminal: no se pudo crear \(file): \(error.localizedDescription)"]
        }
        // Al importar con el perfil ya existente, Terminal crearía «… 1»: antes se borra, y para poder
        // borrarlo se deja de usar (se pasa al perfil anterior).
        let previous = quote(p[previousKey] as? String ?? "Basic")
        let name = quote(profile)
        let script = """
        tell application "Terminal"
            if (name of every settings set) contains \(name) then
                set p to settings set \(previous)
                if name of default settings is \(name) then set default settings to p
                if name of startup settings is \(name) then set startup settings to p
                repeat with w in windows
                    repeat with t in tabs of w
                        if name of current settings of t is \(name) then set current settings of t to p
                    end repeat
                end repeat
                set n to 0
                repeat while ((name of every settings set) contains \(name)) and n < 10
                    delete settings set \(name)
                    set n to n + 1
                end repeat
            end if
            set oldIDs to id of every window
            open POSIX file \(quote(file))
            set tries to 0
            repeat until (((name of every settings set) contains \(name)) and (count windows) > (count oldIDs)) or tries > 30
                delay 0.1
                set tries to tries + 1
            end repeat
            -- importar el archivo abre una ventana nueva: se cierra. Con el shell vivo, Terminal
            -- pide confirmación al cerrar; por eso primero se sale del shell.
            set newIDs to id of every window
            repeat with wid in newIDs
                set wid to contents of wid
                if oldIDs does not contain wid then
                    try
                        set w to window id wid
                        do script "exit" in tab 1 of w
                        set n to 0
                        repeat while (count of processes of tab 1 of w) > 0 and n < 30
                            delay 0.1
                            set n to n + 1
                        end repeat
                        close w
                    end try
                end if
            end repeat
            set s to settings set \(name)
            set default settings to s
            set startup settings to s
            repeat with w in windows
                repeat with t in tabs of w
                    set current settings of t to s
                end repeat
            end repeat
        end tell
        """
        if let error = osascript(script) {
            return ["!Terminal: no se pudo aplicar (\(error)). Revisa Ajustes del Sistema › Privacidad › Automatización."]
        }
        return [what + " en el perfil \"\(profile)\", ahora el perfil por defecto y en las pestañas abiertas" + note]
    }

    private static func set(_ all: [String: Any], defaultProfile: String) {
        let app = bundleID as CFString
        CFPreferencesSetAppValue(windowsKey as CFString, all as CFDictionary, app)
        CFPreferencesSetAppValue(defaultKey as CFString, defaultProfile as CFString, app)
        CFPreferencesSetAppValue(startupKey as CFString, defaultProfile as CFString, app)
    }

    /// Vuelve al perfil que había antes y borra el de la app.
    private static func reset() -> [String] {
        guard let mine = profiles[profile] as? [String: Any] else {
            return ["Terminal: sin cambios (no usa el perfil de la app)"]
        }
        let note = backup()
        let previous = mine[previousKey] as? String ?? "Basic"
        if isRunning {
            let name = quote(profile)
            let script = """
            tell application "Terminal"
                set p to settings set \(quote(previous))
                if name of default settings is \(name) then set default settings to p
                if name of startup settings is \(name) then set startup settings to p
                repeat with w in windows
                    repeat with t in tabs of w
                        if name of current settings of t is \(name) then set current settings of t to p
                    end repeat
                end repeat
                set n to 0
                repeat while ((name of every settings set) contains \(name)) and n < 10
                    delete settings set \(name)
                    set n to n + 1
                end repeat
            end tell
            """
            if let error = osascript(script) {
                return ["!Terminal: no se pudo volver al perfil \"\(previous)\" (\(error)). Revisa Ajustes del Sistema › Privacidad › Automatización."]
            }
        } else {
            var all = profiles
            all[profile] = nil
            let wasDefault = pref(defaultKey) as? String == profile
            set(all, defaultProfile: wasDefault ? previous : pref(defaultKey) as? String ?? previous)
            guard CFPreferencesAppSynchronize(bundleID as CFString) else {
                return ["!Terminal: no se pudieron guardar sus preferencias"]
            }
        }
        return ["Terminal: vuelve al perfil \"\(previous)\"" + note]
    }
}

// MARK: - Tabby (YAML)

/// Colores en Tabby: reemplaza solo `terminal.colorScheme` (y `lightColorScheme` si usa el modo claro
/// o automático) en su config.yaml, sin tocar el resto del archivo.
enum Tabby {
    static var configPath: String {
        let env = ProcessInfo.processInfo.environment["TABBY_CONFIG_DIRECTORY"] ?? ""
        return (env.isEmpty ? NSHomeDirectory() + "/Library/Application Support/tabby" : env) + "/config.yaml"
    }

    static var isRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.lastPathComponent == "Tabby.app" }
    }

    private static func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }
    private static func isContent(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return !t.isEmpty && !t.hasPrefix("#")
    }

    /// Líneas de `key:` y todo lo que cuelga de ella, dentro de `range`, con la sangría `level`.
    static func block(_ key: String, in lines: [String], range: Range<Int>, level: Int) -> Range<Int>? {
        guard let start = range.first(where: {
            indent(lines[$0]) == level && lines[$0].dropFirst(level).hasPrefix(key + ":")
        }) else { return nil }
        var end = start + 1
        var i = end
        while i < range.upperBound {
            if isContent(lines[i]) {
                // una lista puede ir a la misma sangría que su clave
                let item = lines[i].dropFirst(level).hasPrefix("- ") && indent(lines[i]) == level
                if indent(lines[i]) <= level && !item { break }
                end = i + 1
            }
            i += 1
        }
        return start..<end
    }

    private static func scalar(_ line: String) -> String {
        let v = line.split(separator: ":", maxSplits: 1).dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if v.count >= 2, let q = v.first, q == "'" || q == "\"", v.last == q {
            let inner = String(v.dropFirst().dropLast())
            return q == "'" ? inner.replacingOccurrences(of: "''", with: "'") : inner
        }
        return v
    }

    /// `appearance.colorSchemeMode`: dark (por defecto), light o auto.
    static func colorSchemeMode(_ lines: [String]) -> String {
        guard let a = block("appearance", in: lines, range: 0..<lines.count, level: 0),
              let level = lines[a].dropFirst().first(where: isContent).map(indent), level > 0,
              let m = block("colorSchemeMode", in: lines, range: a, level: level) else { return "dark" }
        return scalar(lines[m.lowerBound])
    }

    static func yaml(_ key: String, _ s: TermScheme, indent n: Int) -> [String] {
        let pad = String(repeating: " ", count: n)
        let name = s.name.replacingOccurrences(of: "'", with: "''")
        return ["\(pad)\(key):", "\(pad)  name: '\(name)'", "\(pad)  foreground: '\(s.foreground.hex)'",
                "\(pad)  background: '\(s.background.hex)'", "\(pad)  cursor: '\(s.cursor.hex)'", "\(pad)  colors:"]
            + s.palette.map { "\(pad)    - '\($0.hex)'" }
    }

    /// Texto del config con el esquema puesto (o quitado, con nil). nil si no se puede editar sin riesgo.
    static func edit(_ text: String, scheme: TermScheme?) -> String? {
        var lines = text.components(separatedBy: "\n")
        let mode = colorSchemeMode(lines)
        let keys = mode == "light" ? ["lightColorScheme"] : mode == "auto" ? ["colorScheme", "lightColorScheme"] : ["colorScheme"]

        if block("terminal", in: lines, range: 0..<lines.count, level: 0) == nil {
            guard scheme != nil else { return text }
            while lines.last?.isEmpty == true { lines.removeLast() }
            lines += ["terminal:", ""]
        }
        for key in keys {
            guard let t = block("terminal", in: lines, range: 0..<lines.count, level: 0) else { return nil }
            let value = scalar(lines[t.lowerBound])
            if value == "{}" { lines[t.lowerBound] = "terminal:" }
            else if !value.isEmpty && !value.hasPrefix("#") { return nil }   // terminal: { … } en una línea
            let level = lines[t].dropFirst().first(where: isContent).map(indent) ?? 2
            let new = scheme.map { yaml(key, $0, indent: level) } ?? []
            if let old = block(key, in: lines, range: t.lowerBound + 1..<t.upperBound, level: level) {
                lines.replaceSubrange(old, with: new)
            } else {
                lines.insert(contentsOf: new, at: t.lowerBound + 1)
            }
            // sin hijos, "terminal:" sería null
            if let t = block("terminal", in: lines, range: 0..<lines.count, level: 0),
               !lines[t].dropFirst().contains(where: isContent) { lines[t.lowerBound] = "terminal: {}" }
        }
        return lines.joined(separator: "\n")
    }

    static func currentScheme() -> String? {
        guard let text = try? String(contentsOfFile: configPath, encoding: .utf8) else { return nil }
        return currentScheme(in: text)
    }

    static func currentScheme(in text: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        let key = colorSchemeMode(lines) == "light" ? "lightColorScheme" : "colorScheme"
        guard let t = block("terminal", in: lines, range: 0..<lines.count, level: 0),
              let level = lines[t].dropFirst().first(where: isContent).map(indent), level > 0,
              let c = block(key, in: lines, range: t.lowerBound + 1..<t.upperBound, level: level),
              let inner = lines[c].dropFirst().first(where: isContent).map(indent), inner > level,
              let n = block("name", in: lines, range: c.lowerBound + 1..<c.upperBound, level: inner) else { return nil }
        let name = scalar(lines[n.lowerBound])
        return name.isEmpty || name.hasPrefix("Tabby ") ? nil : name     // los de fábrica no cuentan
    }

    @MainActor static func apply(_ scheme: TermScheme?) -> [String] {
        let path = configPath
        let what = scheme.map { "esquema \"\($0.name)\"" } ?? "colores por defecto"
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return ["!Tabby: no se encontró \(path); ábrelo una vez para que cree su configuración"]
        }
        guard let new = edit(text, scheme: scheme) else {
            return ["!Tabby: no se pudo editar \(path): la sección terminal tiene un formato que la app no conoce"]
        }
        if new == text { return ["Tabby: sin cambios (\(what))"] }
        var msgs: [String]
        do {
            let backup = try Backup.once(path)
            try new.write(toFile: path, atomically: true, encoding: .utf8)
            msgs = ["Tabby: \(what)" + (backup.map { " · copia: " + ($0 as NSString).lastPathComponent } ?? "")]
        } catch {
            return ["!Tabby: no se pudo editar \(path): \(error.localizedDescription)"]
        }
        if isRunning {
            msgs.append("!Tabby: está abierto y no relee su configuración: ciérralo (⌘Q) y ábrelo. Si antes cambias un ajuste en Tabby, sobrescribe estos colores.")
        }
        return msgs
    }
}
