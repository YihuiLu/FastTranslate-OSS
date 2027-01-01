using System;
using System.Globalization;
using System.Runtime.InteropServices;

namespace FastTranslate.Windows;

internal sealed class SpeechReader : IDisposable
{
    // SVSFlagsAsync | SVSFIsNotXML applies even when the selection looks like SSML.
    // 即使选区看起来像 SSML，也强制异步朗读纯文本。
    private const int PlainAsync = 1 | 16;
    private const int Purge = 2;
    private object? voice;
    private bool disposed;

    internal bool Speaking
    {
        get
        {
            if (voice == null) return false;
            try
            {
                if (!((dynamic)voice).WaitUntilDone(0)) return true;
                var finished = voice;
                voice = null;
                Release(finished);
            }
            catch (Exception) { Stop(); }
            return false;
        }
    }

    internal bool Toggle(string text)
    {
        if (disposed) return false;
        if (Speaking)
        {
            Stop();
            return false;
        }
        if (string.IsNullOrWhiteSpace(text) || text.Contains('\0')) return false;
        try
        {
            var type = Type.GetTypeFromProgID("SAPI.SpVoice");
            if (type == null) return false;
            voice = Activator.CreateInstance(type);
            if (voice == null) return false;
            bool chinese = TranslationService.ResolveDirection(text) == TranslationDirection.ToEnglish;
            ChooseVoice(voice, chinese);
            ((dynamic)voice).Speak(text, PlainAsync);
            return true;
        }
        catch (Exception)
        {
            Stop();
            return false;
        }
    }

    private static void ChooseVoice(object speaker, bool chinese)
    {
        object? voices = null;
        try
        {
            // Rank the preferred locale first, then match other regional voices by primary language.
            // 优先普通话或美式英语，再按主语言匹配其他地区的语音。
            voices = ((dynamic)speaker).GetVoices("", chinese ? "Language=804" : "Language=409");
            if (voices == null) return;
            int count = ((dynamic)voices).Count;
            for (int i = 0; i < count; i++)
            {
                object? token = null;
                try
                {
                    token = ((dynamic)voices).Item(i);
                    if (token == null) continue;
                    string languages = ((dynamic)token).GetAttribute("Language");
                    foreach (string code in languages.Split(';'))
                    {
                        if (!int.TryParse(code, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out int locale)
                            || (locale & 0x3FF) != (chinese ? 4 : 9)) continue;
                        ((dynamic)speaker).Voice = token;
                        return;
                    }
                }
                catch (Exception) { continue; }
                finally { Release(token); }
            }
        }
        // A fresh SpVoice already uses the system default if enumeration fails.
        // 枚举失败时，新建的 SpVoice 会沿用系统默认语音。
        catch (Exception) { }
        finally { Release(voices); }
    }

    internal void Stop()
    {
        var current = voice;
        voice = null;
        if (current == null) return;
        try { ((dynamic)current).Speak(string.Empty, PlainAsync | Purge); }
        catch (Exception) { }
        finally { Release(current); }
    }

    private static void Release(object? instance)
    {
        try
        {
            if (instance != null && Marshal.IsComObject(instance)) Marshal.ReleaseComObject(instance);
        }
        catch (Exception) { }
    }

    public void Dispose()
    {
        disposed = true;
        Stop();
    }
}
