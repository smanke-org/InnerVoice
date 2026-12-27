// Ported from the Mac's Speech/VoiceStudioVoices.swift: voices from the separate VoiceStudio
// app's server on this PC (VoiceStudioTTS.Host, 127.0.0.1:3900). The book's text goes to
// 127.0.0.1 only and never leaves the PC. InnerVoice never bundles or links VoiceStudio's code
// (AGPL-3.0); it only calls its HTTP server, so InnerVoice's own license is unaffected.
//
// Everything here sits behind one switch, `IsEnabled` (Settings › Voices, off by default):
// while it's off the engine isn't offered, no book speaks with it, and nothing is sent to
// VoiceStudio, not even a status check.
//
// Only `VoiceStudioTTS.Allowed` models are used (their licenses allow selling the audio).
// Before a model speaks, InnerVoice selects it in VoiceStudio and reads back what's active;
// anything else (VoiceStudio's non-commercial default, say) is refused.

using System.Diagnostics;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json.Nodes;
using Avalonia.Threading;
using InnerVoice.Core;
using InnerVoice.Core.Speech;

namespace InnerVoice.App.Speech;

/// Why VoiceStudio couldn't do something, in words for the narrator (the Mac's VoiceStudioError).
public static class VoiceStudioErrors
{
    public const string Off = "VoiceStudio voices are turned off in Settings › Voices.";
    public const string NotRunning = "VoiceStudio isn’t running. Open the VoiceStudio app, then try again.";
    public const string TimedOut = "VoiceStudio didn’t answer in time. If it’s loading a model for the first time, try again in a minute. If it keeps happening, a firewall may be blocking VoiceStudio’s speech engine from starting: allow it, or quit and reopen VoiceStudio.";
    public static string ModelMissing(string name) => $"{name} isn’t set up in VoiceStudio. Click Set Up in Settings › Voices › VoiceStudio.";
    public static string NotAllowed(string what) => $"VoiceStudio is set to a model InnerVoice doesn’t use ({what}). InnerVoice only speaks with models whose licenses let you sell the audio. Click Set Up in Settings › Voices › VoiceStudio.";
    public static string NotOnWindows(string name) => $"{name} isn’t in VoiceStudio for Windows yet (it runs only on Macs with Apple silicon). Choose a VoxCPM2 voice, or another engine on the Voices page.";
    public static string Server(int code, string message) => $"VoiceStudio couldn’t make the line ({code}): {message}";
}

public sealed class VoiceStudioVoices : IVoiceEngine
{
    public static VoiceStudioVoices Shared { get; } = new();

    public static void Register() => VoiceEngineRegistry.Register(Shared);

    /// Where VoiceStudio's Windows installer puts it by default (per user, electron-builder's
    /// `%LOCALAPPDATA%\Programs\<product>`), for Open VoiceStudio. Only a convenience: Set Up
    /// offers Download when it isn't there.
    public static string AppPath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "VoiceStudio", "VoiceStudio.exe");

    public bool IsInstalledOnPC => OperatingSystem.IsWindows() && File.Exists(AppPath);

    /// Changes (the switch, setup, speeds, status), on the UI thread.
    public event Action? Changed;

    /// Test runs only: the HTTP client underneath, so tests answer with a fake VoiceStudio. A
    /// test run without one sends nothing at all.
    public static HttpClient? TestHttp { get; set; }
    static readonly HttpClient RealHttp = new() { Timeout = Timeout.InfiniteTimeSpan };

    readonly Lock gate = new();
    bool testEnabled;
    HashSet<string> testReady = [];
    Dictionary<string, double> testSpeeds = [];
    /// When each model was last confirmed as VoiceStudio's choice for its engine.
    readonly Dictionary<string, DateTime> verified = [];

    // MARK: The switch

    /// The one setting for the whole feature (`voicestudio.enabled` on the Mac). Off by default.
    public bool IsEnabled => AppPaths.IsTestRun ? testEnabled : AppSettings.Current.VoiceStudioEnabled;

    public void SetEnabled(bool on)
    {
        if (AppPaths.IsTestRun) testEnabled = on;
        else AppSettings.Update(s => s.VoiceStudioEnabled = on);
        if (!on) Status = StudioStatus.Unknown;
        Notify();
    }

    // MARK: Setup state

    /// On, and at least one allowed model is ready in VoiceStudio (as last checked).
    public bool IsSetUp => IsEnabled && ReadyModels.Count > 0;
    /// On, but no model is ready: the Voices menu says "Not Set Up" instead of leaving it out.
    public bool NeedsSetUp => IsEnabled && !IsSetUp;

    /// Allowed models VoiceStudio had installed when last checked (kept between runs, so views
    /// never wait on the network).
    public IReadOnlySet<string> ReadyModels
    {
        get
        {
            lock (gate)
                return AppPaths.IsTestRun ? [.. testReady] : (AppSettings.Current.VoiceStudioReadyModels ?? []).ToHashSet();
        }
    }

    void SetReady(HashSet<string> models)
    {
        if (models.SetEquals(ReadyModels)) return;
        lock (gate)
        {
            if (AppPaths.IsTestRun) testReady = [.. models];
        }
        if (!AppPaths.IsTestRun) AppSettings.Update(s => s.VoiceStudioReadyModels = models.Order(StringComparer.Ordinal).ToList());
        Notify();
    }

    /// Status of VoiceStudio as last checked (Set Up shows it).
    public abstract record StudioStatus
    {
        public sealed record UnknownStatus : StudioStatus;
        public sealed record CheckingStatus : StudioStatus;
        public sealed record NotRunningStatus : StudioStatus;
        /// Running: VoiceStudio's version and each allowed model's state.
        public sealed record Running(string Version, Dictionary<string, VoiceStudioTTS.CatalogEntry> Catalog) : StudioStatus;

        public static readonly StudioStatus Unknown = new UnknownStatus();
        public static readonly StudioStatus Checking = new CheckingStatus();
        public static readonly StudioStatus NotRunning = new NotRunningStatus();
    }

    public StudioStatus Status { get; private set; } = StudioStatus.Unknown;

    // MARK: IVoiceEngine

    public VoiceEngine Engine => VoiceEngine.VoiceStudio;
    // Kokoro and VoxCPM2 have no speed or pitch setting InnerVoice uses: the renderer shades
    // the finished audio, and Render stretches it to the narrator's speed (as for Gemini).
    public bool ShadesPitch => false;
    public bool ShadesPace => false;
    public bool IsReady => IsSetUp;
    public string? NotReadyReason => IsSetUp ? null
        : IsEnabled ? "Set up VoiceStudio in Settings › Voices: open VoiceStudio and choose its voices."
        : "VoiceStudio voices are off. Turn them on in Settings › Voices.";

    /// The voices of the models VoiceStudio has ready, each with its speed; none while off.
    public IReadOnlyList<VoiceInfo> Voices
    {
        get
        {
            if (!IsEnabled) return [];
            return VoiceStudioTTS.Voices(ReadyModels).Select(v =>
                VoiceStudioTTS.ModelFor(v.VoiceID) is { } m ? v with { Detail = v.Detail + " · " + VoiceStudioTTS.SpeedLabel(Speed(m)) } : v).ToList();
        }
    }

    public VoiceInfo? Info(VoiceChoice choice) => Voices.FirstOrDefault(v => v.VoiceID == choice.VoiceID);

    // MARK: Checking VoiceStudio

    /// Asks VoiceStudio whether it's running and which allowed models it has. Only while the
    /// switch is on.
    public async Task Refresh(CancellationToken ct = default)
    {
        if (!IsEnabled) { Status = StudioStatus.Unknown; Notify(); return; }
        Status = StudioStatus.Checking;
        Notify();
        try
        {
            var health = await Get("health", 3, ct);
            var version = (Parse(health) as JsonObject)?["version"] is JsonValue v && v.TryGetValue<string>(out var s) ? s : "";
            var models = await Get("models", 15, ct);
            var catalog = VoiceStudioTTS.Catalog(models);
            Status = new StudioStatus.Running(version, catalog);
            // Ready: installed whole, not marked non-commercial, and offered by VoiceStudio here.
            SetReady(catalog.Where(e => e.Value is { Installed: true, Incomplete: false, NonCommercial: false }
                                        && VoiceStudioTTS.AllowedHere.Any(m => m.Repo == e.Key))
                .Select(e => e.Key).ToHashSet());
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { throw; }
        catch (Exception) { Status = StudioStatus.NotRunning; }
        Notify();
    }

    /// Downloads an allowed model into VoiceStudio (and VoxCPM2's engine, which VoiceStudio
    /// installs separately), then selects it. `progress` gets a line for the window.
    public async Task Install(VoiceStudioTTS.Model model, Action<string> progress, CancellationToken ct = default)
    {
        if (!IsEnabled) throw new SpeechException(VoiceStudioErrors.Off);
        if (!VoiceStudioTTS.AllowedHere.Contains(model)) throw new SpeechException(VoiceStudioErrors.NotOnWindows(model.Name));
        if (model.Backend == VoiceStudioTTS.VoxCPM2.Backend && !VoiceStudioTTS.BackendAvailable(await Get("engines/tts", 15, ct), model.Backend))
        {
            progress("Installing VoxCPM2’s engine in VoiceStudio…");
            await Post($"engines/sidecar/{model.Backend}/install", new JsonObject(), 30, ct);
            // On Windows its engine brings PyTorch for the graphics card: a large download.
            await WaitUntil(45, async () => VoiceStudioTTS.BackendAvailable(await Get("engines/tts", 15, ct), model.Backend), ct);
        }
        progress($"Downloading {model.Name} (about {VoiceStudioTTS.SizeText(model.DownloadGB)})…");
        await Post("models/install", new JsonObject { ["repo_id"] = model.Repo }, 30, ct);
        await WaitUntil(60, async () =>
        {
            var entry = VoiceStudioTTS.Catalog(await Get("models", 15, ct)).GetValueOrDefault(model.Repo);
            if (entry?.NonCommercial == true) throw new SpeechException(VoiceStudioErrors.NotAllowed(model.Repo));
            // VoiceStudio marks a model installed as soon as its first file lands: wait for its
            // install job to finish too.
            bool busy = Encoding.UTF8.GetString(await Get("models/install/status", 10, ct)).Contains(model.Repo, StringComparison.Ordinal);
            return entry is { Installed: true, Incomplete: false } && !busy;
        }, ct);
        progress($"Choosing {model.Name} in VoiceStudio…");
        lock (gate) verified.Remove(model.Repo);
        await Select(model, ct);
        await Refresh(ct);
    }

    static async Task WaitUntil(double minutes, Func<Task<bool>> done, CancellationToken ct)
    {
        var end = DateTime.UtcNow.AddMinutes(minutes);
        while (DateTime.UtcNow < end)
        {
            ct.ThrowIfCancellationRequested();
            if (await done()) return;
            await Task.Delay(AppPaths.IsTestRun ? TimeSpan.FromMilliseconds(10) : TimeSpan.FromSeconds(3), ct);
        }
        throw new SpeechException(VoiceStudioErrors.TimedOut);
    }

    /// Makes sure VoiceStudio speaks this engine with the allowed model: selects it
    /// (`POST /engines/select`), then reads back what's active (`GET /engines/tts`) and refuses
    /// anything else. Checked again after ten minutes, in case the narrator changed it in
    /// VoiceStudio. (The Mac's `prepare`.)
    public async Task Select(VoiceStudioTTS.Model model, CancellationToken ct = default)
    {
        lock (gate)
            if (verified.TryGetValue(model.Repo, out var at) && DateTime.UtcNow - at < TimeSpan.FromMinutes(10)) return;
        var current = await Get("engines/tts", 15, ct);
        if (!VoiceStudioTTS.IsActive(model, current))
        {
            await Post("engines/select", new JsonObject { ["family"] = "tts", ["backend_id"] = model.Backend, ["model_id"] = model.Repo }, 30, ct);
            var after = await Get("engines/tts", 15, ct);
            if (!VoiceStudioTTS.IsActive(model, after))
                throw new SpeechException(VoiceStudioErrors.NotAllowed(VoiceStudioTTS.Active(after)?.Model ?? "another model"));
        }
        lock (gate) verified[model.Repo] = DateTime.UtcNow;
    }

    /// Test runs: back to a fresh install (off, nothing ready, no speeds).
    public void ResetForTests()
    {
        if (!AppPaths.IsTestRun) return;
        lock (gate)
        {
            testEnabled = false;
            testReady = [];
            testSpeeds = [];
            verified.Clear();
        }
        Status = StudioStatus.Unknown;
        Notify();
    }

    /// Checks the model again before the next line (tests, and after Set Up).
    public void ForgetChecks()
    {
        lock (gate) verified.Clear();
    }

    /// Opens VoiceStudio when it's installed where its installer puts it.
    public bool OpenApp()
    {
        if (!IsInstalledOnPC) return false;
        try { Process.Start(new ProcessStartInfo(AppPath) { UseShellExecute = true }); return true; }
        catch (Exception e) { SpeechLog.Write($"VoiceStudio: couldn’t open it: {e.Message}"); return false; }
    }

    // MARK: Speed

    /// Times faster than real time on this PC: measured from real lines, or the typical speed
    /// until there's a measurement.
    public double Speed(VoiceStudioTTS.Model model) => Speeds().GetValueOrDefault(model.Repo, model.TypicalSpeed);

    public bool IsMeasured(VoiceStudioTTS.Model model) => Speeds().ContainsKey(model.Repo);

    Dictionary<string, double> Speeds()
    {
        lock (gate) return AppPaths.IsTestRun ? new(testSpeeds) : new(AppSettings.Current.VoiceStudioSpeeds ?? []);
    }

    void Record(VoiceStudioTTS.Model model, double audioSeconds, double elapsed)
    {
        // Short lines are mostly overhead, and the first line after a load is mostly the load:
        // neither says how fast the model speaks.
        if (audioSeconds < 2 || elapsed <= 0 || elapsed >= audioSeconds * 20) return;
        var s = Speeds();
        // Capped: a line served from VoiceStudio's own cache would claim an absurd speed.
        s[model.Repo] = VoiceStudioTTS.Blend(s.TryGetValue(model.Repo, out var old) ? old : null, Math.Min(audioSeconds / elapsed, 100));
        lock (gate)
        {
            if (AppPaths.IsTestRun) testSpeeds = s;
        }
        if (!AppPaths.IsTestRun) AppSettings.UpdateQuietly(x => x.VoiceStudioSpeeds = s);
        Notify();
    }

    /// The engine list's line about VoiceStudio.
    public string EngineSummary
    {
        get
        {
            var parts = VoiceStudioTTS.Allowed.Where(m => ReadyModels.Contains(m.Repo))
                .Select(m => $"{m.Name}, {VoiceStudioTTS.SpeedLabel(Speed(m)).ToLowerInvariant()}").ToList();
            return "Voices from the VoiceStudio app on this PC" + (parts.Count == 0 ? "." : ": " + string.Join("; ", parts) + ".");
        }
    }

    // MARK: Speech

    /// One line in a VoiceStudio voice. Nothing is sent while the switch is off.
    public async Task<float[]> Render(SpeechRequest request, CancellationToken ct)
    {
        if (!IsEnabled) throw new SpeechException(VoiceStudioErrors.Off);
        if (VoiceStudioTTS.ModelFor(request.Choice.VoiceID) is not { } model)
            throw SpeechException.VoiceMissing(request.Choice.VoiceID);
        if (!VoiceStudioTTS.AllowedHere.Contains(model)) throw new SpeechException(VoiceStudioErrors.NotOnWindows(model.Name));
        if (!ReadyModels.Contains(model.Repo)) throw new SpeechException(VoiceStudioErrors.ModelMissing(model.Name));
        await Select(model, ct);
        var design = request.Choice.Design ?? VoiceStudioTTS.VoxcpmVoices.FirstOrDefault(v => v.VoiceID == request.Choice.VoiceID)?.Design;
        var pieces = new List<byte[]>();
        var started = Stopwatch.StartNew();
        foreach (var piece in ElevenLabsEngine.Chunks(request.Text, VoiceStudioTTS.ChunkLimit).Where(ElevenLabsEngine.HasWords))
        {
            ct.ThrowIfCancellationRequested();
            var body = VoiceStudioTTS.RequestBody(piece, request.Choice.VoiceID, design, request.Tone, request.Kind)
                ?? throw new SpeechException(VoiceStudioErrors.NotAllowed(model.Repo));
            // A slow model loads on its first line; VoxCPM2 can take minutes for a long one.
            pieces.Add(await Send(HttpMethod.Post, "v1/audio/speech", body, model == VoiceStudioTTS.VoxCPM2 ? 600 : 180, ct));
        }
        if (pieces.Count == 0) return SpeechAudio.Silence(0.2);
        double audioSeconds = pieces.Sum(p => p.Length / 2) / 24_000.0;
        Record(model, audioSeconds, started.Elapsed.TotalSeconds);
        double rate = request.Choice.Rate ?? 1;
        var leveled = await Task.Run(() =>
        {
            var joined = new List<float[]>();
            for (int i = 0; i < pieces.Count; i++)
            {
                if (i > 0) joined.Add(new float[(int)(SpeechAudio.SampleRate * 0.18)]);
                joined.Add(ElevenLabsEngine.Pcm16(pieces[i]));
            }
            var samples = SpeechAudio.Leveled(SpeechAudio.Join(joined));
            // Neither model takes a speed: the narrator's speed for the voice stretches the
            // audio (the renderer adds the shade's pitch and pace).
            return Math.Abs(rate - 1) > 0.001 ? SpeechAudio.TimeStretched(samples, rate) : samples;
        }, ct);
        return SpeechAudio.Scaled(leveled, request.Kind == LineKind.Thought ? 0.85f : 1);
    }

    // MARK: HTTP

    Task<byte[]> Get(string path, double timeout, CancellationToken ct) => Send(HttpMethod.Get, path, null, timeout, ct);

    Task<byte[]> Post(string path, JsonObject json, double timeout, CancellationToken ct) =>
        Send(HttpMethod.Post, path, Encoding.UTF8.GetBytes(json.ToJsonString()), timeout, ct);

    /// The one place a request leaves InnerVoice for VoiceStudio, and only to this PC, and only
    /// while the switch is on.
    async Task<byte[]> Send(HttpMethod method, string path, byte[]? body, double timeout, CancellationToken ct)
    {
        var uri = new Uri(new Uri(VoiceStudioTTS.Host), path);
        if (!IsEnabled || uri.Host != VoiceStudioTTS.HostName || uri.Port != VoiceStudioTTS.Port) throw new SpeechException(VoiceStudioErrors.Off);
        var http = AppPaths.IsTestRun ? TestHttp ?? throw new SpeechException(VoiceStudioErrors.NotRunning) : RealHttp;
        using var request = new HttpRequestMessage(method, uri);
        if (body is not null)
        {
            request.Content = new ByteArrayContent(body);
            request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/json");
        }
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(ct);
        limit.CancelAfter(TimeSpan.FromSeconds(timeout));
        HttpResponseMessage response;
        try { response = await http.SendAsync(request, limit.Token); }
        catch (TaskCanceledException) when (!ct.IsCancellationRequested) { throw new SpeechException(VoiceStudioErrors.TimedOut); }
        catch (HttpRequestException)
        {
            if (Status is not StudioStatus.NotRunningStatus) { Status = StudioStatus.NotRunning; Notify(); }
            throw new SpeechException(VoiceStudioErrors.NotRunning);
        }
        using (response)
        {
            byte[] data;
            try { data = await response.Content.ReadAsByteArrayAsync(limit.Token); }
            catch (TaskCanceledException) when (!ct.IsCancellationRequested) { throw new SpeechException(VoiceStudioErrors.TimedOut); }
            int code = (int)response.StatusCode;
            if (code is < 200 or >= 300)
            {
                var detail = (Parse(data) as JsonObject)?["detail"] is JsonValue d && d.TryGetValue<string>(out var s) ? s : null;
                var message = detail ?? Encoding.UTF8.GetString(data.AsSpan(0, Math.Min(300, data.Length)));
                SpeechLog.Write($"VoiceStudio {code} on {path}: {message}");
                throw new SpeechException(VoiceStudioErrors.Server(code, message));
            }
            return data;
        }
    }

    static JsonNode? Parse(byte[] data)
    {
        try { return JsonNode.Parse(data); }
        catch (System.Text.Json.JsonException) { return null; }
    }

    void Notify() => Dispatcher.UIThread.Post(() => Changed?.Invoke());
}
