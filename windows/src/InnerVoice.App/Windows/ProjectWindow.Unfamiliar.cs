using InnerVoice.App.AI;
using InnerVoice.Core;
using InnerVoice.Core.AI;

namespace InnerVoice.App.Windows;

/// Find Unfamiliar Words (the Mac's TaggingController.findUnfamiliarWords): the dictionary
/// for the book's language adds every word it doesn't know to the pronunciation guide; in
/// AI Guess the chosen model then keeps the ones a listener wouldn't know, with an origin and
/// a suggested Say It As. One undo step either way.
public sealed partial class ProjectWindow
{
    /// Returns false when nothing ran (Off, busy, no model, or the cloud model wasn't allowed).
    public async Task<bool> FindUnfamiliarWords()
    {
        var settings = Document.Project.Settings;
        if (Runner.IsRunning || settings.UnfamiliarMode == UnfamiliarWordsMode.Off) return false;
        var language = settings.Language;
        var before = Document.Project.Pronunciations.ConvertAll(p => p.Copy());
        Document.ApplyQuietly(p => UnfamiliarWords.Refresh(p, w => SpellCheck.IsKnown(w, language)));
        int found = Document.Project.Pronunciations.Count - before.Count;
        if (settings.UnfamiliarMode != UnfamiliarWordsMode.Ai)
        {
            Runner.RegisterUnfamiliarUndo(before);
            Runner.Failure = null;
            Runner.LastJob = AIRunner.Job.Unfamiliar;
            Runner.Finished = found == 0 ? "No new unfamiliar words." : found == 1 ? "Found 1 unfamiliar word." : $"Found {found} unfamiliar words.";
            RefreshAIBar();
            return true;
        }
        var chunks = UnfamiliarPrompt.Chunks(Document.Project, Document.Index);
        if (chunks.Count > 0 && (!await EnsureModel()
            || !await CloudAllowed("Find Unfamiliar Words", () => CostEstimator.Requests(chunks.Select(c => c.Messages), 1200))))
        {
            Document.ApplyQuietly(p => p.Pronunciations = before);
            return false;
        }
        await Runner.FindUnfamiliar(chunks, before);
        return true;
    }

    /// The finished banner's button after Find Unfamiliar Words.
    public void ShowUnfamiliarWords()
    {
        Workspace.Go(Pages.PageKind.Pronunciations);
        (Get(Pages.PageKind.Pronunciations) as Pages.PronunciationsPage)?.Show(Pages.PronunciationFilter.Unfamiliar);
    }
}
