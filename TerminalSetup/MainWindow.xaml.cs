using System.Runtime.InteropServices;
using System.Text;
using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;
using Windows.UI;

namespace TerminalSetup;

public sealed partial class MainWindow : Window
{
    private enum StepState { Pending, Active, Ok, Error, Skip }
    private enum LogKind { Normal, Ok, Error, Warn, Step, Header }

    private static readonly string[] StepNames =
        ["Winget", "PowerShell 7", "Windows Terminal", "Oh My Posh", "Nerd Font", "Módulos PS", "Tema"];

    private static readonly Color Green = Ansi.Hex(0xa6e3a1), Red = Ansi.Hex(0xf38ba8),
        Yellow = Ansi.Hex(0xf9e2af), Blue = Ansi.Hex(0x89b4fa), Accent = Ansi.Hex(0xcba6f7),
        Text = Ansi.Hex(0xcdd6f4), SubText = Ansi.Hex(0xa6adc8),
        TermBg = Ansi.Hex(0x0c0c0c), TermFg = Ansi.Hex(0xcccccc);

    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromMinutes(10) };
    private readonly List<(TextBlock Icon, ProgressRing Ring, TextBlock Label)> _stepRows = [];
    private readonly Dictionary<string, string> _previewCache = [];

    private string? _ompExe;
    private string? _themesDir;
    private List<string> _themes = [];
    private int _idx;
    private int _previewReq;
    private bool _done, _allowClose, _dialogOpen;

    public MainWindow()
    {
        InitializeComponent();
        _http.DefaultRequestHeaders.UserAgent.ParseAdd("TerminalSetup/2.0");

        ExtendsContentIntoTitleBar = true;
        SetTitleBar(AppTitleBar);

        var scale = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0;
        AppWindow.Resize(new SizeInt32((int)(980 * scale), (int)(700 * scale)));
        AppWindow.Closing += AppWindow_Closing;

        BuildSteps();
    }

    [DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(nint hwnd);

    private async void RootGrid_Loaded(object sender, RoutedEventArgs e)
    {
        RootGrid.Loaded -= RootGrid_Loaded;
        try
        {
            await RunAllAsync();
        }
        catch (Exception ex)
        {
            LogErr($"Error inesperado: {ex.Message}");
            Status("Error inesperado - revisa el log");
        }
    }

    // ================================================================ UI: pasos, log, estado

    private void BuildSteps()
    {
        foreach (var name in StepNames)
        {
            var row = new Grid { ColumnSpacing = 10 };
            row.MinHeight = 30; // igual con anillo o con icono: las filas no saltan
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(30) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            var icon = new TextBlock { Text = "○", FontSize = 16, Foreground = Brush(SubText),
                                       HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            var ring = new ProgressRing { Width = 26, Height = 26, MinWidth = 26, MinHeight = 26, IsActive = false,
                                          HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                                          Visibility = Visibility.Collapsed, Foreground = Brush(Accent) };
            var label = new TextBlock { Text = name, Foreground = Brush(SubText), VerticalAlignment = VerticalAlignment.Center };
            Grid.SetColumn(label, 1);
            row.Children.Add(icon);
            row.Children.Add(ring);
            row.Children.Add(label);
            StepsPanel.Children.Add(row);
            _stepRows.Add((icon, ring, label));
        }
    }

    private void SetStep(int i, StepState state)
    {
        var (icon, ring, label) = _stepRows[i];
        var active = state == StepState.Active;
        ring.IsActive = active;
        ring.Visibility = active ? Visibility.Visible : Visibility.Collapsed;
        icon.Visibility = active ? Visibility.Collapsed : Visibility.Visible;
        (icon.Text, var color) = state switch
        {
            StepState.Ok => ("✓", Green),
            StepState.Error => ("✗", Red),
            StepState.Skip => ("–", SubText),
            StepState.Active => ("●", Accent),
            _ => ("○", SubText),
        };
        icon.Foreground = Brush(color);
        label.Foreground = Brush(state == StepState.Pending ? SubText : state == StepState.Active ? Accent : Text);
    }

    private void Log(string msg, LogKind kind = LogKind.Normal)
    {
        var tb = new TextBlock
        {
            Text = PrettyPaths(msg),
            FontFamily = new FontFamily("Cascadia Mono, Consolas"),
            FontSize = 12.5,
            TextWrapping = TextWrapping.Wrap,
            IsTextSelectionEnabled = true,
            Foreground = Brush(kind switch
            {
                LogKind.Ok => Green,
                LogKind.Error => Red,
                LogKind.Warn => Yellow,
                LogKind.Step => Blue,
                LogKind.Header => Accent,
                _ => SubText,
            }),
        };
        if (kind == LogKind.Header)
        {
            tb.FontWeight = FontWeights.SemiBold;
            tb.Margin = new Thickness(0, LogPanel.Children.Count == 0 ? 0 : 12, 0, 2);
        }
        LogPanel.Children.Add(tb);
        LogScroll.UpdateLayout();
        LogScroll.ChangeView(null, LogScroll.ScrollableHeight, null, disableAnimation: true);
    }

    private void LogOk(string m) => Log($"[OK]  {m}", LogKind.Ok);
    private void LogStep(string m) => Log($">>    {m}", LogKind.Step);
    private void LogWarn(string m) => Log($"[!]   {m}", LogKind.Warn);
    private void LogErr(string m) => Log($"[X]   {m}", LogKind.Error);
    private void LogSkip(string m) => Log($"[--]  {m}");
    private void LogHeader(string m) => Log(m.ToUpperInvariant(), LogKind.Header);
    private void Status(string m) => StatusText.Text = m;

    private static SolidColorBrush Brush(Color c) => new(c);

    /// <summary>Muestra rutas como %LOCALAPPDATA%\... o %USERPROFILE%\... (mas cortas y sin el nombre de usuario).</summary>
    private static string PrettyPaths(string msg)
    {
        foreach (var (folder, name) in new[]
                 {
                     (Environment.SpecialFolder.LocalApplicationData, "%LOCALAPPDATA%"),
                     (Environment.SpecialFolder.ApplicationData, "%APPDATA%"),
                     (Environment.SpecialFolder.UserProfile, "%USERPROFILE%"),
                 })
        {
            var path = Environment.GetFolderPath(folder);
            if (path.Length > 3) msg = msg.Replace(path, name, StringComparison.OrdinalIgnoreCase);
        }
        return msg;
    }

    private void Tabs_SelectionChanged(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        var theme = sender.SelectedItem == TabTheme;
        var colors = sender.SelectedItem == TabColors;
        var background = sender.SelectedItem == TabBackground;
        ThemePage.Visibility = theme ? Visibility.Visible : Visibility.Collapsed;
        ColorsPage.Visibility = colors ? Visibility.Visible : Visibility.Collapsed;
        var terminals = sender.SelectedItem == TabTerminals;
        BackgroundPage.Visibility = background ? Visibility.Visible : Visibility.Collapsed;
        TerminalsPage.Visibility = terminals ? Visibility.Visible : Visibility.Collapsed;
        LogScroll.Visibility = theme || colors || background || terminals ? Visibility.Collapsed : Visibility.Visible;
        if (terminals) _ = LoadTerminalsAsync();   // la deteccion no depende de la instalacion
        if (theme && _done) _ = ShowThemeAsync();
        if (colors && _done) _ = ShowColorsAsync();
        if (background && _done) _ = ShowBackgroundAsync();
    }

    // ================================================================ instalacion

    private async Task RunAllAsync()
    {
        Shell.RefreshPath();
        var hasWinget = await StepWingetAsync();
        await StepPwshAsync(hasWinget);
        await StepTerminalAsync(hasWinget);
        await StepOmpAsync(hasWinget);
        await StepFontAsync();
        await StepModulesAsync();
        await StepThemesAsync();
        await LoadTerminalsAsync();
        RefreshTerminalInstallUi();   // habilita los botones de la pestaña Terminales (winget ya está libre)
    }

    private async Task<bool> StepWingetAsync()
    {
        SetStep(0, StepState.Active); LogHeader("Winget"); Status("Verificando winget...");
        var r = await Shell.RunAsync("winget", ["--version"], 30);
        if (r.Ok)
        {
            LogOk($"winget {r.Out.Trim()}");
            SetStep(0, StepState.Ok);
            return true;
        }
        LogErr("winget no encontrado. Instala \"App Installer\" desde la Microsoft Store: https://aka.ms/getwinget");
        SetStep(0, StepState.Error);
        return false;
    }

    /// <summary>Instala con winget: primero para el usuario y, si el paquete no lo admite, para el equipo.</summary>
    private async Task<bool> WingetInstallAsync(string id, string name)
    {
        LogStep($"Instalando {name} con winget...");
        string[] common = ["install", "--id", id, "-e", "--silent",
                           "--accept-source-agreements", "--accept-package-agreements", "--disable-interactivity"];
        var r = await Shell.RunAsync("winget", [.. common, "--scope", "user"], 900);
        if (!r.Ok)
        {
            LogStep($"{name} no se puede instalar solo para el usuario; se instala para el equipo (puede aparecer una ventana de permisos)...");
            r = await Shell.RunAsync("winget", common, 900);
        }
        Shell.RefreshPath();
        if (!r.Ok)
        {
            var detail = (r.Err + "\n" + r.Out).Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                                                .LastOrDefault(l => l.Length > 3) ?? $"código {r.Code}";
            LogWarn($"winget falló instalando {name}: {detail}");
        }
        return r.Ok;
    }

    private async Task StepPwshAsync(bool hasWinget)
    {
        SetStep(1, StepState.Active); LogHeader("PowerShell 7"); Status("PowerShell 7...");
        var pwsh = Setup.FindPwsh();
        if (pwsh != null) { LogSkip($"PowerShell 7 ya instalado ({pwsh})"); SetStep(1, StepState.Ok); return; }
        if (!hasWinget) { LogErr("No se puede instalar PowerShell 7 sin winget"); SetStep(1, StepState.Error); return; }

        await WingetInstallAsync("Microsoft.PowerShell", "PowerShell 7");
        pwsh = Setup.FindPwsh();
        if (pwsh != null) { LogOk($"PowerShell 7 instalado ({pwsh})"); SetStep(1, StepState.Ok); }
        else { LogErr("PowerShell 7 no quedó instalado"); SetStep(1, StepState.Error); }
    }

    private async Task StepTerminalAsync(bool hasWinget)
    {
        SetStep(2, StepState.Active); LogHeader("Windows Terminal"); Status("Windows Terminal...");
        if (Setup.HasWindowsTerminal()) { LogSkip("Windows Terminal ya instalado"); SetStep(2, StepState.Ok); return; }
        if (!hasWinget) { LogErr("No se puede instalar Windows Terminal sin winget"); SetStep(2, StepState.Error); return; }

        await WingetInstallAsync("Microsoft.WindowsTerminal", "Windows Terminal");
        if (Setup.HasWindowsTerminal()) { LogOk("Windows Terminal instalado"); SetStep(2, StepState.Ok); }
        else { LogErr("Windows Terminal no quedó instalado"); SetStep(2, StepState.Error); }
    }

    private async Task StepOmpAsync(bool hasWinget)
    {
        SetStep(3, StepState.Active); LogHeader("Oh My Posh"); Status("Oh My Posh...");
        _ompExe = Setup.FindOmp();
        if (_ompExe != null) { LogSkip($"Oh My Posh ya instalado ({_ompExe})"); SetStep(3, StepState.Ok); return; }

        if (hasWinget) await WingetInstallAsync("JanDeDobbeleer.OhMyPosh", "Oh My Posh");
        _ompExe = Setup.FindOmp();

        if (_ompExe == null)
        {
            LogStep("Usando el script oficial de ohmyposh.dev...");
            var r = await Shell.PowerShellAsync(
                "Set-ExecutionPolicy Bypass -Scope Process -Force\n" +
                "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12\n" +
                "Invoke-Expression ((New-Object System.Net.WebClient).DownloadString('https://ohmyposh.dev/install.ps1'))",
                300);
            Shell.RefreshPath();
            _ompExe = Setup.FindOmp();
            if (_ompExe == null && !r.Ok) LogWarn(r.Err.Trim().Split('\n').FirstOrDefault() ?? "");
        }

        if (_ompExe != null) { LogOk($"Oh My Posh instalado ({_ompExe})"); SetStep(3, StepState.Ok); }
        else { LogErr("No se pudo instalar Oh My Posh"); SetStep(3, StepState.Error); }
    }

    private async Task StepFontAsync()
    {
        SetStep(4, StepState.Active); LogHeader("JetBrainsMono Nerd Font"); Status("Fuente...");
        if (Setup.FontInstalled())
        {
            LogSkip("Fuente ya instalada");
        }
        else
        {
            LogStep("Descargando JetBrainsMono Nerd Font v3.2.1...");
            try
            {
                var n = await Setup.InstallFontAsync(_http);
                if (Setup.FontInstalled()) LogOk($"Fuente instalada para el usuario ({n} estilos)");
                else LogErr("La fuente no aparece instalada tras copiarla");
            }
            catch (Exception ex)
            {
                LogErr($"Error instalando la fuente: {ex.Message}");
            }
        }

        if (!Setup.FontInstalled()) { SetStep(4, StepState.Error); return; }

        var msgs = Setup.ConfigureTerminalFont(out var anyFound);
        if (!anyFound)
            LogWarn("No se encontró settings.json de Windows Terminal. Ábrelo una vez y vuelve a ejecutar este programa para configurar la fuente.");
        foreach (var m in msgs)
        {
            if (m.StartsWith('!')) LogWarn(m[1..]);
            else if (m.StartsWith("La fuente ya")) LogSkip(m);
            else LogOk(m);
        }
        SetStep(4, StepState.Ok);
    }

    private async Task StepModulesAsync()
    {
        SetStep(5, StepState.Active); LogHeader("Módulos PowerShell"); Status("Módulos...");

        // Cada version de PowerShell tiene su propia carpeta de modulos de usuario:
        // hay que instalarlos con las dos para que funcionen en ambos perfiles.
        var shells = new List<(string Name, string Exe)> { ("PowerShell 5.1", "powershell.exe") };
        if (Setup.FindPwsh() is { } pwsh) shells.Add(("PowerShell 7", pwsh));

        var allOk = true;
        foreach (var (name, exe) in shells)
        {
            LogStep($"Comprobando módulos en {name}...");
            var r = await Shell.PowerShellAsync(Setup.ModulesScript, 600, exe);
            var lines = r.Out.Split('\n', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
                             .Where(l => l.Contains('|')).ToList();
            if (lines.Count == 0)
            {
                allOk = false;
                LogErr($"{name}: no se pudo ejecutar el script de módulos. {r.Err.Trim().Split('\n').FirstOrDefault()}");
                continue;
            }
            foreach (var parts in lines.Select(l => l.Split('|', 3)).Where(p => p.Length == 3))
            {
                switch (parts[0])
                {
                    case "SKIP": LogSkip($"{name}: {parts[1]} {parts[2]} ya instalado"); break;
                    case "OK": LogOk($"{name}: {parts[1]} {parts[2]} instalado"); break;
                    default: allOk = false; LogErr($"{name}: {parts[1]} — {parts[2]}"); break;
                }
            }
        }
        SetStep(5, allOk ? StepState.Ok : StepState.Error);
    }

    private async Task StepThemesAsync()
    {
        SetStep(6, StepState.Active); LogHeader("Temas"); Status("Cargando temas...");
        _themesDir = Setup.FindThemes(_ompExe);
        if (_themesDir == null)
        {
            LogStep("Descargando temas...");
            try
            {
                _themesDir = await Setup.DownloadThemesAsync(_http);
                LogOk("Temas descargados");
            }
            catch (Exception ex)
            {
                LogErr($"Error descargando temas: {ex.Message}");
                SetStep(6, StepState.Error);
                Status("No hay temas disponibles");
                _done = true;
                return;
            }
        }

        _themes = Setup.ListThemes(_themesDir);
        LogOk($"{_themes.Count} temas disponibles en {_themesDir}");
        SetStep(6, _themes.Count > 0 ? StepState.Ok : StepState.Error);
        _done = true;
        if (_themes.Count == 0) { Status("No hay temas disponibles"); return; }

        // Empezar por el tema pedido con --theme, o por el que ya use el perfil
        var current = ThemeArg() ?? CurrentProfileTheme();
        if (current != null && _themes.FindIndex(t => t.Equals(current, StringComparison.OrdinalIgnoreCase)) is var i and >= 0) _idx = i;

        ThemeControls.IsEnabled = true;
        ColorControls.IsEnabled = true;
        BackgroundControls.IsEnabled = true;
        Status("Instalación completa — selecciona un tema");
        // --tab colores|fondo abre esa pestaña; si no, la de Tema
        Tabs.SelectedItem = Arg("--tab")?.ToLowerInvariant() switch
        {
            "colores" => TabColors,
            "fondo" => TabBackground,
            "terminales" => TabTerminals,
            "instalacion" or "instalación" => TabInstall,
            _ => TabTheme,
        };
    }

    private static string? Arg(string name)
    {
        var args = Environment.GetCommandLineArgs();
        var i = Array.FindIndex(args, a => a.Equals(name, StringComparison.OrdinalIgnoreCase));
        return i >= 0 && i + 1 < args.Length ? args[i + 1] : null;
    }

    private static string? ThemeArg() => Arg("--theme");

    private static string? CurrentProfileTheme()
    {
        try
        {
            var p = Setup.ProfilePaths()[1];
            if (!File.Exists(p)) return null;
            var line = File.ReadLines(p).FirstOrDefault(l => l.StartsWith("#  Tema: "));
            return line?["#  Tema: ".Length..].Trim();
        }
        catch { return null; }
    }

    // ================================================================ preview de temas

    private async Task ShowThemeAsync()
    {
        if (_themes.Count == 0) return;
        var name = _themes[_idx];
        CounterText.Text = $"Tema {_idx + 1} de {_themes.Count}";
        NameText.Text = name;
        var req = ++_previewReq;

        if (_ompExe == null)
        {
            PreviewMessage("Oh My Posh no está instalado: no se puede generar el preview");
            return;
        }

        var cols = PreviewCols(PreviewBorder, PreviewText);
        if (!_previewCache.ContainsKey($"{name}|{cols}"))
        {
            PreviewText.Text = "";
            PreviewText.TextHighlighters.Clear();
            PreviewRing.IsActive = true;
        }
        var (output, err) = await OmpPrintAsync(name, cols);
        if (req != _previewReq) return; // el usuario ya paso a otro tema
        PreviewRing.IsActive = false;
        if (output == null)
        {
            PreviewMessage($"Preview no disponible: {err}");
            return;
        }
        RenderAnsi(PreviewText, Ansi.Parse(output), TermFg, TermBg);
    }

    /// <summary>Columnas que caben en el preview (para que Oh My Posh ajuste la parte derecha).</summary>
    private static int PreviewCols(FrameworkElement border, TextBlock text) =>
        Math.Max(40, (int)((border.ActualWidth - 34) / (text.FontSize * 0.6)));

    /// <summary>Salida ANSI de "oh-my-posh print primary" para un tema (con cache). Err si falla.</summary>
    private async Task<(string? Out, string? Err)> OmpPrintAsync(string theme, int cols)
    {
        var key = $"{theme}|{cols}";
        if (_previewCache.TryGetValue(key, out var cached)) return (cached, null);
        if (_ompExe == null || _themesDir == null) return (null, "Oh My Posh no está instalado");

        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var r = await Shell.RunAsync(_ompExe,
            ["print", "primary", "--config", Path.Combine(_themesDir, theme + ".omp.json"),
             "--shell", "pwsh", "--terminal-width", cols.ToString(), "--pwd", home], 15, home);
        if (!r.Ok || string.IsNullOrWhiteSpace(r.Out))
        {
            var err = r.Err.Trim();
            return (null, err.Length > 0 ? err[..Math.Min(200, err.Length)] : "sin salida");
        }
        _previewCache[key] = r.Out;
        return (r.Out, null);
    }

    /// <summary>Pinta lineas ANSI en un TextBlock con TextHighlighters (colores de texto y fondo).</summary>
    private static void RenderAnsi(TextBlock target, List<List<AnsiSegment>> lines, Color termFg, Color termBg)
    {
        // Un solo TextBlock: los colores de texto y fondo se pintan con TextHighlighters
        var sb = new StringBuilder();
        var ranges = new List<(int Start, int Len, Color Fg, Color Bg)>();
        for (int li = 0; li < lines.Count; li++)
        {
            if (li > 0) sb.Append('\n');
            foreach (var s in lines[li])
            {
                Color? fg = s.Fg, bg = s.Bg;
                if (s.Reverse) (fg, bg) = (bg ?? termBg, fg ?? termFg);
                if (fg != null || bg != null)
                    ranges.Add((sb.Length, s.Text.Length, fg ?? termFg, bg ?? Colors.Transparent));
                sb.Append(s.Text);
            }
        }

        target.TextHighlighters.Clear();
        target.Foreground = Brush(termFg);
        target.Text = sb.ToString();
        foreach (var group in ranges.GroupBy(r => (r.Fg, r.Bg)))
        {
            var h = new TextHighlighter { Foreground = Brush(group.Key.Fg), Background = Brush(group.Key.Bg) };
            foreach (var r in group) h.Ranges.Add(new TextRange { StartIndex = r.Start, Length = r.Len });
            target.TextHighlighters.Add(h);
        }
    }

    private void PreviewMessage(string msg)
    {
        PreviewRing.IsActive = false;
        PreviewText.TextHighlighters.Clear();
        PreviewText.Foreground = Brush(SubText);
        PreviewText.Text = msg;
    }

    private int _lastPreviewWidth;
    private void PreviewBorder_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        // regenerar si cambia el ancho (Oh My Posh oculta la parte derecha si no cabe)
        var w = (int)e.NewSize.Width;
        if (_done && Math.Abs(w - _lastPreviewWidth) > 20 && ThemePage.Visibility == Visibility.Visible)
        {
            _lastPreviewWidth = w;
            _ = ShowThemeAsync();
        }
    }

    // ================================================================ navegacion

    private void Move(int delta)
    {
        if (_themes.Count == 0) return;
        _idx = ((_idx + delta) % _themes.Count + _themes.Count) % _themes.Count;
        _ = ShowThemeAsync();
    }

    private void Prev_Click(object sender, RoutedEventArgs e) => Move(-1);
    private void Next_Click(object sender, RoutedEventArgs e) => Move(1);
    private void Back10_Click(object sender, RoutedEventArgs e) => Move(-10);
    private void Fwd10_Click(object sender, RoutedEventArgs e) => Move(10);

    private void SearchBox_TextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        if (args.Reason != AutoSuggestionBoxTextChangeReason.UserInput) return;
        var q = sender.Text.Trim();
        sender.ItemsSource = q.Length == 0 ? null
            : _themes.Where(t => t.Contains(q, StringComparison.OrdinalIgnoreCase)).Take(15).ToList();
    }

    private void SearchBox_QuerySubmitted(AutoSuggestBox sender, AutoSuggestBoxQuerySubmittedEventArgs args)
    {
        var q = (args.ChosenSuggestion as string ?? args.QueryText).Trim();
        var i = _themes.FindIndex(t => t.Equals(q, StringComparison.OrdinalIgnoreCase));
        if (i < 0) i = _themes.FindIndex(t => t.Contains(q, StringComparison.OrdinalIgnoreCase));
        if (i < 0) { Status($"No hay ningún tema llamado \"{q}\""); return; }
        _idx = i;
        sender.Text = "";
        sender.ItemsSource = null;
        _ = ShowThemeAsync();
    }

    private void Preview_Tapped(object sender, TappedRoutedEventArgs e) => OpenThemeWeb();
    private void Web_Click(object sender, RoutedEventArgs e) => OpenThemeWeb();

    private void OpenThemeWeb()
    {
        if (_themes.Count > 0) Shell.OpenUrl($"https://ohmyposh.dev/docs/themes#{_themes[_idx]}");
    }

    // ================================================================ perfiles

    private async void Apply_Click(object sender, RoutedEventArgs e)
    {
        if (_themes.Count == 0 || _themesDir == null) return;
        var name = _themes[_idx];
        await WriteProfileAsync(ProfileMode.Theme, name, Path.Combine(_themesDir, name + ".omp.json"));
    }

    private async void Disable_Click(object sender, RoutedEventArgs e) =>
        await WriteProfileAsync(ProfileMode.NoOmp, "sin-tema", null);

    private async void Restore_Click(object sender, RoutedEventArgs e) =>
        await WriteProfileAsync(ProfileMode.Minimal, "default", null);

    private async Task WriteProfileAsync(ProfileMode mode, string label, string? themeFile)
    {
        LogHeader("Perfil");
        var msgs = Setup.WriteProfiles(Setup.BuildProfile(mode, label, _ompExe, themeFile));
        var errors = msgs.Where(m => m.StartsWith('!')).Select(m => m[1..]).ToList();
        foreach (var m in msgs)
        {
            if (m.StartsWith('!')) LogErr(m[1..]); else LogOk(m);
        }

        var what = mode switch
        {
            ProfileMode.Theme => $"Tema \"{label}\" aplicado.",
            ProfileMode.NoOmp => "Oh My Posh desactivado.",
            _ => "Perfil restaurado al mínimo.",
        };
        Status(mode == ProfileMode.Theme ? $"Tema: {label}" : what);

        if (errors.Count > 0)
            await ShowDialogAsync("No se pudo escribir todo", string.Join("\n", errors), "Aceptar");
        else
            await ShowDialogAsync("Listo", $"{what}\n\nAbre una ventana NUEVA de PowerShell para ver los cambios.", "Aceptar");
    }

    // ================================================================ dialogos y cierre

    private async Task<bool> ShowDialogAsync(string title, string content, string primary, string? close = null)
    {
        if (_dialogOpen) return false;
        _dialogOpen = true;
        try
        {
            var dlg = new ContentDialog
            {
                Title = title,
                Content = new TextBlock { Text = content, TextWrapping = TextWrapping.Wrap },
                PrimaryButtonText = primary,
                CloseButtonText = close ?? "",
                DefaultButton = ContentDialogButton.Primary,
                XamlRoot = RootGrid.XamlRoot,
            };
            return await dlg.ShowAsync() == ContentDialogResult.Primary;
        }
        finally { _dialogOpen = false; }
    }

    private void Close_Click(object sender, RoutedEventArgs e) => Close();

    private async void AppWindow_Closing(AppWindow sender, AppWindowClosingEventArgs args)
    {
        if (_done || _allowClose) return;
        args.Cancel = true;
        if (await ShowDialogAsync("Salir", "La instalación no ha terminado. ¿Salir de todas formas?", "Salir", "Cancelar"))
        {
            _allowClose = true;
            Close();
        }
    }
}
