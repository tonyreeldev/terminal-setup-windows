import SwiftUI

// MARK: - Paso 4: Colores

struct ColorsView: View {
    @EnvironmentObject var model: SetupModel
    @EnvironmentObject var look: AppearanceModel

    private var promptTheme: String? { model.selected ?? model.currentTheme }

    var body: some View {
        StepPage { space in
          let wide = space.width >= Layout.twoColumns
          VStack(alignment: .leading, spacing: 14) {
            Header(title: "Colores del terminal",
                   subtitle: look.schemes.isEmpty
                       ? "Fondo, texto, cursor y los 16 colores ANSI de la ventana. Son aparte del tema del prompt."
                       : "\(look.schemes.count) esquemas del catálogo de WezTerm (\(look.catalogSource)) · el prompt es el tema elegido")

            RowOrColumn {
                TextField("Buscar esquema (Catppuccin, Dracula, Nord…)", text: $look.schemeSearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 200, idealWidth: 260, maxWidth: 320)
                Picker("", selection: $look.schemeFilter) {
                    ForEach(SchemeFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 240)
                if let current = look.currentScheme {
                    (Text("En uso: ").foregroundColor(.secondary) + Text(current).fontWeight(.semibold)).lineLimit(1)
                }
            }

            let columns = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                               : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            columns {
                // Lista de esquemas
                ScrollViewReader { proxy in
                    List(look.filteredSchemes, selection: $look.selectedScheme) { s in
                        SchemeRow(scheme: s, inUse: s.name == look.currentScheme)
                    }
                    .frame(width: wide ? Layout.clamp(space.width * 0.34, 240, 340) : space.width,
                           height: wide ? max(300, space.height - 115) : Layout.clamp(space.height * 0.4, 150, 260))
                    .overlay {
                        if look.loadingSchemes { ProgressView("Cargando esquemas…") }
                        else if look.filteredSchemes.isEmpty && !look.schemes.isEmpty {
                            Text("Ningún esquema coincide").foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: look.selectedScheme) { name in
                        // fuera del ciclo del delegado de la tabla (AppKit avisa de reentrada)
                        guard let name else { return }
                        DispatchQueue.main.async { proxy.scrollTo(name) }
                    }
                }

                // Vista previa y acciones
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(look.selectedScheme ?? "—").font(.title3.weight(.semibold))
                        if let s = look.scheme {
                            Text(s.isDark ? "oscuro" : "claro").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { look.move(-10) } label: { Text("−10") }
                        Button { look.move(-1) } label: { Image(systemName: "chevron.left") }
                        Button { look.move(1) } label: { Image(systemName: "chevron.right") }
                        Button { look.move(10) } label: { Text("+10") }
                    }
                    PreviewWebView(html: look.colorPreviewHTML(theme: promptTheme, font: model.previewFontFamily))
                        .frame(height: wide ? Layout.clamp(space.height - 330, 210, 620) : 210)
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                    RowOrColumn {
                        TargetToggles(terminals: look.colorTerminals, selection: $look.colorOn) { t in
                            if let s = look.schemeIn[t.id] { return "en uso: \(s)" }
                            switch t.id {
                            case "ghostty": return "recarga con ⌘⇧,"
                            case "tabby": return "hay que reabrirlo"
                            default: return "se recarga solo"
                            }
                        }
                        if let url = look.scheme?.webURL { Link("Ver en web", destination: url) }
                    }
                    OtherTerminals(feature: .colors)

                    ResultLog(lines: look.colorLog,
                              footer: "WezTerm, Kitty y Terminal cambian solos; en Ghostty pulsa ⌘⇧,; Tabby hay que cerrarlo y abrirlo. En Terminal se crea el perfil «\(TerminalApp.profile)» (copia del que usabas, con estos colores) y queda por defecto; «Colores por defecto» vuelve al perfil anterior.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        } footer: {
                    HStack {
                        Button("Colores por defecto") { look.applyScheme(nil, font: nerdFont) }
                            .disabled(!anyColorTarget)
                        Spacer()
                        Button("Usar estos colores") { look.applyScheme(look.scheme, font: nerdFont) }
                            .keyboardShortcut(.defaultAction)
                            .disabled(look.scheme == nil || !anyColorTarget)
                    }
        }
        .onAppear {
            look.loadSchemesIfNeeded()
            look.loadPrompt(theme: promptTheme, themesDir: model.themesDir)
        }
    }

    private var anyColorTarget: Bool {
        look.colorTerminals.contains { $0.installed && look.colorOn.contains($0.id) }
    }

    /// Nerd Font para la configuración nueva de WezTerm (si hay que crearla).
    private var nerdFont: String? {
        let f = model.previewFontFamily
        return f == "Menlo" ? nil : f
    }
}

struct SchemeRow: View {
    let scheme: TermScheme
    let inUse: Bool

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color(scheme.background))
                Text("Aa").font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(scheme.foreground))
            }
            .frame(width: 30, height: 20)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(scheme.name).lineLimit(1)
                    if inUse { Text("en uso").font(.caption2.weight(.semibold)).foregroundStyle(.green) }
                }
                HStack(spacing: 1) {
                    ForEach(1..<7) { i in Rectangle().fill(Color(scheme.palette[i])).frame(width: 12, height: 5) }
                }
            }
        }
    }
}

extension Color {
    init(_ c: RGB) { self.init(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255) }
}

// MARK: - Paso 5: Fondo

struct BackgroundView: View {
    @EnvironmentObject var model: SetupModel
    @EnvironmentObject var look: AppearanceModel

    private var promptTheme: String? { model.selected ?? model.currentTheme }

    var body: some View {
        StepPage { space in
          let wide = space.width >= Layout.twoColumns
          VStack(alignment: .leading, spacing: 14) {
            Header(title: "Fondo del terminal",
                   subtitle: "Imagen de fondo, transparencia y desenfoque de la ventana.")

            let columns = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 18))
                               : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            columns {
                VStack(alignment: .leading, spacing: 14) {
                    GroupBox("Imagen") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: look.imagePath == nil ? "photo.badge.plus" : "photo")
                                    .foregroundStyle(.secondary)
                                Text(look.imagePath.map { ($0 as NSString).lastPathComponent } ?? "Sin imagen")
                                    .lineLimit(1).truncationMode(.middle)
                                    .help(look.imagePath ?? "")
                            }
                            HStack {
                                Button("Elegir imagen…") { look.chooseImage() }
                                Button("Sin imagen") { look.clearImage() }.disabled(look.imagePath == nil)
                            }
                            LabeledSlider(title: "Brillo de la imagen", value: $look.imageBrightness, range: 0.05...1,
                                          text: "\(Int(look.imageBrightness * 100)) %",
                                          help: "Baja el brillo para que el texto se lea bien sobre la imagen.")
                                .disabled(look.imagePath == nil)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(4)
                    }

                    GroupBox("Ventana") {
                        VStack(alignment: .leading, spacing: 8) {
                            LabeledSlider(title: "Opacidad", value: $look.windowOpacity, range: 0.5...1,
                                          text: "\(Int(look.windowOpacity * 100)) %",
                                          help: "Por debajo de 100 % se ve el escritorio detrás de la ventana.")
                            LabeledSlider(title: "Desenfoque", value: $look.blur, range: 0...60,
                                          text: "\(Int(look.blur))",
                                          help: "Desenfoca lo que se ve detrás. Solo se nota con opacidad menor a 100 %.")
                                .disabled(look.windowOpacity >= 0.995)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(4)
                    }

                    GroupBox("Aplicar en") {
                        VStack(alignment: .leading, spacing: 6) {
                            TargetToggles(terminals: look.managedTerminals, selection: $look.backgroundOn) { t in
                                switch t.id {
                                case "ghostty": return "recarga con ⌘⇧,"
                                case "kitty": return "imagen en PNG (se convierte sola)"
                                default: return "se recarga solo"
                                }
                            }
                            ForEach(look.managedTerminals.filter { $0.installed && look.backgroundOn.contains($0.id) }) { t in
                                ForEach(look.backgroundLimits(t), id: \.self) { limit in
                                    Label("\(t.name): \(limit)", systemImage: "exclamationmark.triangle.fill")
                                        .font(.caption).foregroundStyle(.orange)
                                }
                            }
                            OtherTerminals(feature: .background).padding(.top, 2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(4)
                    }
                }
                .frame(width: wide ? Layout.clamp(space.width * 0.38, 300, 400) : space.width)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Vista previa").font(.headline)
                    PreviewWebView(html: look.backgroundPreviewHTML(prompt: promptTheme.flatMap { look.prompts[$0] },
                                                                    font: model.previewFontFamily))
                        .frame(height: wide ? Layout.clamp(space.height - 190, 240, 700) : 220)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    Text("Colores: \(look.selectedScheme ?? look.currentScheme ?? "los del terminal") · prompt: \(promptTheme ?? "ninguno")")
                        .font(.caption).foregroundStyle(.secondary)
                    ResultLog(lines: look.backgroundLog,
                              footer: "La imagen se copia a ~/.config/oh-my-posh-setup/fondos, así el fondo sigue aunque borres la original.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        } footer: {
            HStack {
                Button("Quitar fondo") { look.applyBackground(remove: true, font: nerdFont) }
                Spacer()
                Button("Aplicar fondo") { look.applyBackground(remove: false, font: nerdFont) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!look.managedTerminals.contains { $0.installed && look.backgroundOn.contains($0.id) })
            }
        }
        .onAppear {
            look.loadSchemesIfNeeded()
            look.loadPrompt(theme: promptTheme, themesDir: model.themesDir)
        }
    }

    private var nerdFont: String? {
        let f = model.previewFontFamily
        return f == "Menlo" ? nil : f
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let text: String
    let help: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(text).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range)
        }
        .help(help)
    }
}

/// Resultado de aplicar: líneas con ✔, avisos (las que empiezan con "!") con ⚠.
struct ResultLog: View {
    let lines: [String]
    let footer: String

    var body: some View {
        if !lines.isEmpty {
            GroupBox {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(lines, id: \.self) { line in
                        let warn = line.hasPrefix("!")
                        Label(warn ? String(line.dropFirst()) : line,
                              systemImage: warn ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(warn ? Color.orange : Color.green)
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                    if !lines.contains(where: { $0.hasPrefix("!") }) {
                        Text(footer).font(.caption).foregroundStyle(.secondary).padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(2)
            }
        }
    }
}

// MARK: - Terminales

/// Casillas de los terminales con su versión; los no instalados, desactivados y con botón Instalar.
struct TargetToggles: View {
    let terminals: [TerminalInfo]
    @Binding var selection: Set<String>
    let note: (TerminalInfo) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(terminals) { t in
                HStack(spacing: 8) {
                Toggle(isOn: Binding(
                    get: { t.installed && selection.contains(t.id) },
                    set: { on in if on { selection.insert(t.id) } else { selection.remove(t.id) } })
                ) {
                    HStack(spacing: 6) {
                        Text(t.name).frame(width: 64, alignment: .leading)
                        if t.installed {
                            Text(t.version ?? "versión ?").font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text("· " + note(t)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        } else {
                            Text("no instalado").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(!t.installed)
                .help(t.path ?? "")
                if !t.installed && t.cask != nil { InstallTerminalButton(id: t.id) }
                }
            }
        }
    }
}

/// Los demás terminales instalados: qué admiten por sí mismos y dónde cambiarlo a mano.
struct OtherTerminals: View {
    enum Feature { case colors, background }
    @EnvironmentObject var look: AppearanceModel
    let feature: Feature
    @State private var open = false

    var body: some View {
        let others = look.otherInstalled(colors: feature == .colors)
        if !others.isEmpty {
            DisclosureGroup(isExpanded: $open) {
                VStack(alignment: .leading, spacing: 6) {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                        GridRow {
                            Text("Terminal"); Text("Colores"); Text("Imagen"); Text("Transparencia")
                        }
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(others) { t in
                            GridRow {
                                Text(t.name + (t.version.map { " \($0)" } ?? "")).font(.caption)
                                SupportMark(t.colors)
                                SupportMark(t.image)
                                SupportMark(t.transparency)
                            }
                            .help(t.howTo)
                        }
                    }
                    ForEach(others) { t in
                        Text("\(t.name): \(t.howTo)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)
            } label: {
                Text("\(others.count) terminal\(others.count == 1 ? "" : "es") más instalado\(others.count == 1 ? "" : "s") (\(others.map(\.name).joined(separator: ", "))): la app no \(feature == .colors ? "cambia sus colores" : "les pone fondo")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct SupportMark: View {
    let support: Support
    init(_ s: Support) { support = s }
    var body: some View {
        Label(support.rawValue, systemImage: support.ok ? "checkmark" : "xmark")
            .font(.caption)
            .foregroundStyle(support.ok ? Color.green : Color.secondary)
    }
}

/// Instala un terminal con Homebrew. Mientras instala, muestra el progreso y Cancelar.
struct InstallTerminalButton: View {
    @EnvironmentObject var model: SetupModel
    let id: String

    var body: some View {
        if model.installing == "term:" + id {
            ProgressView().controlSize(.mini)
            Button("Cancelar") { model.cancelInstall() }
                .controlSize(.small).disabled(model.cancelling)
        } else {
            Button("Instalar") { model.install("term:" + id) }
                .controlSize(.small)
                .disabled(model.installing != nil || !model.brewInstalled)
                .help(model.brewInstalled
                      ? (model.installCommand(for: "term:" + id) ?? "") + " (la salida queda en Requisitos › Registro)"
                      : "Primero instala Homebrew (paso Requisitos)")
        }
    }
}

/// Paso Requisitos: terminales que se pueden instalar desde la app.
struct TerminalInstallList: View {
    @EnvironmentObject var look: AppearanceModel

    var body: some View {
        GroupBox {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 24)], alignment: .leading, spacing: 6) {
                ForEach(look.terminals.filter { $0.cask != nil }) { t in
                    HStack(spacing: 8) {
                        Image(systemName: t.installed ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(t.installed ? Color.green : Color.secondary)
                        Text(t.name)
                        Text(t.installed ? (t.version ?? "instalado") : Terminals.appSupport(t))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 4)
                        if !t.installed { InstallTerminalButton(id: t.id) }
                    }
                    .help(Terminals.appSupport(t))
                }
            }
            .padding(4)
        } label: {
            Text("Terminal (opcional)") + Text(" · si quieres otro terminal, instálalo aquí").foregroundColor(.secondary)
        }
    }
}
