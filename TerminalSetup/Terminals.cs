using System.Diagnostics;
using System.Text.RegularExpressions;

namespace TerminalSetup;

/// <summary>Que admite un terminal por si mismo (no lo que hace la app).</summary>
public enum Support { Si, No, Plugins, Temas }

/// <summary>Terminal conocido, con lo que admite, si esta instalado y su version.</summary>
public sealed record TerminalInfo(
    string Id, string Name, Support Colors, Support Image, Support Transparency,
    bool Managed, string HowTo)
{
    public bool Installed { get; init; }
    public string? Version { get; init; }
    public string? Path { get; init; }

    /// <summary>true/false si la version instalada llega al minimo; null si no se sabe la version.</summary>
    public bool? AtLeast(string minimum) => Version == null ? null : Terminals.Compare(Version, minimum) >= 0;
}

/// <summary>Deteccion de los terminales de Windows y requisitos de version de lo que escribe la app.</summary>
public static partial class Terminals
{
    /// <summary>Windows Terminal: "opacity" sin acrilico (transparencia normal). Ademas requiere Windows 11.</summary>
    public const string WtOpacity = "1.12";
    /// <summary>WezTerm: win32_system_backdrop = 'Acrylic'.</summary>
    public const string WezAcrylic = "20230712";

    public static bool IsWindows11 => Environment.OSVersion.Version.Build >= 22000;

    private static string LocalAppData => Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
    private static string ProgramFiles => Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
    private static string ProgramFilesX86 => Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);

    private sealed record Known(TerminalInfo Info, string[] Exes, string? PathExe);

    private static Known[] KnownTerminals() =>
    [
        new(new("wt", "Windows Terminal", Support.Si, Support.Si, Support.Si, true, "settings.json"),
            [], null),
        new(new("wezterm", "WezTerm", Support.Si, Support.Si, Support.Si, true, "~/.wezterm.lua"),
            [System.IO.Path.Combine(ProgramFiles, @"WezTerm\wezterm-gui.exe"),
             System.IO.Path.Combine(LocalAppData, @"Programs\WezTerm\wezterm-gui.exe")], "wezterm.exe"),
        new(new("conhost", "Consola de Windows", Support.Si, Support.No, Support.Si, false,
                "clic derecho en la barra de título › Propiedades › Colores (y Opacidad)"),
            [System.IO.Path.Combine(Environment.SystemDirectory, "conhost.exe")], null),
        new(new("alacritty", "Alacritty", Support.Si, Support.No, Support.Si, false,
                @"%APPDATA%\alacritty\alacritty.toml ([colors] y [window] opacity)"),
            [System.IO.Path.Combine(ProgramFiles, @"Alacritty\alacritty.exe")], "alacritty.exe"),
        new(new("tabby", "Tabby", Support.Si, Support.No, Support.Si, false,
                "Settings › Appearance (opacidad) y Color scheme"),
            [System.IO.Path.Combine(LocalAppData, @"Programs\Tabby\Tabby.exe"),
             System.IO.Path.Combine(ProgramFiles, @"Tabby\Tabby.exe")], null),
        new(new("warp", "Warp", Support.Temas, Support.Temas, Support.Si, false,
                "Settings › Appearance › Themes (un tema propio puede llevar imagen)"),
            [System.IO.Path.Combine(LocalAppData, @"Programs\Warp\warp.exe"),
             System.IO.Path.Combine(ProgramFiles, @"Warp\warp.exe")], null),
        new(new("hyper", "Hyper", Support.Si, Support.Plugins, Support.Si, false,
                @"%USERPROFILE%\.hyper.js (colores y CSS; imagen con plugins)"),
            [System.IO.Path.Combine(LocalAppData, @"Programs\Hyper\Hyper.exe")], null),
        new(new("conemu", "ConEmu", Support.Si, Support.Si, Support.Si, false,
                "Settings › Features › Colors y Main › Background"),
            [System.IO.Path.Combine(ProgramFiles, @"ConEmu\ConEmu64.exe"),
             System.IO.Path.Combine(ProgramFilesX86, @"ConEmu\ConEmu.exe")], null),
        new(new("rio", "Rio", Support.Si, Support.Si, Support.Si, false,
                @"%LOCALAPPDATA%\rio\config.toml"),
            [System.IO.Path.Combine(ProgramFiles, @"Rio\rio.exe")], "rio.exe"),
    ];

    /// <summary>Todos los terminales conocidos con su estado. Lento (consulta versiones): llamar fuera del hilo de la UI.</summary>
    public static async Task<List<TerminalInfo>> DetectAsync()
    {
        var list = new List<TerminalInfo>();
        foreach (var k in KnownTerminals())
        {
            if (k.Info.Id == "wt")
            {
                list.Add(await DetectWindowsTerminalAsync(k.Info));
                continue;
            }
            var exe = k.Exes.FirstOrDefault(File.Exists) ?? (k.PathExe != null ? Shell.FindOnPath(k.PathExe) : null);
            string? version = null;
            if (k.Info.Id == "wezterm")
            {
                // "wezterm 20240203-110809-5046fc22": el exe no trae la version en sus propiedades
                var cli = Shell.FindOnPath("wezterm.exe")
                          ?? (exe != null ? System.IO.Path.Combine(System.IO.Path.GetDirectoryName(exe)!, "wezterm.exe") : null);
                if (cli != null && File.Exists(cli))
                {
                    var r = await Shell.RunAsync(cli, ["--version"], 10);
                    version = VersionRx().Match(r.Out) is { Success: true } m ? m.Value : null;
                }
            }
            else if (k.Info.Id == "conhost")
            {
                version = Environment.OSVersion.Version.ToString();
            }
            else if (exe != null)
            {
                version = FileVersion(exe);
            }
            list.Add(k.Info with { Installed = exe != null || version != null, Version = version, Path = exe });
        }
        return list;
    }

    /// <summary>Windows Terminal es un paquete de la Store: la version sale de Get-AppxPackage.</summary>
    private static async Task<TerminalInfo> DetectWindowsTerminalAsync(TerminalInfo info)
    {
        var installed = Setup.HasWindowsTerminal() || Setup.TerminalSettingsFiles().Count > 0;
        string? version = null;
        if (installed)
        {
            var r = await Shell.PowerShellAsync(
                "Get-AppxPackage -Name Microsoft.WindowsTerminal* | Sort-Object Version -Descending | " +
                "Select-Object -First 1 -ExpandProperty Version", 20);
            version = VersionRx().Match(r.Out) is { Success: true } m ? m.Value : null;
        }
        return info with { Installed = installed, Version = version, Path = Setup.TerminalSettingsFiles().FirstOrDefault() };
    }

    private static string? FileVersion(string exe)
    {
        try
        {
            var v = FileVersionInfo.GetVersionInfo(exe);
            var s = v.ProductVersion ?? v.FileVersion;
            return s != null && VersionRx().Match(s) is { Success: true } m ? m.Value : null;
        }
        catch { return null; }
    }

    [GeneratedRegex(@"\d+(?:[.-][0-9A-Za-z]+)+|\d{8}")]
    private static partial Regex VersionRx();

    /// <summary>Compara versiones por sus numeros ("1.21.3" con "1.12", "20240203-..." con "20230712").</summary>
    public static int Compare(string a, string b)
    {
        static int[] Nums(string s)
        {
            var head = Regex.Match(s, @"^[0-9.]+").Value;   // "20240203-110809-5046fc22" -> "20240203"
            return head.Split('.', StringSplitOptions.RemoveEmptyEntries).Select(x => int.TryParse(x, out var n) ? n : 0).ToArray();
        }
        var x = Nums(a);
        var y = Nums(b);
        for (int i = 0; i < Math.Max(x.Length, y.Length); i++)
        {
            int p = i < x.Length ? x[i] : 0, q = i < y.Length ? y[i] : 0;
            if (p != q) return p < q ? -1 : 1;
        }
        return 0;
    }

    /// <summary>Paquete de winget para instalar el terminal; null si no se instala (la consola viene con Windows).</summary>
    public static string? WingetId(string id) => id switch
    {
        "wt" => "Microsoft.WindowsTerminal",
        "wezterm" => "wez.wezterm",
        "alacritty" => "Alacritty.Alacritty",
        "tabby" => "Eugeny.Tabby",
        "warp" => "Warp.Warp",
        "hyper" => "Vercel.Hyper",
        "conemu" => "Maximus5.ConEmu",
        "rio" => "raphamorim.rio",
        _ => null,
    };

    public static string Text(Support s) => s switch
    {
        Support.Si => "sí",
        Support.No => "no",
        Support.Plugins => "con plugins",
        _ => "con temas",
    };
}
