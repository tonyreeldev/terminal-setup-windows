using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Storage.Pickers;

namespace TerminalSetup;

/// <summary>Pestana Fondo y deteccion de terminales (versiones y otros terminales instalados).</summary>
public sealed partial class MainWindow
{
    private List<TerminalInfo> _terminals = [];
    private Task? _terminalsTask;
    private bool _bgLoaded;
    private string? _bgImagePath;
    private int _bgReq;

    // ---------------------------------------------------------------- terminales

    private TerminalInfo? Term(string id) => _terminals.FirstOrDefault(t => t.Id == id);

    /// <summary>Detecta los terminales una sola vez (las dos pestañas esperan la misma tarea).</summary>
    private Task LoadTerminalsAsync() => _terminalsTask ??= LoadTerminalsCoreAsync();

    private async Task LoadTerminalsCoreAsync()
    {
        _terminals = await Task.Run(() => Terminals.DetectAsync());

        LogHeader("Terminales");
        foreach (var t in _terminals.Where(t => t.Installed))
            LogOk($"{t.Name} {t.Version ?? "(versión desconocida)"}");

        // versiones en las casillas de las pestañas Colores y Fondo
        foreach (var (box, id) in new[] { (WtCheck, "wt"), (WezCheck, "wezterm"), (BgWtCheck, "wt"), (BgWezCheck, "wezterm") })
            if (Term(id) is { Installed: true, Version: { } v } t) box.Content = $"{t.Name} {v}";

        FillOthers(ColorOthersExpander, ColorOthersHeader, ColorOthersPanel, "cambia sus colores");
        FillOthers(BgOthersExpander, BgOthersHeader, BgOthersPanel, "les pone fondo");
        RefreshTerminalInstallUi();
    }

    // ---------------------------------------------------------------- instalar terminales

    private bool _installingTerminal;

    /// <summary>Botones Instalar junto a las casillas y lista de la pestaña Terminales.</summary>
    private void RefreshTerminalInstallUi()
    {
        foreach (var (button, id) in new[] { (WtInstallButton, "wt"), (WezInstallButton, "wezterm"),
                                             (BgWtInstallButton, "wt"), (BgWezInstallButton, "wezterm") })
        {
            button.Visibility = Term(id)?.Installed == true ? Visibility.Collapsed : Visibility.Visible;
            button.IsEnabled = !_installingTerminal;
        }

        TermInstallPanel.Children.Clear();
        foreach (var t in _terminals.Where(t => Terminals.WingetId(t.Id) != null))
        {
            var row = new Grid { ColumnSpacing = 12 };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            var name = new TextBlock
            {
                Text = $"{t.Name} — {(t.Installed ? "instalado" + (t.Version != null ? " " + t.Version : "") : "no instalado")}" +
                       (t.Managed ? "" : " · la app no lo configura"),
                VerticalAlignment = VerticalAlignment.Center,
                TextWrapping = TextWrapping.Wrap,
            };
            // _done: no lanzar winget mientras la instalación inicial lo está usando
            var button = new Button { Content = t.Installed ? "Instalado" : "Instalar", Tag = t.Id, IsEnabled = !t.Installed && !_installingTerminal && _done };
            button.Click += InstallTerminal_Click;
            Grid.SetColumn(button, 1);
            row.Children.Add(name);
            row.Children.Add(button);
            TermInstallPanel.Children.Add(row);
        }
        TermInstallStatus.Text = _installingTerminal ? "Instalando... (el detalle está en la pestaña Instalación)"
                               : !_done ? "Los botones se activan cuando termine la instalación inicial."
                               : $"{_terminals.Count(t => t.Installed && Terminals.WingetId(t.Id) != null)} de {TermInstallPanel.Children.Count} instalados.";
    }

    private async void InstallTerminal_Click(object sender, RoutedEventArgs e)
    {
        if (_installingTerminal || sender is not Button { Tag: string id } || Terminals.WingetId(id) is not { } package) return;
        var name = Term(id)?.Name ?? id;
        _installingTerminal = true;
        RefreshTerminalInstallUi();
        Status($"Instalando {name} con winget...");
        LogHeader(name);
        var ok = await WingetInstallAsync(package, name);
        _installingTerminal = false;

        _terminalsTask = null;              // volver a detectar versiones e instalados
        await LoadTerminalsAsync();
        var installed = Term(id)?.Installed == true;
        if (installed) LogOk($"{name} instalado");
        Status(installed ? $"{name} instalado" : ok ? $"{name} instalado; si no aparece, reinicia la app" : $"No se pudo instalar {name} (ver pestaña Instalación)");

        // marcar la casilla del terminal recién instalado, como hace la app de Mac
        CheckBox[] boxes = id switch { "wt" => [WtCheck, BgWtCheck], "wezterm" => [WezCheck, BgWezCheck], _ => [] };
        var usable = id == "wt" ? Setup.TerminalSettingsFiles().Count > 0 : installed;
        foreach (var box in boxes)
        {
            box.IsEnabled = usable;
            box.IsChecked = usable;
            ToolTipService.SetToolTip(box, usable ? null
                : installed ? "Abre Windows Terminal una vez para que cree su settings.json" : $"{name} no está instalado");
        }
    }

    /// <summary>Lista de los demas terminales instalados: que admiten y donde cambiarlo a mano.</summary>
    private void FillOthers(Expander expander, TextBlock header, StackPanel panel, string what)
    {
        var others = _terminals.Where(t => t.Installed && !t.Managed).ToList();
        expander.Visibility = others.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        if (others.Count == 0) return;

        header.Text = $"{others.Count} terminal{(others.Count == 1 ? "" : "es")} más instalado{(others.Count == 1 ? "" : "s")} " +
                      $"({string.Join(", ", others.Select(t => t.Name))}): la app no {what}";
        panel.Children.Clear();
        foreach (var t in others)
        {
            panel.Children.Add(new TextBlock
            {
                Text = $"{t.Name}{(t.Version != null ? " " + t.Version : "")} — colores: {Terminals.Text(t.Colors)} · " +
                       $"imagen: {Terminals.Text(t.Image)} · transparencia: {Terminals.Text(t.Transparency)}",
                FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            });
            panel.Children.Add(new TextBlock
            {
                Text = $"   {t.HowTo}",
                TextWrapping = TextWrapping.Wrap,
                Foreground = Brush(SubText),
                Margin = new Thickness(0, 0, 0, 4),
            });
        }
    }

    // ---------------------------------------------------------------- pestana Fondo

    private async Task ShowBackgroundAsync()
    {
        BackgroundControls.IsEnabled = true;
        await LoadTerminalsAsync();
        if (!_bgLoaded)
        {
            var wt = Term("wt")?.Installed == true && Setup.TerminalSettingsFiles().Count > 0;
            var wez = Term("wezterm")?.Installed == true;
            BgWtCheck.IsEnabled = wt;
            BgWtCheck.IsChecked = wt;
            BgWezCheck.IsEnabled = wez;
            BgWezCheck.IsChecked = wez;
            if (!wt) ToolTipService.SetToolTip(BgWtCheck, "No se encontró settings.json de Windows Terminal (ábrelo una vez)");
            if (!wez) ToolTipService.SetToolTip(BgWezCheck, "WezTerm no está instalado");

            // empezar desde el fondo que ya hay
            if (Background.Current() is { } cur)
            {
                _bgImagePath = cur.ImagePath != null && File.Exists(cur.ImagePath) ? cur.ImagePath : null;
                BgBrightness.Value = Math.Clamp(Math.Round(cur.Brightness * 100), 5, 100);
                BgOpacity.Value = Math.Clamp(Math.Round(cur.Opacity * 100), 50, 100);
                BgAcrylic.IsChecked = cur.Acrylic;
            }
            _bgLoaded = true;
            await LoadBgImageAsync();
        }
        await RenderBackgroundAsync();
    }

    private BackgroundOptions CurrentBgOptions() =>
        new(_bgImagePath, BgBrightness.Value / 100, BgOpacity.Value / 100, BgAcrylic.IsChecked == true);

    /// <summary>Carga la imagen del preview (reducida) desde un stream: funciona en una app sin empaquetar.</summary>
    private async Task LoadBgImageAsync()
    {
        BgImageName.Text = _bgImagePath != null ? Path.GetFileName(_bgImagePath) : "Sin imagen";
        ToolTipService.SetToolTip(BgImageName, _bgImagePath);
        BgNoImageButton.IsEnabled = _bgImagePath != null;
        BgBrightness.IsEnabled = _bgImagePath != null;
        if (_bgImagePath == null) { BgImage.Source = null; return; }
        try
        {
            using var stream = File.OpenRead(_bgImagePath);
            var bmp = new BitmapImage { DecodePixelWidth = 1400 };
            await bmp.SetSourceAsync(stream.AsRandomAccessStream());
            BgImage.Source = bmp;
        }
        catch (Exception ex)
        {
            BgImage.Source = null;
            Status($"No se pudo abrir la imagen: {ex.Message}");
        }
    }

    /// <summary>Preview: colores del esquema, imagen con su brillo, ventana con su opacidad y el prompt.</summary>
    private async Task RenderBackgroundAsync()
    {
        if (!_bgLoaded) return;
        var s = CurrentScheme ?? new ColorScheme("Campbell", "c", TermBg, TermFg, TermFg, TermFg, Ansi.Ansi16);
        var o = CurrentBgOptions();
        BgColorRect.Fill = new SolidColorBrush(s.Background);
        BgImage.Opacity = o.Brightness;           // como backgroundImageOpacity de Windows Terminal
        BgWindowLayer.Opacity = o.Opacity;
        BgPreviewCaption.Text = $"Colores: {(CurrentScheme != null ? s.Name : "los del terminal")} (pestaña Colores) · " +
                                "el acrílico no se ve en el preview";
        UpdateBgWarnings();

        var req = ++_bgReq;
        string? prompt = null;
        if (_themes.Count > 0)
        {
            (prompt, _) = await OmpPrintAsync(_themes[_idx], 90);
            if (req != _bgReq) return;
        }
        RenderAnsi(BgPreviewText, Ansi.Parse(SampleText(prompt, s), s.Palette), s.Foreground, s.Background);
    }

    /// <summary>Avisos de lo que no se va a poder aplicar con las versiones instaladas.</summary>
    private void UpdateBgWarnings()
    {
        var o = CurrentBgOptions();
        var w = new List<string>();
        var transparent = o.Opacity < 0.995;
        if (BgWtCheck.IsChecked == true && transparent && !o.Acrylic)
        {
            if (!Terminals.IsWindows11)
                w.Add("Windows Terminal: en Windows 10 la transparencia solo funciona con acrílico (se activará solo).");
            else if (Term("wt")?.AtLeast(Terminals.WtOpacity) == false)
                w.Add($"Windows Terminal {Term("wt")!.Version}: la transparencia sin acrílico necesita la versión {Terminals.WtOpacity} o posterior (se activará el acrílico).");
        }
        if (BgWezCheck.IsChecked == true && o.Acrylic)
        {
            if (!transparent)
                w.Add("WezTerm: el acrílico solo se ve con opacidad menor que 100 %.");
            else if (Term("wezterm")?.AtLeast(Terminals.WezAcrylic) == false)
                w.Add($"WezTerm {Term("wezterm")!.Version}: el acrílico necesita la versión {Terminals.WezAcrylic} o posterior (se aplicará solo la opacidad).");
        }
        BgWarningsText.Text = string.Join("\n", w.Select(x => "⚠ " + x));
        BgWarningsText.Visibility = w.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private void BgOption_Changed(object sender, Microsoft.UI.Xaml.Controls.Primitives.RangeBaseValueChangedEventArgs e)
    {
        if (!_bgLoaded) return;   // ValueChanged tambien salta mientras se carga el XAML
        BgImage.Opacity = BgBrightness.Value / 100;
        BgWindowLayer.Opacity = BgOpacity.Value / 100;
        UpdateBgWarnings();
    }

    private void BgAcrylic_Click(object sender, RoutedEventArgs e)
    {
        if (_bgLoaded) UpdateBgWarnings();
    }

    private async void BgChoose_Click(object sender, RoutedEventArgs e)
    {
        var picker = new FileOpenPicker { SuggestedStartLocation = PickerLocationId.PicturesLibrary, ViewMode = PickerViewMode.Thumbnail };
        foreach (var ext in Background.ImageExtensions) picker.FileTypeFilter.Add(ext);
        WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
        var file = await picker.PickSingleFileAsync();
        if (file == null) return;
        _bgImagePath = file.Path;
        await LoadBgImageAsync();
        await RenderBackgroundAsync();
    }

    private async void BgNoImage_Click(object sender, RoutedEventArgs e)
    {
        _bgImagePath = null;
        await LoadBgImageAsync();
        await RenderBackgroundAsync();
    }

    private async void BgApply_Click(object sender, RoutedEventArgs e) => await ApplyBackgroundAsync(remove: false);

    private async void BgRemove_Click(object sender, RoutedEventArgs e) => await ApplyBackgroundAsync(remove: true);

    private async Task ApplyBackgroundAsync(bool remove)
    {
        bool wt = BgWtCheck.IsChecked == true, wez = BgWezCheck.IsChecked == true;
        if (!wt && !wez)
        {
            await ShowDialogAsync("Fondo", "Marca al menos un terminal (Windows Terminal o WezTerm).", "Aceptar");
            return;
        }

        var options = remove ? null : CurrentBgOptions();
        LogHeader("Fondo");
        var msgs = new List<string>();
        if (wt) msgs.AddRange(Background.ApplyToWindowsTerminal(options, Term("wt")));
        if (wez) msgs.AddRange(Background.ApplyToWezTerm(options, Term("wezterm")));
        foreach (var m in msgs)
        {
            if (m.StartsWith('!')) LogWarn(m[1..]); else LogOk(m);
        }

        var what = remove ? "Fondo quitado." : "Fondo aplicado.";
        Status(what);
        var warnings = msgs.Where(m => m.StartsWith('!')).Select(m => "• " + m[1..]).ToList();
        await ShowDialogAsync(warnings.Count > 0 ? "Aplicado con avisos" : "Listo",
            what + "\n\nWindows Terminal y WezTerm recargan su configuración solos: las ventanas abiertas cambian al momento." +
            (!remove && _bgImagePath != null ? $"\n\nLa imagen se copió a {Background.ImagesDir}, así el fondo sigue aunque borres la original." : "") +
            (warnings.Count > 0 ? "\n\n" + string.Join("\n", warnings) : ""),
            "Aceptar");
    }
}
