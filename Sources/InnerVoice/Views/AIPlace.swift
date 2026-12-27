import InnerVoiceKit
import SwiftUI

/// Where an AI runs. Settings › AI, Settings › Voices and every engine menu are grouped by
/// this, so it's always plain which choices keep the book on the Mac.
enum AIPlace: String, CaseIterable, Identifiable {
    case mac, cloud

    var id: String { rawValue }
    var title: String { self == .mac ? "On This Mac" : "Cloud" }
    var symbol: String { self == .mac ? "lock.shield" : "cloud" }
    /// Green for a safe choice and orange for Cloud, as in `LocalOriginBadge` and `CloudBadge`.
    var tint: Color { self == .mac ? .green : .orange }

    func holds(_ engine: VoiceEngine) -> Bool { engine.isCloud == (self == .cloud) }
}

/// The heading of a Local or Cloud section, with what it means for the book.
struct AIPlaceHeader: View {
    var place: AIPlace
    var title: String?
    var detail: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Image(systemName: place.symbol).foregroundStyle(place.tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title ?? place.title).font(.title3.weight(.semibold)).foregroundStyle(.primary)
                Text(detail)
                    .font(.callout)
                    .fontWeight(.regular)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The voice engines of a menu under "On This Mac" and "Cloud". Cloud ones say so in their
/// own name too, because a closed menu shows only the name.
struct EngineMenuItems: View {
    var choices: [VoiceEngine]
    /// VoiceStudio is on but has no voices yet: named, so it doesn't seem to be missing.
    var studioNeedsSetUp = false

    var body: some View {
        ForEach(AIPlace.allCases) { place in
            let engines = choices.filter(place.holds)
            if !engines.isEmpty || (place == .mac && studioNeedsSetUp) {
                Section(place.title) {
                    ForEach(engines) { e in Text(e.isCloud ? "\(e.title) (Cloud)" : e.title).tag(e) }
                    if place == .mac, studioNeedsSetUp { Text("VoiceStudio (Not Set Up)").tag(VoiceEngine.voicestudio) }
                }
            }
        }
    }
}
