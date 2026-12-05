using System.Diagnostics;
using System.Text;

namespace TerminalSetup;

public record ProcResult(int Code, string Out, string Err)
{
    public bool Ok => Code == 0;
}

/// <summary>Ejecucion de procesos y utilidades de PATH.</summary>
public static class Shell
{
    public static async Task<ProcResult> RunAsync(string file, IEnumerable<string> args,
                                                  int timeoutSec = 120, string? cwd = null,
                                                  IDictionary<string, string>? env = null)
    {
        var psi = new ProcessStartInfo(file)
        {
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (var a in args) psi.ArgumentList.Add(a);
        if (cwd != null) psi.WorkingDirectory = cwd;
        if (env != null)
            foreach (var (k, v) in env) psi.Environment[k] = v;

        try
        {
            using var p = Process.Start(psi)!;
            var stdout = p.StandardOutput.ReadToEndAsync();
            var stderr = p.StandardError.ReadToEndAsync();
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(timeoutSec));
            try
            {
                await p.WaitForExitAsync(cts.Token);
            }
            catch (OperationCanceledException)
            {
                try { p.Kill(entireProcessTree: true); } catch { }
                return new ProcResult(-1, await stdout, $"tiempo agotado ({timeoutSec} s)");
            }
            return new ProcResult(p.ExitCode, await stdout, await stderr);
        }
        catch (Exception ex)
        {
            return new ProcResult(-1, "", ex.Message);
        }
    }

    /// <summary>Ejecuta un script con -EncodedCommand (sin problemas de comillas).</summary>
    public static Task<ProcResult> PowerShellAsync(string script, int timeoutSec = 120,
                                                   string exe = "powershell.exe")
    {
        script = "[Console]::OutputEncoding = [Text.Encoding]::UTF8\n" + script;
        var encoded = Convert.ToBase64String(Encoding.Unicode.GetBytes(script));
        return RunAsync(exe, ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                              "-EncodedCommand", encoded], timeoutSec,
                        env: new Dictionary<string, string> { ["PSModulePath"] = CleanPSModulePath() });
    }

    /// <summary>
    /// PSModulePath tal como lo da el registro. Si la app se abre desde PowerShell 7, hereda
    /// las rutas de modulos de PS 7 y PS 5.1 cargaria su PackageManagement (incompatible).
    /// Cada PowerShell anade sus propias rutas por defecto a partir de este valor.
    /// </summary>
    private static string CleanPSModulePath()
    {
        var machine = Environment.GetEnvironmentVariable("PSModulePath", EnvironmentVariableTarget.Machine) ?? "";
        var user = Environment.GetEnvironmentVariable("PSModulePath", EnvironmentVariableTarget.User) ?? "";
        return Environment.ExpandEnvironmentVariables(string.Join(";",
            new[] { user, machine }.Where(s => s.Length > 0)));
    }

    /// <summary>Recarga PATH del registro para ver lo que se acaba de instalar.</summary>
    public static void RefreshPath()
    {
        var machine = Environment.GetEnvironmentVariable("Path", EnvironmentVariableTarget.Machine) ?? "";
        var user = Environment.GetEnvironmentVariable("Path", EnvironmentVariableTarget.User) ?? "";
        Environment.SetEnvironmentVariable("Path", Environment.ExpandEnvironmentVariables(machine + ";" + user));
    }

    public static string? FindOnPath(string exe)
    {
        foreach (var dir in (Environment.GetEnvironmentVariable("Path") ?? "").Split(';'))
        {
            if (string.IsNullOrWhiteSpace(dir)) continue;
            try
            {
                var full = Path.Combine(dir.Trim().Trim('"'), exe);
                if (File.Exists(full)) return full;
            }
            catch (ArgumentException) { }
        }
        return null;
    }

    public static void OpenUrl(string url) =>
        Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
}
