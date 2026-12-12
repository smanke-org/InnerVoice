using Avalonia.Controls;
using InnerVoice.App.Pages;
using Page = InnerVoice.App.Pages.Page;
using InnerVoice.App.Controls;
using InnerVoice.App.UI;
using InnerVoice.Core;

namespace InnerVoice.App.Windows;

/// Pages and commands that arrive milestone by milestone.
public sealed partial class ProjectWindow
{
    /// The pages the sidebar lists for the project type (the Mac's `Page.isShown(in:)`).
    internal IEnumerable<PageKind> VisiblePages()
    {
        var project = Document.Project;
        yield return PageKind.Manuscript;
        yield return PageKind.Review;
        yield return PageKind.Cast;
        if (project.ShowsVoices) yield return PageKind.Voices;
        if (project.ShowsPronunciations) yield return PageKind.Pronunciations;
        if (project.ShowsNarrationTools) yield return PageKind.Index;
        if (project.ShowsNarrationTools) yield return PageKind.Teleprompter;
        if (Document.Project.Revisions.Count > 0) yield return PageKind.Revisions;
    }

    Page MakeOtherPage(PageKind kind) => kind switch
    {
        PageKind.Review => new ReviewPage(Document, Workspace),
        PageKind.Index => new IndexPage(Document, Workspace),
        PageKind.Revisions => new RevisionsPage(Document, Workspace),
        PageKind.Voices => new VoicesPage(Document, Workspace),
        PageKind.Pronunciations => new PronunciationsPage(Document, Workspace),
        _ => new ManuscriptPage(Document, Workspace),
    };

    void AddFileItems(MenuItem file)
    {
        file.Items.Add(new Separator());
        file.Items.Add(Item("_Import Revised Manuscript…", "Ctrl+Shift+I", () => _ = ImportRevision()));
        file.Items.Add(Item("_Export…", "Ctrl+Shift+E", () => _ = InnerVoice.App.Export.ExportWindow.Show(this, Document)));
        file.Items.Add(new Separator());
        file.Items.Add(Item("Se_ttings…", "Ctrl+OemComma", () => SettingsWindow.Show(this)));
    }

    void AddStepsMenu(MenuItem view)
    {
        view.Items.Add(new Separator());
        view.Items.Add(Item("Show/Hide _Steps", null, () => AppSettings.Update(s => s.StepsHidden = !s.StepsHidden)));
    }

    void AddBookMenu(Menu menu)
    {
        var book = Top("_Book");
        AddAIMenu(book);
        AddBookItems(book);
        menu.Items.Add(book);
    }

    void AddBookItems(MenuItem book)
    {
        book.Items.Add(new Separator());
        // Allow Editing (per window, never saved) and the paragraphs corrected with it.
        var editing = Item("Allow _Editing", "Ctrl+Alt+E", () => Workspace.EditingAllowed = !Workspace.EditingAllowed);
        editing.ToggleType = MenuItemToggleType.CheckBox;
        ToolTip.SetTip(editing, "Unlock this window's manuscript to fix a typo: double-click a paragraph, or select text and press Delete");
        book.SubmenuOpened += (_, _) => editing.IsChecked = Workspace.EditingAllowed;
        book.Items.Add(editing);
        book.Items.Add(Item("Te_xt Edits…", null, () => TextEditsWindow.Show(this, Document, Workspace)));
        book.Items.Add(new Separator());
        book.Items.Add(Typed(Item("_Narrators…", null, () => NarratorsWindow.Show(this, Document)), p => p.ShowsNarrationTools));
        book.Items.Add(Item("_Next Line That Needs You", "Ctrl+Down", () => { Workspace.Go(PageKind.Manuscript); (Get(PageKind.Manuscript) as ManuscriptPage)?.NextNeedingYou(1); }));
        book.Items.Add(Item("Pre_vious Line That Needs You", "Ctrl+Up", () => { Workspace.Go(PageKind.Manuscript); (Get(PageKind.Manuscript) as ManuscriptPage)?.NextNeedingYou(-1); }));
        AddPronunciationItems(book);
        AddMoreBookItems(book);
    }

    /// This PC's pronunciations, per book (the Mac's Book menu): share the book's entries with
    /// every book on this PC, and turn This PC's list on or off for this book.
    void AddPronunciationItems(MenuItem book)
    {
        book.Items.Add(new Separator());
        book.Items.Add(Typed(Item("Add This Book’s Pronunciations to This _PC…", null,
            () => _ = InnerVoice.App.Speech.ComputerPronunciations.AddBook(this, Document)), p => p.ShowsPronunciations));
        var use = Item("_Use This PC’s Pronunciations", null,
            () => PronunciationsPage.SetUsesComputer(Document, !Document.Project.Settings.UsesComputerPronunciations));
        use.ToggleType = MenuItemToggleType.CheckBox;
        ToolTip.SetTip(use, "On: this book uses This PC’s list for words it has no entry of its own for");
        book.SubmenuOpened += (_, _) => use.IsChecked = Document.Project.Settings.UsesComputerPronunciations;
        book.Items.Add(Typed(use, p => p.ShowsPronunciations));
    }

    void AddMoreBookItems(MenuItem book) => AddVoiceItems(book);

    void AddHelpWindowItem(MenuItem help) => help.Items.Add(Item("InnerVoice _Help", "F1", () => InnerVoice.App.Help.HelpWindow.Show()));

    /// Brings in the author's new draft, keeping every tag and note on the paragraphs that
    /// didn't change. Recorded marks, retakes and pronunciations from older versions are
    /// carried along unseen, so nothing in the file is lost.
    async Task ImportRevision()
    {
        var path = await Dialogs.OpenFile(this, "Choose the Revised Manuscript", Dialogs.Manuscripts);
        if (path is null) return;
        var fromImages = await Dialogs.PdfChoice(this, path);
        if (fromImages is null) return;
        try
        {
            var book = await Task.Run(() =>
            {
                InnerVoice.Core.Import.PdfReader.FromImages = fromImages.Value;
                return InnerVoice.Core.Import.ManuscriptImporter.Read(path);
            });
            var result = RevisionMerger.Merge(Document.Project, book, Path.GetFileName(path));
            var oldIDs = Document.Project.Lines.Select(l => l.Id).ToHashSet();
            int carried = result.Project.Lines.Count(l => l.Source != AssignmentSource.None && oldIDs.Contains(l.Id));
            Document.Change("Import Revised Manuscript", p =>
            {
                p.Chapters = result.Project.Chapters;
                p.Lines = result.Project.Lines;
                p.Recorded = result.Project.Recorded;
                p.Retakes = result.Project.Retakes;
                p.Characters = result.Project.Characters;
                p.Pronunciations = result.Project.Pronunciations;
                p.Revisions = result.Project.Revisions;
                p.SourceFileName = result.Project.SourceFileName;
            }, textChanged: true);
            Activity.Record(ActivityKey.LinesCarriedOver, carried);
            Workspace.Go(PageKind.Revisions);
        }
        catch (Exception e)
        {
            await Dialogs.Alert(this, "Couldn't Open the Revised Manuscript", e.Message);
        }
    }

    StepsBar? steps;

    void RefreshSteps()
    {
        if (AppSettings.Current.StepsHidden) { stepsHost.Child = null; steps = null; return; }
        if (steps is null) stepsHost.Child = steps = new StepsBar(Document, GoToStep);
        else steps.Refresh();
    }

    void GoToStep(GuidedStep step)
    {
        // Listen: a table read from the top of the chapter in view (Export Audio is in the File menu).
        if (step == GuidedStep.Listen)
        {
            ListenStep();
            return;
        }
        Workspace.Go(step switch
        {
            GuidedStep.Review => PageKind.Review,
            GuidedStep.Characters => PageKind.Cast,
            GuidedStep.Teleprompter => PageKind.Teleprompter,
            GuidedStep.Voices => PageKind.Voices,
            _ => PageKind.Manuscript,
        });
    }

    void AddHelpItems(MenuItem help)
    {
        AddHelpWindowItem(help);
        help.Items.Add(Item("_About InnerVoice", null, () => AboutWindow.Show(this)));
    }
}
