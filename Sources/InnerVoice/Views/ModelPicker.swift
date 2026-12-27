import AppKit
import InnerVoiceKit
import SwiftUI

/// The model list in its own scroll view, so "Cloud Models" can jump past the long local list.
struct ScrollingModelPicker: View {
    var showsInUse = true
    var padding = Space.xl

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ModelPicker(showsInUse: showsInUse) { place in withAnimation { proxy.scrollTo(place, anchor: .top) } }
                    .padding(padding)
            }
        }
    }
}

/// Choose the AI that reads the book, in two sections: the models that run on this Mac
/// (recommended from its memory; every one says why it fits or not) and the cloud ones.
struct ModelPicker: View {
    /// The model in use and where it runs, on top (the model sheet has its own line).
    var showsInUse = true
    /// Scrolls to a section; nil where the list doesn't scroll by itself.
    var jump: ((AIPlace) -> Void)?
    @State private var manager = ModelManager.shared
    @State private var showAll = false

    var body: some View {
        let mem = ModelManager.memoryGB
        VStack(alignment: .leading, spacing: Space.md) {
            if showsInUse { inUse }
            AIPlaceHeader(place: .mac, detail: "Your manuscript never leaves this Mac. A model is downloaded once, from Hugging Face. This Mac has \(mem) GB of memory; the best fit is first.")
                .id(AIPlace.mac)
            if !showsInUse, jump != nil { cloudButton }
            let sorted = ModelCatalog.all.sorted { a, b in
                let fa = ModelCatalog.advice(for: a, memoryGB: mem).fit, fb = ModelCatalog.advice(for: b, memoryGB: mem).fit
                if fa != fb { return fa < fb }
                return a.quality == b.quality ? a.speed > b.speed : a.quality > b.quality
            }
            let visible = showAll ? sorted : sorted.filter { ModelCatalog.advice(for: $0, memoryGB: mem).fit != .tooLarge }
            VStack(spacing: Space.sm) {
                ForEach(visible) { m in ModelRow(model: m, manager: manager) }
                AppleModelRow(manager: manager)
                OMLXModelRow(manager: manager)
            }
            HStack {
                if sorted.count != visible.count || showAll {
                    Button(showAll ? "Hide Models Too Large for This Mac" : "Show Models Too Large for This Mac") { showAll.toggle() }
                        .buttonStyle(.link)
                }
                Spacer()
                HelpButton(topic: .choosingModel)
                Button("Choose a Model File…") { manager.chooseFile() }
                    .help("Use a GGUF model you already have")
            }
            .font(.callout)
            if manager.selection.hasPrefix("file:") {
                Label("Using \(manager.selectionName) (your own file)", systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
            }
            Divider().padding(.vertical, Space.sm)
            AIPlaceHeader(place: .cloud, detail: "The book’s text is sent to the company you choose, which charges for it. Each one needs its own API key, and every book asks before anything is sent.")
                .id(AIPlace.cloud)
            VStack(spacing: Space.sm) {
                ForEach(CloudTextService.allCases) { CloudModelRow(manager: manager, service: $0) }
            }
        }
    }

    /// "In use: Gemma 4 31B · On This Mac", and the way to the other section.
    private var inUse: some View {
        let cloud = CloudTextService.parse(manager.selection)
        let place: AIPlace = cloud == nil ? .mac : .cloud
        let none = manager.selection.isEmpty
        return HStack(spacing: Space.sm) {
            Text(none ? "No model chosen yet" : "In use: \(manager.selectionName)").font(.headline)
            if !none {
                Label(cloud.map { "Cloud · text goes to \($0.service.company)" } ?? "Runs on this Mac", systemImage: place.symbol)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .foregroundStyle(place.tint)
                    .background(place.tint.opacity(0.12), in: Capsule())
            }
            Spacer()
            if jump != nil { cloudButton }
        }
        .padding(.bottom, Space.xs)
    }

    private var cloudButton: some View {
        Button("Cloud Models", systemImage: "arrow.down") { jump?(.cloud) }
            .controlSize(.small)
            .help("Go to the cloud models, below the ones that run on this Mac")
    }
}

struct ModelRow: View {
    let model: CatalogModel
    var manager: ModelManager

    var body: some View {
        let advice = ModelCatalog.advice(for: model, memoryGB: ModelManager.memoryGB)
        let selected = manager.selection == "catalog:" + model.id
        let isDownloaded = manager.downloaded.contains(model.id)
        HStack(alignment: .top, spacing: Space.md) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.sm) {
                    Text(model.name).font(.headline)
                    if model.fromChina { LocalOriginBadge(about: "Qwen4 comes from Alibaba’s Qwen team in China. It runs entirely on this Mac from an open model file (Apache 2.0): your book’s text is never sent anywhere.") }
                    FitBadge(fit: advice.fit)
                    Spacer()
                    Text(model.sizeDescription).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text(model.blurb).font(.callout)
                Text(advice.note)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // How it did on this person's own books (Settings › Activity), once there's enough to go on.
                if let acc = ModelAccuracy.all(in: ActivityStore.shared.combined(allMacs: true).lifetime).first(where: { $0.model == model.name }), acc.reviewed >= 10 {
                    Label("On your books: \(Int((acc.rate * 100).rounded()))% of \(acc.reviewed.formatted()) checked guesses kept", systemImage: "chart.bar")
                        .font(.callout)
                        .foregroundStyle(Palette.accentText)
                }
                HStack(spacing: Space.lg) {
                    Meter(label: "Accuracy", value: model.quality)
                    Meter(label: "Speed", value: model.speed)
                    Spacer()
                    actions(selected: selected, isDownloaded: isDownloaded)
                }
                .padding(.top, 2)
            }
        }
        .padding(Space.md)
        .background(selected ? AnyShapeStyle(.tint.opacity(0.08)) : AnyShapeStyle(.quaternary.opacity(0.35)), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? AnyShapeStyle(.tint.opacity(0.5)) : AnyShapeStyle(.clear)))
    }

    @ViewBuilder
    private func actions(selected: Bool, isDownloaded: Bool) -> some View {
        switch manager.downloads[model.id] {
        case .downloading(let p, let bytes)?:
            HStack(spacing: Space.sm) {
                ProgressView(value: p).frame(width: 120)
                Text("\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) of \(model.sizeDescription)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button("Cancel") { manager.cancelDownload(model) }.controlSize(.small)
            }
        case .verifying?:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Checking the download…").font(.caption).foregroundStyle(.secondary)
            }
        case .failed(let message)?:
            HStack(spacing: Space.sm) {
                Text(message).font(.caption).foregroundStyle(.orange).lineLimit(2)
                Button("Download") { manager.download(model) }.controlSize(.small)
            }
        case nil:
            if isDownloaded {
                HStack(spacing: Space.sm) {
                    if !selected {
                        Button("Use This Model") { manager.selection = "catalog:" + model.id }.controlSize(.small)
                    }
                    Menu {
                        Button("Move to Trash", role: .destructive) { manager.delete(model) }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Remove the downloaded model")
                }
            } else {
                Button("Download") { manager.download(model) }
                    .controlSize(.small)
                    .help("Download \(model.sizeDescription) from Hugging Face")
            }
        }
    }
}

struct AppleModelRow: View {
    var manager: ModelManager

    var body: some View {
        let availability = AppleTextModel.availability
        let selected = manager.selection == "apple"
        HStack(alignment: .top, spacing: Space.md) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    Text("Apple On-Device Model").font(.headline)
                    Text("No download").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
                Text("Built into macOS with Apple Intelligence. Quick to start, but it reads shorter passages and gets more lines wrong than the downloaded models.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Meter(label: "Accuracy", value: 2)
                    Meter(label: "Speed", value: 4)
                    Spacer()
                    if availability.ok {
                        if !selected { Button("Use This Model") { manager.selection = "apple" }.controlSize(.small) }
                    } else {
                        Text(availability.why).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(Space.md)
        .background(selected ? AnyShapeStyle(.tint.opacity(0.08)) : AnyShapeStyle(.quaternary.opacity(0.35)), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct FitBadge: View {
    let fit: ModelAdvice.Fit
    var body: some View {
        let (symbol, tint): (String, Color) = switch fit {
        case .recommended: ("star.fill", .accentColor)
        case .good: ("checkmark", .green)
        case .tight: ("exclamationmark.triangle.fill", .orange)
        case .tooLarge: ("xmark.octagon.fill", Color(nsColor: .attention))
        }
        Label(fit.title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

struct Meter: View {
    let label: String
    let value: Int
    var body: some View {
        HStack(spacing: Space.xs) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { i in
                    Capsule().fill(i <= value ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary)).frame(width: 10, height: 4)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value) of 5")
    }
}

/// Picks the model for a job: Build Summaries asks every time, with the model chosen in
/// Settings › AI already picked so one click confirms it; Tag Speakers asks when no model
/// is ready; Book › Choose Model… just picks. Picking here changes it in Settings too.
struct ModelSheet: View {
    var job: ModelSheetJob = .tagSpeakers
    var done: (Bool) -> Void
    @State private var manager = ModelManager.shared

    private var jobName: String? {
        switch job {
        case .tagSpeakers, .tagSpeakersAgain: "Tag Speakers"
        case .summaries: "Build Summaries"
        case .choose: nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text(jobName.map { "Choose a Model for \($0)" } ?? "Choose a Model").font(.title2.weight(.semibold))
            Text("InnerVoice reads your book with the model you pick. The one in use is checked: keep it, or pick another (it changes in Settings › AI too). On-device models keep the book on this Mac; the one marked Best for this Mac balances accuracy and speed for your memory.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.sm) {
                Image(systemName: manager.isReady ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(manager.isReady ? Color.green : Color.orange)
                Text(manager.isReady ? "In use: \(manager.selectionName)" : "\(manager.selectionName) isn’t ready yet: download it, set it up, or pick another.")
                    .font(.callout.weight(.medium))
            }
            .accessibilityElement(children: .combine)
            ScrollingModelPicker(showsInUse: false, padding: Space.xs)
            .frame(minHeight: 360, maxHeight: 520)
            HStack {
                Spacer()
                if let jobName {
                    Button("Cancel") { done(false) }.keyboardShortcut(.cancelAction)
                    Button(jobName) { done(true) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .disabled(!manager.isReady)
                } else {
                    Button("Done") { done(false) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(Space.xl)
        .frame(width: 640)
        .noInitialFocus()
    }
}
