using System.Runtime.InteropServices;
using System.Runtime.Versioning;

namespace InnerVoice.App;

/// Whether a word is in the dictionary, for Find Terms (the Mac passes its system spell
/// checker). On Windows: the Windows Spell Checking API (ISpellChecker), English first.
/// Elsewhere (development on a Mac) nothing is "known", so Find Terms lists more.
public static class SpellCheck
{
    static readonly Dictionary<string, bool> Cache = new(StringComparer.Ordinal);
    static readonly Dictionary<string, object?> Checkers = new(StringComparer.OrdinalIgnoreCase);
    static ISpellCheckerFactory? factory;
    static bool tried;

    /// Test runs: a word list in place of Windows' dictionary (word, book language → known).
    public static Func<string, string, bool>? Override { get; set; }

    /// In the system's language (English when it has no dictionary), as Find Terms always did.
    public static bool IsKnown(string word) => IsKnown(word, "");

    /// In a book language ("en_GB", "fr_FR"), falling back to its base language ("fr") and
    /// then English when Windows has no dictionary for it (the Mac's SpellCheck.isKnown(_:language:)).
    public static bool IsKnown(string word, string language)
    {
        if (word.Length == 0) return true;
        if (Override is { } o) return o(word, language);
        lock (Cache)
        {
            var key = language + "|" + word;
            if (Cache.TryGetValue(key, out var known)) return known;
            known = OperatingSystem.IsWindows() && CheckWindows(word, language);
            Cache[key] = known;
            return known;
        }
    }

    [SupportedOSPlatform("windows")]
    static bool CheckWindows(string word, string language)
    {
        try
        {
            if (!Checkers.TryGetValue(language, out var checker))
            {
                if (!tried) { tried = true; factory = (ISpellCheckerFactory)new SpellCheckerFactoryClass(); }
                checker = null;
                if (factory is not null)
                {
                    var tags = language.Length == 0
                        ? new[] { System.Globalization.CultureInfo.CurrentUICulture.Name, "en-US", "en-GB" }
                        : new[] { InnerVoice.Core.BookLanguages.SpellLanguage(language), InnerVoice.Core.BookLanguages.BaseLanguage(language), "en-US", "en-GB" };
                    foreach (var lang in tags)
                    {
                        try { if (lang.Length > 0 && factory.IsSupported(lang) != 0) { checker = factory.CreateSpellChecker(lang); break; } }
                        catch (COMException) { } // not a tag Windows knows: try the next
                    }
                }
                Checkers[language] = checker;
            }
            if (checker is not ISpellChecker sc) return false;
            var errors = sc.Check(word);
            int hr = errors.Next(out var error);
            if (error is not null) Marshal.ReleaseComObject(error);
            Marshal.ReleaseComObject(errors);
            return hr != 0; // S_FALSE: no errors, the word is known
        }
        catch (COMException) { return false; }
    }

    [ComImport, Guid("7AB36653-1796-484B-BDFA-E74F1DB7C1DC")]
    class SpellCheckerFactoryClass { }

    [ComImport, Guid("8E018A9D-2415-4677-BF08-794EA61F94BB"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ISpellCheckerFactory
    {
        [return: MarshalAs(UnmanagedType.Interface)] object get_SupportedLanguages();
        int IsSupported([MarshalAs(UnmanagedType.LPWStr)] string languageTag);
        [return: MarshalAs(UnmanagedType.Interface)] ISpellChecker CreateSpellChecker([MarshalAs(UnmanagedType.LPWStr)] string languageTag);
    }

    [ComImport, Guid("B6FD0B71-E2BC-4653-8D05-F197E412770B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ISpellChecker
    {
        [return: MarshalAs(UnmanagedType.LPWStr)] string get_LanguageTag();
        [return: MarshalAs(UnmanagedType.Interface)] IEnumSpellingError Check([MarshalAs(UnmanagedType.LPWStr)] string text);
    }

    [ComImport, Guid("803E3BD4-2828-4410-8290-418D1D73C762"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IEnumSpellingError
    {
        [PreserveSig] int Next([MarshalAs(UnmanagedType.Interface)] out object? value);
    }
}
