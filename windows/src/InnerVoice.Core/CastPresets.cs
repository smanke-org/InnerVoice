// Ported from the Mac's Sources/InnerVoiceKit/CastPresets.swift.

using System.Text.Json;

namespace InnerVoice.Core;

/// A saved cast: the voiced characters of a book (names, aliases, voices, Voice Notes), its
/// narrator voice, its shared role voices and its engine, kept apart from any project so the
/// next book in a series, or the next draft of this one, can use them without the old file.
/// Applying one goes through `SeriesVoices`, the same matching as Use Voices from Another Project.
public sealed class CastPreset
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = "";
    /// The book it was last saved from.
    public string BookTitle { get; set; } = "";
    public AppleDate Saved { get; set; } = AppleDate.Now;
    /// Only characters, settings voices and the title; no manuscript.
    public Project Cast { get; set; } = new();
    /// Lines each character spoke in that book, so main characters match first.
    public Dictionary<Guid, int> Lines { get; set; } = [];

    public CastPreset() { }

    public CastPreset(string name, Project project, BookIndex index, Guid? id = null)
    {
        Id = id ?? Guid.NewGuid();
        Name = name;
        BookTitle = project.Title;
        var p = new Project { Title = project.Title, Author = project.Author, ImportedAt = project.ImportedAt };
        p.Characters = SeriesVoices.Voiced(project, index).Select(c => new BookCharacter(c.Name, c.ColorHex)
        {
            Id = c.Id, Aliases = [.. c.Aliases], VoiceNotes = c.VoiceNotes, Gender = c.Gender, IsMain = c.IsMain,
            Voices = c.Voices?.ToDictionary(kv => kv.Key, kv => kv.Value.Copy()),
        }).ToList();
        p.Settings.VoiceEngine = project.Settings.VoiceEngine;
        p.Settings.NarratorVoices = project.Settings.NarratorVoices?.ToDictionary(kv => kv.Key, kv => kv.Value.Copy());
        p.Settings.RoleVoices = project.Settings.RoleVoices?.ToDictionary(kv => kv.Key, kv => kv.Value.ToDictionary(v => v.Key, v => v.Value.Copy()));
        Cast = p;
        Lines = p.Characters.ToDictionary(c => c.Id, c => index.StatsFor(c.Id)?.Lines ?? 0);
    }

    /// Something worth saving: at least one voiced character, a narrator voice or a role voice.
    public static bool CanSave(Project p) =>
        p.Characters.Any(c => c.Voices is { Count: > 0 }) || p.Settings.NarratorVoices is { Count: > 0 } || p.Settings.RoleVoices is { Count: > 0 };

    /// "4 characters · narrator · 2 role voices".
    public string Summary
    {
        get
        {
            int n = Cast.Characters.Count;
            var parts = new List<string> { $"{n} character" + (n == 1 ? "" : "s") };
            if (Cast.Settings.NarratorVoices is { Count: > 0 }) parts.Add("narrator");
            int r = Cast.Settings.RoleVoices?.Count ?? 0;
            if (r > 0) parts.Add($"{r} role voice" + (r == 1 ? "" : "s"));
            return string.Join(" · ", parts);
        }
    }
}

/// The saved casts in one folder (one JSON file each), newest first.
public sealed class CastPresetStore(string folder)
{
    public string Folder { get; } = folder;

    string FileOf(Guid id) => Path.Combine(Folder, id.ToString().ToUpperInvariant() + ".json");

    public List<CastPreset> All()
    {
        if (!Directory.Exists(Folder)) return [];
        var list = new List<CastPreset>();
        foreach (var f in Directory.GetFiles(Folder, "*.json"))
        {
            try { if (JsonSerializer.Deserialize<CastPreset>(File.ReadAllBytes(f), ProjectJson.Options) is { } p) list.Add(p); }
            catch { /* A damaged file is skipped, like the Mac. */ }
        }
        return list.OrderByDescending(p => p.Saved.Seconds).ToList();
    }

    public void Save(CastPreset preset)
    {
        Directory.CreateDirectory(Folder);
        var tmp = FileOf(preset.Id) + ".tmp";
        File.WriteAllBytes(tmp, JsonSerializer.SerializeToUtf8Bytes(preset, ProjectJson.Options));
        File.Move(tmp, FileOf(preset.Id), overwrite: true);
    }

    public void Delete(Guid id)
    {
        try { File.Delete(FileOf(id)); } catch { }
    }
}
