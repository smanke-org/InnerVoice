import AppKit
import InnerVoiceKit
import SwiftUI

/// VoiceStudio in Settings › Voices: one switch for the whole feature (off by default), and
/// while it's on, its status and Set Up…
struct VoiceStudioRow: View {
    @State private var showSetup = false
    private var studio: VoiceStudioVoices { .shared }

    var body: some View {
        LabeledContent {
            HStack(spacing: Space.sm) {
                if studio.isEnabled {
                    Button("Set Up…") { showSetup = true }
                        .controlSize(studio.isSetUp ? .small : .regular)
                        .help("Connect to VoiceStudio and choose which of its voices to use")
                }
                Toggle("Use VoiceStudio voices", isOn: Binding(
                    get: { studio.isEnabled },
                    set: { on in
                        studio.setEnabled(on)
                        if on, !studio.isSetUp { showSetup = true }
                    }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .help(studio.isEnabled ? "Turn off every VoiceStudio feature in InnerVoice" : "Turn on voices from the VoiceStudio app")
            }
        } label: {
            HStack(spacing: Space.xs) {
                Text("VoiceStudio").fixedSize()
                BetaBadge()
                if studio.isSetUp { VoiceStudioSpeedBadges() }
            }
            if studio.needsSetUp {
                Text("Not set up yet, so it has no voices to choose. Click Set Up…").foregroundStyle(.orange)
            }
            Text(studio.isEnabled
                 ? "Voices from VoiceStudio, a free app you install separately. It runs on this Mac: the text it speaks never leaves the Mac. InnerVoice uses only its voices you’re allowed to sell audiobooks with."
                 : "Off. Turn on to use voices from VoiceStudio, a separate free app that runs speech models on this Mac, including very fast ones.")
        }
        .sheet(isPresented: $showSetup) { VoiceStudioSetupSheet(isPresented: $showSetup) }
        // VoiceStudio may have been set up, or opened, since the last look.
        .task { if studio.needsSetUp { await studio.refresh() } }
    }
}

struct BetaBadge: View {
    var body: some View {
        Text("Beta")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(.purple)
            .background(.purple.opacity(0.12), in: Capsule())
            .fixedSize()
            .help("New: works, but may change")
    }
}

/// "⚡ 16× faster than real time": how fast a model speaks on this Mac. Fast ones are
/// highlighted, because speed is the point of them.
struct SpeedBadge: View {
    var speed: Double
    var measured = false

    var body: some View {
        let fast = VoiceStudioTTS.isFast(speed)
        Label(VoiceStudioTTS.speedLabel(speed), systemImage: fast ? "bolt.fill" : "tortoise")
            .font(.caption2.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(fast ? Color.green : .secondary)
            .background((fast ? Color.green : .secondary).opacity(0.12), in: Capsule())
            .fixedSize()
            .help((measured ? "Measured on this Mac. " : "Typical on Apple silicon; measured on this Mac once it has spoken a few lines. ")
                  + "An hour of audio takes about \(VoiceStudioTTS.durationText(3600 / max(speed, 0.05))) to make.")
    }
}

/// The badges of the models VoiceStudio has ready (or all allowed ones before setup).
struct VoiceStudioSpeedBadges: View {
    private var studio: VoiceStudioVoices { .shared }
    var body: some View {
        let ready = VoiceStudioTTS.allowed.filter { studio.readyModels.contains($0.repo) }
        HStack(spacing: Space.xs) {
            ForEach(ready.isEmpty ? VoiceStudioTTS.allowed : ready) { m in
                HStack(spacing: 2) {
                    Text(m.name).font(.caption2).foregroundStyle(.secondary).fixedSize()
                    SpeedBadge(speed: studio.speed(for: m), measured: studio.isMeasured(m))
                }
            }
        }
    }
}

extension VoiceStudioVoices {
    /// The engine list's line about VoiceStudio.
    var engineSummary: String {
        let parts = VoiceStudioTTS.allowed.filter { readyModels.contains($0.repo) }.map { m in
            "\(m.name), \(VoiceStudioTTS.speedLabel(speed(for: m)).lowercased())"
        }
        return "Voices from the VoiceStudio app on this Mac" + (parts.isEmpty ? "." : ": " + parts.joined(separator: "; ") + ".")
    }
}

struct VoiceStudioSetupSheet: View {
    @Binding var isPresented: Bool
    @State private var wanted: Set<String> = [VoiceStudioTTS.kokoro.repo]
    @State private var working = false
    @State private var opening = false
    @State private var progress: String?
    @State private var error: String?
    private var studio: VoiceStudioVoices { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(spacing: Space.sm) {
                Text("Set Up VoiceStudio").font(.title2.weight(.semibold))
                BetaBadge()
            }
            Text("VoiceStudio is a free app, separate from InnerVoice, that runs speech models on this Mac. InnerVoice asks it to speak each line; the text goes only to VoiceStudio on this Mac, never to the internet.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            stepOne
            stepTwo
            licenseNote
            HStack {
                HelpButton(topic: .voices)
                Button("Turn Off VoiceStudio") {
                    studio.setEnabled(false)
                    isPresented = false
                }
                .help("Turn off every VoiceStudio feature in InnerVoice. VoiceStudio itself stays installed.")
                Spacer()
                Button("Done") { isPresented = false }
                    .keyboardShortcut(.defaultAction)
                    .disabled(working)
            }
        }
        .padding(Space.xl)
        .frame(width: 600)
        .fixedSize(horizontal: false, vertical: true)
        .noInitialFocus()
        .task { await studio.refresh() }
    }

    // MARK: 1. VoiceStudio running

    private var stepOne: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("1. Install and open VoiceStudio").font(.headline)
            HStack(spacing: Space.sm) {
                switch studio.status {
                case .unknown, .checking:
                    ProgressView().controlSize(.small)
                    Text("Looking for VoiceStudio…").foregroundStyle(.secondary)
                case .notRunning:
                    Label(studio.isInstalledOnMac ? "VoiceStudio isn’t open." : "VoiceStudio isn’t installed.",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                case .running(let version, _):
                    Label("VoiceStudio \(version) is running", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
            .font(.callout)
            if isRunning, studio.usesWrongFolder {
                Label("VoiceStudio can’t see its models, because an earlier version of InnerVoice opened it with the wrong folder. Your models are safe. Reopen VoiceStudio to fix it.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Button(opening ? "Reopening…" : "Reopen VoiceStudio") {
                    opening = true
                    Task { await studio.reopenApp(); opening = false }
                }
                .disabled(opening || working)
                .help("Quits VoiceStudio and opens it again")
            }
            if studio.status == .notRunning {
                HStack {
                    if studio.isInstalledOnMac {
                        Button(opening ? "Opening…" : "Open VoiceStudio") {
                            opening = true
                            Task { await studio.openApp(); opening = false }
                        }
                    } else {
                        Button("Download VoiceStudio") { NSWorkspace.shared.open(VoiceStudioTTS.downloadPage) }
                            .help("Opens VoiceStudio’s download page. Choose the Mac “arm64” DMG, then drag VoiceStudio to Applications.")
                    }
                    Button("Check Again") { Task { await studio.refresh() } }
                }
                Text(studio.isInstalledOnMac
                     ? "VoiceStudio takes a few seconds to start. Keep it open while InnerVoice speaks with its voices."
                     : "On the download page, choose the DMG that ends in “mac-arm64”, open it and drag VoiceStudio to Applications. Then click Check Again.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 2. Models

    private var stepTwo: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("2. Choose voices").font(.headline)
            ForEach(VoiceStudioTTS.allowed) { modelRow($0) }
            HStack(spacing: Space.sm) {
                Button("Download and Set Up") { setUp() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!isRunning || studio.usesWrongFolder || working || toInstall.isEmpty)
                if working { ProgressView().controlSize(.small) }
                if let progress { Text(progress).font(.callout).foregroundStyle(.secondary) }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func modelRow(_ m: VoiceStudioTTS.Model) -> some View {
        let ready = studio.readyModels.contains(m.repo)
        let count = m == VoiceStudioTTS.kokoro ? VoiceStudioTTS.kokoroVoices.count : VoiceStudioTTS.voxcpmVoices.count
        let what = m == VoiceStudioTTS.kokoro
            ? "\(count) American and British voices. Can’t act out tones."
            : "\(count) voices designed from descriptions, acted in each tone. Slow: a long book takes hours."
        return HStack(alignment: .top, spacing: Space.sm) {
            if ready {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).frame(width: 16)
            } else {
                Toggle("", isOn: Binding(get: { wanted.contains(m.repo) }, set: { if $0 { wanted.insert(m.repo) } else { wanted.remove(m.repo) } }))
                    .toggleStyle(.checkbox).labelsHidden()
                    .disabled(working)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.xs) {
                    Text(m.name).fontWeight(.medium)
                    SpeedBadge(speed: studio.speed(for: m), measured: studio.isMeasured(m))
                    if VoiceStudioTTS.isFast(studio.speed(for: m)) { FastestTag() }
                    if m.chineseOrigin { ChinaOriginBadge(model: m) }
                }
                Text(what + " " + (ready ? "Ready." : "\(VoiceStudioVoices.sizeText(m.downloadGB)) download.") + " License: \(m.license).")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var licenseNote: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label("Audio you can sell", systemImage: "checkmark.seal").font(.callout.weight(.semibold))
            Text("InnerVoice uses only VoiceStudio models whose licenses allow selling the audio you make with them. VoiceStudio’s own default voice model is for non-commercial use only, so InnerVoice never uses it: it chooses the model in VoiceStudio before speaking and stops if VoiceStudio is set to anything else. VoiceStudio also adds an inaudible watermark that marks the audio as AI-made.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Link("VoiceStudio’s License", destination: VoiceStudioTTS.licensePage).font(.caption)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private var isRunning: Bool { if case .running = studio.status { true } else { false } }

    private var toInstall: [VoiceStudioTTS.Model] {
        VoiceStudioTTS.allowed.filter { wanted.contains($0.repo) && !studio.readyModels.contains($0.repo) }
    }

    private func setUp() {
        working = true
        error = nil
        let models = toInstall
        Task {
            defer { working = false }
            do {
                for m in models {
                    try await studio.install(m) { progress = $0 }
                }
                progress = "Done."
                if EngineSwitches.shared.defaultEngine == .apple { EngineSwitches.shared.setDefault(.voicestudio) }
            } catch {
                progress = nil
                self.error = error.localizedDescription
            }
        }
    }
}

struct FastestTag: View {
    var body: some View {
        Text("Fastest")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(.white)
            .background(.green, in: Capsule())
            .fixedSize()
    }
}

/// Like `LocalOriginBadge`, for a VoiceStudio model developed in China (VoxCPM2).
struct ChinaOriginBadge: View {
    var model: VoiceStudioTTS.Model
    var body: some View {
        Label(LocalOriginBadge.text, systemImage: "lock.shield")
            .font(.caption2.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(.green)
            .background(.green.opacity(0.12), in: Capsule())
            .fixedSize()
            .help("\(model.name) comes from \(model.developer). It runs inside VoiceStudio on this Mac from open model files (\(model.license)): your book’s text and the audio never leave the Mac. The only network use is the one-time model download from Hugging Face.")
    }
}
