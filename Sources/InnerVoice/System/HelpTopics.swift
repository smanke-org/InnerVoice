import Foundation

/// The pages of Help, in sidebar order. Words follow docs/GLOSSARY.md: project, manuscript,
/// line, character, Assign, Tag Speakers, Who's Speaking?, Unsure. When a feature or shortcut
/// changes, change its page here too (and ShortcutCatalog for shortcuts).
enum HelpTopic: String, CaseIterable, Identifiable, Hashable {
    case gettingStarted
    case openingManuscript
    case taggingSpeakers
    case fixingLines
    case colors
    case castAndSummaries
    case voices
    case castingStyle
    case index
    case narratorsAndScripts
    case pronunciations
    case teleprompter
    case revisedManuscripts
    case choosingModel
    case keyboardShortcuts
    case commandLine
    case settings
    case updates

    var id: String { rawValue }

    /// The pages this copy shows: the App Store copy has no updater and no innervoice
    /// command, so their pages are left out (Distribution).
    static var shown: [HelpTopic] {
        Distribution.appStore ? allCases.filter { $0 != .updates && $0 != .commandLine } : allCases
    }

    var title: String {
        switch self {
        case .gettingStarted: "Getting Started"
        case .openingManuscript: "Opening a Manuscript"
        case .taggingSpeakers: "Tagging Speakers"
        case .fixingLines: "Fixing Lines"
        case .colors: "Colors"
        case .castAndSummaries: "Cast & Summaries"
        case .voices: "Voices & Listening"
        case .castingStyle: "Casting Style"
        case .index: "Index"
        case .narratorsAndScripts: "Narrators & Scripts"
        case .pronunciations: "Pronunciations"
        case .teleprompter: "Teleprompter"
        case .revisedManuscripts: "Revised Manuscripts"
        case .choosingModel: "Choosing a Model"
        case .keyboardShortcuts: "Keyboard Shortcuts"
        case .commandLine: "Command Line & Links"
        case .settings: "Settings & Sync"
        case .updates: "Updates"
        }
    }

    var symbol: String {
        switch self {
        case .gettingStarted: "sparkles"
        case .openingManuscript: "doc.text"
        case .taggingSpeakers: "quote.bubble"
        case .fixingLines: "pencil.line"
        case .colors: "paintpalette"
        case .castAndSummaries: "person.3"
        case .voices: "person.wave.2"
        case .castingStyle: "person.3"
        case .index: "list.bullet.indent"
        case .narratorsAndScripts: "mic"
        case .pronunciations: "character.bubble"
        case .teleprompter: "text.alignleft"
        case .revisedManuscripts: "arrow.triangle.2.circlepath.doc.on.clipboard"
        case .choosingModel: "cpu"
        case .keyboardShortcuts: "keyboard"
        case .commandLine: "link"
        case .settings: "gearshape"
        case .updates: "arrow.down.circle"
        }
    }

    /// The page's blocks, without any this copy leaves out (an empty text).
    var blocks: [HelpBlock] {
        allBlocks.filter { if case .text("") = $0 { false } else { true } }
    }

    private var allBlocks: [HelpBlock] {
        switch self {
        case .gettingStarted: [
            .text("InnerVoice reads your audiobook manuscript with an AI that runs on your Mac, colors every spoken line by the character who says it, and gives you the cast with a summary of each character, and a voice for each one: notes on how they sound when you narrate, or an AI voice when you produce with AI voices."),
            .heading("Your first project"),
            .text("Choose File › New from Manuscript… (⌘N), or drop a manuscript on the Start window. InnerVoice makes a project, a .innervoice file with its own copy of the manuscript, and finds every quoted line right away. Lines it hasn't tagged yet show as Who's Speaking?."),
            .text("Then click Tag Speakers (⇧⌘T). The on-device AI reads the book chapter by chapter and assigns each line to a character. You can keep reading while it works, and Stop keeps what's done."),
            .heading("Follow the steps"),
            .text("The steps across the top of the window show where the book stands and what comes next: Manuscript, Speakers, Review, Characters, then Voices and Listen when you produce with AI voices, or the Teleprompter when you narrate it yourself. Each step says how far along it is (\"3 to review\", \"2 need a voice\"), and the next step has a button to start it. Nothing starts until you click."),
            .text("1. Manuscript: delete anything you won't read aloud, like a copyright page or an ISBN, then click It's Ready. 2. Speakers: Tag Speakers finds who says each line. 3. Review: confirm the lines the AI wasn't sure of; typing a name that isn't in the cast adds a new character. 4. Characters: Build Summaries reads the book again for how each character sounds and writes a voice brief into their Voice Notes. 5. Voices: cast and audition a voice for every character, including the ones you added in Review. 6. Listen: play a table read and export the audio."),
            .text("Click any step to go to its page. Skip moves on without it; right-click a step to bring it back. Click × or choose View › Hide Steps to hide them, and View › Show Steps to bring them back."),
            .heading("Two kinds of project"),
            .text("A new project asks what it's for, and shows the tools for that job. Projects made with an earlier InnerVoice ask once, the next time they're opened."),
            .keys([
                ("Narration Tools", "You'll narrate the book yourself: who's speaking on every line, character summaries and voice notes, the Index, a teleprompter for the booth, and Narrator Scripts. You record in your own audio app."),
                ("Produce with AI Voices", "You'll make the audiobook with AI voices: a voice and a tone for every character, pronunciations for names, table reads and Export Audio. The setup chooses an engine, runs Tag Speakers, casts the voices and opens the Voices page."),
            ]),
            .text("Both have the Manuscript, Cast, Review and Revisions. Change a project's type in Book › Project Settings (⌥⌘,): the other type's pages and commands are hidden, never deleted, and come back when you switch again."),
            .heading("The project window"),
            .text("The sidebar has {pages}, as the project type shows them. ⌘1 to ⌘7 go straight to each one, in that order."),
            .keys([
                ("Manuscript", "Read the colored book and fix lines"),
                ("Cast", "Every character, with a summary, line counts and narrator"),
                ("Index", "Each character's lines by chapter, with links"),
                ("Pronunciations", "Names and made-up words, and how the AI voices should say them"),
                ("Teleprompter", "The book in large type for the booth, one paragraph at a time"),
                ("Review Tagging", "Lines, tones and voices that need you (⌘6)"),
                ("Voices", "A voice for each character and the narrator (⌘7)"),
            ]),
            .tip("Your manuscript stays on this Mac. The only downloads are the AI models themselves. The exceptions are ElevenLabs, Gemini TTS and Speechify voices and the cloud AI models Claude, ChatGPT and Gemini (VoiceStudio voices stay on this Mac too), which you have to set up and allow for each book: see Voices & Listening and Choosing a Model."),
            .tip("Quitting asks first. Turn off \"Ask before quitting\" in Settings › General, or tick \"Don't ask again\" when it asks."),
        ]

        case .openingManuscript: [
            .text("InnerVoice opens Word (.docx and .doc), PDF, RTF, plain text, Markdown, OpenDocument (.odt), Pages, EPUB and HTML. It splits the manuscript into chapters at headings such as \"Chapter 1\", \"CHAPTER ONE\", \"Prologue\" and \"Part II\", and at Word heading styles."),
            .heading("Google Docs"),
            .text("Download the document as Word first: in Google Docs, choose File › Download › Microsoft Word (.docx), then open that file in InnerVoice."),
            .heading("Pages"),
            .text("InnerVoice reads the preview Pages saves inside the document. If a Pages file says it can't be read, open it in Pages, choose File › Export To › Word, and open the Word file instead."),
            .heading("EPUB"),
            .text("An EPUB's chapters come from its own table of contents, with the chapter titles it gives, even when the whole book is one long file inside. The contents page and the copyright page are left out. If the book has no table of contents, or one with a single entry, InnerVoice finds the chapters at their headings instead."),
            .text("Footnotes and endnotes aren't part of the narration: the notes are left out, and so are the little numbers and symbols in the text that link to them."),
            .heading("PDF"),
            .text("Running headers, footers and page numbers are left out, and paragraphs split across pages are joined again. Lines that a book spreads out to fill the width (with wide gaps between the letters) are read as ordinary words in their paragraph. A scanned PDF has pictures of pages and no text: choose Read Page Images when you open it."),
            .text("Some PDFs carry the wrong letters for what's printed: the pages look right, but the text inside reads \"xhe\" for \"The\" or \"loo-ed\" for \"looked\". InnerVoice checks every page's text against the dictionary, and when a page's text looks damaged it reads that page from its image instead, on this Mac. The Manuscript then says how many pages it repaired: click Next Repaired Paragraph to check them with the page beside the text. Dashes can come out as hyphens on a repaired line."),
            .text("When you open a PDF, InnerVoice asks how to read it. Use the PDF’s Text is fastest and right for most PDFs. If an import came out with wrong letters or garbled words, open the PDF again and choose Read Page Images: InnerVoice keeps the PDF’s lines and paragraphs but reads every word from the page’s picture, on this Mac. It can take a few minutes for a long book, and italics aren’t kept. It also reads a scanned PDF that has no text at all."),
            .text("For a book imported before this check, choose Book › Check Text Against PDF…. InnerVoice reads the original PDF again and lists each paragraph that reads differently, with the page to compare. Keep the fixes you want; speakers and tones stay with their lines. Book › Show Original PDF opens the PDF beside the manuscript at any time."),
            .tip("InnerVoice keeps its own copy of the manuscript in the project, so moving or changing the original file doesn't change your project. To bring in a new draft, see Revised Manuscripts."),
        ]

        case .taggingSpeakers: [
            .text("Tag Speakers (⇧⌘T, or Book › Tag Speakers) uses the on-device AI to decide who speaks each line. Chapters fill with color as it goes, and the toolbar shows which chapter it's on."),
            .heading("How it decides"),
            .text("Plain rules come first: \"said Tom\", \"Tom asked\" and a pronoun after a named speaker settle most lines with no AI at all. In a back-and-forth with no tags, the lines alternate between the two characters. The model reads the rest, and any name it finds that isn't in the cast becomes a new character."),
            .text("Lines you assigned yourself are never changed by Tag Speakers. Stop (⌘.) keeps everything done so far, and Tag Speakers carries on from there next time. Undo Tag Speakers takes the whole run back."),
            .heading("Privacy"),
            .text("The AI runs on your Mac. Your manuscript, your cast and your notes never leave it, and InnerVoice works offline. The only thing downloaded is the model you choose, once."),
            .tip("When it's done, a banner says how many lines need you. Click Show Lines That Need You, or press ⌘↓ to go to the next one."),
        ]

        case .fixingLines: [
            .text("Click a line to assign it. The Assign To popover lists the characters with their colors: pinned characters first, then the ones used most in this chapter. Type to filter the list, or press a number key to pick one of the first nine. Narration (not spoken) sits at the top of the list for text no one says out loud."),
            .keys([
                ("Click a line", "Open Assign To"),
                ("Return", "Open Assign To for the focused line"),
                ("1 – 9", "Assign to that character in the list"),
                ("Type", "Filter the characters"),
                ("New Character…", "Make a character and assign the line to them"),
                ("0 or Narration (not spoken)", "No one says it: the color goes and you read it as narration"),
                ("⌘Z", "Undo the change"),
            ]),
            .text("A line you assign is marked as yours, and a later Tag Speakers run never changes it. You can also right-click a line and choose Assign To."),
            .heading("Find a speaker fast"),
            .text("In the right-click Assign To list, the search field is ready the moment the list opens: type any part of a name (\"uin\" finds Mara Quinn) and press Return to pick the first match. Esc clears the search, then closes the menu."),
            .heading("Pin the speakers you use most"),
            .text("Pinned characters sit at the top of every speaker list, A to Z by first name, with everyone else A to Z below them. Hold Option in the right-click list and choose Pin, click the pin beside a name in Assign To, or right-click a character in Cast and choose Pin to Top of Speaker Lists."),
            .heading("Fix lines from the margin"),
            .text("Click a name (or a red ?) in the left margin to assign every line in that paragraph at once: Return confirms the best guess for all of them, or pick someone else and the whole paragraph changes. Right-click the name for the same choice as a menu."),
            .text("To give several paragraphs to one character, ⌘-click their names in the margin (⌘-click a line to add just that line). A bar shows how many lines you picked; click Assign…, press Return, or click any picked name, and one choice goes to all of them."),
            .heading("Fix a whole exchange"),
            .text("When you fix one line in a back-and-forth that had no tags, the lines after it are probably off by one too. A banner offers to swap the rest of the exchange, up to the next tagged line or break in the narration. Click Swap or Keep."),
            .heading("Several lines at once"),
            .text("Shift-click or ⌘-click to select several lines, or select all of one character's lines in a chapter, then assign them all at once."),
            .heading("Merge characters"),
            .text("When the same person turns up under two names, say Tom and Thomas, select both in Cast and choose Merge. Every line and fact moves to one character, and the other name becomes an alias."),
            .heading("Allow Editing"),
            .text("Every manuscript opens read-only, so a stray key can't change it. To fix a typo or a scanning mistake, click Allow Editing in the toolbar (or Book › Allow Editing, ⌥⌘E), then double-click a paragraph, or right-click it and choose Edit Paragraph…. Change the text and click Save. Speakers, tones and delivery stay with each line, and ⌘Z undoes it. The manuscript file you imported never changes."),
            .text("A change that would lose a line you assigned yourself isn't saved: keep the words inside their quotation marks, or mark the line as narration first. Chapter titles are renamed in the sidebar."),
            .text("Book › Text Edits… (or the button beside the lock) lists every paragraph you changed, before and after, newest first. Revert puts one back; Revert All puts them all back. Click Lock Text when you're done. To have manuscripts open unlocked, turn on Settings › Manuscript › Open manuscripts with editing allowed."),
            .heading("Delete text the narrator doesn't read"),
            .text("With editing allowed, select an ISBN, a copyright page, or an ad for another book and press Delete (or right-click and choose Delete Text). It goes from the project and from every script and export; the manuscript file you imported never changes. Select a chapter's heading and all of its text to delete the whole chapter, or right-click a chapter in the sidebar and choose Delete Chapter. Front matter often comes in as a chapter heading: delete a heading on its own and its text joins the chapter before (the book's first text stays, under Opening). ⌘Z brings it back."),
            .heading("Lines to review in each chapter"),
            .text("In the sidebar, \"2 to review\" beside a chapter means two of its lines still need you to confirm who says them. A checkmark means every line in the chapter has a speaker. The numbers beside the cast are how many lines each character speaks."),
            .tip("Once you've saved a project with a name, it saves itself every 30 seconds while it has changes, so you can keep working without stopping to save. A new project waits for your first File › Save."),
            .heading("Review the guesses"),
            .text("When the AI or the rules aren't sure, they still make a best guess: the margin shows the name with a question mark (\"Cyrus?\") and the line stays red until you check it. Review in the sidebar (⌘6) lists every line that needs you, Unsure Guesses first. Return confirms the guess, typing or 1–9 picks someone else, 0 makes it narration, and ↓ ↑ move between lines. A settled line leaves the list and the next one comes up."),
            .text("Each card shows the line's whole paragraph, headed with its chapter's title and paragraph number (\"Chapter 6 · ¶26\"). Lines in the same paragraph that need you share one card, with a row for each: its best guess, its words, and Confirm, Assign… and Show. Click a row to make it the line the keys act on. The lines under review are red; the paragraphs around them are smaller and dimmer, keep their speakers' colors, and start with who speaks in them."),
            .text("Context in the toolbar sets how many paragraphs show before and after the line, from This paragraph only up to 5 paragraphs around; click − or + to change it. Cards never reach past the chapter's edges, and the setting stays the same for every book."),
            .tip("⌘↓ and ⌘↑ jump to the next and previous line that needs you and open Assign To with the guess picked: Return confirms it. The inspector's Confirm button does the same."),
        ]

        case .colors: [
            .text("Every character has a color, and each line shows the color of the character who says it. Red is never a character's color: it's kept for lines that need you."),
            .heading("Automatic colors"),
            .text("Colors start on Automatic: blues and greens for men, pinks and purples for women, and warm colors (amber, orange, gold) for anyone the book hasn't said yet. Main characters get the clearest colors. When Tag Speakers or Build Summaries learns more about someone (\"she said\", a title like Mrs., their summary), their color follows, and two characters share a color only when a family runs out."),
            .heading("Choose a color"),
            .text("To choose a character's color yourself, open their page in Cast and click Highlight Color… (or their picture). In the Manuscript, right-click one of their lines and choose Change Highlight Color…; the new color shows on every one of their lines in the book. A color you choose stays until you choose Automatic again."),
            .text("Four pickers give you any color: Palette (InnerVoice's colors by family), Wheel (hue around the wheel, stronger toward the edge, brightness on the slider), Honeycomb (lighter in the middle, with grays below) and Basic (rows of shades). Type an exact color as hex (#3B82F6), RGB or HSL and press Return. Colors other characters use have a dot, and the wheel shows them as small rings."),
            .text("If a color is hard to tell apart from another character's, the picker says whose it looks like. Click Suggest Distinct for the color farthest from all the others. Click + under Custom Colors to keep a color for every book; right-click one to remove it."),
            .heading("Highlight, Outline or Underline"),
            .text("Highlight fills each line with its color; Outline draws a line around it; Underline draws a colored line under the words and keeps the page calmest. Choose in the toolbar or the View menu (⌥⌘H, ⌥⌘O, ⌥⌘U). Each project keeps its own choice."),
            .keys([
                ("Spoken", "Highlighted, outlined or underlined in the character's color"),
                ("Thought", "Dashed"),
                ("Written", "Dotted, for letters, signs and texts"),
            ]),
            .heading("Red means it needs you"),
            .text("Red is kept for lines that need you, and no character is ever red. Who's Speaking? is a line the AI couldn't decide on. Unsure is a line it tagged with low confidence: the margin shows its best guess with a question mark (\"Cyrus?\"), and Who's Speaking? lines show just \"?\"."),
            .heading("Speakers in the margin"),
            .text("Each line also shows who says it in the margin, so you never have to rely on color alone. Choose initials, first names or full names in Settings › Manuscript or View › Speakers in Margin; long names are shortened with \"…\". Turn them off for a project with View › Show Speakers in Margin."),
            .heading("Text size and spacing"),
            .text("Make the text bigger or smaller with the buttons in the toolbar, or View › Bigger Text (⌘+), Smaller Text (⌘−) and Actual Size (⌘0). Switch between single and double line spacing with the spacing button beside them (⌥⌘L), or in Settings › Manuscript. The page keeps your place when you change either."),
        ]

        case .castingStyle: [
            .text("Casting Style is how a book shares its voices, the way audiobooks are really made. Choose it when you start a project, then change it any time: on the Voices page when you produce with AI voices, on the Cast page when you narrate. Changing it never deletes a voice or a narrator; it only decides who reads each character."),
            .heading("The four styles"),
            .keys([
                ("One Voice / Just Me", "One voice reads the narration and plays everyone, shading a little lower for men and higher for women. Most audiobooks are made this way."),
                ("Narrator + Two Voices / Three Narrators", "A narrator, one voice (or narrator) for every man, one for every woman, and an Other group for anyone else."),
                ("First-Person Narrator", "For books told in the first person: Narrator + Two Voices plus the “I” character, who can sound the same as the narrator, a shaded variant of them, or entirely different."),
                ("Full Cast", "Every main character has a voice (or narrator) of their own, plus the narrator."),
            ]),
            .heading("First-Person Narrator"),
            .text("Choose the “I” character, then how they sound: Same as Narrator, Variant of Narrator (the narrator’s voice a little higher and quicker; set the pitch and pace), or Different Voice (a voice of their own, chosen on the Voices page). Everyone else is read as in Narrator + Two Voices."),
            .text("Their voice reads the narration is off at first, so the narrator reads it and the “I” character speaks only their own lines; turn it on to have the whole book in their voice. Their voice reads their thoughts is on at first; turn it off and the narrator reads their thoughts. For a book with more than one “I”, Narrator by Chapter… chooses who tells each chapter; the other chapters follow the book’s “I” character."),
            .heading("Shading"),
            .text("When the narrator plays a character, InnerVoice works out a shade from their gender, age and voice brief: Subtle, Clear or Strong is about one, two or three semitones for a character of another gender. Open a character on the Voices page to hear the shade, or set the pitch and pace yourself. Pocket TTS shifts the short clip it copies the narrator’s voice from, so a shaded character still sounds like the narrator."),
            .text("When you narrate yourself (Just Me), choose Your Voice on the Cast page. Characters of your own gender are read in your voice; others get an arrow in the manuscript margin (↓ lower, ↑ higher, doubled for a bigger change) and a Shade cue on the Teleprompter and in Narrator Scripts."),
            .heading("Who reads whom"),
            .text("The Cast page lists Prominent Characters (at least 3% of the dialogue, and 5 lines or more) first, then Minor Characters."),
            .text("Right-click a character to choose who reads them, to mark them as a main character, or to set their gender. Main characters always have a voice of their own in Full Cast; InnerVoice suggests the characters with the most lines, but only you mark them."),
            .text("Narrator + Two Voices sorts characters by gender. When the book doesn’t settle someone’s gender, they’re listed under Gender to Review: click the filter on the Voices or Cast page, or the Genders to Review list on the Review page, and choose Male, Female or Other. To set several at once, ⌘-click them in the Voices list or on the Cast page (⇧-click picks a run), then click Male, Female or Other once for all of them."),
            .text("Tag Speakers knows the casting style too. In Narrator + Two Voices every man shares one voice and every woman another, so it tells the AI that a line's gender is what matters: a line where it's sure a man speaks but not which man doesn't go to Review. If you later switch the book to Full Cast or First-Person Narrator, where who exactly speaks decides the voice, InnerVoice offers to tag the speakers again for each character. Lines you confirmed stay as they are, and one Undo puts the old tags back."),
            .text("For a book read by two people, choose the men’s or women’s voice (or narrator) under Narration: they read the narration too."),
            .tip("Export Audio can save the voices Separate, a file per voice, all the same length so they line up in an audio editor."),
        ]
        case .voices: [
            .text("InnerVoice can read the book aloud with a different voice for each character, so you can hear a scene before you record it, check who says what, or rehearse against the other parts. Apple Voices, Pocket TTS, Qwen3-TTS, Chatterbox and Orpheus run on your Mac and send nothing anywhere. ElevenLabs and Gemini TTS, if you set them up, run in the cloud (see below)."),
            .heading("Voices for the cast"),
            .text("After Tag Speakers and Build Summaries, InnerVoice casts a voice for each character from what the book says about them: gender, age and accent from the summary, or a title like Mrs. or a \"she said\" when the summary is quiet. Main characters choose first, and two characters who share a scene get different voices. The narrator gets the best voice of all."),
            .text("Open the Voices page (⌘7) to hear and change them. Click a character, then play any voice: it says one of that character's own lines. Click Use to give them that voice, or Confirm to keep the one casting picked. Speed and pitch make an Apple voice older, younger or more distinct; casting does the same for a child or an older character with Pocket TTS's stock voices."),
            .text("The Narrator is always first: on the Voices page, the Cast page and in the sidebar's Cast list. The narrator's voice reads the narration, every line nobody is cast for, and letters, signs and other written text (Settings › Voices can give written text to the character who wrote it). Give a minor character Same as Narrator and their lines are read in the narrator's voice. In a first-person book, mark the character who tells the story as the narrator on their page and the narration uses their voice, unless you choose a separate narrator voice. Export Audio can save the narrator's part on its own."),
            .text("A red ? means casting wasn't sure, usually because the book hasn't said whether the character is a woman or a man. Those wait for you in Review › Unsure Voices."),
            .heading("How each line is said"),
            .text("Every line also gets a tone: neutral, excited, confused, sad, angry, whispered, scared, tender or sarcastic. \"She snapped\" is angry and \"he whispered\" is a whisper; Tag Speakers asks the AI about the rest, with the paragraphs around each line. Tones the AI isn't sure of wait in Review › Unsure Tones, where 1 to 9 pick a tone and Space plays the line."),
            .text("Change a tone yourself from the inspector or by right-clicking a line. Tag Speakers never changes a tone you set."),
            .text("If the AI gave the book more feeling than you want, Book › Remove Tones… clears tones across the whole manuscript. Choose the tones from Tag Speakers, the tones you set yourself, or both, and check any tone you want to keep (Sarcastic, say, when the others are too dramatic): kept tones stay on their lines. Lines without a tone are read evenly; getting tones back means running Tag Speakers again, which takes a while, so it asks first. Edit › Undo puts them back while the book is open."),
            .heading("Listening"),
            .keys([
                ("⌥Space", "Play the selected line in its character's voice"),
                ("⌥⇧Space", "Play from Here: a table read to the end of the book"),
                ("⌥Esc", "Stop playing"),
            ]),
            .text("Or right-click anywhere in the manuscript and choose Play from Here to start at that spot. While it plays, right-click again and choose Stop Playback."),
            .text("Play from Here follows along in the manuscript. Settings › Voices decides whether narration is read too (a full table read) or only the dialogue."),
            .heading("Pauses and speed"),
            .text("Settings › Voices › Pauses sets each gap in seconds: between sentences, between a line and the narration around it, between paragraphs, after a chapter title, at a scene break and between chapters. Tight, Natural and Relaxed are starting points. With \"Set the pause between sentences\" on, each sentence is spoken on its own so that gap is exact; turn it off to let each voice pace its own sentences."),
            .text("Click Try It to hear a passage from the front book over and over; move a slider and the next pause changes, with nothing to remake. Playback speed (0.75× to 2×) speeds up Play, pauses included, without changing the voices' pitch. Export Audio always saves at normal speed, with your pauses."),
            .heading("Exporting audio"),
            .text("File › Export Audio… saves all the voices or one character's lines as M4A or WAV files, one file per chapter or all in one. Under Chapters, check the chapters to include: Select All checks or clears every one, and ⇧-click checks a run of chapters. The window remembers your choice until you close the book. When chapters have recaps, Say chapter recaps reads each one (\"Previously…\") after the chapter's title. Each file is finished on this Mac and then moved into the folder you chose, so exporting into OneDrive, iCloud Drive or Dropbox works too."),
            .text("Export Speed (Settings › Voices, and in the Export Audio window) sets how many lines are made at once for each engine. Slowest but most reliable makes one at a time. Faster and Fastest save time, most of all with ElevenLabs, but might not work correctly with every voice. If a line has trouble at a faster speed, it's made again on its own and the rest of the export goes one at a time. With ElevenLabs, the window also estimates the credits the export will use and shows what your plan has left."),
            .heading("EPUB with Audio"),
            .text("File › Export EPUB with Audio… saves the book as an EPUB with the voices built in. Open it in a reading app that plays read-along books (EPUB 3 Media Overlays), such as Thorium Reader, and click Play: each sentence is highlighted as it's read. Apps that don't play them show the book as ordinary text. Check the chapters to include, as in Export Audio. Every chapter is read with narration, in the voices and tones you chose, and the file is finished on this Mac before it's moved into the folder you chose."),
            .tip("Reading the whole book takes as long as Export Audio does. Lines already played or exported come from the audio cache, so they're quick."),
            .heading("Engines"),
            .text("Choose the engine for each project from the menu at the top of the Voices page. Each engine keeps its own casting, so switching back and forth loses nothing."),
            .keys([
                ("Apple Voices", "Come with your Mac and work right away. They can't act, so a tone only changes speed and pitch a little. More natural Premium voices are a free download in System Settings › Accessibility › Spoken Content."),
                ("Pocket TTS", "Kyutai's small, fast voice model. Nine stock voices (Orpheus's eight young American voices, five women and three men, plus Alba, Pocket TTS's own), and any voice you clone on this Mac. Every line is spoken from a short clip of the voice, so it stays the same voice from line to line. It has no setting for feeling: a tone changes how freely it reads (livelier for angry or excited, steadier for sad or tender) and a little of its pace and pitch, so tones are milder than with Orpheus or ElevenLabs. It can't whisper: a whispered line is said softly and slowly. Casting picks a stock voice by gender and age, and makes it higher for a child or lower and slower for an older character. Pocket TTS can't make a voice from a description. 240 MB; about 1 GB of memory while it speaks."),
                ("Qwen3-TTS", "Developed in China by Alibaba's Qwen team, and it runs entirely on this Mac: your text and the audio never leave it, and it never connects to Alibaba or any server in China (the only download is the model, once, from Hugging Face). It designs a voice for each character from what the book says about them and from your Voice Notes, or from any description you write, and acts each tone in that voice. Every line is spoken from a short sample of the voice, so it stays the same from line to line; it also speaks voices you clone on this Mac. Characters the book says little about get one of sixteen ready-made voices. 6.2 GB; about 6 GB of memory while it speaks."),
                ("Chatterbox", "Resemble AI's expressive model (MIT). It uses parts developed in China (its speech tokenizer and part of its voice decoder come from Alibaba's CosyVoice research, its speaker encoder from Alibaba's 3D-Speaker), and it runs entirely on this Mac: your text and the audio never leave it, and it never connects to Resemble, Alibaba or any server in China (the only download is the model, once, from Hugging Face). Ten stock voices (Pocket TTS's nine plus Chatterbox's own) and any voice you clone on this Mac, each spoken from a short clip so it stays the same voice. Each tone sets its emotion: angry and excited are the most intense, sad and tender quieter. It can't whisper: a whispered line is said softly. It can't make a voice from a description. 3.2 GB; about 4 GB of memory while it speaks."),
                ("Orpheus", "Eight natural American voices that act from the words. A sigh, laugh, gasp or groan in the speech tag (\"she sighed\") is performed too. 3.6 GB."),
                ("VoiceStudio (Beta)", "Voices from VoiceStudio, a free app you install separately, that runs speech models on this Mac: your text goes only to VoiceStudio on this Mac and never to the internet. It's off until you turn it on in Settings › Voices. Kokoro gives 27 American and British voices and is very fast (about 16 to 50 times faster than real time on Apple silicon, so a whole novel takes well under an hour), but can't act out tones. VoxCPM2 gives eight voices designed from descriptions that act out each tone, but it's slow (about real time: a 10-hour book takes about 10 hours). The speed shown next to each is measured on your Mac as it speaks."),
                ("ElevenLabs (Cloud)", "Natural voices from your ElevenLabs account, made on ElevenLabs' servers. Pick the model in Settings › Voices › ElevenLabs: the list comes from your account, so new models appear there on their own, each with its credits per character (Flash and Turbo cost half) and an estimate for a novel; Export Audio shows the estimate for your book. Eleven v4 (the default) and v3 act each tone and any delivery hint (\"barely audible\"; see Choosing a Model › Claude's own features); older models can't, so tones and sounds are left out. Changing the model makes lines again the next time they play. Unlike the others it sends text off your Mac: every line an ElevenLabs voice speaks goes to ElevenLabs, and uses your plan's credits."),
                ("Gemini TTS (Cloud)", "Thirty voices from Google, made on Google's servers with Gemini 3.8 Flash TTS (or Flash-Lite, which costs less; choose in Settings › Voices). Each tone and delivery hint is given as a spoken direction (\"in a quiet whisper\"), and sighs and laughs from the speech tags are performed. It sends text off your Mac to Google and is billed to your own Gemini API key: about $8 for a 10-hour book with Flash at Google's 2026 prices, which double on January 1, 2027."),
                ("Speechify (Cloud)", "Speechify's ready-made English voices, made on Speechify's servers with its Simba 3.5 model. Tones change only the pace, pitch and loudness (Speechify's current models don't act emotions). It sends text off your Mac to Speechify and uses your Speechify API plan's characters: the free plan has a monthly allowance, and beyond it Speechify charges about $20 per million characters (about $12 for a 10-hour book). The API is a separate plan from the Speechify reading app: a Premium subscription doesn't include it."),
            ]),
            .heading("VoiceStudio voices"),
            .text("VoiceStudio is a separate, free app that hosts many speech models. InnerVoice can use some of them, and it's off by default: turn on VoiceStudio in Settings › Voices. Turning it off again hides every VoiceStudio voice and setting; a book that used it plays with your default engine until you turn it back on, and keeps its VoiceStudio voices for then."),
            .text("To set it up, click Set Up… next to VoiceStudio. If VoiceStudio isn't installed, click Download VoiceStudio, choose the DMG that ends in \"mac-arm64\", and drag VoiceStudio to Applications. Open it, click Check Again, tick the voices you want (Kokoro, VoxCPM2 or both) and click Download and Set Up. Keep VoiceStudio open while you play or export with its voices."),
            .text("Audio you can sell: InnerVoice uses only VoiceStudio models whose licenses allow selling what you make with them (Kokoro and VoxCPM2 are both Apache 2.0). VoiceStudio's own default voice model is for non-commercial use only, so InnerVoice never uses it: before speaking it chooses the model in VoiceStudio itself, and if VoiceStudio is set to anything else, it stops and says so. VoiceStudio adds an inaudible watermark to its audio that marks it as AI-made. VoxCPM2 was developed in China (OpenBMB) and runs entirely on this Mac."),
            .text("Export Audio shows how long VoiceStudio will take to make the lines not made yet, from the speed measured on your Mac. If the first line with VoxCPM2 never finishes, a firewall such as Little Snitch may be holding back VoiceStudio's speech engine: allow it, then quit and reopen VoiceStudio."),
            .heading("New models and voices"),
            .text("InnerVoice reads ElevenLabs', Gemini TTS's and Speechify's models and voices from each service's own API, when the app opens and once a day, so a new model or voice appears without an InnerVoice update. Settings › Voices › Cloud Models and Voices shows when each was last updated and what's new since (new models are also marked New in the model menus); click Refresh to check now, or Got It to clear the New marks. Only the lists are fetched: no book text is sent. Your chosen model never changes on its own. If a service stops offering it, Settings says so and suggests the closest model. Newer Gemini models can be chosen too; their cost is estimated from the closest model InnerVoice knows. Gemini's thirty voices are built in, because Google doesn't list them, and Speechify has a single model."),
            .heading("Cloud voices and your manuscript"),
            .text("ElevenLabs, Gemini TTS and Speechify are the only voices that send your book anywhere. Set it up in Settings › Voices: Open API Keys Page, create a key, paste it, click Check Key, and tick that you understand your text goes to ElevenLabs. The key is kept in your Mac's keychain."),
            .text("Then each book asks before its text is sent for the first time, when you choose ElevenLabs for it, or the first time it plays or exports with ElevenLabs. If you don't allow it, nothing plays until you do, or until you choose an engine that runs on this Mac from the engine menu on the Voices page. A table read or an exported book sends the whole manuscript, so allow it only for books you have the right to share. Stop Sending This Book on the Voices page ends it for that book, and Disconnect in Settings › Voices forgets the key. Audio ElevenLabs already made stays in the saved audio on this Mac."),
            .text("Gemini TTS works the same way, with its own yes: in Settings › Voices, click Set Up… next to Gemini TTS, open Google AI Studio, create a Gemini API key, paste it, click Check Key and tick that you understand your text goes to Google. Turn on billing for the key's project: on Google's free tier Google may use what you send to improve its products. Each book then asks separately before anything goes to Google, even if it already allows ElevenLabs."),
            .text("Speechify works the same way, with its own yes: in Settings › Voices, click Set Up… next to Speechify, open Speechify API Keys, sign in at platform.speechify.ai, create an API key, paste it, click Check Key and tick that you understand your text goes to Speechify. Each book then asks separately before anything goes to Speechify. Export Audio estimates the characters and cost of the lines not made yet before it starts."),
            .heading("Books in a series"),
            .text("Give the characters the voices they had in an earlier book: on the Voices page, click Use Voices from Another Project (or choose Book › Use Voices from Another Project…), and pick the earlier book's project from Recent Projects or with Choose Project…. Nothing changes yet."),
            .text("Each character with a voice in the earlier book is listed, main characters first, with their voice, next to who InnerVoice thinks they are in this book. Same name means the names (or a name they go by) match; First name only means just the first name does, so check it; Not matched means nobody here was found. Choose anyone from the menu, or Not in this book. Each character here gets one voice: choosing someone already matched moves the match."),
            .text("Use These Voices gives the matched characters every voice they had, on every engine, as your own choices, so casting never changes them; one Undo takes it all back. Bring their Voice Notes too copies what you wrote about how they sound, which casting and ElevenLabs' Voice Design read. The narrator's voice, the shared voices for men, women and others, and the earlier book's engine can come along too. ElevenLabs voices still need this book's own permission."),
            .text("Save Cast keeps a book's voices on this Mac so you don't need its project file: on the Voices page, click Save Cast (or choose Book › Save Cast…), name it after the series, and click Save. To keep a saved cast up to date after you change voices in a later book, choose Replace next to Save as. Saved casts are listed first in Use Voices from Another Project and are matched the same way. Control-click one there to delete it."),
            .text("A new draft of the book you're working on works the same way: import the new draft as a new project, then use the voices from the earlier draft's project or a saved cast."),
            .heading("Audition Notes"),
            .text("Click the pencil beside any voice on the Voices page to write your own notes about it, on any engine: \"too breathy for a villain\", \"great for older men, slow it to 0.9×\". The notes show under the voice wherever it's listed, in every book, so your earlier auditions are there the next time you cast. They're yours, not the book's: with settings sync on they follow you to your other Macs. Searching the voice list finds words in your notes too. Clear a note to remove it."),
            .heading("Voice Notes and the AI voices"),
            .text("Qwen3-TTS and ElevenLabs make voices from a description. Qwen3-TTS does it on your Mac: a character's Voice Notes are added to their voice's description every time it speaks, so editing the notes changes the voice (on the Voices page, Describe a Voice lets you write or change the description itself, or start from the summary). ElevenLabs gets the Voice Notes when you ask it to: your own notes first, then the voice brief and \"From the book\". Pocket TTS, Orpheus and Apple's voices can't take a description, so editing Voice Notes doesn't change how they sound; casting reads the notes for gender, age, pitch and pace when it chooses a voice."),
            .text("With ElevenLabs, click Design Voice under Design a Voice from Voice Notes on a character's Voices page. You see exactly what will be sent; ElevenLabs designs a voice from it, adds it to your ElevenLabs voices, and gives it to the character. It uses credits and one of your plan's voice slots, so it only happens when you click. ElevenLabs checks text against its content policy and can block a line, without saying why. InnerVoice then names the line and the voice. Some Voice Library voices have Live Moderation, turned on by the voice's owner: ElevenLabs checks every line they speak, which blocks more fiction (violent or mature scenes). The Voices page marks those voices Live Moderation; for mature scenes, choose a voice without it, ideally one you designed or cloned. If a character's voice list says ElevenLabs voices haven't loaded, click Load Voices; when loading fails it says why (a key without permission to read voices, no credits left, or no internet). For a voice your Mac can speak that matches a description, clone a voice from a recording of someone who sounds right (below)."),
            .heading("Clone a voice"),
            .text("You can make a voice from a recording of a real person, such as yourself or an actor who has agreed to it, and give it to any character. Choose Book › Clone a Voice… (or click Clone a Voice… on the Voices page), then choose where the voice is made: On This Mac or ElevenLabs (Cloud)."),
            .text("Name the voice, choose who in this book it's for (or No One Yet), then click Record… to record with your Mac's microphone or Add Files… to add recordings (you can drop files on the list too). Use one person speaking clearly, with no music, echo or other voices. Something to read aloud gives you a passage if you need one. Tick that you have the right and the consent of the person to clone their voice, then click Clone Voice."),
            .heading("On this Mac"),
            .text("Pocket TTS (a free download in Settings › Voices; Qwen3-TTS and Chatterbox can speak the voice too) learns the voice from the first 15 seconds of speech in your recordings; 15 to 30 seconds is plenty. InnerVoice finds the words in that clip on this Mac and shows them under The Clip, so you can check it's the part you want; fix any word that's wrong, or type them if your Mac can't find them. Play Clip lets you hear the part that's used."),
            .text("Nothing leaves your Mac and it's free. The voice is listed first among the Pocket TTS, Qwen3-TTS and Chatterbox voices in every project, marked Cloned, and it's heard in books that speak with Pocket TTS, Qwen3-TTS, Chatterbox or Mix Engines. Rename or delete it in Settings › Voices › Voices Cloned on This Mac."),
            .heading("With ElevenLabs"),
            .text("For a book that has ElevenLabs set up and allowed, ElevenLabs (Cloud) makes the voice in your ElevenLabs account. One to two minutes of recording works best; at least 10 seconds is needed."),
            .text("The recordings and the name go to ElevenLabs; no text from your book is sent. The voice is saved in your ElevenLabs account, so every InnerVoice project (and elevenlabs.io) can use it: it's listed first among the ElevenLabs voices, marked Cloned. Casting never chooses a cloned voice on its own, so it goes only where you put it. Play it, then click Use for… to give it to the character. Recordings made in InnerVoice are deleted when the sheet closes unless you click Save…; files you added stay where they are."),
            .text("Cloning needs a paid ElevenLabs plan (Starter or above), and each cloned voice takes one of your plan's voice slots; the sheet shows how many are in use. Play, rename or delete cloned voices in Settings › Voices › Cloned Voices (Play reads a random passage from the front book, or the sample book when that book hasn’t allowed ElevenLabs). Voices cloned at elevenlabs.io show up there too; click Refresh to fetch them. Deleting one frees its slot, and characters that used it will need another voice. Your API key needs write access to Voices to clone, rename or delete."),
            .text("Download Pocket TTS, Qwen3-TTS and Orpheus once from Settings › Voices, or from the Voices page when you choose one. Downloading is the only time they use the internet; your book never leaves the Mac. They need a Mac with Apple silicon, and the first line takes a few seconds while the engine loads."),
            .text("Each book speaks with one engine: its voice previews, table reads and exports all use it. Choose it on the Voices page's engine menu, or in Settings › Voices › Voice Engine while the book is open; that changes only that book. With no book open, Settings › Voices › Voice Engine sets the default every new book starts with. A book saved with Mix Engines (earlier versions) asks which one engine to use when it opens; the voices you'd picked on that engine come with it."),
            .text("The first line from Pocket TTS, Qwen3-TTS or Orpheus takes a few seconds while the engine loads; a bar at the bottom of the window says so. If a line can't play, the bar says why."),
            .text("InnerVoice 1.0.0 to 1.0.2 had set Qwen3-TTS aside, and books opened in those versions had their Qwen3-TTS voices switched to Pocket TTS; they keep those Pocket TTS voices. To use Qwen3-TTS in one again, choose it from the engine menu on the Voices page and cast its voices."),
            .text("Each engine keeps its own voices: the narrator, the shared voices and every character. Switch engines, or turn one off and back on, and its voices come back as you left them; casting only fills in voices that are missing. To have casting choose again, click Cast Voices Again."),
            .tip("Made audio is kept in a cache, so a line plays at once the second time. Settings › Voices shows its size and can clear it."),
            .heading("Credits"),
            .text("Pocket TTS is made by Kyutai and shared under the Creative Commons Attribution 4.0 license (CC BY 4.0); InnerVoice downloads mlx-community’s MLX conversion of it. Its Mimi audio codec is Kyutai’s too. The stock voice Alba is a clip by Alba MacKenna from Kyutai’s voice collection, CC BY 4.0, converted to 24 kHz mono. The other eight stock voices were spoken by Orpheus TTS (Canopy Labs, Apache 2.0). Qwen3-TTS is made by Alibaba's Qwen team and shared under the Apache 2.0 license; InnerVoice downloads mlx-community's 8-bit MLX conversions of it. About InnerVoice lists these with links to the licenses."),
            .text("Chatterbox is made by Resemble AI and shared under the MIT license, with its speech tokenizer from Alibaba’s CosyVoice; InnerVoice downloads mlx-community’s MLX conversions. The stock voice Chatterbox is the default voice Resemble ships with Chatterbox Turbo."),
        ]

        case .castAndSummaries: [
            .text("Cast shows every character as a card, with their color, line and word counts, first appearance and narrator. Click a card or its name to open that character’s page and read their summary."),
            .heading("Summaries"),
            .text("Build Summaries first asks which model to use, with the one chosen in Settings › AI already picked: click Build Summaries to keep it, or pick another (that changes it in Settings too). Then it has the AI read the text around each character and fill in what the book says: age, gender, accent, voice, personality, history and relationships. Each fact has a source, such as \"Ch 3 ¶12\". Click it to see that paragraph in the manuscript."),
            .text("Build Summaries in the Cast toolbar (⇧⌘B) does every character in one go. On a character's page, Build Summary does just that character; click its arrow and choose Build Everyone's Summaries to do them all from there."),
            .text("While it reads, a bar shows how far it is with the character it's reading, named below the bar; for the whole cast there's a second bar for the run (\"Character 3 of 12\"). Stop keeps what it has found. Running it for the whole cast again asks first, because new notes can change the voices casting picked."),
            .heading("Voice briefs"),
            .text("After it reads about everyone, Build Summaries writes a voice brief for each character into their Voice Notes under \"Voice brief:\": pitch, pace, texture, attitude, and how they should differ from the characters they share scenes with (\"Lower and slower than Mara; rougher than Edda\"). Main characters come first, so each later brief can set itself apart from voices already described. Your own notes come first when the AI writes it."),
            .heading("Physical descriptions"),
            .text("Build Summaries also writes a Physical Description for each character the book describes, on their page under Voice Notes (click it to open). It isn't used for narration: it's a character profile for the author, and a start for any tool that draws or films the book later. Each feature has its own field: Apparent Age, Height, Build, Hair, Eyes, Skin, Face, Distinguishing Marks, Typical Clothing and Other. Anything the AI interpreted or guessed rather than read in the book is marked Inferred; click the label once you've checked it, and typing in a field makes it yours."),
            .text("Changes During the Story lists looks that change, from the chapter they change in (a haircut, a scar, growing older); add your own with Add. Continuity to Check lists places where the book contradicts itself, like blue eyes in one chapter and green in another, with an orange mark on the heading; click Dismiss once it's settled. Once you edit a description, Build Summaries leaves it alone. Export › Character Profiles saves every profile as PDF, Word or Markdown."),
            .text("Casting reads the brief: a low or high pitch and a slow or quick pace nudge the pitch and speed of Apple and Pocket TTS voices, and go into the description Qwen3-TTS and ElevenLabs design from. Like \"From the book\", the brief is yours once you edit it."),
            .heading("When the AI is working"),
            .text("Whenever the AI is working in the background (Tag Speakers, Build Summaries, voice briefs, or an AI voice engine loading its models), a bar at the top of the page shows how far it has got, with Stop for the runs you started. It's on every page, the Cast page and each character's page included; in the Manuscript, Tag Speakers shows its own banner."),
            .heading("Voice notes from the book"),
            .text("What Build Summary learns about how a character sounds (age, gender, accent, voice and manner) goes into their Voice Notes under \"From the book:\", below anything you wrote. Casting and the AI voices read the notes, so editing them fine-tunes how the character sounds; voices you chose yourself don't change. Once you edit the \"From the book\" part it's yours, and Build Summary leaves it alone. Delete it to get a fresh one next time."),
            .text("A fact the AI can't back up with text from the book is dropped, so every fact you see can be checked."),
            .heading("Revealed Late"),
            .text("A fact marked Revealed Late is first mentioned after the character's first line, for example \"First speaks Ch 2, revealed Ch 20\". It's worth knowing before you choose a voice in Chapter 2."),
            .heading("Editing"),
            .text("Change a character's name, aliases, color or any fact, and add your own notes and voice notes. A fact you edited is never replaced when Build Summaries runs again."),
            .text("What you type in these fields is saved when you pause, press Return or click elsewhere, so typing stays quick on a long book. A burst of typing is one step to undo (⌘Z)."),
        ]

        case .index: [
            .text("Index lists each character's lines by chapter. Click a line to go to it in the manuscript."),
            .heading("Show in Index"),
            .text("Each character has a Show in Index switch. Main characters with a large share of the lines start hidden, so the index stays useful for finding the smaller parts; turn them on whenever you like."),
            .tip("⌘F finds text anywhere in the manuscript, and ⌘G goes to the next match."),
        ]

        case .narratorsAndScripts: [
            .text("For a production with more than one narrator, add the narrators in Cast and cast each character to one of them."),
            .heading("Narrator Scripts"),
            .text("Export a Narrator Script for each narrator as PDF or Word. It has only their lines, each with its cue line and its chapter and paragraph, and the summaries of the characters they voice. Send it to the narrator; they don't need InnerVoice."),
            .text("A chapter with a recap (\"Previously…\", in the inspector next to the chapter, or from Book › Cloud AI › Write Chapter Recaps) has it under the chapter's title."),
            .heading("The whole manuscript"),
            .text("You can also export the tagged manuscript as a PDF with colors, initials and a key to the characters, for printing or reading on an iPad, the cast list as PDF or CSV, and Character Profiles (physical descriptions and summaries) as PDF, Word or Markdown."),
        ]

        case .pronunciations: [
            .text("AI voices guess how to say a word from its spelling, and names and made-up words often come out wrong. Pronunciations is where you correct them: what you type in Say It As is swapped in for the word before any voice speaks it, so every voice says it your way from then on. Audio you already exported doesn't change until you export again."),
            .text("InnerVoice also lists the names, places and unusual words it found, with how often each one appears. To fix a word while you read, right-click it in the Manuscript and choose Fix Pronunciation. Every book has it: in Narration Tools books it's your guide to how the names are said."),
            .heading("Unfamiliar words"),
            .text("A book set somewhere you've never been can be full of names, places and words in other languages. Choose the Book Language at the top of the page (the language and region the book is written for, like English (South Africa)), then click Find Unfamiliar Words. Every word that language's dictionary doesn't know is added, even one that appears just once."),
            .text("Unfamiliar Words has three settings. AI Guess (the usual one) has the AI model look at each word in its sentence: words a listener would know are dismissed (Show Dismissed brings them back), and the rest get an Origin, like Swahili or Zulu place name, and a suggested Say It As for you to check. Dictionary only uses the dictionary, and nothing is sent anywhere. Off stops marking words in the manuscript."),
            .text("Words that still need a Say It As have a dotted gray underline in the Manuscript. Right-click one and choose Hear to hear the narrator's voice say it, or Fix Pronunciation to type how it's said; the underline goes once it has a Say It As. The Unfamiliar button at the top of the list shows just these words. Click Export Prep Sheet… for a PDF, Word or CSV list with how to say each word, where it comes from and where it's first used."),
            .heading("This Book and This Mac"),
            .text("There are two lists. This Book's entries are saved in the book. This Mac's list is one list for every book on this Mac, for the names and words you say the same way everywhere. When both have a word, this book's entry wins. The All, This Book and This Mac buttons at the top of the page show either list or both; the List column says where each entry comes from."),
            .text("To put a book's entries in This Mac's list, click Add This Book's to This Mac… (or choose Book › Add This Book's Pronunciations to This Mac…). Right-click entries to add just those. If This Mac's list already says a word differently, you choose whether to keep This Mac's or use the book's. Right-click a This Mac word and choose Change for This Book Only to say it differently in this book alone."),
            .text("A book whose names are said differently can turn This Mac's list off: uncheck Use This Mac's Pronunciations at the top of the page (or in the Book menu). It's on in every book unless you turn it off."),
            .text("Each book keeps a copy of This Mac's entries it uses, saved with the book, so it sounds the same when you open it on another computer. There, those words show as Another Computer, and that computer's own list comes first. Right-click one to add it to that computer's list. A word you delete from This Mac's list is gone from every book on this Mac."),
            .text("Edit This Mac's list in Settings › Pronunciations (or click Edit This Mac's List…). Import… adds words from a CSV file, a text file with one \"word = how to say it\" a line, or InnerVoice's JSON; Export… saves the list as CSV, which opens in Numbers and Excel, or JSON. Lists exported from InnerVoice for Windows import here, and the other way around. With Sync settings on, This Mac's list follows you to your other Macs."),
            .text("One entry covers the word's plural and possessive too: an entry for Barnaby also fixes Barnaby's, Barnaby’s and the Barnabys. Capitals don't matter unless you check Match Case."),
            .keys([
                ("Say It As", "How to say it, in your own spelling, with capitals for the stressed part: \"BAR-nuh-bee\""),
                ("Play button", "Hear it in the narrator's voice, in the sentence where it first appears"),
                ("Match Case", "Only fix it when the capitals match, so Will the name doesn't change will"),
                ("Note", "Anything else: where it comes from, what the author said"),
                ("Confirmed", "Mark it once the author has confirmed it"),
                ("Suggest Spellings", "Cloud: your cloud model (Claude, ChatGPT or Gemini) suggests a Say It As for each term without one. Only the terms and the sentence each first appears in are sent; you check each spelling you want to use"),
            ]),
        ]

        case .teleprompter: [
            .text("The Teleprompter shows the book in large type for the booth, one paragraph at a time, with the speaker's name, color and voice cue, and who speaks next below it. Each book opens where you left off."),
            .keys([
                ("Space or →", "Next paragraph"),
                ("← or ↑", "Back one paragraph"),
            ]),
            .text("Noisy keyboard, foot pedal or presenter clicker? Choose the Next and Previous keys in Settings › Teleprompter: Space, Return, Right Arrow, Down Arrow or Page Down, or Record Key… and press any key (a pedal or clicker that sends a key works the same way). While the Teleprompter is open it keeps those keys to itself, so they never type, press a button or scroll. Previous can be None."),
            .heading("Follow My Voice"),
            .text("Click Follow My Voice in the Teleprompter's bar (or turn it on in Settings › Teleprompter) and it moves on as you read aloud: the words you've said turn gray, a long paragraph scrolls along, and the next paragraph comes up as you finish one."),
            .text("It listens with speech recognition on this Mac. Nothing is recorded, kept or sent anywhere, and no AI model is used: it matches the words it hears against the text near your place. Skipped words, ad-libs and retakes are fine; it moves on only when it hears two or three words in a row from the page."),
            .text("Lost My Place means what it hears doesn't match the text nearby (a chat between takes, say). Keep reading and it finds you again, or press your Next or Previous key: the keys always work as a nudge."),
            .text("The first time, macOS asks to let InnerVoice use the microphone and Speech Recognition. If you said no, turn InnerVoice on in System Settings › Privacy & Security › Microphone and › Speech Recognition. On-device recognition needs Dictation's English download (System Settings › Keyboard)."),
            .tip("InnerVoice doesn't record sound. Record in your own audio app while you read; the Teleprompter only keeps your place."),
        ]

        case .revisedManuscripts: [
            .text("When the author sends a new draft, choose File › Import Revised Manuscript… and pick it. InnerVoice compares it with the manuscript in your project, paragraph by paragraph."),
            .heading("What is kept"),
            .text("Every paragraph that didn't change keeps its tags, your corrections and notes, even when paragraphs were added, removed or moved around it. In a lightly edited paragraph, lines whose text still matches keep their character."),
            .heading("Review what changed"),
            .text("A list shows the added, changed and removed paragraphs; click one to go to it. Changed paragraphs go through Tag Speakers again, and your own assignments still win."),
        ]

        case .choosingModel: [
            .text("The model is the AI that reads your book. Most run on your Mac and are downloaded once; Claude, ChatGPT and Gemini run in the cloud. Settings › AI shows the model in use and where it runs, then two sections: On This Mac, with the one that fits your Mac best first and a note on each about why it fits or not, and Cloud (click Cloud Models to go straight there)."),
            .heading("How much memory"),
            .text("Recommendations come from your Mac's memory. With 8 GB, a small model; with 16 GB, a medium one; with 24 to 36 GB, a large one; with 48 GB or more, the most accurate. A model too big for your memory makes everything slow."),
            .keys([
                ("Download", "Get the model; you can cancel, and it picks up where it stopped"),
                ("Use This Model", "Tag with it from now on"),
                ("Remove Download", "Free the disk space it takes"),
            ]),
            .heading("No download"),
            .text("On a Mac with Apple Intelligence, Apple's on-device model is offered too. It needs no download and is quicker, but it is less accurate at deciding who speaks."),
            .heading("Claude, ChatGPT and Gemini (cloud)"),
            .text("Claude is Anthropic's AI, offered next to the downloaded models and marked Cloud. It is the most accurate choice and needs no download, but it runs on Anthropic's computers: each passage of the book is sent to Anthropic while Tag Speakers or Build Summaries runs, and Anthropic charges for what you use. ChatGPT (OpenAI) and Gemini (Google) work the same way, each with its own API key, its own yes and its own permission in every book. An API key is billed apart from a ChatGPT, Claude or Gemini subscription."),
            .keys([
                ("Set Up…", "Read the cloud warning, paste an API key from the company (a link takes you there) and agree; the key is kept in your keychain"),
                ("Model menu", "Pick one of the models your key can use; new models appear within a day, or click Refresh. No InnerVoice update is needed"),
                ("Use Claude, Use ChatGPT, Use Gemini", "Tag and summarize with it from now on"),
                ("Disconnect", "Nothing more is sent, and the key is forgotten (a Gemini key stays while your Gemini voices use it)"),
            ]),
            .text("Each book asks once for each company before anything is sent, for example \"Send this book to Claude?\" Until you say yes, nothing from that book leaves your Mac. To take the yes back, choose Book › Stop Sending This Book to Claude. Anthropic and OpenAI don't train on API data unless your organization has opted in. Google doesn't with a paid key, but with a free Gemini key it may, and people may read the text. The setup window links to each company's rules."),
            .text("While a cloud model is chosen, or this book uses ElevenLabs, Gemini TTS or Speechify voices, a Cloud Usage button (a bar chart) appears in the toolbar. It shows, for each cloud model, the tokens sent and received (characters for ElevenLabs, characters and seconds of audio for Gemini TTS), the number of requests and the cost at the list price, with charts by day. Switch between This Book and All Books. ElevenLabs also shows your plan's credits used and left; what's left with the other companies is on their billing pages. Only these numbers are kept, on this Mac, never any text from your books."),
            .text("After Tag Speakers runs with a cloud model, Review AI Changes lists every line it gave a new speaker or tone. Everything starts checked; uncheck what you don’t want and click Undo Unchecked, and those lines go back to how they were, in one Undo step. Keep All keeps everything. Lines you assigned yourself are never changed. To keep the changes straight away instead, turn off the review under Cloud AI in Book › Project Settings…"),
            .heading("oMLX"),
            .text("oMLX is a free app that runs MLX models on your Mac. If you already use it, InnerVoice can use its models instead of the built-in engine: start oMLX, then click Connect… in Settings › AI and pick a model. Nothing leaves your Mac, and InnerVoice only connects to oMLX on this Mac. If oMLX asks for a key, it's the one in oMLX's own settings."),
            .heading("What it costs"),
            .text("Before Tag Speakers, Build Summaries or any of the Cloud AI features sends a book, InnerVoice shows the estimated cost for the model you picked, worked out on your Mac from the book's length (nothing is sent to count it). It's an estimate: your bill may differ. A model InnerVoice doesn't know the price of shows tokens only. Tick \"Don’t show the estimate again\" to skip it next time."),
            .heading("Cloud AI features"),
            .text("Book › Cloud AI has four features that need Claude, ChatGPT or Gemini. Each one sends text to that company, so each asks first, and each is one Undo step."),
            .keys([
                ("Clean Up Text…", "Finds what importing left behind: scanning mistakes, words broken by a hyphen, page numbers and headers, footnote markers, spaced-out letters. Only the project changes; your manuscript file never does, and lines you assigned keep their speakers"),
                ("Write Chapter Recaps…", "A short \"Previously…\" for each chapter, in the inspector next to the chapter. Edit it, and it's yours. Narrator Scripts include it, and Export Audio can say it after the chapter title"),
                ("Suggest Delivery Hints…", "How each line is performed beyond its tone (\"barely audible\", \"through gritted teeth\"). Hints go to ElevenLabs (as audio tags) and Gemini TTS (as directions) only; edit them in the inspector. Produce with AI Voices only"),
                ("Suggest Spellings…", "A Say It As for each pronunciation without one; only the terms and the sentence each first appears in are sent. You confirm each one"),
            ]),
            .text("With the Cloud AI review on (Book › Project Settings…), fixes, recaps and hints wait in a list to keep or leave out; nothing changes until you apply them. Suggested spellings always wait for you."),
            .tip("With a downloaded model or Apple's, your manuscript never leaves this Mac. Only the model is downloaded."),
        ]

        case .keyboardShortcuts: [
            .heading("Projects"),
            .keys([
                ("⌘N", "New from Manuscript…"),
                ("⌘O", "Open…"),
                ("⇧⌘T", "Tag Speakers"),
                ("⌘.", "Stop Tag Speakers"),
                ("⌘1 – ⌘7", "{pages}"),
                ("⌥⇧⌘E", "Export Audio…"),
                ("⌥⌘,", "Project Settings…"),
            ]),
            .heading("Listening"),
            .keys([
                ("⌥Space", "Play Line"),
                ("⌥⇧Space", "Play from Here"),
                ("⌥Esc", "Stop Playing"),
            ]),
            .heading("Manuscript"),
            .keys([
                ("⇧⌘F", "Find in Manuscript (⌘F in the manuscript; ⌘G and ⇧⌘G for next and previous)"),
                ("⌥⌘E", "Allow Editing / Lock Text"),
                ("Double-click", "Edit Paragraph…, while editing is allowed"),
                ("⌘F on Cast or Voices", "Find a character: the field at the top of the page filters by name, notes or voice; Esc clears it"),
                ("⌘↓", "Next Line That Needs You"),
                ("⌘↑", "Previous Line That Needs You"),
                ("Return", "Assign To for the focused line"),
                ("1 – 9", "In Assign To: pick a character"),
                ("⌘F", "Find"),
                ("⌘G", "Find Next"),
                ("⌘Z", "Undo"),
            ]),
            .heading("Teleprompter"),
            .keys([
                ("Space or →", "Next paragraph (or the key you chose)"),
                ("← or ↑", "Previous paragraph (or the key you chose)"),
            ]),
            .heading("Everywhere"),
            .keys([
                ("⌘,", "Settings"),
                ("⌘?", "InnerVoice Help"),
            ]),
            .tip("ShortcutsLens lists InnerVoice's shortcuts too."),
        ]

        case .commandLine: [
            .text("The innervoice command runs InnerVoice from Terminal, a script or an AI agent such as Claude Code: list the lines and the cast, assign lines, run Tag Speakers and Build Summaries, and export. Changes show in the project's window at once, and Edit › Undo takes them back. If InnerVoice isn't open, the command opens it in the background. Type innervoice help for the list, and add --json to get JSON for scripts. If innervoice isn't found, type the full path: /Applications/InnerVoice.app/Contents/MacOS/InnerVoice."),
            .text("Merging characters, clearing lines back to Who's Speaking? and downloading a model only say what they would do until you add --yes."),
            .heading("Links"),
            .text("An innervoice:// link opens InnerVoice and shows something, in the project in front or the one you name with project=: innervoice://open/cast?character=Mara opens Mara on the Cast page, innervoice://open/review?project=Harbor the Review page of Harbor, innervoice://lines/reveal/3f2a9c1e a line in the manuscript, and innervoice://projects/open?path=/Users/you/Books/Harbor.innervoice a project. Put a link in your notes, a document or a web page, and click it."),
            .text("Links only show things: they never change your book, save, export, run the AI or download anything. A link that can't be followed says why."),
            .tip("Everything happens on this Mac: the command and links talk only to InnerVoice, never to the internet."),
        ]

        case .settings: [
            .keys([
                ("General", Distribution.appStore
                    ? "Appearance, asking before quitting, the Dock and menu bar icons and iCloud"
                    : "Appearance, asking before quitting, the Dock and menu bar icons, iCloud and updates"),
                ("Manuscript", "The typeface, text size, line spacing, and initials, first names or full names in the margin"),
                ("AI", "The model"),
                ("Voices", "Table reads, written text, the voice engines and saved audio"),
                ("Teleprompter", "The Teleprompter's text size, its Next and Previous keys (or a recorded pedal key), and Follow My Voice"),
                ("Activity", "What InnerVoice has done for you: lines tagged, how often the AI's guesses held up (by model), time saved, audio made"),
            ]),
            .heading("Activity and Book Stats"),
            .text("Settings › Activity counts what InnerVoice did across all your books: lines tagged by the rules and the AI, guesses you kept or changed, tones, facts and audio. Time saved is an estimate, about six seconds for each line you didn't have to tag by hand. With settings sync on, All Macs adds up every Mac. Only numbers are kept; nothing from your books is counted or sent."),
            .text("Book › Book Stats shows the same kind of numbers for the open book. Choose a Model shows how each model did on your books once you've checked enough of its guesses."),
            .heading("Words and characters"),
            .text("Click the 123 button to the right of the book's name at the top of the window to see how many words the book has and how many billable characters, the letters, numbers, spaces and punctuation a cloud voice would be sent (headings count, scene breaks don't), and what the whole book would cost once with ElevenLabs (credits), Speechify and Gemini TTS, your book's engine first. Book Stats… there opens the rest of the book's numbers. Both numbers change as you delete text. Retakes and changed lines cost again, and your plan's monthly allowance isn't taken off."),
            .heading("Where InnerVoice appears"),
            .text("Show InnerVoice in the Dock, the menu bar, both, or neither. The menu bar menu has New from Manuscript…, Open…, Open Recent and Settings…. With neither, open InnerVoice again from Applications or Spotlight to get back to Settings. With the Dock icon on, its right-click menu has Settings…."),
            .text(Distribution.appStore ? "" : "While ToolHUD is running, InnerVoice's menu moves into ToolHUD's menu bar menu as a submenu, with Tag Speakers and Teleprompter for the project in front. To keep the icon in the menu bar, turn off \"Put in ToolHUD's menu while ToolHUD is running\" in Settings › General."),
            .heading("Sync"),
            .text("With \"Sync settings with your other Macs\" on, appearance, the accent color, asking before quitting, where InnerVoice appears\(Distribution.appStore ? "" : " and the update choices") follow you to every Mac signed in to the same iCloud account. Projects never sync; they are files you keep where you like."),
        ]

        case .updates: [
            .text("Settings › General › Updates chooses what InnerVoice does when a new version is out: install it automatically while your Mac is idle and the AI isn't working, ask you first, or not check at all. Check Now looks right away."),
            .heading("What's new"),
            .text("The update window shows the notes for the latest releases, with the ones you don't have yet marked New. \"Don't remind me about this version\" is ticked to begin with: click Not Now with it ticked, and InnerVoice stops reminding you about that version (Check Now still offers it)."),
            .text("The version you're running is on the Welcome window, under the book's name at the top of every project window, and in About InnerVoice."),
            .text("After an update that installed itself, Settings shows what changed the next time it opens. What's New… beside Check Now shows the notes any time, and About InnerVoice shows the last 10 releases."),
        ]
        }
    }
}
