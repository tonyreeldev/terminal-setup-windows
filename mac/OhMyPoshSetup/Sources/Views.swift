import SwiftUI

@main
struct OhMyPoshSetupApp: App {
    @StateObject private var model = SetupModel()
    @StateObject private var look = AppearanceModel()

    var body: some Scene {
        WindowGroup("Oh My Posh Setup") {
            ContentView()
                .environmentObject(model)
                .environmentObject(look)
                .frame(minWidth: Layout.minWindow.width, minHeight: Layout.minWindow.height)
        }
        .defaultSize(Layout.initialWindow)
        .windowResizability(.contentMinSize)
    }
}

struct ContentView: View {
    @EnvironmentObject var model: SetupModel
    @EnvironmentObject var look: AppearanceModel

    var body: some View {
        NavigationSplitView {
            List(Step.allCases, selection: Binding(
                get: { model.step },
                set: { if let s = $0 { model.step = s } })
            ) { step in
                Label(step.rawValue, systemImage: stepIcon(step))
                    .tag(step)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190, max: 240)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tema actual").font(.caption).foregroundStyle(.secondary)
                    Text(model.currentTheme ?? "ninguno").font(.callout.weight(.semibold))
                    Text("Colores").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                    Text(look.currentScheme ?? "por defecto").font(.callout.weight(.semibold)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
        } detail: {
            switch model.step {
            case .requisitos: RequirementsView()
            case .tema: ThemesView()
            case .aplicar: ApplyView()
            case .colores: ColorsView()
            case .fondo: BackgroundView()
            }
        }
        .onChange(of: model.lastInstalled) { id in
            if let id { look.terminalInstalled(id) }
        }
    }

    private func stepIcon(_ step: Step) -> String {
        switch step {
        case .requisitos: return model.allRequiredOK ? "checkmark.circle.fill" : step.icon
        case .tema: return model.selected != nil && !model.themes.isEmpty ? "checkmark.circle.fill" : step.icon
        case .aplicar: return model.applied ? "checkmark.circle.fill" : step.icon
        case .colores, .fondo: return step.icon
        }
    }
}

// MARK: - Paso 1

struct RequirementsView: View {
    @EnvironmentObject var model: SetupModel
    @EnvironmentObject var look: AppearanceModel

    var body: some View {
        StepPage { space in
          VStack(alignment: .leading, spacing: 16) {
            Header(title: "Requisitos",
                   subtitle: "Lo que necesita Oh My Posh. Instala lo que falte con un clic.")

            VStack(spacing: 0) {
                ForEach(model.deps) { dep in
                    DependencyRow(dep: dep)
                    if dep.id != model.deps.last?.id { Divider() }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

            if model.deps.first(where: { $0.id == "brew" })?.installed == false {
                Text("Homebrew se instala desde la Terminal porque pide tu contraseña. Sigue las instrucciones de brew.sh y vuelve a esta ventana.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            TerminalInstallList()

            GroupBox("Registro") {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(model.log.isEmpty ? "Aquí aparecerá la salida de las instalaciones." : model.log)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(model.log.isEmpty ? .secondary : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                        Color.clear.frame(height: 1).id("end")
                    }
                    .onChange(of: model.log) { _ in proxy.scrollTo("end") }
                }
            }
            // ocupa lo que sobra en pantallas altas, con un mínimo legible en las bajas
            .frame(height: max(130, space.height - 540))
          }
        } footer: {
            HStack {
                Button("Volver a comprobar") { model.refreshDeps(); look.detectTerminals() }
                Spacer()
                Button("Continuar") { model.step = .tema }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.allRequiredOK)
            }
        }
    }
}

struct DependencyRow: View {
    @EnvironmentObject var model: SetupModel
    let dep: Dependency

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: dep.installed ? "checkmark.circle.fill" : "xmark.circle")
                .font(.title2)
                .foregroundStyle(dep.installed ? .green : (dep.id == "eza" ? .secondary : Color.orange))
            VStack(alignment: .leading, spacing: 2) {
                Text(dep.name).font(.headline)
                Text(dep.purpose).font(.caption).foregroundStyle(.secondary)
                Text(dep.detail).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { actions }
                VStack(alignment: .trailing, spacing: 6) { actions }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    @ViewBuilder private var actions: some View {
            if model.installing == dep.id {
                ProgressView().controlSize(.small)
                Text(model.cancelling ? "Cancelando…" : "Instalando…").font(.caption).foregroundStyle(.secondary)
                Button("Cancelar") { model.cancelInstall() }.disabled(model.cancelling)
            } else if !dep.installed {
                if dep.id == "font" {
                    Picker("", selection: $model.fontChoice) {
                        ForEach(NerdFontChoice.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().frame(width: 210)
                }
                if dep.id == "brew" {
                    Link("Abrir brew.sh", destination: URL(string: "https://brew.sh")!)
                } else {
                    Button("Instalar") { model.install(dep.id) }
                        .disabled(model.installing != nil || !model.brewInstalled)
                }
            }
    }
}

// MARK: - Paso 2

struct ThemesView: View {
    @EnvironmentObject var model: SetupModel

    var body: some View {
        GeometryReader { g in
        VStack(spacing: 0) {
            RowOrColumn(spacing: 12) {
                Header(title: "Elegir tema",
                       subtitle: model.themes.isEmpty ? "Cargando catálogo…" : "\(model.themes.count) temas · imágenes oficiales de ohmyposh.dev")
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextField("Buscar tema", text: $model.search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
            }
            .padding([.horizontal, .top], g.size.width < 560 ? 14 : 24).padding(.bottom, 12)

            if model.galleryHTML.isEmpty {
                VStack(spacing: 10) {
                    if let status = model.themesStatus, !model.loadingThemes {
                        Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                        Text(status)
                        Button("Reintentar") { model.loadThemesIfNeeded() }
                    } else {
                        ProgressView()
                        Text(model.themesStatus ?? "Preparando la galería…").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GalleryWebView(html: model.galleryHTML, search: model.search, selected: $model.selected)
            }

            Divider()

            // Vista previa grande, dentro de la misma ventana
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Vista previa").font(.headline)
                    if let s = model.selected {
                        Text(s).font(.headline).foregroundStyle(.tint)
                        if s == model.currentTheme {
                            Text("en uso").font(.caption.weight(.semibold)).foregroundStyle(.green)
                        }
                    }
                    Spacer()
                    Button("Usar este tema") { model.step = .aplicar }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.selected == nil)
                }
                PreviewWebView(html: model.previewHTML(for: model.selected))
                    .frame(height: Layout.clamp(g.size.height * 0.3, 90, 260))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .padding(g.size.height < 520 ? 10 : 16)
        }
        }
        .onAppear { model.loadThemesIfNeeded() }
        .onChange(of: model.galleryHTML) { html in
            // Al instalar otra fuente se vacía la galería: reconstruirla
            if html.isEmpty && !model.themes.isEmpty { model.buildGallery() }
        }
    }
}

// MARK: - Paso 3

struct ApplyView: View {
    @EnvironmentObject var model: SetupModel

    var body: some View {
        StepPage { space in
          VStack(alignment: .leading, spacing: 16) {
            Header(title: "Aplicar tema",
                   subtitle: "Se guarda una copia de cada archivo antes de modificarlo.")

            if let theme = model.selected {
                HStack {
                    Text("Tema:").foregroundStyle(.secondary)
                    Text(theme).font(.headline)
                    Spacer()
                    Button("Cambiar tema") { model.step = .tema }
                }
                PreviewWebView(html: model.previewHTML(for: theme))
                    .frame(height: Layout.clamp(space.height * 0.35, 110, 280))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Text("Todavía no elegiste un tema.").foregroundStyle(.secondary)
                Button("Elegir tema") { model.step = .tema }
            }

            GroupBox("Shells donde aplicar") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach($model.shells) { $shell in
                        Toggle(isOn: $shell.enabled) {
                            HStack {
                                Text(shell.name).frame(width: 50, alignment: .leading)
                                Text(shell.configPath).font(.caption.monospaced()).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                        }
                    }
                    if Shell.which("eza") != nil {
                        Text("También se configuran los alias de eza (ls, ll, la, lt, lS, lm, l., tree).")
                            .font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                    }
                    if WezTerm.installed {
                        Divider().padding(.vertical, 4)
                        Toggle(isOn: $model.setWezTermFont) {
                            VStack(alignment: .leading) {
                                Text("Poner la Nerd Font (\(model.previewFontFamily)) en WezTerm")
                                Text(WezTerm.configPath(forWrite: true) ?? "").font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(model.installedNerdFonts().isEmpty)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }

            if !model.applyLog.isEmpty {
                GroupBox(model.applied ? "Listo" : "Resultado") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(model.applyLog, id: \.self) {
                            Text($0).font(.caption.monospaced()).textSelection(.enabled)
                        }
                        if model.applied {
                            Text("Abre una ventana nueva de la terminal para ver el tema. Si ves □ en lugar de iconos, elige una Nerd Font en las preferencias de tu terminal.")
                                .font(.callout).padding(.top, 6)
                            RowOrColumn {
                                Text("Siguiente: los colores y el fondo de la ventana.").font(.callout).foregroundStyle(.secondary)
                                Button("Elegir colores") { model.step = .colores }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
            }

          }
        } footer: {
            HStack {
                Spacer()
                Button("Aplicar tema") { model.apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.selected == nil || !model.shells.contains(where: \.enabled))
            }
        }
    }
}

struct Header: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.largeTitle.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
