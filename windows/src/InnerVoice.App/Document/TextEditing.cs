// Allow Editing's paragraph edits as undo steps (the Mac's Views/TextEditing.swift
// InnerVoiceDocument extension). The rules live in Core's TextEdits.

using InnerVoice.Core;

namespace InnerVoice.App.Document;

public static class TextEditing
{
    /// Replaces a paragraph's text (one undo step, "Edit Text"). Returns why it didn't, or null.
    public static TextEdits.Refusal? EditParagraph(this ProjectDocument d, Guid id, string text)
    {
        if (TextEdits.Edit(id, text, d.Project.Copy(), out _) is { } refused) return refused;
        d.Change("Edit Text", p => TextEdits.Edit(id, text, p, out _), textChanged: true);
        return null;
    }

    /// Puts a paragraph back as it was before `edit` (one undo step, "Revert Edit").
    public static TextEdits.Refusal? RevertEdit(this ProjectDocument d, TextEdit edit)
    {
        if (TextEdits.Revert(edit, d.Project.Copy()) is { } refused) return refused;
        d.Change("Revert Edit", p => TextEdits.Revert(edit, p), textChanged: true);
        return null;
    }

    /// Puts back every edited paragraph that can be ("Revert All Edits"). Returns how many couldn't.
    public static int RevertAllEdits(this ProjectDocument d)
    {
        int failed = 0;
        d.Change("Revert All Edits", p => failed = TextEdits.RevertAll(p), textChanged: true);
        return failed;
    }
}
