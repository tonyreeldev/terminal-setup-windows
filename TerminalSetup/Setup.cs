using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace TerminalSetup;

public enum ProfileMode { Theme, NoOmp, Minimal }

/// <summary>Deteccion e instalacion de componentes, y escritura de perfiles.</summary>
public static partial class Setup
{
    public const string ProfileMarker = "Terminal personalizado - Terminal Setup";
    public const string FontFamily = "JetBrainsMono Nerd Font";
    private const string FontZipUrl =
        "https://github.com/ryanoasis/nerd-fonts/releases/download/v3.2.1/JetBrainsMono.zip";
    private const string ThemesZipUrl =
        "https://github.com/jandedobbeleer/oh-my-posh/releases/latest/download/themes.zip";

    private static string LocalAppData => Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
    private static string ProgramFiles => Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
    private static string UserFontsDir => Path.Combine(LocalAppData, @"Microsoft\Windows\Fonts");

    // ---------------------------------------------------------------- deteccion

    public static string? FindPwsh() =>
        Shell.FindOnPath("pwsh.exe")
        ?? new[] { Path.Combine(ProgramFiles, @"PowerShell\7\pwsh.exe"),
                   Path.Combine(LocalAppData, @"Microsoft\WindowsApps\pwsh.exe") }
           .FirstOrDefault(File.Exists);

    public static bool HasWindowsTerminal() =>
        File.Exists(Path.Combine(LocalAppData, @"Microsoft\WindowsApps\wt.exe"))
        || Shell.FindOnPath("wt.exe") != null;

    public static string? FindOmp() =>
        new[]
        {
            Path.Combine(LocalAppData, @"Microsoft\WindowsApps\oh-my-posh.exe"),
            Path.Combine(ProgramFiles, @"oh-my-posh\bin\oh-my-posh.exe"),
            Path.Combine(LocalAppData, @"Programs\oh-my-posh\oh-my-posh.exe"),
            Path.Combine(LocalAppData, @"Programs\oh-my-posh\bin\oh-my-posh.exe"),
        }.FirstOrDefault(File.Exists) ?? Shell.FindOnPath("oh-my-posh.exe");

    public static string? FindThemes(string? ompExe)
    {
        var env = Environment.GetEnvironmentVariable("POSH_THEMES_PATH");
        if (!string.IsNullOrEmpty(env) && Directory.Exists(env)) return env;

        if (ompExe != null)
        {
            // ...\oh-my-posh\bin\oh-my-posh.exe -> ...\oh-my-posh\themes
            var dir = Path.GetDirectoryName(ompExe)!;
            foreach (var c in new[] { Path.Combine(dir, "themes"), Path.Combine(dir, @"..\themes") })
                if (Directory.Exists(c)) return Path.GetFullPath(c);
        }

        foreach (var c in new[]
                 {
                     Path.Combine(LocalAppData, @"Programs\oh-my-posh\themes"),
                     Path.Combine(LocalAppData, @"oh-my-posh\themes"),
                     Path.Combine(ProgramFiles, @"oh-my-posh\themes"),
                 })
            if (Directory.Exists(c)) return c;
        return null;
    }

    public static async Task<string> DownloadThemesAsync(HttpClient http)
    {
        var dest = Path.Combine(LocalAppData, @"oh-my-posh\themes");
        var zip = Path.Combine(Path.GetTempPath(), "omp-themes.zip");
        await DownloadAsync(http, ThemesZipUrl, zip);
        try
        {
            Directory.CreateDirectory(dest);
            await Task.Run(() => ZipFile.ExtractToDirectory(zip, dest, overwriteFiles: true));
        }
        finally { File.Delete(zip); }
        return dest;
    }

    public static List<string> ListThemes(string dir) =>
        Directory.GetFiles(dir, "*.omp.json")
                 .Select(f => Path.GetFileName(f)[..^".omp.json".Length])
                 .OrderBy(n => n, StringComparer.OrdinalIgnoreCase)
                 .ToList();

    // ---------------------------------------------------------------- fuente

    public static bool FontInstalled()
    {
        const string f = "JetBrainsMonoNerdFont-Regular.ttf";
        var winFonts = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Fonts");
        return File.Exists(Path.Combine(winFonts, f)) || File.Exists(Path.Combine(UserFontsDir, f));
    }

    [GeneratedRegex(@"^JetBrainsMonoNerdFont-[A-Za-z]+\.ttf$")]
    private static partial Regex FontFileRx();

    /// <summary>
    /// Instala la familia JetBrainsMono Nerd Font para el usuario actual (sin admin):
    /// copia a %LOCALAPPDATA%\Microsoft\Windows\Fonts y la registra en HKCU.
    /// </summary>
    public static async Task<int> InstallFontAsync(HttpClient http)
    {
        var zip = Path.Combine(Path.GetTempPath(), "JetBrainsMono-NF.zip");
        await DownloadAsync(http, FontZipUrl, zip);
        try
        {
            return await Task.Run(() =>
            {
                Directory.CreateDirectory(UserFontsDir);
                using var key = Registry.CurrentUser.CreateSubKey(
                    @"Software\Microsoft\Windows NT\CurrentVersion\Fonts", writable: true);
                int n = 0;
                using var archive = ZipFile.OpenRead(zip);
                foreach (var entry in archive.Entries.Where(e => FontFileRx().IsMatch(e.Name)))
                {
                    var target = Path.Combine(UserFontsDir, entry.Name);
                    if (!File.Exists(target)) entry.ExtractToFile(target);
                    var style = Path.GetFileNameWithoutExtension(entry.Name).Split('-')[1];
                    key.SetValue($"{FontFamily} {style} (TrueType)", target);
                    AddFontResourceW(target);
                    n++;
                }
                SendMessageTimeoutW(0xffff, 0x001D, 0, 0, 2, 1000, out _); // WM_FONTCHANGE
                return n;
            });
        }
        finally { File.Delete(zip); }
    }

    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
    private static extern int AddFontResourceW(string file);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern nint SendMessageTimeoutW(nint hWnd, uint msg, nint wParam, nint lParam,
                                                   uint flags, uint timeout, out nint result);

    // ---------------------------------------------------------------- Windows Terminal

    /// <summary>
    /// Pone la Nerd Font en profiles.defaults de settings.json, editando el JSON de verdad
    /// (no con expresiones regulares). Guarda una copia antes, porque se pierden los comentarios.
    /// </summary>
    public static List<string> ConfigureTerminalFont(out bool anyFound)
    {
        var msgs = new List<string>();
        anyFound = false;

        foreach (var p in TerminalSettingsFiles())
        {
            anyFound = true;
            try
            {
                var root = LoadTerminalSettings(p, out var defaults);
                var font = defaults["font"] as JsonObject ?? new JsonObject();
                defaults["font"] = font;

                if ((font["face"]?.GetValue<string>() ?? "").Contains("JetBrainsMono", StringComparison.OrdinalIgnoreCase))
                {
                    msgs.Add($"La fuente ya estaba configurada en {p}");
                    continue;
                }
                font["face"] = FontFamily;
                defaults.Remove("fontFace"); // clave antigua, chocaria con font.face

                var bak = SaveTerminalSettings(p, root);
                msgs.Add($"Fuente configurada en Windows Terminal{(bak != null ? $" (copia: {Path.GetFileName(bak)})" : "")}");
            }
            catch (Exception ex)
            {
                msgs.Add($"!No se pudo editar {p}: {ex.Message}");
            }
        }
        return msgs;
    }

    /// <summary>settings.json de Windows Terminal (estable, Preview y sin empaquetar) que existen.</summary>
    public static List<string> TerminalSettingsFiles() =>
        new[]
        {
            Path.Combine(LocalAppData, @"Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"),
            Path.Combine(LocalAppData, @"Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"),
            Path.Combine(LocalAppData, @"Microsoft\Windows Terminal\settings.json"),
        }.Where(File.Exists).ToList();

    /// <summary>Lee settings.json y devuelve la raiz y profiles.defaults (los crea si faltan).</summary>
    public static JsonObject LoadTerminalSettings(string path, out JsonObject defaults)
    {
        var root = JsonNode.Parse(File.ReadAllText(path), null, new JsonDocumentOptions
        {
            CommentHandling = JsonCommentHandling.Skip,
            AllowTrailingCommas = true,
        })?.AsObject() ?? throw new InvalidDataException("settings.json vacio");

        // "profiles" puede ser objeto {defaults, list} o el formato antiguo (array)
        if (root["profiles"] is JsonArray legacy)
        {
            root.Remove("profiles");
            root["profiles"] = new JsonObject { ["defaults"] = new JsonObject(), ["list"] = legacy };
        }
        var profiles = root["profiles"] as JsonObject ?? new JsonObject();
        root["profiles"] = profiles;
        defaults = profiles["defaults"] as JsonObject ?? new JsonObject();
        profiles["defaults"] = defaults;
        return root;
    }

    private static readonly HashSet<string> BackedUp = new(StringComparer.OrdinalIgnoreCase);

    /// <summary>
    /// Copia de seguridad del archivo (una sola vez por ejecucion, para no llenar la carpeta
    /// de copias al probar varios esquemas). Devuelve la ruta de la copia o null si ya se hizo.
    /// </summary>
    public static string? BackupOnce(string path)
    {
        if (!File.Exists(path) || !BackedUp.Add(path)) return null;
        var bak = $"{path}.backup-{DateTime.Now:yyyyMMdd-HHmmss}";
        File.Copy(path, bak, overwrite: true);
        return bak;
    }

    /// <summary>Guarda settings.json (respaldo antes: al reescribirlo se pierden los comentarios).</summary>
    public static string? SaveTerminalSettings(string path, JsonObject root)
    {
        var bak = BackupOnce(path);
        File.WriteAllText(path, root.ToJsonString(new JsonSerializerOptions
        {
            WriteIndented = true,
            Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        }), new UTF8Encoding(false));
        return bak;
    }

    // ---------------------------------------------------------------- modulos

    /// <summary>Script que instala los modulos en la version de PowerShell que lo ejecuta.</summary>
    public const string ModulesScript = """
        $ProgressPreference = 'SilentlyContinue'
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        if ($PSVersionTable.PSVersion.Major -lt 6) {
            $nuget = Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue |
                     Where-Object { $_.Version -ge [version]'2.8.5.201' }
            if (-not $nuget) {
                try { Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force -ErrorAction Stop | Out-Null }
                catch { "ERR|NuGet|$($_.Exception.Message)" }
            }
        }
        Set-PSRepository -Name PSGallery -InstallationPolicy Trusted -ErrorAction SilentlyContinue
        foreach ($m in @('PSReadLine', 'Terminal-Icons', 'z')) {
            $min = if ($m -eq 'PSReadLine') { [version]'2.2.0' } else { [version]'0.0' }
            $have = Get-Module -ListAvailable -Name $m | Sort-Object Version -Descending | Select-Object -First 1
            if ($have -and $have.Version -ge $min) { "SKIP|$m|$($have.Version)"; continue }
            try {
                Install-Module -Name $m -Scope CurrentUser -Force -AllowClobber -SkipPublisherCheck -ErrorAction Stop
                $v = (Get-Module -ListAvailable -Name $m | Sort-Object Version -Descending | Select-Object -First 1).Version
                if ($v) { "OK|$m|$v" } else { "ERR|$m|instalado pero no aparece en PSModulePath" }
            } catch { "ERR|$m|$($_.Exception.Message)" }
        }
        """;

    // ---------------------------------------------------------------- perfiles

    /// <summary>Rutas de los perfiles de PS 5.1 y PS 7 (respeta Documentos en OneDrive).</summary>
    public static string[] ProfilePaths()
    {
        var docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
        return
        [
            Path.Combine(docs, @"WindowsPowerShell\Microsoft.PowerShell_profile.ps1"),
            Path.Combine(docs, @"PowerShell\Microsoft.PowerShell_profile.ps1"),
        ];
    }

    /// <summary>Cadena entre comillas dobles para PowerShell; usa $env:LOCALAPPDATA si aplica.</summary>
    private static string PsPath(string path)
    {
        static string Esc(string s) => s.Replace("`", "``").Replace("$", "`$").Replace("\"", "`\"");
        var local = LocalAppData;
        if (path.StartsWith(local + "\\", StringComparison.OrdinalIgnoreCase))
            return "\"$env:LOCALAPPDATA" + Esc(path[local.Length..]) + "\"";
        return "\"" + Esc(path) + "\"";
    }

    public static string BuildProfile(ProfileMode mode, string label, string? ompExe, string? themeFile)
    {
        var l = new List<string>
        {
            "# ================================================================",
            $"#  {ProfileMarker}",
            $"#  Tema: {label}",
            "# ================================================================",
            "",
            "# SILENCIAR MENSAJES MOLESTOS",
            "$ProgressPreference = 'SilentlyContinue'",
            "$WarningPreference = 'SilentlyContinue'",
            "$VerbosePreference = 'SilentlyContinue'",
            "$DebugPreference = 'SilentlyContinue'",
            "$InformationPreference = 'SilentlyContinue'",
            "",
        };

        if (mode == ProfileMode.Theme)
        {
            l.AddRange(
            [
                "# --- Oh My Posh ---",
                $"$ompExe = {PsPath(ompExe ?? "oh-my-posh.exe")}",
                "if (-not (Test-Path $ompExe)) { $ompExe = (Get-Command oh-my-posh -ErrorAction SilentlyContinue).Source }",
                $"if ($ompExe) {{ & $ompExe init pwsh --config {PsPath(themeFile!)} | Invoke-Expression }}",
                "",
            ]);
        }
        else if (mode == ProfileMode.NoOmp)
        {
            l.AddRange(["# --- Oh My Posh desactivado ---", ""]);
        }

        // Sin Get-Module -ListAvailable (recorre todas las carpetas de modulos en cada arranque)
        l.AddRange(
        [
            "# --- PSReadLine (PowerShell ya lo carga; en 5.1 puede ser la 2.0 del sistema) ---",
            "$psrl = Get-Module PSReadLine",
            "if (-not $psrl) { $psrl = Import-Module PSReadLine -PassThru -ErrorAction SilentlyContinue }",
            "if ($psrl) {",
            "    if ($psrl.Version -ge [version]'2.2.0') {",
            "        Set-PSReadLineOption -PredictionSource History -PredictionViewStyle ListView -ErrorAction SilentlyContinue",
            "    }",
            "    Set-PSReadLineOption -BellStyle None",
            "    Set-PSReadLineKeyHandler -Key Tab       -Function MenuComplete",
            "    Set-PSReadLineKeyHandler -Key UpArrow   -Function HistorySearchBackward",
            "    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward",
            "}",
            "Remove-Variable psrl",
            "",
        ]);

        // Terminal-Icons tarda ~1,5 s en importarse: se carga cuando el prompt ya esta visible
        var lazy = mode == ProfileMode.Minimal ? new[] { "z" } : new[] { "Terminal-Icons", "z" };
        l.Add($"# --- {string.Join(" y ", lazy)}: se cargan cuando el prompt ya está visible ---");
        l.Add("$null = Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -Action {");
        l.AddRange(lazy.Select(m => $"    Import-Module {m} -Global -ErrorAction SilentlyContinue"));
        l.AddRange(
        [
            "}",
            "",
            "# --- Aliases ---",
            "Set-Alias -Name ll -Value Get-ChildItem",
            "Set-Alias -Name la -Value Get-ChildItem",
            "function lsl   { Get-ChildItem -Force | Format-Table -AutoSize }",
            "function which { param($cmd) (Get-Command $cmd -ErrorAction SilentlyContinue).Source }",
            "",
            "# LIMPIAR PANTALLA AL INICIAR",
            "Clear-Host",
            "",
        ]);
        return string.Join("\r\n", l);
    }

    /// <summary>
    /// Escribe el perfil en PS 5.1 y PS 7. UTF-8 con BOM para que PS 5.1 lea bien
    /// rutas con tildes. Respalda los perfiles que no genero este instalador.
    /// Devuelve mensajes; los que empiezan por '!' son errores.
    /// </summary>
    public static List<string> WriteProfiles(string content)
    {
        var msgs = new List<string>();
        foreach (var p in ProfilePaths())
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(p)!);
                if (File.Exists(p) && !File.ReadAllText(p).Contains(ProfileMarker))
                {
                    var bak = Path.Combine(Path.GetDirectoryName(p)!,
                        $"{Path.GetFileNameWithoutExtension(p)}.backup-{DateTime.Now:yyyyMMdd-HHmmss}.ps1");
                    File.Copy(p, bak, overwrite: true);
                    msgs.Add($"Respaldo del perfil anterior: {bak}");
                }
                File.WriteAllText(p, content, new UTF8Encoding(true));
                msgs.Add($"Perfil escrito: {p}");
            }
            catch (Exception ex)
            {
                msgs.Add($"!Error escribiendo {p}: {ex.Message}");
            }
        }
        return msgs;
    }

    // ---------------------------------------------------------------- util

    private static async Task DownloadAsync(HttpClient http, string url, string dest)
    {
        using var resp = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead);
        resp.EnsureSuccessStatusCode();
        await using var fs = File.Create(dest);
        await resp.Content.CopyToAsync(fs);
    }
}
