import AppKit
import InnerVoiceKit
import SwiftUI

/// Claude, ChatGPT or Gemini in Settings › AI: marked Cloud, with Set Up… until it has a
/// key and the narrator's yes, then a model menu.
struct CloudModelRow: View {
    var manager: ModelManager
    let service: CloudTextService
    @State private var settingUp = false
    @State private var picked: String?

    private var about: String {
        switch service {
        case .claude: "Anthropic’s models, run in the cloud. The most accurate choice and nothing to download, but each passage of the book is sent to Anthropic, it needs an API key, and Anthropic charges for what you use. Each book asks before anything is sent."
        case .openai: "OpenAI’s GPT models, run in the cloud. Nothing to download, but each passage of the book is sent to OpenAI. It needs an API key, billed apart from a ChatGPT subscription. Each book asks before anything is sent."
        case .gemini: "Google’s models, run in the cloud. Nothing to download, but each passage of the book is sent to Google. It needs an API key; the one for Gemini voices works too. Each book asks before anything is sent."
        }
    }

    var body: some View {
        let account = CloudText.account(service)
        let chosen = CloudTextService.parse(manager.selection).flatMap { $0.service == service ? $0.modelID : nil }
        let modelID = chosen ?? picked ?? account.preferredModelID
        ModelChoiceBox(selected: chosen != nil) {
            HStack {
                Text(service.title).font(.headline)
                CloudBadge(service: service.company)
            }
            Text(about)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if service == .claude {
                    Meter(label: "Accuracy", value: 5)
                    Meter(label: "Speed", value: 4)
                }
                Spacer()
                if account.isSetUp {
                    Picker("Model", selection: Binding(get: { modelID }, set: { id in
                        picked = id
                        if chosen != nil { manager.selection = service.selection(id) }
                    })) {
                        let fresh = Set(ServiceCatalogs.shared.state(service.catalog).newModels)
                        ForEach(account.models, id: \.id) { Text(fresh.contains($0.id) ? $0.name + " (New)" : $0.name).tag($0.id) }
                        // A chosen model the service stopped listing still shows.
                        if !account.models.contains(where: { $0.id == modelID }) { Text(account.name(of: modelID)).tag(modelID) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .controlSize(.small)
                    if chosen == nil { Button("Use \(service.title)") { manager.selection = service.selection(modelID) }.controlSize(.small) }
                    Button("Disconnect") { account.disconnect() }.controlSize(.small)
                } else {
                    Button("Set Up…") { settingUp = true }.controlSize(.small)
                }
            }
            if account.isSetUp {
                Divider()
                ServiceCatalogRow(service: service.catalog)
            }
        }
        .onAppear { if account.isSetUp { Task { await ServiceCatalogs.shared.refresh(service.catalog) } } }
        .sheet(isPresented: $settingUp) { CloudModelSetupSheet(manager: manager, service: service) }
    }
}

/// The card around a model choice, with its check mark.
struct ModelChoiceBox<Content: View>: View {
    let selected: Bool
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: Space.xs) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Space.md)
        .background(selected ? AnyShapeStyle(.tint.opacity(0.08)) : AnyShapeStyle(.quaternary.opacity(0.35)), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Setting up a cloud model: the warning, the key, and the narrator's yes. Checking the key
/// lists models only; no book text is sent.
struct CloudModelSetupSheet: View {
    var manager: ModelManager
    let service: CloudTextService
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var agreed = false
    @State private var checking = false
    @State private var problem: String?

    var body: some View {
        let account = CloudText.account(service)
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text("Set Up \(service.title)").font(.title2.weight(.semibold))
                CloudBadge(service: service.company)
            }
            Label {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(account.warning).fixedSize(horizontal: false, vertical: true)
                    Link(service == .claude ? "How to check" : "How \(service.company) uses API data", destination: account.privacyHelp)
                }
            } icon: {
                Image(systemName: "exclamationmark.icloud").foregroundStyle(.orange)
            }
            .padding(Space.md)
            .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: Space.xs) {
                Text("API key").font(.headline)
                SecureField(account.keyHint, text: $key).textFieldStyle(.roundedBorder)
                Link(service == .claude ? "Get a key in the Claude Console" : "Get a key from \(service.company)", destination: account.keysPage).font(.callout)
            }
            Toggle("I understand that book text I send to \(service.title) goes to \(service.company).", isOn: $agreed)
            if let problem { Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(checking ? "Checking…" : "Connect") { connect() }
                    .disabled((key.trimmingCharacters(in: .whitespaces).isEmpty && !account.hasOtherKey) || !agreed || checking)
            }
        }
        .padding(Space.xl)
        .frame(width: 480)
    }

    private func connect() {
        checking = true
        problem = nil
        let account = CloudText.account(service)
        // A mistyped key must not replace the one Gemini's voices use.
        let voicesKey = service == .gemini ? GeminiVoices.shared.apiKey : nil
        account.save(key: key, consent: true)
        Task {
            do {
                try await account.refreshModels()
                if CloudTextService.parse(manager.selection)?.service != service { manager.selection = service.selection(account.preferredModelID) }
                Task { await ServiceCatalogs.shared.refresh(service.catalog) }
                dismiss()
            } catch {
                account.save(key: "", consent: false)
                if let voicesKey { GeminiVoices.shared.saveKey(voicesKey) }
                problem = error.localizedDescription
            }
            checking = false
        }
    }
}

/// oMLX in Settings › AI: models the oMLX app runs on this Mac, instead of the built-in engine.
struct OMLXModelRow: View {
    var manager: ModelManager
    @State private var server = OMLXServer.shared
    @State private var settingUp = false
    @State private var picked: String?

    var body: some View {
        let chosen = manager.selection.hasPrefix("omlx:") ? String(manager.selection.dropFirst(5)) : nil
        let modelID = chosen ?? picked.flatMap { server.models.contains($0) ? $0 : nil } ?? server.models.first ?? ""
        ModelChoiceBox(selected: chosen != nil) {
            HStack {
                Text("oMLX").font(.headline)
                Text("Runs on this Mac").font(.caption).foregroundStyle(.secondary)
            }
            Text("Use a model from oMLX, a free app that runs MLX models, instead of InnerVoice’s built-in engine. Nothing leaves this Mac. Download and manage the models in oMLX, and keep it running while InnerVoice works.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Link("Get oMLX", destination: OMLX.website).font(.callout)
                Spacer()
                if server.isConnected {
                    Picker("Model", selection: Binding(get: { modelID }, set: { id in
                        picked = id
                        if chosen != nil { manager.selection = "omlx:" + id }
                    })) {
                        ForEach(server.models, id: \.self) { Text($0).tag($0) }
                        if !server.models.contains(modelID) { Text(modelID).tag(modelID) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 260)
                    .controlSize(.small)
                    if chosen == nil { Button("Use oMLX") { manager.selection = "omlx:" + modelID }.controlSize(.small).disabled(modelID.isEmpty) }
                    Button("Refresh") { Task { await server.refresh() } }.controlSize(.small).disabled(server.isRefreshing)
                    Button("Disconnect") { server.disconnect() }.controlSize(.small)
                } else {
                    Button("Connect…") { settingUp = true }.controlSize(.small)
                }
            }
            if server.isConnected, let problem = server.problem {
                Text(problem).font(.callout).foregroundStyle(Color(nsColor: .attention)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { Task { await server.refresh() } }
        .sheet(isPresented: $settingUp) { OMLXSetupSheet(manager: manager) }
    }
}

struct OMLXSetupSheet: View {
    var manager: ModelManager
    @Environment(\.dismiss) private var dismiss
    @State private var address = OMLXServer.shared.address
    @State private var key = ""
    @State private var checking = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Connect to oMLX").font(.title2.weight(.semibold))
            Text("Open oMLX, download a language model there and start its server. InnerVoice talks only to an address on this Mac, so your book stays here.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Address").font(.headline)
                TextField(OMLX.defaultAddress, text: $address).textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("API key").font(.headline)
                SecureField("Only if oMLX asks for one", text: $key).textFieldStyle(.roundedBorder)
                Text("oMLX shows its key in its own settings. InnerVoice keeps it in your keychain.").font(.caption).foregroundStyle(.secondary)
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(checking ? "Checking…" : "Connect") { connect() }.disabled(checking)
            }
        }
        .padding(Space.xl)
        .frame(width: 460)
    }

    private func connect() {
        checking = true
        problem = nil
        Task {
            do {
                try await OMLXServer.shared.connect(address: address, key: key)
                if !manager.selection.hasPrefix("omlx:"), let first = OMLXServer.shared.models.first { manager.selection = "omlx:" + first }
                dismiss()
            } catch { problem = error.localizedDescription }
            checking = false
        }
    }
}
