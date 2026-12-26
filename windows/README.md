# InnerVoice for Windows

InnerVoice for Mac, on Windows: open a manuscript, see who speaks every line, fix it, build
character summaries with a local AI model (or Claude, ChatGPT or Gemini, in the cloud, once the narrator sets it
up and allows the book), keep an index and narrator scripts, and read from the teleprompter in
the booth (record in your own audio app). Books made with AI voices give every character a
voice and a tone, play table reads and export audio or an EPUB with audio, with Windows' own
voices, Pocket TTS, Qwen3-TTS, Chatterbox and Orpheus (downloaded once, running on this PC through ONNX
Runtime, on the graphics card with DirectML or on the processor), or ElevenLabs and Gemini TTS (in the
cloud, each set up and allowed per book, per company). See docs/WINDOWS-PLAN.md § Local voices. Projects (`.innervoice`) open
on both Windows and the Mac.

The plan and the decisions behind it are in [../docs/WINDOWS-PLAN.md](../docs/WINDOWS-PLAN.md).

New in 1.2.7, as on the Mac:

- **Character colors.** Choose any color yourself from a palette, a color wheel, a honeycomb or a
  basic grid, or type it as hex, RGB or HSL. The picker marks colors other characters already use,
  warns when two would be hard to tell apart, and Suggest Distinct finds the color farthest from all
  of them; keep favorites in Custom Colors (`Controls/ColorChooser.cs`, math in Core `ColorMath.cs`).
- **Read-only until you say so.** Manuscripts open locked, so a stray key can't change the book.
  Click Allow Editing (Ctrl+Alt+E) to fix a typo: double-click a paragraph, change it and save, and
  every line keeps its speaker and tone. Text Edits lists each corrected paragraph, before and after,
  with Revert and Revert All. The file you imported never changes (Core `TextEdits`,
  `Pages/ManuscriptPage.Editing.cs`, `Windows/TextEditsWindow.cs`).
- **Unfamiliar words.** Pick the book's language and region, and Find Unfamiliar Words adds every
  word its dictionary doesn't know. With AI Guess (on by default), the AI model keeps the ones a
  listener wouldn't know, says where each comes from (Swahili, a Zulu place name) and suggests how to
  say it; Dictionary uses the dictionary alone. Words still to learn get a dotted underline in the
  manuscript: right-click to hear one in the narrator's voice or fix it. Export a prep sheet with each
  word, its origin, how to say it and where it's first used (Core `UnfamiliarWords.cs`,
  `Pages/PronunciationsPage.Unfamiliar.cs`, `Windows/ProjectWindow.Unfamiliar.cs`).

## Layout

- `src/InnerVoice.Core` — the book model and logic, ported from the Mac's `Sources/InnerVoiceKit`
  (no UI). `Model/` (project.json rules, archive), `Import/` (Word, PDF, RTF, text, Markdown,
  OpenDocument, Pages, EPUB, HTML), rules, dialogue finder, prompts, llama.cpp binding, voices
  (`Voices.cs`, `ToneRules.cs`, `SpeechScript.cs`, `SeriesVoices.cs`), pronunciations
  (`PronunciationLists.cs`: This Book's and This PC's lists; `PronunciationFile.cs`: CSV, text and
  JSON import/export in the Mac's format) and `Speech/` (the voice
  engine interface, renderer and audio cache, resolver, audio DSP, WAV, audio export;
  `Speech/Neural/`: Pocket TTS, Qwen3-TTS, Chatterbox and Orpheus on ONNX Runtime, voice packs, the
  hardware check), `GeminiTTS.cs` (Gemini TTS's voices, request and reply) and `Chatterbox.cs` (its
  voices, tones and run-on cut).
- `src/InnerVoice.Agent` — the agent interface shared by the app and the CLI (the Mac's
  `Sources/InnerVoice/Agent/`): the command list, parser, help, output, MCP server, named pipe,
  `innervoice://` links. No packages.
- `src/InnerVoice.Cli` — `innervoice.exe`, the command line (a console program: Windows gives a
  windowed program no console). Publishing the app puts it in the app's `cli\` folder.
- `src/InnerVoice.App` — the Avalonia app: `Agent/` (what each command does, the pipe server,
  link registration), `Document/` (open, save, undo, edits), `Pages/`, `Windows/`, `Controls/`
  (the manuscript view), `AI/`, `Speech/` (Windows Voices, ElevenLabs, Gemini TTS, the voice model
  downloads, cloning on this PC, the player, `ComputerPronunciations.cs`: This PC's pronunciation
  list), `Export/`, `Help/`.
- `tools/VoiceBench` — measures Pocket TTS, Qwen3-TTS, Chatterbox and Orpheus on a computer (`--hardware`, `--bench`, `--clone`).
- `tools/PocketCheck` — the provenance check for the Pocket TTS ONNX files (every weight is Kyutai's).
- `tools/MacFixtures` — writes the Mac-made fixtures (the Mac's Pocket TTS sample and a Qwen3-TTS
  book, which opens as Qwen3-TTS and saves back unchanged) with the Mac's own Kit; `make-stock-voices.sh` copies the
  Mac's stock voice clips into `Resources/StockVoices` as WAV. `make-pronunciation-fixtures.sh`
  writes the Mac's pronunciation exports, This Mac's list and a book with its copy into
  `Fixtures/pronunciations`, and checks the Mac reads the files the Windows tests exported there
  (`KIT_ROOT=<checkout>` takes the Kit from another checkout).
- `tests/InnerVoice.Core.Tests` — xUnit tests, including golden checks against fixtures the Mac's
  Kit writes (`Fixtures/`).
- `tests/InnerVoice.App.Tests` — headless app tests and light/dark snapshots of every page.
- `packaging/` — the Microsoft Store manifest, tiles, and `pack.ps1`.
- `tools/fetch-llama.sh` — downloads llama.cpp b13723 for Windows (x64 Vulkan, ARM64 CPU) with
  SHA-256 checks into `native/` (not committed).
- `tools/check-agent-cli.ps1` — the agent-CLI check (the Mac's `check-agent-cli.sh`), on Windows.

## Build and test (on the Mac or Windows)

Needs the .NET 10 SDK (`~/.dotnet` on this Mac, from Microsoft's dotnet-install script).

```bash
dotnet test tests/InnerVoice.Core.Tests
```

```bash
dotnet run --project tests/InnerVoice.App.Tests
```

- `INNERVOICE_SNAP_DIR=<folder>` writes light and dark PNGs of every page.
- `INNERVOICE_TEST_MODEL=<file.gguf>` also tags the sample book with a real model.
- On a Mac, the llama.cpp tests use the Mac app's `Frameworks/llama.xcframework`
  (`Tools/fetch_llama.sh` in the repo root).

Run the app on the Mac for a quick look (the sample book is under Open the Sample Book):

```bash
dotnet run --project src/InnerVoice.App
```

Build for Windows from the Mac:

```bash
tools/fetch-llama.sh && dotnet publish src/InnerVoice.App -c Release -r win-x64 --self-contained -o artifacts/win-x64
```

The x64 build needs the Visual C++ runtime next to it (CI copies it in) or installed on the PC;
the Store package gets it from its VCLibs dependency. The publish also writes `cli\innervoice.exe`
(one self-contained file, about 14 MB).

## Agent CLI, MCP and links

The same commands, options, JSON and exit codes as the Mac's `innervoice` (`innervoice help` is
the Mac's word for word, but for the five Mac/PC words in `AgentCommands.WindowsWording`;
`AgentTests` compares it with `Fixtures/agent/`, taken from the Mac build's `innervoice help`,
`help <command>` and `help --json`). Agents use the repo's `.claude/skills/innervoice` the same
way on both.

- **Transport:** one JSON line each way over the named pipe `\\.\pipe\InnerVoice.Agent.<user>`
  (current user only), where the Mac uses a Unix socket. If nothing answers, the CLI starts
  `..\InnerVoice.exe --agent` (in the background) and waits up to 10 seconds.
- **One copy at a time:** a second start of the app (a double-clicked project, a link) hands its
  files and links to the running one through the pipe and quits.
- **Links:** `innervoice://open/cast?character=Mara`, `innervoice://open/review`,
  `innervoice://lines/reveal/3f2a9c1e`, `innervoice://projects/open?path=C:\Books\Harbor.innervoice`.
  Links only run `open`, `lines reveal` and `projects open`. The Store package declares the scheme
  in its manifest; a copy run from a folder writes `HKCU\Software\Classes\innervoice` at launch.
  `innervoice <link>` follows one from the command line.
- **MCP:** `claude mcp add --scope user innervoice -- innervoice mcp`.
- **Voices:** `lines tone`, tones in `lines list`, each character's `voice` (on the engine in use),
  `casting style` shades, `pronunciations set --match-case` and `export --kind pronunciations`
  work as on the Mac. `open` shows the Manuscript for any page the project type doesn't show
  (Narration Tools hides Voices; Produce with AI Voices hides Index and the Teleprompter).
- **Pronunciations:** `pronunciations list` gives each item a `source` (book, computer or
  bookCopy) and says `usesComputerPronunciations`; `pronunciations share [--replace]` adds the
  book's entries to This PC's list (words it says differently are kept unless `--replace`);
  `pronunciations computer list`, `computer import <path> [--replace]` and `computer export <path>`
  (CSV or JSON by the extension) work on This PC's list. Paths are absolute. The help says "This
  PC" where the Mac's says "This Mac" (`WindowsWording`).
  `pronunciations unfamiliar [--language en_ZA] [--mode off|dictionary|ai]` runs Find Unfamiliar
  Words; `pronunciations list` gives each book entry its `origin`.
- **Text edits:** `text edit --chapter 3 --paragraph 12 --text "…"` replaces a paragraph as Edit
  Paragraph… does (even while the window is locked; refused if it would lose a line the narrator
  assigned), `text edits` lists them, `text revert <id>` or `text revert --all` puts them back.
- **Test copies:** `APP_STORE=<folder>` makes a test copy: its own pipe (named from the folder),
  its settings and models in that folder, and it only opens or saves projects in the temporary
  folder. `INNERVOICE_DEMO=1` opens the sample book at launch; `projects demo` opens another.
  `APP_AGENT_PIPE` names the pipe outright, `INNERVOICE_APP` the app to start. Unlike the Mac,
  Release builds honor these too (CI tests a Release build). A Debug CLI only ever starts test
  copies, and a Debug app that isn't one stays off the pipe (it would otherwise hand itself to
  the person's running InnerVoice). Stop a test copy by its process id (`status --json` gives `pid` in test copies),
  never by name: that would also close the person's own copy.

```bash
dotnet run --project tests/InnerVoice.App.Tests -- -class InnerVoice.App.Tests.AgentAppTests
```

On Windows, after a publish:

```powershell
pwsh tools/check-agent-cli.ps1 artifacts/win-x64/cli/innervoice.exe
```

Needs a Windows PC to confirm: the pipe's per-user security, starting the app from the CLI,
protocol activation (Store and registry), the `innervoice.exe` alias from the Store package, and
the check script. The pipe itself also runs on the Mac (.NET uses a Unix socket there), which is
how the tests above exercise it.

## Fixtures

`Fixtures/` is written by the Mac's Kit (`Tests/InnerVoiceKitTests/WindowsFixtures.swift`), only
when asked:

```bash
INNERVOICE_WRITE_FIXTURES="$PWD/windows/Fixtures" swift test --filter WindowsFixtures
```

Placeholder text only (the sample story, every name made up). Never put a real manuscript here.

## Testing in a Windows 11 ARM virtual machine on this Mac

1. Install VMware Fusion Pro (free) from Broadcom's site, or UTM (free) as the fallback.
2. Download the Windows 11 ARM64 ISO from Microsoft's "Download Windows 11 Disk Image (ISO) for
   Arm-based PCs" page.
3. Create a VM with 4 cores, 8 GB of memory or more, and 80 GB of disk; install Windows (it runs
   unactivated for testing).
4. Share a folder from the Mac with the VM, copy in a build (`artifacts/win-arm64`, or `win-x64`
   to try it under emulation), and run `InnerVoice.exe`.
5. Use the sample book and the files in `Fixtures/import`; never a real manuscript.

The VM has no GPU for the AI, so Tag Speakers runs on the processor: use Gemma 4 E2B or
Llama 3.1 8B there.

Voices: Windows Voices and the speakers work in the VM if it has audio; check real speech
output, the ElevenLabs key in Credential Manager, the microphone in Clone a Voice and M4A
export (Media Foundation) there or on a PC. On the Mac, tests use fake engines and play
silently (`INNERVOICE_SPEECH_AUDIBLE` has no effect off Windows).

Pocket TTS, Qwen3-TTS, Chatterbox and Orpheus: the tests use fake models. To run the real ones (Pocket TTS
0.5 GB, Qwen3-TTS 8.8 GB, Chatterbox 1.5 GB, Orpheus 2.5 GB; any of them), download the
packs into a folder laid out like Voice Models and set `INNERVOICE_TEST_VOICE_MODELS` to it for
`NeuralVoiceTests.TheRealModelsSpeak` and `ChatterboxTests.TheRealModelSpeaks`, or run `dotnet run --project tools/VoiceBench -- --bench
<folder> <output folder>` for speeds and WAV files to listen to. On a PC, run VoiceBench
`--hardware` too and compare a graphics card with the processor.

Qwen3-TTS (engine "qwen", back beside Pocket TTS since 2026-11-14) comes from Alibaba's Qwen team
in China and is marked so in Settings › Voices ("Developed in China · Runs on this PC", with a
note that it runs entirely on this PC from open model files, Apache 2.0). That's true here: its
files come only from Hugging Face (WaveKat's ONNX exports, pinned and checked by SHA-256 in
`VoicePacks.cs`), and `QwenModel` loads them from the Voice Models folder with ONNX Runtime and
fetches nothing. It designs a voice from a description (sixteen presets, "design", casting's
descriptions and Voice Notes), records one sample per description and tone into Voice
Models\Samples, and clones every line from it; voices cloned on this PC speak with it too (cut to
10 seconds for its ONNX codec encoder).

Chatterbox (engine "chatterbox", Resemble AI, MIT; since 2026-11-14) runs the ONNX Community's
export `onnx-community/chatterbox-ONNX` (pinned and checked by SHA-256 in `VoicePacks.cs`: the speech
encoder, embed_tokens, the 4-bit language model and the conditional decoder, 1.5 GB). Its speech
tokenizer and voice decoder come from Alibaba's CosyVoice and its speaker encoder from 3D-Speaker,
so it's marked "Uses parts developed in China · Runs on this PC" wherever it's offered; nothing is
fetched at load. It clones from Pocket TTS's stock clips, its own default voice
(`Resources/StockVoices/chatterbox.wav`, the Mac's chatterbox.m4a as WAV) and voices cloned on this
PC. The tone sets the export's emotion exaggeration; the export has no classifier-free guidance, so
the Mac's CFG weight becomes a slight slowdown (`ChatterboxDelivery.Rate`). Sampling is Chatterbox's
own (temperature 0.8, min-p 0.05, repetition penalty 1.2): the export's greedy example got stuck on
its silence token. Measured on an Apple M-series processor (CPU): about real time for a long line,
a few seconds for a short one (the decoder takes most of it).

Gemini TTS (engine "gemini", cloud) works like ElevenLabs: a key in Credential Manager
(`InnerVoice/gemini`), the narrator's yes, and each book's own `googleVoicesAllowed` (separate
from ElevenLabs' `cloudVoicesAllowed`). `GeminiAppTests` checks against a fake Google that nothing
is sent without all three.

## Releasing

Through the Microsoft Store, which signs the package and updates the app. `packaging/store.json`
takes the identity from Partner Center once the name is reserved; a `win-v*` tag makes CI build
`InnerVoice_<version>.msixbundle` to upload. Windows tags are never GitHub releases, so the Mac
updater never sees them. Versions follow the Mac's rule (A.B.C, C runs 0–9).

## License

© 2026 Steve Manke. All rights reserved.
