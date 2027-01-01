using System;
using System.Drawing;
using System.Globalization;
using System.Text;
using FastTranslate.Windows;

internal sealed class Options
{
    internal string Process { get; private set; } = "";
    internal string Title { get; private set; } = "";
    internal string? Expected { get; private set; }
    internal ReadStatus? Rejection { get; private set; }
    internal bool Diagnostic => Expected == null && Rejection == null;
    internal int Count { get; private set; } = 1;
    internal int Wait { get; private set; } = 15;
    internal Point? Point { get; private set; }
    internal bool CopiedSample { get; private set; }
    internal bool ConfirmCopy { get; private set; }
    internal bool CheckHit { get; private set; }
    internal bool Inspect { get; private set; }
    internal bool Observe { get; private set; }
    internal bool Highlight { get; private set; }

    internal static Options Parse(string[] args)
    {
        var options = new Options();
        static string Decode(string input) => new UTF8Encoding(false, true).GetString(Convert.FromBase64String(input));
        for (int i = 0; i < args.Length; ++i)
        {
            string Value()
            {
                if (++i >= args.Length) throw new ArgumentException();
                return args[i];
            }
            switch (args[i])
            {
                case "--process": options.Process = Value(); break;
                case "--title": options.Title = Value(); break;
                case "--title-base64": options.Title = Decode(Value()); break;
                case "--expect": options.Expected = Value(); break;
                case "--expect-base64": options.Expected = Decode(Value()); break;
                case "--reject":
                    if (!Enum.TryParse<ReadStatus>(Value(), true, out var status) ||
                        status is not (ReadStatus.Empty or ReadStatus.Multiple or ReadStatus.TooLong
                            or ReadStatus.Protected or ReadStatus.Unavailable)) throw new ArgumentException();
                    options.Rejection = status;
                    break;
                case "--count": options.Count = int.Parse(Value(), CultureInfo.InvariantCulture); break;
                case "--wait": options.Wait = int.Parse(Value(), CultureInfo.InvariantCulture); break;
                case "--point":
                    var xy = Value().Split(',');
                    if (xy.Length != 2) throw new ArgumentException();
                    options.Point = new Point(int.Parse(xy[0], CultureInfo.InvariantCulture),
                        int.Parse(xy[1], CultureInfo.InvariantCulture));
                    break;
                case "--copied-sample": options.CopiedSample = true; break;
                case "--confirm-copy": options.ConfirmCopy = true; break;
                case "--check-hit": options.CheckHit = true; break;
                case "--inspect": options.Inspect = true; break;
                case "--observe": options.Observe = true; break;
                case "--highlight": options.Highlight = true; break;
                default: throw new ArgumentException();
            }
        }
        if ((options.Highlight && (!options.Observe || options.Point != null || options.CheckHit || options.Expected == null)) ||
            (options.ConfirmCopy && !options.CopiedSample) ||
            (options.CopiedSample && (options.Expected == null || options.Observe || options.CheckHit || options.Point != null)) ||
                (options.CheckHit && options.Expected == null) || string.IsNullOrWhiteSpace(options.Process) || string.IsNullOrWhiteSpace(options.Title) ||
            options.Title.Contains('\0') || options.Count is < 1 or > 100 || options.Wait is < 1 or > 180 ||
            (options.Diagnostic && !options.Inspect && !options.Observe) ||
            (options.Expected != null && options.Rejection != null) ||
            (options.Expected != null && (string.IsNullOrWhiteSpace(options.Expected) ||
                options.Expected.Length > Selection.MaximumLength)))
            throw new ArgumentException();
        return options;
    }
}
