import InnerVoiceKit
import SwiftUI

/// Save Cast: keeps this book's voices (characters, narrator, shared role voices, engine) as a
/// saved cast on this Mac, new or replacing one, for Use Voices from Another Project.
struct SaveCastSheet: View {
    @ObservedObject var document: InnerVoiceDocument
    @Binding var isPresented: Bool
    @State private var presets: [CastPreset] = CastPresetLibrary.store.all()
    /// nil: a new saved cast.
    @State private var replacing: UUID?
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Save Cast").font(.title2.weight(.semibold))
            Text("Keeps the voices in “\(document.project.title)” on this Mac: every character with a voice, the narrator and the shared voices. Use them in the next book of the series, or a new draft of this one, with Use Voices from Another Project.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker("Save as", selection: $replacing) {
                Text("A New Saved Cast").tag(UUID?.none)
                if !presets.isEmpty { Divider() }
                ForEach(presets) { p in Text("Replace “\(p.name)”").tag(Optional(p.id)) }
            }
            TextField("Name", text: $name, prompt: Text("Series name"))
            Text(CastPreset(name: "", from: document.project, index: document.index).summary)
                .font(.callout).foregroundStyle(.secondary)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary).font(.callout)
            }
            HStack {
                HelpButton(topic: .voices)
                Spacer()
                Button("Cancel") { isPresented = false }.keyboardShortcut(.cancelAction)
                Button(replacing == nil ? "Save" : "Replace", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(Space.xl)
        .frame(width: 520)
        .onAppear { name = document.project.title }
        .onChange(of: replacing) { _, id in
            name = presets.first { $0.id == id }?.name ?? document.project.title
        }
    }

    private func save() {
        let preset = CastPreset(id: replacing ?? UUID(), name: name.trimmingCharacters(in: .whitespaces),
                                from: document.project, index: document.index)
        do {
            try CastPresetLibrary.store.save(preset)
            isPresented = false
        } catch {
            self.error = "Unable to save the cast: \(error.localizedDescription)"
        }
    }
}
