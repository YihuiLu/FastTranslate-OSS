using System;
using System.Drawing;
using FastTranslate.Windows;

int passed = 0;
void Check(bool condition, string name)
{
    if (!condition) throw new InvalidOperationException(name);
    Console.WriteLine("PASS " + name);
    passed++;
}

foreach (bool? password in new bool?[] { true, null })
{
    var source = new Fixture(password, 1, "protected");
    Check(Selection.Read(source).Status == ReadStatus.Protected && source.Probes == 0, "reject password or unknown before access");
}
foreach (var item in new[] { (-1, ReadStatus.Unavailable), (0, ReadStatus.Empty), (2, ReadStatus.Multiple) })
{
    var source = new Fixture(false, item.Item1, "unread");
    Check(Selection.Read(source).Status == item.Item2 && source.Probes == 1, "never read " + item.Item2);
}
const string example = "  Optical axis 光轴👩‍🔧[微笑]\r\nsecond line ";
var one = new Fixture(false, 1, example);
Check(Selection.Read(one) == new Selection(ReadStatus.Ready, example) && one.Probes == 2, "unicode and whitespace preserved");
Check(Selection.Read(new Fixture(false, 1, " \r\n　")).Status == ReadStatus.Empty, "blank selection");
Check(Selection.Read(new Fixture(false, 1, new string('a', 2048))).Status == ReadStatus.Ready, "exact size");
Check(Selection.Read(new Fixture(false, 1, new string('a', 2049))) == new Selection(ReadStatus.TooLong), "no silent truncation");
Check(Selection.CanPublish(1, 1, 3, 3), "same foreground");
Check(!Selection.CanPublish(1, 2, 3, 3), "changed foreground");
Check(!Selection.CanPublish(1, 1, 3, 4), "stale response");
Check(!Selection.CanPublish(0, 0, 1, 1), "no foreground");
var line = new Rectangle(2094, 647, 254, 56);
Check(Selection.MatchesDrag(line, new(2095, 675), new(2347, 675), 192), "document drag with transient overlay");
Check(Selection.MatchesDrag(line, new(2350, 675), new(2093, 675), 192), "reverse document drag within scaled margin");
Check(!Selection.MatchesDrag(line, new(2110, 570), new(2300, 675), 192), "ignore drag from toolbar");
Check(!Selection.MatchesDrag(line, new(2110, 675), new(2300, 760), 192), "ignore drag out of range");
Check(!Selection.MatchesDrag(Rectangle.Empty, new(1, 1), new(4, 4), 192), "reject missing document geometry");
var startRun = new Rectangle(300, 120, 125, 24);
var endRun = new Rectangle(240, 150, 185, 24);
Check(Selection.MatchesTextRange(startRun, endRun, new(302, 133), new(420, 159), 96),
    "deep document multiline forward drag");
Check(Selection.MatchesTextRange(startRun, endRun, new(420, 159), new(302, 133), 96),
    "deep document multiline reverse drag");
Check(Selection.MatchesTextRange(startRun, endRun, new(302, 133), new(510, 159), 96),
    "release in line-end whitespace");
Check(Selection.MatchesTextRange(startRun, endRun, new(416, 156), new(150, 133), 192),
    "scaled reverse drag through leading whitespace");
Check(!Selection.MatchesTextRange(startRun, endRun, new(220, 133), new(441, 159), 96),
    "deep document ignores an unrelated drag origin");
Check(!Selection.MatchesTextRange(startRun, endRun, new(302, 133), new(420, 188), 96),
    "deep document ignores a different last line");
Check(!Selection.MatchesTextRange(startRun, endRun, new(302, 133), new(700, 160), 96),
    "deep document ignores a release in a distant column");
Check(!Selection.MatchesTextRange(startRun, Rectangle.Empty, new(302, 133), new(426, 160), 96),
    "deep document rejects missing range bounds");
var mismatch = new Fixture(false, 1, "unread");
Check(Selection.Read(mismatch, () => false).Status == ReadStatus.FocusChanged && mismatch.Probes == 1,
    "reject stale geometry before asking provider for text");
Check(Selection.Read(new Fixture(false, 2, "unread"), () => throw new InvalidOperationException()).Status == ReadStatus.Multiple,
    "multiple selections never enter geometry or text provider");
var bounds = new Rectangle(-1920, -180, 1920, 1040);
Check(Placement.Fit(bounds, new(-200, 780, 100, 26), new(350, 120), 8)
    == new Rectangle(-350, 652, 350, 120), "negative monitor and flip above");
Check(Placement.Fit(bounds, new(-1750, 50, 100, 24), new(480, 180), 12)
    == new Rectangle(-1750, 86, 480, 180), "scaled geometry");
Check(Placement.Fit(new(10, 20, 180, 60), new(80, 10, 5, 5), new(320, 90), 8)
    == new Rectangle(10, 20, 180, 60), "tiny working area");
Console.WriteLine($"{passed} policy checks passed.");
await TranslationChecks.RunAsync();

sealed class Fixture(bool? password, int count, string text) : ISelectionSource
{
    public int Probes { get; private set; }
    public bool? IsPassword => password;
    public int RangeCount { get { Probes++; return count; } }
    public string GetText(int maximum)
    {
        Probes++;
        if (maximum != 2049) throw new InvalidOperationException("unexpected maximum");
        return text[..Math.Min(text.Length, maximum)];
    }
}
