using System.Text.RegularExpressions;
using Windows.UI;

namespace TerminalSetup;

/// <summary>Tramo de texto con colores. Fg/Bg null = color por defecto del terminal.</summary>
public record AnsiSegment(string Text, Color? Fg, Color? Bg, bool Bold, bool Reverse);

/// <summary>Convierte la salida ANSI de "oh-my-posh print primary" en lineas de tramos.</summary>
public static partial class Ansi
{
    /// <summary>Paleta Campbell de Windows Terminal (la usada si no se indica otra).</summary>
    public static readonly Color[] Ansi16 =
    [
        Hex(0x0c0c0c), Hex(0xc50f1f), Hex(0x13a10e), Hex(0xc19c00),
        Hex(0x0037da), Hex(0x881798), Hex(0x3a96dd), Hex(0xcccccc),
        Hex(0x767676), Hex(0xe74856), Hex(0x16c60c), Hex(0xf9f1a5),
        Hex(0x3b78ff), Hex(0xb4009e), Hex(0x61d6d6), Hex(0xf2f2f2),
    ];

    public static Color Hex(int rgb) =>
        Color.FromArgb(255, (byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);

    private static Color Ansi256(int n, Color[] pal)
    {
        if (n < 16) return pal[Math.Max(0, n)];
        if (n < 232)
        {
            n -= 16;
            int[] v = [0, 95, 135, 175, 215, 255];
            return Color.FromArgb(255, (byte)v[n / 36], (byte)v[(n / 6) % 6], (byte)v[n % 6]);
        }
        var g = (byte)Math.Min(255, 8 + (n - 232) * 10);
        return Color.FromArgb(255, g, g, g);
    }

    [GeneratedRegex(@"\x1b\][^\x07\x1b]*(\x07|\x1b\\)")] private static partial Regex Osc();
    [GeneratedRegex(@"\x1b[78=>]")] private static partial Regex Esc();
    [GeneratedRegex(@"\x1b\[[0-9;?]*[A-Za-ln-z]")] private static partial Regex NonSgrCsi();
    [GeneratedRegex(@"\x1b\[([0-9;]*)m")] private static partial Regex Sgr();

    /// <param name="palette">Los 16 colores ANSI del esquema; null = Campbell.</param>
    public static List<List<AnsiSegment>> Parse(string text, Color[]? palette = null)
    {
        var pal = palette is { Length: 16 } ? palette : Ansi16;
        // titulo de ventana, guardar/restaurar cursor y otras secuencias que no son color
        text = Osc().Replace(text, "");
        text = Esc().Replace(text, "");
        text = NonSgrCsi().Replace(text, "");
        text = text.Replace("\r", "").Replace("\x07", "").Replace('⠀', ' ');

        var lines = new List<List<AnsiSegment>> { new() };
        Color? fg = null, bg = null;
        bool bold = false, rev = false;
        int pos = 0;

        void Emit(string s)
        {
            var parts = s.Split('\n');
            for (int k = 0; k < parts.Length; k++)
            {
                if (k > 0) lines.Add([]);
                if (parts[k].Length > 0)
                    lines[^1].Add(new AnsiSegment(parts[k], fg, bg, bold, rev));
            }
        }

        foreach (Match m in Sgr().Matches(text))
        {
            if (m.Index > pos) Emit(text[pos..m.Index]);
            pos = m.Index + m.Length;

            var codes = m.Groups[1].Value.Split(';')
                         .Select(c => int.TryParse(c, out var n) ? n : 0).ToArray();
            for (int i = 0; i < codes.Length; i++)
            {
                int c = codes[i];
                switch (c)
                {
                    case 0: fg = bg = null; bold = rev = false; break;
                    case 1: bold = true; break;
                    case 22: bold = false; break;
                    case 7: rev = true; break;
                    case 27: rev = false; break;
                    case 39: fg = null; break;
                    case 49: bg = null; break;
                    case >= 30 and <= 37: fg = pal[c - 30]; break;
                    case >= 90 and <= 97: fg = pal[c - 90 + 8]; break;
                    case >= 40 and <= 47: bg = pal[c - 40]; break;
                    case >= 100 and <= 107: bg = pal[c - 100 + 8]; break;
                    case 38 or 48 when i + 1 < codes.Length:
                        Color? col = null;
                        if (codes[i + 1] == 2 && i + 4 < codes.Length)
                        {
                            col = Color.FromArgb(255, Clamp(codes[i + 2]), Clamp(codes[i + 3]), Clamp(codes[i + 4]));
                            i += 4;
                        }
                        else if (codes[i + 1] == 5 && i + 2 < codes.Length)
                        {
                            col = Ansi256(codes[i + 2], pal);
                            i += 2;
                        }
                        if (c == 38) fg = col; else bg = col;
                        break;
                }
            }
        }
        if (pos < text.Length) Emit(text[pos..]);

        // quitar lineas vacias al final
        while (lines.Count > 1 && lines[^1].All(s => string.IsNullOrWhiteSpace(s.Text) && s.Bg == null))
            lines.RemoveAt(lines.Count - 1);
        return lines;
    }

    private static byte Clamp(int v) => (byte)Math.Clamp(v, 0, 255);
}
