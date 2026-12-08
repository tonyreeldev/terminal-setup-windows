using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace TerminalSetup;

/// <summary>Opciones del fondo elegidas en la pestaña Fondo.</summary>
public sealed record BackgroundOptions(
    string? ImagePath,        // imagen original elegida; null = sin imagen
    double Brightness,        // 0.05–1: brillo de la imagen
    double Opacity,           // 0.5–1: opacidad de la ventana
    bool Acrylic);            // desenfoque acrilico de Windows detras de la ventana

/// <summary>
/// Fondo del terminal (imagen, brillo, opacidad y acrilico) en Windows Terminal y WezTerm.
/// Los mensajes que empiezan con '!' son avisos o errores.
/// </summary>
public static class Background
{
    private static string LocalAppData => Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);

    /// <summary>Carpeta estable donde se copian las imagenes (si se borra la original, el fondo sigue).</summary>
    public static string ImagesDir => Path.Combine(LocalAppData, "TerminalSetup", "fondos");

    /// <summary>Formatos que leen los dos terminales.</summary>
    public static readonly string[] ImageExtensions = [".png", ".jpg", ".jpeg", ".gif", ".bmp"];

    private static string Num(double v) => Math.Round(v, 2).ToString(CultureInfo.InvariantCulture);

    /// <summary>Copia la imagen a <see cref="ImagesDir"/> y devuelve la ruta de la copia.</summary>
    public static string StoreImage(string src)
    {
        Directory.CreateDirectory(ImagesDir);
        var dest = Path.Combine(ImagesDir, Path.GetFileName(src));
        if (!string.Equals(Path.GetFullPath(src), Path.GetFullPath(dest), StringComparison.OrdinalIgnoreCase))
            File.Copy(src, dest, overwrite: true);
        return dest;
    }

    // ---------------------------------------------------------------- Windows Terminal

    private static readonly string[] WtKeys =
        ["backgroundImage", "backgroundImageOpacity", "backgroundImageStretchMode", "opacity", "useAcrylic"];

    /// <summary>
    /// Escribe (o quita, con options = null) el fondo en profiles.defaults de settings.json.
    /// Sin Windows 11 o con Windows Terminal anterior a 1.12, la transparencia necesita acrilico.
    /// </summary>
    public static List<string> ApplyToWindowsTerminal(BackgroundOptions? options, TerminalInfo? wt)
    {
        var msgs = new List<string>();
        var files = Setup.TerminalSettingsFiles();
        if (files.Count == 0)
        {
            msgs.Add("!Windows Terminal: no hay settings.json. Ábrelo una vez y vuelve a intentarlo.");
            return msgs;
        }

        // ¿transparencia sin acrilico? requiere Windows 11 y Windows Terminal 1.12
        var acrylic = options?.Acrylic ?? false;
        if (options != null && options.Opacity < 0.995 && !acrylic
            && (!Terminals.IsWindows11 || wt?.AtLeast(Terminals.WtOpacity) == false))
        {
            acrylic = true;
            msgs.Add(!Terminals.IsWindows11
                ? "!Windows Terminal: en Windows 10 la transparencia solo funciona con acrílico; se activó el acrílico."
                : $"!Windows Terminal {wt?.Version}: la transparencia sin acrílico necesita la versión {Terminals.WtOpacity} o posterior; se activó el acrílico.");
        }

        string? image = null;
        if (options?.ImagePath != null)
        {
            try { image = StoreImage(options.ImagePath); }
            catch (Exception ex) { msgs.Add($"!No se pudo copiar la imagen: {ex.Message}"); return msgs; }
        }

        foreach (var p in files)
        {
            try
            {
                var root = Setup.LoadTerminalSettings(p, out var defaults);
                foreach (var k in WtKeys) defaults.Remove(k);
                if (options != null)
                {
                    if (image != null)
                    {
                        defaults["backgroundImage"] = image;
                        defaults["backgroundImageOpacity"] = Math.Round(options.Brightness, 2);
                        defaults["backgroundImageStretchMode"] = "uniformToFill";
                    }
                    if (options.Opacity < 0.995) defaults["opacity"] = (int)Math.Round(options.Opacity * 100);
                    if (acrylic) defaults["useAcrylic"] = true;
                }

                var bak = Setup.SaveTerminalSettings(p, root);
                var what = options == null ? "fondo quitado" : image != null ? "fondo con imagen" : "fondo sin imagen";
                msgs.Add($"Windows Terminal: {what}{(bak != null ? $" (copia: {Path.GetFileName(bak)})" : "")}");

                // perfiles con su propio fondo u opacidad no heredan el de defaults
                if (root["profiles"]?["list"] is JsonArray list)
                    foreach (var prof in list.OfType<JsonObject>().Where(o => o["hidden"]?.GetValue<bool>() != true))
                    {
                        var own = WtKeys.Where(k => prof[k] != null).ToList();
                        if (own.Count > 0)
                            msgs.Add($"!Windows Terminal: el perfil \"{prof["name"]}\" tiene su propio {string.Join(", ", own)} y no cambia.");
                    }
            }
            catch (Exception ex)
            {
                msgs.Add($"!No se pudo editar {p}: {ex.Message}");
            }
        }
        return msgs;
    }

    // ---------------------------------------------------------------- WezTerm

    /// <summary>Escribe (o quita, con options = null) el fondo en la configuracion de WezTerm.</summary>
    public static List<string> ApplyToWezTerm(BackgroundOptions? options, TerminalInfo? wez)
    {
        var msgs = new List<string>();
        string? image = null;
        if (options?.ImagePath != null)
        {
            try { image = StoreImage(options.ImagePath); }
            catch (Exception ex) { msgs.Add($"!No se pudo copiar la imagen: {ex.Message}"); return msgs; }
        }

        var transparent = options != null && options.Opacity < 0.995;
        var acrylic = options?.Acrylic == true && transparent;
        if (acrylic && wez?.AtLeast(Terminals.WezAcrylic) == false)
        {
            acrylic = false;
            msgs.Add($"!WezTerm {wez.Version}: el acrílico necesita la versión {Terminals.WezAcrylic} o posterior; se aplica solo la opacidad.");
        }
        else if (options?.Acrylic == true && !transparent)
        {
            msgs.Add("!WezTerm: el acrílico solo se ve con opacidad menor que 100 %; no se aplicó.");
        }

        var what = options == null ? "fondo quitado" : image != null ? "fondo con imagen" : "fondo sin imagen";
        msgs.AddRange(WezLua.Apply(
        [
            ("window_background_image", image != null ? WezLua.Str(image) : null),
            ("window_background_image_hsb", image != null ? $"{{ brightness = {Num(options!.Brightness)}, hue = 1.0, saturation = 1.0 }}" : null),
            ("window_background_opacity", transparent ? Num(options!.Opacity) : null),
            ("win32_system_backdrop", acrylic ? "'Acrylic'" : null),
        ], what));

        if (image != null && WezLua.ConfigPath(forWrite: false) is { } path && File.Exists(path)
            && WezLua.Find("background", File.ReadAllText(path)) != null)
            msgs.Add("!WezTerm: la configuración define config.background (capas), que reemplaza a window_background_image.");
        return msgs;
    }

    /// <summary>Lee el fondo que ya tiene WezTerm (o Windows Terminal) para empezar desde ahi.</summary>
    public static BackgroundOptions? Current()
    {
        try
        {
            if (WezLua.ConfigPath(forWrite: false) is { } path && File.Exists(path))
            {
                var lua = File.ReadAllText(path);
                var img = WezLua.Unquote(WezLua.Value("window_background_image", lua));
                var hsb = WezLua.Value("window_background_image_hsb", lua);
                var b = hsb != null && Regex.Match(hsb, @"brightness\s*=\s*([0-9.]+)") is { Success: true } m
                    ? double.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture) : 0.25;
                var o = double.TryParse(WezLua.Value("window_background_opacity", lua), NumberStyles.Float,
                                        CultureInfo.InvariantCulture, out var op) ? op : 1.0;
                var a = WezLua.Value("win32_system_backdrop", lua)?.Contains("Acrylic") == true;
                if (img != null || o < 1 || a) return new BackgroundOptions(img, b, o, a);
            }
            foreach (var p in Setup.TerminalSettingsFiles())
            {
                Setup.LoadTerminalSettings(p, out var d);
                var img = d["backgroundImage"]?.GetValue<string>();
                var b = d["backgroundImageOpacity"]?.GetValue<double>() ?? 0.25;
                var o = (d["opacity"]?.GetValue<int>() ?? 100) / 100.0;
                var a = d["useAcrylic"]?.GetValue<bool>() ?? false;
                if (img != null || o < 1 || a) return new BackgroundOptions(img, b, o, a);
            }
        }
        catch { }
        return null;
    }
}

/// <summary>
/// Edicion de la configuracion de WezTerm (Lua) sin reescribirla entera: cambia, agrega o quita
/// sentencias "config.clave = valor" (tambien "clave = valor," dentro de "return { ... }").
/// El valor puede ocupar varias lineas (tablas).
/// </summary>
public static class WezLua
{
    public static string? ConfigPath(bool forWrite) => ColorSchemes.WezTermConfigPath(forWrite);

    public static string Str(string s) => "'" + s.Replace("\\", "\\\\").Replace("'", "\\'") + "'";

    /// <summary>Cadena Lua '...' o "..." sin comillas.</summary>
    public static string? Unquote(string? lua)
    {
        if (lua is not { Length: >= 2 } || (lua[0] != '\'' && lua[0] != '"') || lua[^1] != lua[0]) return null;
        return lua[1..^1].Replace("\\'", "'").Replace("\\\"", "\"").Replace("\\\\", "\\");
    }

    /// <summary>Posicion de una sentencia: inicio de linea, inicio y fin del valor, fin (tras el salto de linea).</summary>
    public sealed record Statement(int LineStart, int ValueStart, int ValueEnd, int End);

    public static Statement? Find(string key, string text)
    {
        var m = Regex.Match(text, @"^[ \t]*(?:[A-Za-z_]\w*\.)?" + Regex.Escape(key) + @"[ \t]*=[ \t]*", RegexOptions.Multiline);
        if (!m.Success) return null;

        int start = m.Index + m.Length, i = start, depth = 0, valueEnd = start, len = text.Length;
        while (i < len)
        {
            var c = text[i];
            if (c is '\'' or '"')
            {
                var j = i + 1;
                while (j < len && text[j] != c && text[j] != '\n') j += text[j] == '\\' ? 2 : 1;
                i = Math.Min(j + 1, len); valueEnd = i; continue;
            }
            if (c == '[' && i + 1 < len && text[i + 1] == '[')
            {
                var close = text.IndexOf("]]", i + 2, StringComparison.Ordinal);
                i = close < 0 ? len : close + 2; valueEnd = i; continue;
            }
            if (c == '-' && i + 1 < len && text[i + 1] == '-')
            {
                while (i < len && text[i] != '\n') i++;
                continue;
            }
            if (c == '\n')
            {
                if (depth <= 0) break;
                i++; continue;
            }
            if (c is '{' or '(' or '[') depth++;
            if (c is '}' or ')' or ']') depth--;
            if (c is not (' ' or '\t' or '\r')) valueEnd = i + 1;
            i++;
        }
        var ve = valueEnd;
        while (ve > start && text[ve - 1] is ',' or ' ' or '\t') ve--;   // sin la coma (forma de tabla)
        var end = i < len ? i + 1 : len;
        return new Statement(m.Index, start, ve, end);   // el patron empieza en el inicio de la linea
    }

    public static string? Value(string key, string text) =>
        Find(key, text) is { } s ? text[s.ValueStart..s.ValueEnd] : null;

    /// <summary>Pone (valor) o quita (null) cada clave. Las asignaciones repetidas se quitan.</summary>
    public static string Edit(string text, IEnumerable<(string Key, string? Value)> changes, string nl)
    {
        foreach (var (key, value) in changes)
        {
            if (value == null)
            {
                while (Find(key, text) is { } s) text = text.Remove(s.LineStart, s.End - s.LineStart);
                continue;
            }
            if (Find(key, text) is { } first)
            {
                text = text.Remove(first.ValueStart, first.ValueEnd - first.ValueStart).Insert(first.ValueStart, value);
                // quitar repeticiones posteriores
                var after = first.ValueStart + value.Length;
                while (Find(key, text[after..]) is { } dup)
                    text = text.Remove(after + dup.LineStart, dup.End - dup.LineStart);
                continue;
            }
            text = Insert(text, key, value, nl);
        }
        // no dejar varias lineas en blanco seguidas
        return Regex.Replace(text, @"(\r?\n)(?:[ \t]*\r?\n){2,}", "$1$1");
    }

    private static string Insert(string text, string key, string value, string nl)
    {
        // antes del ultimo "return config" (encima de la linea en blanco que lo separa, si hay)
        var ret = Regex.Matches(text, @"^[ \t]*return[ \t]+(?<var>[A-Za-z_]\w*)[ \t]*\r?$", RegexOptions.Multiline).LastOrDefault();
        if (ret != null)
        {
            var at = ret.Index;
            var blank = Regex.Match(text[..at], @"\r?\n\r?\n$");
            if (blank.Success) at = blank.Index + (text[blank.Index] == '\r' ? 2 : 1);
            return text.Insert(at, $"{ret.Groups["var"].Value}.{key} = {value}{nl}");
        }
        // configuracion como tabla: "return {"
        var table = Regex.Match(text, @"^[ \t]*return[ \t]*\{[ \t]*\r?\n", RegexOptions.Multiline);
        if (table.Success) return text.Insert(table.Index + table.Length, $"  {key} = {value},{nl}");
        throw new InvalidDataException("no se reconoce el formato del archivo");
    }

    /// <summary>
    /// Aplica los cambios al archivo de WezTerm (lo crea si no existe, con la Nerd Font).
    /// WezTerm recarga solo el archivo que leyo al abrirse: si se crea ahora, hay que recargarlo.
    /// </summary>
    public static List<string> Apply(IEnumerable<(string Key, string? Value)> changes, string what)
    {
        var list = changes.ToList();
        var path = ConfigPath(forWrite: true)!;
        try
        {
            var created = false;
            string text;
            if (File.Exists(path))
            {
                text = File.ReadAllText(path);
            }
            else
            {
                if (list.All(c => c.Value == null)) return ["WezTerm: no hay configuración, ya usa los valores por defecto"];
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                text = string.Join("\n",
                [
                    "local wezterm = require 'wezterm'",
                    "local config = wezterm.config_builder()",
                    "",
                    $"config.font = wezterm.font({Str(Setup.FontFamily)})",
                    "",
                    "return config",
                    "",
                ]);
                created = true;
            }
            var nl = text.Contains("\r\n") ? "\r\n" : "\n";
            var updated = Edit(text, list, nl);
            if (updated == text && !created) return [$"WezTerm: sin cambios ({what})"];

            var bak = Setup.BackupOnce(path);
            File.WriteAllText(path, updated, new UTF8Encoding(false));
            var msgs = new List<string>
            {
                $"WezTerm: {what}{(created ? $" (configuración nueva: {path})" : "")}{(bak != null ? $" (copia: {Path.GetFileName(bak)})" : "")}",
            };
            if (created) msgs.Add(ReloadHint);
            return msgs;
        }
        catch (Exception ex)
        {
            return [$"!No se pudo editar {path}: {ex.Message}"];
        }
    }

    /// <summary>Aviso cuando se crea la primera configuracion de WezTerm.</summary>
    public const string ReloadHint =
        "!WezTerm: es su primera configuración; si ya estaba abierto, pulsa Ctrl+Shift+R en WezTerm (o ciérralo y ábrelo) para cargarla.";
}
