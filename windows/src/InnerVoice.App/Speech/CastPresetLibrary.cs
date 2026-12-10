// Saved casts on this PC (the Mac's Speech/CastPresetLibrary.swift): %LOCALAPPDATA%\InnerVoice\Saved Casts.
// Test runs without a support folder keep them in a temp folder, never the narrator's own.

using InnerVoice.Core;

namespace InnerVoice.App.Speech;

public static class CastPresetLibrary
{
    static readonly string TestFolder = Path.Combine(Path.GetTempPath(), $"InnerVoice-test-casts-{Environment.ProcessId}");

    public static CastPresetStore Store => new(AppPaths.IsTestRun
        && Environment.GetEnvironmentVariable("INNERVOICE_SUPPORT_DIR") is not { Length: > 0 } && string.IsNullOrEmpty(InnerVoice.Agent.AgentPipe.Store)
        ? TestFolder : Path.Combine(AppPaths.Support, "Saved Casts"));
}
