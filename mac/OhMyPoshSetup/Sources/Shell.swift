import Foundation

/// Ejecución de comandos externos con un PATH que incluye Homebrew
/// (Apple Silicon e Intel) y Cargo, aunque la app se abra desde Finder.
enum Shell {
    static let searchPath: String = [
        "/opt/homebrew/bin", "/opt/homebrew/sbin",
        "/usr/local/bin", "/usr/local/sbin",
        NSHomeDirectory() + "/.cargo/bin",
        "/usr/bin", "/bin", "/usr/sbin", "/sbin",
    ].joined(separator: ":")

    /// Ruta completa de un ejecutable, o nil si no está instalado.
    static func which(_ command: String) -> String? {
        for dir in searchPath.split(separator: ":") {
            let candidate = "\(dir)/\(command)"
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    private static func makeProcess(_ command: String) -> (Process, Pipe) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", command]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPath
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["NONINTERACTIVE"] = "1"
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        return (process, pipe)
    }

    /// Ejecuta y entrega la salida a medida que llega. Devuelve el código de salida.
    static func run(_ command: String, onStart: @escaping @Sendable (Int32) -> Void = { _ in },
                    onOutput: @escaping @Sendable (String) -> Void) async -> Int32 {
        await withCheckedContinuation { continuation in
            let (process, pipe) = makeProcess(command)
            let handle = pipe.fileHandleForReading
            handle.readabilityHandler = { h in
                let data = h.availableData
                if !data.isEmpty, let text = String(data: data, encoding: .utf8) { onOutput(text) }
            }
            process.terminationHandler = { proc in
                handle.readabilityHandler = nil
                let rest = handle.readDataToEndOfFile()
                if !rest.isEmpty, let text = String(data: rest, encoding: .utf8) { onOutput(text) }
                continuation.resume(returning: proc.terminationStatus)
            }
            do {
                try process.run()
                onStart(process.processIdentifier)
            } catch {
                handle.readabilityHandler = nil
                onOutput("No se pudo ejecutar el comando: \(error.localizedDescription)\n")
                continuation.resume(returning: -1)
            }
        }
    }

    /// PID del proceso y de todos sus descendientes (brew lanza ruby, make, clang…).
    static func processTree(_ root: Int32) -> [Int32] {
        var children: [Int32: [Int32]] = [:]
        for line in capture("/bin/ps -Ao pid=,ppid=").split(separator: "\n") {
            let f = line.split(separator: " ").compactMap { Int32($0) }
            if f.count == 2 { children[f[1], default: []].append(f[0]) }
        }
        var tree = [root], i = 0
        while i < tree.count { tree += children[tree[i]] ?? []; i += 1 }
        return tree
    }

    /// Detiene el proceso y sus descendientes: TERM y, si alguno sigue vivo a los 5 s, KILL.
    static func terminateTree(_ root: Int32) async {
        let tree = processTree(root)
        tree.reversed().forEach { kill($0, SIGTERM) }
        for _ in 0..<25 {
            if tree.allSatisfy({ kill($0, 0) != 0 }) { return }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        tree.filter { kill($0, 0) == 0 }.forEach { kill($0, SIGKILL) }
    }

    /// Ejecuta y devuelve toda la salida (para comandos cortos).
    static func capture(_ command: String) -> String {
        let (process, pipe) = makeProcess(command)
        do { try process.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
