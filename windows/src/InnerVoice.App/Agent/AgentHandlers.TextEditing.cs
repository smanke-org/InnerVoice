using InnerVoice.Agent;
using InnerVoice.App.Document;
using InnerVoice.Core;

namespace InnerVoice.App.Agent;

/// `text edit`, `text edits`, `text revert` and `pronunciations unfamiliar` (the Mac's
/// AgentCommands.textEditing).
public static partial class AgentHandlers
{
    static void AddTextEditing(Action<string, Func<Args, object?>> add)
    {
        add("text edit", args =>
        {
            var (w, d) = Project(args);
            var para = ParagraphAt(args, d);
            // Works even while the window's manuscript is locked, as on the Mac.
            if (d.EditParagraph(para.Id, args.Required("text")) is { } refusal) throw AgentError.Usage(TextEdits.RefusalText(refusal));
            return new JObject { ["project"] = Name(w), ["ref"] = d.Index.Reference(para.Id), ["edits"] = d.Project.TextEdits?.Count ?? 0 };
        });

        add("text edits", args =>
        {
            var (w, d) = Project(args);
            return Page(d.Project.TextEdits ?? [], args, "edits", new JObject { ["project"] = Name(w) }, e => EditJSON(e, d));
        });

        add("text revert", args =>
        {
            var (w, d) = Project(args);
            if (args.Bool("all") == true)
            {
                int failed = d.RevertAllEdits();
                return new JObject { ["project"] = Name(w), ["kept"] = failed, ["edits"] = d.Project.TextEdits?.Count ?? 0 };
            }
            var id = args.Required("id").ToLowerInvariant();
            var edit = (d.Project.TextEdits ?? []).FirstOrDefault(e => Short(e.Id) == id || e.Id.ToString("D").ToLowerInvariant() == id)
                ?? throw AgentError.Usage($"no edit {id}; see `innervoice text edits`");
            if (d.RevertEdit(edit) is { } refusal) throw AgentError.Usage(TextEdits.RefusalText(refusal));
            return new JObject { ["project"] = Name(w), ["ref"] = d.Index.Reference(edit.ParagraphID), ["edits"] = d.Project.TextEdits?.Count ?? 0 };
        });

        add("pronunciations unfamiliar", args =>
        {
            var (w, d) = Project(args);
            var language = args.String("language");
            UnfamiliarWordsMode? mode = null;
            if (args.String("mode") is { } m)
                mode = UnfamiliarWordsModes.All.Where(x => x.Raw() == m).Cast<UnfamiliarWordsMode?>().FirstOrDefault()
                    ?? throw AgentError.Usage("mode is off, dictionary or ai");
            if (language is not null || mode is not null)
                d.UpdateSettings("Change Unfamiliar Words", s =>
                {
                    if (language is not null) s.BookLanguage = language;
                    if (mode is { } mm) s.UnfamiliarWords = mm;
                });
            if (d.Project.Settings.UnfamiliarMode == UnfamiliarWordsMode.Off)
                throw AgentError.Usage("Unfamiliar Words is off for this book; pass --mode dictionary or ai");
            if (w.ExistingRunner?.IsRunning == true) throw AgentError.Usage("the AI is busy with this book; try again when `status` shows no job");
            if (d.Project.Settings.UnfamiliarMode == UnfamiliarWordsMode.Ai) RequireModel();
            int before = d.Project.Pronunciations.Count;
            _ = w.FindUnfamiliarWords();
            return new JObject
            {
                ["project"] = Name(w), ["language"] = d.Project.Settings.Language, ["mode"] = d.Project.Settings.UnfamiliarMode.Raw(),
                ["added"] = d.Project.Pronunciations.Count - before, ["running"] = w.ExistingRunner?.IsRunning == true,
            };
        });
    }

    /// The paragraph at "Ch <chapter> ¶<paragraph>" (1-based, as `ref` reads everywhere).
    static Paragraph ParagraphAt(Args args, ProjectDocument d)
    {
        int c = args.Int("chapter", 0), n = args.Int("paragraph", 0);
        var chapters = d.Project.Chapters;
        if (c < 1 || c > chapters.Count || n < 1 || n > chapters[c - 1].Paragraphs.Count) throw AgentError.Usage($"no paragraph Ch {c} ¶{n}");
        return chapters[c - 1].Paragraphs[n - 1];
    }

    static JObject EditJSON(TextEdit e, ProjectDocument d) => new()
    {
        ["id"] = Short(e.Id), ["ref"] = d.Index.Reference(e.ParagraphID), ["before"] = e.Before, ["after"] = e.After,
        ["date"] = Json.Date(e.Date.ToUtc()),
    };
}
