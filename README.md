# InnerVoice

InnerVoice helps audiobook narrators prepare a book before they press record, and helps writers turn a book into an audiobook with AI voices. Open the manuscript and an AI that runs entirely on your Mac reads it, colors every spoken line by who says it, and builds a summary of each character from what the book says about them: age, gender, accent, voice, personality, history. When it isn't sure who's speaking, the line turns red with its best guess in the margin ("Cyrus?"), so you can confirm or fix it with a keystroke.

No more highlighter pens, character notes in a separate document, or hunting for a minor character's three lines in chapter 31. Your manuscript stays on your Mac, unless you choose ElevenLabs' or Google's cloud voices for a book (InnerVoice asks first).

<p align="center"><img src="docs/images/manuscript.jpg" width="820" alt="The manuscript in InnerVoice: spoken lines highlighted in each character's color, initials in the margin, unsure lines in red, and the inspector showing the selected line"></p>

## Download

### [⬇ Download InnerVoice for Mac](https://github.com/smanke-org/InnerVoice/releases/latest/download/InnerVoice.dmg)

1. Open `InnerVoice.dmg`.
2. Drag InnerVoice to Applications.
3. Open InnerVoice and drop a manuscript on the Welcome window.

The first time you click Tag Speakers, InnerVoice suggests an AI model for your Mac's memory and downloads it once (2.5 to 19 GB). Requires macOS 26 or later on Apple silicon. Free.

## Features

- **Two kinds of project.** When you open a book, choose what it's for. **Narration Tools** is for narrating it yourself: who's speaking, summaries, the index, rehearsal, the booth teleprompter, retakes and narrator scripts. **Produce with AI Voices** is for making the audiobook with AI voices: a voice and a tone for every character, table reads and audio export, with a guided setup. Each shows only its own tools; switch any time in Book › Project Settings and nothing is lost.
- **Casting Style: one voice, two, or a full cast.** Every project also asks how its voices are shared, with nothing picked for you and a Hear It sample of the same passage in each style. **One Voice** (called **Just Me** when you narrate it yourself): one voice reads the narration and plays everyone, a little lower for men and higher for women, the way most audiobooks are read. **Narrator + Two Voices** (**Three Narrators**): a narrator, one voice for every man and one for every woman, plus an Other group for anyone else. **Full Cast**: every main character gets a voice of their own. Change it any time on the Voices page or the Cast page; no voice or narrator is lost.
- **Shading, worked out for you.** When one voice plays a character, InnerVoice works out a shade from their gender, age and voice brief, Subtle, Clear or Strong. With Pocket TTS it shifts the clip it copies the narrator's voice from, so a shaded character still sounds like the same narrator. Hear each shade on the Voices page or set the pitch and pace yourself. If you narrate it, the cues are yours to follow: arrows in the manuscript margin (↓ lower, ↑ higher), a Shade cue on the Teleprompter and in Narrator Scripts. Set Your Voice and characters of your own gender aren't shaded.
- **You choose who's main and who's who.** InnerVoice suggests main characters (the most lines) and you mark them; right-click any character for Read By, Main Character and Gender. Characters the book doesn't settle wait in Gender to Review, where 1, 2 and 3 choose Male, Female or Other.
- **Steps that show the way.** A bar across the top of the window walks you from manuscript to finished book: check the manuscript, Tag Speakers, review the lines the AI wasn't sure of (naming new speakers as you go), let the AI read the book again for how each character sounds, then cast and audition the voices and export, or add pronunciations and record if you narrate it yourself. Each step says how far along it is and has one button for what's next; nothing starts until you click. Skip any step, or hide the bar in the View menu.
- **Opens the manuscript you were sent.** Word (.docx and .doc), PDF, RTF, plain text, Markdown, OpenDocument, Pages (with a preview saved), EPUB and HTML. PDF page numbers, running headers and hyphenation are cleaned up. For Google Docs, choose File › Download › Microsoft Word first.
- **Tag Speakers.** Plain rules find every line first ("said Tom", a quote that runs across paragraphs, a two-person back-and-forth, italic thoughts, letters), then the on-device AI decides who speaks the rest. Chapters fill with color while you keep reading; Stop keeps what's done.
- **Your choice of model.** InnerVoice reads your Mac's memory and recommends a model, with a note on every model saying why it fits or doesn't: from a 2.5 GB model for 8 GB Macs to a 19 GB one for 64 GB Macs, or Apple's built-in on-device model with no download. You can also use any GGUF model file.
- **Highlight, outline or underline.** Each character has a color (red is kept for lines that need you). Colors are automatic, blues and greens for men, pinks and purples for women, warm colors until the book says, or choose any color yourself from a palette, a color wheel, a honeycomb or a basic grid, or type it as hex, RGB or HSL. The picker marks colors other characters already use, warns when two would be hard to tell apart, and Suggest Distinct finds the color farthest from all of them; keep favorites in Custom Colors. Thoughts are dashed and written text is dotted, and the speaker's initials, first name or full name sits in the margin, so color is never the only clue. Make the text bigger or smaller right from the toolbar, and read single- or double-spaced.
- **Review the guesses fast.** Review in the sidebar lists every line that needs you, best guesses first, each with the paragraphs around it: Return confirms, typing or 1–9 picks someone else, ↓ moves on. In the manuscript, ⌘↓ jumps to the next one with the guess ready to confirm.
- **Fix lines in a click.** Click a line, type a few letters or press 1–9, and it's assigned; Narration (not spoken), at the top of the same list, takes the color off text no one says aloud. Pin the characters you use most to the top of every speaker list, start typing in the right-click list to find anyone, and right-click a name in the margin to give that speaker's lines in the paragraph to someone else. Fix one line of a back-and-forth and InnerVoice offers to swap the rest of the exchange. Select a passage to assign several lines at once, merge "Mara" into "Mara Quinn", or make a line from text it missed. Everything can be undone.
- **Read-only until you say so.** Manuscripts open locked, so a stray key can't change the book. Click Allow Editing to fix a typo: double-click a paragraph, change it and save, and every line keeps its speaker and tone. Text Edits lists each corrected paragraph, before and after, with Revert and Revert All. The file you imported never changes.
- **Delete what you won't read.** With editing allowed, select an ISBN, a copyright page or an ad for another book and press Delete, even when it came in as a chapter heading; it leaves the project and every script, and the file you imported stays as it was. Projects save themselves 30 seconds after a change, so you never stop to save.
- **Character summaries you can check.** Each fact the AI finds links to the paragraph it came from, and facts revealed only after a character first speaks are flagged **Revealed Late**, so you know about that Highland accent before chapter 2, not after chapter 20. Edit any fact, add your own, and keep voice notes.
- **Voice notes that write themselves.** Build Summaries on the Cast page reads the book for every character, with a bar for the whole cast, a bar for the character being read, and their name. What it learns about how someone sounds (age, accent, voice, manner) goes into their Voice Notes under "From the book", followed by a **voice brief**: pitch, pace, texture, attitude, and how they should sound different from the characters they share scenes with. Your own notes always come first, and anything you edit is yours. Running it again on the whole cast asks first.
- **Hear every character.** InnerVoice casts a voice for each character from their summary and Voice Notes (gender, age, accent, pitch, pace) and keeps two characters in the same scene from sounding alike. The Voices page plays any voice with the character's own words; speed and pitch fine-tune it. Every line also gets a tone (excited, sad, angry, whispered and five more) from the speech tags and the AI, with unsure ones waiting in Review. Play a line (⌥Space), play a table read from anywhere (⌥⇧Space, with or without narration), or export the book, a chapter or one character's lines as M4A or WAV, as one file or a file per voice (all the same length, so they line up in an audio editor).
- **A narrator voice everywhere.** The narrator has a voice of their own on the Voices page, the Cast page, the sidebar and Export Audio, and any character can be "Same as Narrator". Letters and signs are read by the narrator (a setting), thoughts stay in the character's voice, softer, and a first-person book is narrated in the POV character's voice.
- **Seven voice engines.** Apple's voices (including the free Premium ones) work right away. Four AI engines that run on your Mac are a download away in Settings › Voices: **Pocket TTS** (from Kyutai, CC BY 4.0; a 240 MB download) speaks in nine stock voices and in any voice you clone, keeps each one the same from line to line, and reads each tone a little livelier or steadier, quicker or slower (it has no setting for feeling, so tones are milder than with the others); casting picks a stock voice by gender and age. **Qwen3-TTS** (developed in China by Alibaba's Qwen team, Apache 2.0; a 6.2 GB download) designs a voice for each character from what the book says about them and from your Voice Notes, or from any description you write, and acts each tone in it. It runs entirely on your Mac: your text and audio never leave it, and it never connects to Alibaba or any server in China. **Chatterbox** (from Resemble AI, MIT; a 3.2 GB download) speaks the same stock voices plus its own, and your clones, with each tone setting how much feeling it puts in; it uses parts developed in China (a speech tokenizer and speaker encoder from Alibaba research) and is labeled that way, but it too runs entirely on your Mac. **Orpheus** has eight natural voices and performs the sighs, laughs and gasps in the speech tags. **Mix Engines** casts from all of them at once, for a wider range. Turn off any engine you don't want.
- **ElevenLabs or Gemini TTS, if you choose them.** ElevenLabs' cloud voices (your choice of model from your account, Eleven v4 by default, with credit costs shown) and Google's Gemini TTS (30 voices, directed in plain words for each tone, billed to your own Gemini API key) are the exceptions to on-device: set it up with your own API key and a clear yes, and each book asks before any of its text is sent. **Design a Voice from Voice Notes** has ElevenLabs design a new voice from a character's description and notes, shown to you before anything is sent. Clone a Voice can also use ElevenLabs (needs a paid ElevenLabs plan). Each book asks separately for each company, and everything cloud is labeled Cloud.
- **Clone a voice.** Book › Clone a Voice… makes a voice from a recording of a real person, with their consent, such as your own voice, and gives it to any character. On this Mac, Pocket TTS (or Qwen3-TTS or Chatterbox) learns it from 15 seconds of speech; the words are found on your Mac so you can check the clip, nothing leaves your Mac, and it's free. Or clone it with ElevenLabs. Every project can use the voice, and casting never hands it out on its own.
- **Books in a series.** Use Voices from Another Project brings the voices from an earlier book: InnerVoice lists its characters next to who they are in this book (same name, first name only, or not matched), you confirm or change each match, and the matched characters get the same voices, and their Voice Notes if you like, so the series sounds the same book to book.
- **Pauses and speed, tuned by ear.** Set the pause between sentences, after a line, between paragraphs, after a chapter title, at a scene break and between chapters, start from Tight, Natural or Relaxed, and try it at 0.75× to 2× on a passage from your own book. Changes apply while it plays, and to Export Audio.
- **Index.** Every character's lines by chapter, each a link into the book. Main characters start hidden so the index stays short; turn any character on or off.
- **Multi-narrator productions.** Add narrators, cast characters to them, and export a Narrator Script for each one (PDF or Word) with their lines, cue lines and character summaries. With Three Narrators, Set Up Narrators adds one for the narration, the men and the women, and the Cast page groups the cast by part; for a book read by two people, the men's or women's narrator reads the narration too.
- **Pronunciations for AI voices.** InnerVoice lists the names, places and invented words it finds. Say how each one sounds and the AI voices say it that way; mark it confirmed with the author. Two lists: This Book's, saved in the book, and This Mac's, used by every book (the book's entry wins). Each book keeps a copy of the ones it uses so it sounds the same on another computer, any book can turn This Mac's list off, and This Mac's list imports and exports as CSV or JSON. In Narration Tools books too.
- **Unfamiliar words.** Pick the book's language and region, and Find Unfamiliar Words adds every word its dictionary doesn't know. With AI Guess (on by default), the AI model keeps the ones a listener wouldn't know, says where each comes from (Swahili, a Zulu place name) and suggests how to say it; Dictionary uses the dictionary alone. Words still to learn get a dotted underline in the manuscript: right-click to hear one in the narrator's voice or fix it. Export a prep sheet with each word, its origin, how to say it and where it's first used.
- **Teleprompter.** A large-type teleprompter for the booth: one paragraph at a time, the speaker's color and voice cue, the next speaker below. Space or → moves on, ← goes back, and each book opens where you left off. Foot pedals that send keys work too. InnerVoice doesn't record sound: record in your own audio app while you read.
- **Revised manuscripts.** When the author sends a new draft, import it: tags and notes stay on every paragraph that didn't change, edited lines keep their speakers, and a Revisions list walks you through what's new.
- **Physical descriptions.** Build Summaries also writes how each character looks, field by field (age, height, build, hair, eyes, marks, clothing…), marks anything the AI inferred, lists changes during the story by chapter, and flags continuity slips like eyes that change color. For author profiles, not narration.
- **Exports.** The tagged manuscript as a color PDF for print or iPad, Narrator Scripts, the cast list and the pronunciation guide as a prep sheet with origins and first uses (PDF, Word or CSV), plus Character Profiles for authors (PDF, Word or Markdown).
- **See how much it saves you.** Book › Book Stats shows how much of the book was tagged for you and what's left to review; Settings › Activity counts lines tagged, voices played and exported, time saved (an estimate) and how often each AI model's guesses were kept, on this Mac or all your Macs. Only counts are kept, never anything from a book.
- **New models and voices without an update.** InnerVoice reads ElevenLabs', Gemini TTS's and Speechify's models and voices from their own APIs once a day and marks what's new in Settings › Voices › Models and Voices. Your chosen model never changes on its own; if a service retires it, InnerVoice tells you and suggests the closest one.
- **Words and billable characters at a glance.** Click the 123 button beside the book's name for its word count and the characters a cloud voice would bill, with what the whole book would cost on ElevenLabs, Speechify and Gemini TTS.
- **Always know what's running.** A bar at the top of the window shows any AI work in the background (Tag Speakers, Build Summaries, voice briefs, a voice engine loading), with Stop. The version is on the Welcome window and under the book's name.
- **The usual comforts.** Light or dark appearance, menu bar and Dock icons you can hide, Ask before quitting, settings that follow you to your other Macs, updates from GitHub, ToolHUD and ShortcutsLens support, and Help built in (⌘?).

## Screenshots

<table>
<tr>
<td width="50%"><img src="docs/images/casting-style.jpg" alt="How will the voices be shared? One Voice, Narrator + Two Voices or Full Cast, each with Hear It"><br><sub><b>Casting Style.</b> One voice, two, or a full cast. Hear each first.</sub></td>
<td width="50%"><img src="docs/images/casting-shared.jpg" alt="The Voices page with Narrator + Two Voices: the narration, the men's voice, the women's voice and Other, each listing who it reads"><br><sub><b>Narrator + Two Voices.</b> One voice for the men, one for the women.</sub></td>
</tr>
<tr>
<td width="50%"><img src="docs/images/casting-justme.jpg" alt="The manuscript in Just Me: shade arrows next to the initials in the margin show which lines to read lower"><br><sub><b>Just Me.</b> Shade cues in the margin when you play everyone.</sub></td>
<td width="50%"><img src="docs/images/project-type.jpg" alt="What is this project for? Narration Tools or Produce with AI Voices"><br><sub><b>Project types.</b> Narrate it yourself, or produce it with AI voices.</sub></td>
</tr>
<tr>
<td width="50%"><img src="docs/images/cast.jpg" alt="The Cast page while Build Summaries runs: a bar for the whole cast and one for the character being read, above a card per character"><br><sub><b>Build Summaries.</b> The whole cast, one character at a time.</sub></td>
<td width="50%"><img src="docs/images/character.jpg" alt="A character page with their voice, best-fitting voices, summary facts linked to their source paragraphs, and Voice Notes"><br><sub><b>Characters.</b> Voice, summary and Voice Notes on one page.</sub></td>
</tr>
<tr>
<td width="50%"><img src="docs/images/voices.jpg" alt="The Voices page mixing engines: the narrator and cast on the left, the chosen voice and best fits on the right"><br><sub><b>Voices.</b> Mix engines, or clone a voice.</sub></td>
<td width="50%"><img src="docs/images/pauses.jpg" alt="Settings, Voices: table read options, pause sliders with presets, playback speed, and the voice engines"><br><sub><b>Pauses.</b> Tune the gaps by ear, at any speed.</sub></td>
</tr>
<tr>
<td width="50%"><img src="docs/images/casting-genders.jpg" alt="Gender to Review on the Review page: a character the book does not settle, their lines, and Male, Female and Other buttons"><br><sub><b>Gender to Review.</b> You settle what the book doesn't.</sub></td>
<td width="50%"><img src="docs/images/stats.jpg" alt="Book Stats: share of lines tagged for you, chapters done, lines that need you, and counts for speakers and narration"><br><sub><b>Book Stats.</b> What's done and what's left.</sub></td>
</tr>
<tr>
<td width="50%"><img src="docs/images/teleprompter.jpg" alt="Teleprompter: the current paragraph in large type, the speaker with their shade and voice cues above it, and who speaks next below"><br><sub><b>Teleprompter.</b> Large type, cues and your place, for the booth.</sub></td>
<td width="50%"><img src="docs/images/models.jpg" alt="Choosing a model: each model with a fit badge and a note about this Mac's memory"><br><sub><b>Models.</b> Recommended for your Mac's memory.</sub></td>
</tr>
</table>

## Privacy

InnerVoice reads your manuscript with a model running on your Mac, and Apple Voices, Pocket TTS, Qwen3-TTS, Chatterbox and Orpheus speak it on your Mac too. Nothing in the book is sent anywhere, with exceptions you choose: ElevenLabs and Gemini TTS (Google). Each is off until you add your own key and agree that text goes to that company, and then each book asks before its text is sent to it; the lines their voices speak, and the descriptions for any voice you design with ElevenLabs, go to their servers. Stop Sending This Book ends it for a book. The only downloads are the models you choose (once, from Hugging Face) and InnerVoice's own updates (from GitHub).

## Updates

InnerVoice checks GitHub for new versions (you choose how often, or turn it off, in Settings › General) and can install them for you.

## Building

```bash
Tools/fetch_llama.sh        # the pinned llama.cpp framework (once)
./build.sh                  # .build/app/InnerVoice.app
swift test                  # unit tests
tools/selftest.sh           # in-app self-test on the sample book
```

## Credits

- [Pocket TTS](https://huggingface.co/kyutai/pocket-tts) and its Mimi codec by Kyutai, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); InnerVoice downloads [mlx-community's MLX conversion](https://huggingface.co/mlx-community/pocket-tts).
- [Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS) by Alibaba's Qwen team, [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0); InnerVoice downloads mlx-community's 8-bit MLX conversions ([VoiceDesign](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-1.7B-VoiceDesign-8bit), [Base](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-1.7B-Base-8bit)). It runs on your Mac only.
- [Chatterbox](https://github.com/resemble-ai/chatterbox) by Resemble AI, [MIT](https://opensource.org/licenses/MIT), with its speech tokenizer from Alibaba's CosyVoice; InnerVoice downloads mlx-community's MLX conversions ([Chatterbox-TTS-fp16](https://huggingface.co/mlx-community/Chatterbox-TTS-fp16), [S3TokenizerV2](https://huggingface.co/mlx-community/S3TokenizerV2)). It runs on your Mac only. Its stock voice "Chatterbox" is the default voice Resemble ships with Chatterbox Turbo.
- The stock voice Alba: a clip by Alba MacKenna from [Kyutai's voice collection](https://huggingface.co/kyutai/tts-voices), CC BY 4.0, converted to 24 kHz mono.
- The other eight stock voices were spoken by [Orpheus TTS](https://github.com/canopyai/Orpheus-TTS) (Canopy Labs, Apache 2.0).

## License

© 2026 Steve Manke. All rights reserved.
