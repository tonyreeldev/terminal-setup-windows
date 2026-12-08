using System.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace TerminalSetup;

/// <summary>Pestana Colores: esquema de colores de Windows Terminal y WezTerm.</summary>
public sealed partial class MainWindow
{
    private List<ColorScheme> _schemes = [];      // catalogo completo
    private List<ColorScheme> _schemeView = [];   // filtrado (todos / oscuros / claros)
    private int _cidx;
    private int _colorReq;
    private bool _schemesLoading, _schemesLoaded;

    private async Task ShowColorsAsync()
    {
        ColorControls.IsEnabled = true;
        if (!_schemesLoaded)
        {
            if (_schemesLoading) return;
            _schemesLoading = true;
            ColorCounterText.Text = "Cargando esquemas...";
            ColorPreviewRing.IsActive = true;
            ColorPreviewText.Text = "";
            var (list, source) = await ColorSchemes.LoadAsync(_http);
            ColorPreviewRing.IsActive = false;
            _schemesLoading = false;
            _schemes = list;
            _schemesLoaded = true;

            await LoadTerminalsAsync();   // versiones en las casillas y otros terminales instalados
            var hasWt = Setup.TerminalSettingsFiles().Count > 0;
            var hasWez = ColorSchemes.WezTermInstalled();
            WtCheck.IsEnabled = hasWt;
            WtCheck.IsChecked = hasWt;
            WezCheck.IsEnabled = hasWez;
            WezCheck.IsChecked = hasWez;
            if (!hasWt) ToolTipService.SetToolTip(WtCheck, "No se encontró settings.json de Windows Terminal (ábrelo una vez)");
            if (!hasWez) ToolTipService.SetToolTip(WezCheck, "WezTerm no está instalado");

            if (_schemes.Count == 0)
            {
                ColorCounterText.Text = "Sin esquemas";
                ColorPreviewMessage("No se pudo cargar el catálogo de esquemas de color");
                return;
            }
            ColorSourceText.Text = $"{_schemes.Count} esquemas del catálogo de WezTerm ({source}) · " +
                                   "el prompt es el tema elegido en la pestaña Tema";
            LogHeader("Colores");
            LogOk($"{_schemes.Count} esquemas de color ({source})");

            var current = ColorSchemes.Current();
            BuildSchemeView(current);
        }
        await RenderSchemeAsync();
    }

    /// <summary>Aplica el filtro y deja seleccionado el esquema indicado si sigue en la lista.</summary>
    private void BuildSchemeView(string? keepName)
    {
        _schemeView = ColorFilter.SelectedIndex switch
        {
            1 => _schemes.Where(s => s.IsDark).ToList(),
            2 => _schemes.Where(s => !s.IsDark).ToList(),
            _ => _schemes,
        };
        var i = keepName == null ? -1
            : _schemeView.FindIndex(s => s.Name.Equals(keepName, StringComparison.OrdinalIgnoreCase));
        _cidx = Math.Max(0, i);
    }

    private ColorScheme? CurrentScheme => _schemeView.Count > 0 ? _schemeView[_cidx] : null;

    private async Task RenderSchemeAsync()
    {
        if (CurrentScheme is not { } s) { ColorPreviewMessage("Ningún esquema con este filtro"); return; }
        ColorCounterText.Text = $"Esquema {_cidx + 1} de {_schemeView.Count}";
        ColorNameText.Text = s.Name;
        var req = ++_colorReq;

        // Prompt del tema de Oh My Posh elegido en la pestaña Tema, pintado con esta paleta
        string? prompt = null;
        if (_themes.Count > 0)
        {
            var cols = PreviewCols(ColorPreviewBorder, ColorPreviewText);
            var theme = _themes[_idx];
            if (!_previewCache.ContainsKey($"{theme}|{cols}")) ColorPreviewRing.IsActive = true;
            (prompt, _) = await OmpPrintAsync(theme, cols);
            if (req != _colorReq) return; // ya se paso a otro esquema
            ColorPreviewRing.IsActive = false;
        }

        ColorPreviewBorder.Background = new SolidColorBrush(s.Background);
        RenderAnsi(ColorPreviewText, Ansi.Parse(SampleText(prompt, s), s.Palette), s.Foreground, s.Background);
    }

    /// <summary>Contenido de ejemplo del preview: prompt + comando, salida de git, mensajes y la paleta.</summary>
    private static string SampleText(string? prompt, ColorScheme s)
    {
        const string E = "\x1b[";
        var cursor = $"{E}48;2;{s.Cursor.R};{s.Cursor.G};{s.Cursor.B}m {E}0m";
        var sb = new StringBuilder();

        sb.Append(string.IsNullOrWhiteSpace(prompt) ? $"{E}32mPS{E}0m C:\\Users> " : prompt.TrimEnd('\r', '\n'));
        sb.Append($"{E}0mgit status\n");
        sb.Append("En la rama main\n");
        sb.Append("Cambios no preparados para el commit:\n");
        sb.Append($"  {E}31mmodificado:   README.md{E}0m\n");
        sb.Append($"  {E}32mnuevo:        TerminalSetup/Colors.cs{E}0m\n");
        sb.Append($"{E}32m[OK]{E}0m listo  {E}33m[!]{E}0m aviso  {E}31m[X]{E}0m error  " +
                  $"{E}34minfo{E}0m  {E}35mmagenta{E}0m  {E}36mcian{E}0m  {E}90m# comentario{E}0m\n");

        // los 16 colores: normales arriba, brillantes abajo
        for (int row = 0; row < 2; row++)
        {
            for (int i = 0; i < 8; i++) sb.Append($"{E}{(row == 0 ? 40 : 100) + i}m     {E}0m ");
            sb.Append('\n');
        }
        sb.Append($"{E}0m> {cursor}");
        return sb.ToString();
    }

    private void ColorPreviewMessage(string msg)
    {
        ColorPreviewRing.IsActive = false;
        ColorPreviewBorder.Background = new SolidColorBrush(TermBg);
        ColorPreviewText.TextHighlighters.Clear();
        ColorPreviewText.Foreground = new SolidColorBrush(SubText);
        ColorPreviewText.Text = msg;
    }

    private int _lastColorPreviewWidth;
    private void ColorPreviewBorder_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        var w = (int)e.NewSize.Width;
        if (_schemesLoaded && Math.Abs(w - _lastColorPreviewWidth) > 20 && ColorsPage.Visibility == Visibility.Visible)
        {
            _lastColorPreviewWidth = w;
            _ = RenderSchemeAsync();
        }
    }

    // ---------------------------------------------------------------- navegacion

    private void ColorMove(int delta)
    {
        if (_schemeView.Count == 0) return;
        _cidx = ((_cidx + delta) % _schemeView.Count + _schemeView.Count) % _schemeView.Count;
        _ = RenderSchemeAsync();
    }

    private void ColorPrev_Click(object sender, RoutedEventArgs e) => ColorMove(-1);
    private void ColorNext_Click(object sender, RoutedEventArgs e) => ColorMove(1);
    private void ColorBack10_Click(object sender, RoutedEventArgs e) => ColorMove(-10);
    private void ColorFwd10_Click(object sender, RoutedEventArgs e) => ColorMove(10);

    private void ColorFilter_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!_schemesLoaded) return;
        BuildSchemeView(CurrentScheme?.Name);
        _ = RenderSchemeAsync();
    }

    private void ColorSearchBox_TextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        if (args.Reason != AutoSuggestionBoxTextChangeReason.UserInput) return;
        var q = sender.Text.Trim();
        sender.ItemsSource = q.Length == 0 ? null
            : _schemes.Where(s => s.Name.Contains(q, StringComparison.OrdinalIgnoreCase)).Select(s => s.Name).Take(15).ToList();
    }

    private void ColorSearchBox_QuerySubmitted(AutoSuggestBox sender, AutoSuggestBoxQuerySubmittedEventArgs args)
    {
        var q = (args.ChosenSuggestion as string ?? args.QueryText).Trim();
        var match = _schemes.FirstOrDefault(s => s.Name.Equals(q, StringComparison.OrdinalIgnoreCase))
                    ?? _schemes.FirstOrDefault(s => s.Name.Contains(q, StringComparison.OrdinalIgnoreCase));
        if (match == null) { Status($"No hay ningún esquema llamado \"{q}\""); return; }

        // si el filtro lo oculta, mostrar todos
        if (!_schemeView.Contains(match)) ColorFilter.SelectedIndex = 0;
        BuildSchemeView(match.Name);
        sender.Text = "";
        sender.ItemsSource = null;
        _ = RenderSchemeAsync();
    }

    private void ColorWeb_Click(object sender, RoutedEventArgs e)
    {
        if (CurrentScheme is { } s) Shell.OpenUrl(ColorSchemes.WebUrl(s));
    }

    // ---------------------------------------------------------------- aplicar

    private async void ColorApply_Click(object sender, RoutedEventArgs e)
    {
        if (CurrentScheme is { } s) await ApplyColorsAsync(s);
    }

    private async void ColorReset_Click(object sender, RoutedEventArgs e) => await ApplyColorsAsync(null);

    private async Task ApplyColorsAsync(ColorScheme? scheme)
    {
        bool wt = WtCheck.IsChecked == true, wez = WezCheck.IsChecked == true;
        if (!wt && !wez)
        {
            await ShowDialogAsync("Colores", "Marca al menos un terminal (Windows Terminal o WezTerm).", "Aceptar");
            return;
        }

        LogHeader("Colores");
        var msgs = new List<string>();
        if (wt) msgs.AddRange(ColorSchemes.ApplyToWindowsTerminal(scheme));
        if (wez) msgs.AddRange(ColorSchemes.ApplyToWezTerm(scheme));
        foreach (var m in msgs)
        {
            if (m.StartsWith('!')) LogWarn(m[1..]); else LogOk(m);
        }

        var what = scheme == null ? "Colores por defecto restaurados." : $"Esquema \"{scheme.Name}\" aplicado.";
        Status(scheme == null ? what : $"Colores: {scheme.Name}");
        var warnings = msgs.Where(m => m.StartsWith('!')).Select(m => "• " + m[1..]).ToList();
        await ShowDialogAsync(warnings.Count > 0 ? "Aplicado con avisos" : "Listo",
            what + "\n\nWindows Terminal y WezTerm recargan su configuración solos: las ventanas abiertas cambian al momento." +
            (warnings.Count > 0 ? "\n\n" + string.Join("\n", warnings) : ""),
            "Aceptar");
    }
}
