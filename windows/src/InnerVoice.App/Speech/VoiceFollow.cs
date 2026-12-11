using System.Globalization;
using System.Speech.Recognition;
using Avalonia.Threading;
using InnerVoice.Core;

namespace InnerVoice.App.Speech;

/// Follow My Voice: the Mac's VoiceFollow. Listens with Windows' own offline recognizer (SAPI,
/// System.Speech: recognized on this PC, never sent anywhere, nothing recorded or kept), steered
/// by a grammar of phrases from the page around the place (ScriptPhrases, rebuilt as it moves)
/// with dictation beside it at a lower weight for whatever isn't on the page, and
/// moves the Teleprompter as the narrator reads, through the Core's VoiceFollower. SAPI
/// listens continuously (no time limit like the Mac's recognizer); each recognized phrase
/// starts a new hypothesis, so the follower is told (NewTask). Test runs never touch the
/// microphone: Start only builds the follower, and Hear feeds it.
public sealed class VoiceFollow : IDisposable
{
    public enum FollowStatus { Off, Starting, Listening, Lost, Problem }

    public FollowStatus Status { get; private set; } = FollowStatus.Off;
    /// Why it can't listen (Status is Problem), and the Windows Settings page that fixes it.
    public string? ProblemText { get; private set; }
    public string? SettingsUri { get; private set; }
    public VoiceFollower? Follower { get; private set; }
    public bool IsOn => Status != FollowStatus.Off;

    /// The highlight or the status changed (on the UI thread).
    public event Action? Changed;
    /// Following moved to another paragraph (an index in the Teleprompter's list).
    public Action<int>? OnParagraph;

    SpeechRecognitionEngine? engine;
    Grammar? scriptGrammar;
    int scriptBuiltAt = int.MinValue / 2;
    IReadOnlyList<string> paragraphTexts = [];
    int generation;

    public async Task Start(IReadOnlyList<string> paragraphs, int index)
    {
        if (Status != FollowStatus.Off) return;
        int gen = ++generation;
        Set(FollowStatus.Starting);
        // A whole novel takes a moment to cut into words: off the UI thread.
        var built = await Task.Run(() => new VoiceFollower(paragraphs, index));
        if (gen != generation || Status != FollowStatus.Starting) return;
        Follower = built;
        paragraphTexts = paragraphs;
        if (AppPaths.IsTestRun) { Set(FollowStatus.Listening); return; }
        if (!OperatingSystem.IsWindows())
        {
            Fail("Follow My Voice uses Windows speech recognition, which this computer doesn't have.", null);
            return;
        }
        try
        {
            var installed = SpeechRecognitionEngine.InstalledRecognizers();
            var culture = CultureInfo.CurrentCulture;
            var info = installed.FirstOrDefault(r => r.Culture.Name == culture.Name && culture.TwoLetterISOLanguageName == "en")
                ?? installed.FirstOrDefault(r => r.Culture.Name == "en-US")
                ?? installed.FirstOrDefault(r => r.Culture.TwoLetterISOLanguageName == "en");
            if (info is null)
            {
                Fail("Windows speech recognition for English isn't installed. Add English with speech in Settings › Time & language › Language & region, then try again.", "ms-settings:regionlanguage");
                return;
            }
            var e = new SpeechRecognitionEngine(info);
            e.LoadGrammar(new DictationGrammar { Name = "dictation", Weight = 0.3f, Priority = 0 });
            engine = e;
            LoadScript();
            e.SetInputToDefaultAudioDevice();
            e.SpeechHypothesized += (_, a) => Post(gen, a.Result.Text, phraseEnded: false);
            e.SpeechRecognized += (_, a) => Post(gen, a.Result.Text, phraseEnded: true);
            e.SpeechRecognitionRejected += (_, _) => Post(gen, null, phraseEnded: true);
            e.RecognizeAsync(RecognizeMode.Multiple);
            Set(FollowStatus.Listening);
        }
        catch (Exception ex)
        {
            Fail("InnerVoice can't use the microphone. Connect one, and turn on “Let desktop apps access your microphone” in Settings › Privacy & security › Microphone. (" + ex.Message + ")",
                "ms-settings:privacy-microphone");
        }
    }

    public void Stop()
    {
        generation++;
        if (engine is { } e)
        {
            try { e.RecognizeAsyncCancel(); } catch { }
            e.Dispose();
        }
        engine = null;
        scriptGrammar = null;
        scriptBuiltAt = int.MinValue / 2;
        Follower = null;
        ProblemText = null;
        SettingsUri = null;
        Set(FollowStatus.Off);
    }

    public void Dispose() => Stop();

    /// A manual move (the advance key, a click): follow on from the start of that paragraph.
    public void Jump(int index)
    {
        if (Follower is null) return;
        Follower.JumpToParagraph(index);
        LoadScript();
        if (Status == FollowStatus.Lost) Set(FollowStatus.Listening);
    }

    /// The current phrase's hypothesis so far (from the recognizer, or a test).
    public void Hear(string transcript)
    {
        if (Follower is not { } f) return;
        int before = f.Paragraph;
        if (!f.Hear(transcript)) return;
        if (Status != FollowStatus.Problem)
            Status = f.State == VoiceFollower.FollowState.Lost ? FollowStatus.Lost : FollowStatus.Listening;
        if (f.Paragraph != before) OnParagraph?.Invoke(f.Paragraph);
        if (ScriptPhrases.NeedsRebuild(scriptBuiltAt, f.Cursor)) LoadScript();
        Changed?.Invoke();
    }

    /// The recognizer finished a phrase: the next hypothesis starts empty.
    public void NewTask() => Follower?.NewTask();

    /// The phrases near the place as the recognizer's main grammar (replacing the last one).
    void LoadScript()
    {
        if (engine is not { } e || Follower is not { } f) return;
        var phrases = ScriptPhrases.Build(f, paragraphTexts);
        scriptBuiltAt = f.Cursor;
        if (phrases.Count == 0) return;
        try
        {
            // Any of the phrases, one after another, so a long utterance is a chain of them.
            var grammar = new Grammar(new GrammarBuilder(new Choices(phrases.ToArray()), 1, 40)) { Name = "script", Weight = 1f, Priority = 1 };
            if (scriptGrammar is { } old) e.UnloadGrammar(old);
            e.LoadGrammarAsync(grammar);
            scriptGrammar = grammar;
        }
        catch (Exception) { /* dictation alone still follows */ }
    }

    void Post(int gen, string? text, bool phraseEnded) => Dispatcher.UIThread.Post(() =>
    {
        if (gen != generation) return;
        if (text is { Length: > 0 }) Hear(text);
        if (phraseEnded) NewTask();
    });

    void Fail(string text, string? uri)
    {
        ProblemText = text;
        SettingsUri = uri;
        Set(FollowStatus.Problem);
    }

    void Set(FollowStatus status)
    {
        Status = status;
        Changed?.Invoke();
    }
}
