using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Windows.UI;

namespace TerminalSetup;

/// <summary>Esquema de colores del terminal (formato del catalogo de WezTerm).</summary>
public sealed record ColorScheme(string Name, string Prefix, Color Background, Color Foreground,
                                 Color Cursor, Color SelectionBg, Color[] Palette)
{
    /// <summary>Fondo oscuro segun su luminancia percibida.</summary>
    public bool IsDark => 0.299 * Background.R + 0.587 * Background.G + 0.114 * Background.B < 128;

    public static string ToHex(Color c) => $"#{c.R:X2}{c.G:X2}{c.B:X2}";
}

/// <summary>
/// Catalogo de esquemas de color de WezTerm (~1000, los mismos nombres que acepta config.color_scheme)
/// y su aplicacion a Windows Terminal y WezTerm.
/// </summary>
public static partial class ColorSchemes
{
    private const string CatalogUrl =
        "https://raw.githubusercontent.com/wezterm/wezterm/main/docs/colorschemes/data.json";
    private static readonly TimeSpan CacheMaxAge = TimeSpan.FromDays(30);

    private static string LocalAppData => Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
    private static string CacheFile => Path.Combine(LocalAppData, "TerminalSetup", "colorschemes.json");

    // ---------------------------------------------------------------- catalogo

    /// <summary>
    /// Carga el catalogo: cache reciente, si no descarga (y guarda en cache), si falla cache vieja,
    /// y como ultimo recurso la copia incluida en la app. Devuelve tambien de donde salio.
    /// </summary>
    public static async Task<(List<ColorScheme> Schemes, string Source)> LoadAsync(HttpClient http)
    {
        if (File.Exists(CacheFile) && DateTime.Now - File.GetLastWriteTime(CacheFile) < CacheMaxAge
            && TryParse(await File.ReadAllTextAsync(CacheFile), out var cached))
            return (cached, "caché local");

        try
        {
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(20));
            var json = await http.GetStringAsync(CatalogUrl, cts.Token);
            if (TryParse(json, out var downloaded))
            {
                Directory.CreateDirectory(Path.GetDirectoryName(CacheFile)!);
                await File.WriteAllTextAsync(CacheFile, json, new UTF8Encoding(false));
                return (downloaded, "wezterm.org (descargado)");
            }
        }
        catch { /* sin conexion: seguir con la cache o la copia incluida */ }

        if (File.Exists(CacheFile) && TryParse(await File.ReadAllTextAsync(CacheFile), out var stale))
            return (stale, "caché local (sin conexión)");

        await using var res = typeof(ColorSchemes).Assembly.GetManifestResourceStream("colorschemes.json");
        if (res != null)
        {
            using var reader = new StreamReader(res, Encoding.UTF8);
            if (TryParse(await reader.ReadToEndAsync(), out var embedded))
                return (embedded, "copia incluida en la app");
        }
        return ([], "ninguna");
    }

    private static bool TryParse(string json, out List<ColorScheme> list)
    {
        list = [];
        try
        {
            using var doc = JsonDocument.Parse(json);
            foreach (var e in doc.RootElement.EnumerateArray())
            {
                if (!e.TryGetProperty("colors", out var c) || !e.TryGetProperty("metadata", out var m)) continue;
                var name = Str(m, "name");
                if (string.IsNullOrWhiteSpace(name)) continue;
                if (!c.TryGetProperty("ansi", out var ansi) || !c.TryGetProperty("brights", out var brights)) continue;
                var pal = ansi.EnumerateArray().Concat(brights.EnumerateArray())
                              .Select(x => ParseHex(x.GetString())).ToArray();
                if (pal.Length != 16 || pal.Any(p => p == null)) continue;
                var bg = ParseHex(Str(c, "background"));
                var fg = ParseHex(Str(c, "foreground"));
                if (bg == null || fg == null) continue;

                list.Add(new ColorScheme(
                    name,
                    Str(m, "prefix") ?? name[..1].ToLowerInvariant(),
                    bg.Value, fg.Value,
                    ParseHex(Str(c, "cursor_bg")) ?? fg.Value,
                    ParseHex(Str(c, "selection_bg")) ?? fg.Value,
                    pal.Select(p => p!.Value).ToArray()));
            }
        }
        catch { return false; }

        list = list.DistinctBy(s => s.Name, StringComparer.OrdinalIgnoreCase)
                   .OrderBy(s => s.Name, StringComparer.OrdinalIgnoreCase).ToList();
        return list.Count > 0;
    }

    private static string? Str(JsonElement e, string prop) =>
        e.TryGetProperty(prop, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

    /// <summary>"#rrggbb" (o "#rrggbbaa", se ignora el alfa).</summary>
    private static Color? ParseHex(string? s)
    {
        if (s is null || s.Length < 7 || s[0] != '#') return null;
        return int.TryParse(s.AsSpan(1, 6), System.Globalization.NumberStyles.HexNumber, null, out var rgb)
            ? Ansi.Hex(rgb) : null;
    }

    /// <summary>Pagina del esquema en wezterm.org (el ancla es el slug de mkdocs).</summary>
    public static string WebUrl(ColorScheme s)
    {
        var slug = Regex.Replace(Regex.Replace(s.Name.ToLowerInvariant(), @"[^\w\s-]", ""), @"\s+", "-").Trim('-');
        return $"https://wezterm.org/colorschemes/{Uri.EscapeDataString(s.Prefix.ToLowerInvariant())}/index.html#{slug}";
    }

    /// <summary>Esquema configurado ahora (Windows Terminal primero, si no WezTerm).</summary>
    public static string? Current()
    {
        foreach (var p in Setup.TerminalSettingsFiles())
        {
            try
            {
                Setup.LoadTerminalSettings(p, out var defaults);
                if (defaults["colorScheme"] is JsonValue v && v.TryGetValue<string>(out var name)) return name;
            }
            catch { }
        }
        var lua = WezTermConfigPath(forWrite: false);
        if (lua != null && File.Exists(lua))
        {
            var m = LuaSchemeRx().Match(File.ReadAllText(lua));
            if (m.Success) return Regex.Match(m.Groups["val"].Value, @"^(['""])(.*)\1$") is { Success: true } q ? q.Groups[2].Value : null;
        }
        return null;
    }

    // ---------------------------------------------------------------- Windows Terminal

    private static readonly string[] WtNames =
    [
        "black", "red", "green", "yellow", "blue", "purple", "cyan", "white",
        "brightBlack", "brightRed", "brightGreen", "brightYellow", "brightBlue", "brightPurple", "brightCyan", "brightWhite",
    ];

    /// <summary>
    /// Agrega el esquema a "schemes" y lo pone en profiles.defaults.colorScheme.
    /// Con scheme = null quita colorScheme (vuelve el esquema por defecto de Windows Terminal).
    /// Mensajes con '!' al inicio son errores o avisos.
    /// </summary>
    public static List<string> ApplyToWindowsTerminal(ColorScheme? scheme)
    {
        var msgs = new List<string>();
        var files = Setup.TerminalSettingsFiles();
        if (files.Count == 0)
        {
            msgs.Add("!Windows Terminal: no hay settings.json. Ábrelo una vez y vuelve a intentarlo.");
            return msgs;
        }

        foreach (var p in files)
        {
            try
            {
                var root = Setup.LoadTerminalSettings(p, out var defaults);
                if (scheme == null)
                {
                    defaults.Remove("colorScheme");
                }
                else
                {
                    var schemes = root["schemes"] as JsonArray ?? new JsonArray();
                    root["schemes"] = schemes;
                    var obj = new JsonObject
                    {
                        ["name"] = scheme.Name,
                        ["background"] = ColorScheme.ToHex(scheme.Background),
                        ["foreground"] = ColorScheme.ToHex(scheme.Foreground),
                        ["cursorColor"] = ColorScheme.ToHex(scheme.Cursor),
                        ["selectionBackground"] = ColorScheme.ToHex(scheme.SelectionBg),
                    };
                    for (int i = 0; i < 16; i++) obj[WtNames[i]] = ColorScheme.ToHex(scheme.Palette[i]);

                    // reemplazar si ya existe uno con el mismo nombre
                    for (int i = schemes.Count - 1; i >= 0; i--)
                        if (schemes[i] is JsonObject o && string.Equals(o["name"]?.GetValue<string>(), scheme.Name,
                                StringComparison.OrdinalIgnoreCase))
                            schemes.RemoveAt(i);
                    schemes.Add(obj);
                    defaults["colorScheme"] = scheme.Name;
                }

                var bak = Setup.SaveTerminalSettings(p, root);
                var what = scheme == null ? "esquema por defecto" : $"esquema \"{scheme.Name}\"";
                msgs.Add($"Windows Terminal: {what}{(bak != null ? $" (copia: {Path.GetFileName(bak)})" : "")}");

                // perfiles con su propio colorScheme no heredan el de defaults
                if (root["profiles"]?["list"] is JsonArray list)
                    foreach (var prof in list.OfType<JsonObject>().Where(o => o["colorScheme"] != null && o["hidden"]?.GetValue<bool>() != true))
                        msgs.Add($"!Windows Terminal: el perfil \"{prof["name"]}\" tiene su propio esquema ({prof["colorScheme"]}) y no cambia.");
            }
            catch (Exception ex)
            {
                msgs.Add($"!No se pudo editar {p}: {ex.Message}");
            }
        }
        return msgs;
    }

    // ---------------------------------------------------------------- WezTerm

    public static bool WezTermInstalled() =>
        Shell.FindOnPath("wezterm.exe") != null
        || new[]
           {
               Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"WezTerm\wezterm.exe"),
               Path.Combine(LocalAppData, @"Programs\WezTerm\wezterm.exe"),
           }.Any(File.Exists)
        || WezTermConfigPath(forWrite: false) is { } p && File.Exists(p);

    /// <summary>
    /// Archivo de configuracion que lee WezTerm: $WEZTERM_CONFIG_FILE, ~/.wezterm.lua o
    /// ~/.config/wezterm/wezterm.lua. Para escribir sin ninguno existente: ~/.wezterm.lua.
    /// </summary>
    public static string? WezTermConfigPath(bool forWrite)
    {
        var env = Environment.GetEnvironmentVariable("WEZTERM_CONFIG_FILE");
        if (!string.IsNullOrEmpty(env)) return env;
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var dot = Path.Combine(home, ".wezterm.lua");
        var xdg = Path.Combine(home, @".config\wezterm\wezterm.lua");
        if (File.Exists(dot)) return dot;
        if (File.Exists(xdg)) return xdg;
        return forWrite ? dot : null;
    }

    // linea "config.color_scheme = ..." o "color_scheme = ...," (configuracion como tabla)
    [GeneratedRegex(@"^(?<indent>[ \t]*)(?<lhs>(?:\w+\.)?color_scheme)[ \t]*=[ \t]*(?<val>[^\r\n]*?)(?<comma>,?)(?<comment>[ \t]*--[^\r\n]*)?[ \t]*(?<nl>\r?\n|$)",
        RegexOptions.Multiline)]
    private static partial Regex LuaSchemeRx();

    [GeneratedRegex(@"^[ \t]*return[ \t]+(?<var>[A-Za-z_]\w*)[ \t]*$", RegexOptions.Multiline)]
    private static partial Regex LuaReturnVarRx();

    [GeneratedRegex(@"^[ \t]*return[ \t]*\{[ \t]*\r?\n", RegexOptions.Multiline)]
    private static partial Regex LuaReturnTableRx();

    private static string LuaString(string s) => "'" + s.Replace("\\", "\\\\").Replace("'", "\\'") + "'";

    /// <summary>
    /// Pone (o quita, con scheme = null) color_scheme en la configuracion de WezTerm.
    /// WezTerm recarga el archivo solo. Mensajes con '!' al inicio son errores o avisos.
    /// </summary>
    public static List<string> ApplyToWezTerm(ColorScheme? scheme)
    {
        var msgs = new List<string>();
        var path = WezTermConfigPath(forWrite: true)!;
        try
        {
            if (!File.Exists(path))
            {
                if (scheme == null) { msgs.Add("WezTerm: no hay configuración, ya usa los colores por defecto"); return msgs; }
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                File.WriteAllText(path, string.Join("\n",
                [
                    "local wezterm = require 'wezterm'",
                    "local config = wezterm.config_builder()",
                    "",
                    $"config.color_scheme = {LuaString(scheme.Name)}",
                    $"config.font = wezterm.font({LuaString(Setup.FontFamily)})",
                    "",
                    "return config",
                    "",
                ]), new UTF8Encoding(false));
                msgs.Add($"WezTerm: configuración creada con el esquema \"{scheme.Name}\" ({path})");
                msgs.Add(WezLua.ReloadHint);
                return msgs;
            }

            var lua = File.ReadAllText(path);
            var nl = lua.Contains("\r\n") ? "\r\n" : "\n";
            string updated;

            if (LuaSchemeRx().IsMatch(lua))
            {
                updated = LuaSchemeRx().Replace(lua, m => scheme == null
                    ? ""
                    : $"{m.Groups["indent"].Value}{m.Groups["lhs"].Value} = {LuaString(scheme.Name)}{m.Groups["comma"].Value}{m.Groups["comment"].Value}{m.Groups["nl"].Value}");
                if (scheme == null) // no dejar dos lineas en blanco seguidas donde estaba
                    updated = Regex.Replace(updated, @"(\r?\n)(?:[ \t]*\r?\n){2,}", "$1$1");
            }
            else if (scheme == null)
            {
                msgs.Add("WezTerm: ya usa los colores por defecto");
                return msgs;
            }
            else if (LuaReturnVarRx().Matches(lua).LastOrDefault() is { } ret)
            {
                // antes del "return config" final
                updated = lua.Insert(ret.Index, $"{ret.Groups["var"].Value}.color_scheme = {LuaString(scheme.Name)}{nl}{nl}");
            }
            else if (LuaReturnTableRx().Match(lua) is { Success: true } table)
            {
                updated = lua.Insert(table.Index + table.Length, $"  color_scheme = {LuaString(scheme.Name)},{nl}");
            }
            else
            {
                msgs.Add($"!WezTerm: no se reconoce el formato de {path}. Agrega a mano: config.color_scheme = {LuaString(scheme.Name)}");
                return msgs;
            }

            var bak = Setup.BackupOnce(path);
            File.WriteAllText(path, updated, new UTF8Encoding(false));
            var what = scheme == null ? "colores por defecto" : $"esquema \"{scheme.Name}\"";
            msgs.Add($"WezTerm: {what}{(bak != null ? $" (copia: {Path.GetFileName(bak)})" : "")}");

            if (scheme != null && Regex.IsMatch(updated, @"^[ \t]*(?:\w+\.)?colors[ \t]*=", RegexOptions.Multiline))
                msgs.Add("!WezTerm: la configuración también define config.colors, que cambia algunos colores encima del esquema.");
        }
        catch (Exception ex)
        {
            msgs.Add($"!No se pudo editar {path}: {ex.Message}");
        }
        return msgs;
    }
}
