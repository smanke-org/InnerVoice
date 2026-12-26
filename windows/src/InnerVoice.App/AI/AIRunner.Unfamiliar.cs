// Unfamiliar Words' AI Guess (the Mac's TaggingController.findUnfamiliarWords): the chosen
// model reads the words the dictionary didn't know and says which a listener wouldn't know,
// where each comes from and how to say it. Familiar words are dismissed. One undo step.

using InnerVoice.Core;
using InnerVoice.Core.AI;

namespace InnerVoice.App.AI;

public sealed partial class AIRunner
{
    /// Asks the model about `chunks` (UnfamiliarPrompt). `before` is the pronunciation list
    /// before Find Unfamiliar Words added the dictionary's words: Undo puts it back.
    public async Task FindUnfamiliar(List<UnfamiliarPrompt.Chunk> chunks, List<Pronunciation> before)
    {
        if (IsRunning) return;
        Failure = null;
        Finished = null;
        Set(new Status(Job.Unfamiliar, 0, "Loading the model…"));
        cts = new CancellationTokenSource();
        var ct = cts.Token;
        int kept = 0, looked = 0;
        try
        {
            if (chunks.Count == 0)
            {
                Finished = "No new words to look up.";
                return;
            }
            var model = await ModelManager.Shared.Model(bookAllowed: document.Project.Settings.AllowsText(ModelManager.Shared.Selection), book: document.Project.UsageKey());
            double total = chunks.Count;
            for (int n = 0; n < chunks.Count; n++)
            {
                ct.ThrowIfCancellationRequested();
                Set(new Status(Job.Unfamiliar, n / total, $"Looking up unfamiliar words ({n + 1} of {chunks.Count})…"));
                int nn = n;
                var text = await model.Complete(chunks[n].Messages, UnfamiliarPrompt.Grammar, 1600, f =>
                    Update(s => s.Job == Job.Unfamiliar ? s with { Progress = Math.Max(s.Progress, (nn + f) / total) } : s), ct);
                if (UnfamiliarPrompt.Parse(text, chunks[n]) is not { } answers) continue;
                looked += answers.Count;
                document.ApplyQuietly(p => kept += UnfamiliarPrompt.Apply(answers, p));
            }
            Finished = kept == 0 ? $"Looked up {looked} words: none look unfamiliar."
                : $"Found {kept} unfamiliar {(kept == 1 ? "word" : "words")}, each with where it comes from and a suggested Say It As to check.";
        }
        catch (OperationCanceledException) { Finished = "Stopped. Words looked up so far are kept."; }
        catch (Exception e) { Failure = e.Message; }
        finally
        {
            RegisterUnfamiliarUndo(before);
            Set(null);
        }
    }

    /// One undo step for Find Unfamiliar Words when the list changed.
    public void RegisterUnfamiliarUndo(List<Pronunciation> before)
    {
        var now = document.Project.Pronunciations;
        bool same = now.Count == before.Count && now.Zip(before).All(x =>
            x.First.Id == x.Second.Id && x.First.Origin == x.Second.Origin && x.First.SayItAs == x.Second.SayItAs
            && x.First.Dismissed == x.Second.Dismissed && x.First.Occurrences == x.Second.Occurrences);
        if (same) return;
        var saved = before.ConvertAll(p => p.Copy());
        document.RegisterRunUndo("Find Unfamiliar Words", p => p.Pronunciations = saved.ConvertAll(x => x.Copy()));
    }
}
