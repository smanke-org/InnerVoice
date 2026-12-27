import InnerVoiceKit
import SwiftUI

/// The orange warning shown before Tag Speakers or Build Summaries while a cloud model is
/// chosen: whose computers the book goes to, and the way to another model.
struct CloudTextWarning: View {
    let service: CloudTextService
    let model: String

    var body: some View {
        HStack(alignment: .center, spacing: Space.md) {
            Image(systemName: "exclamationmark.icloud.fill")
                .font(.title)
                .foregroundStyle(.orange)
                .accessibilityLabel("Warning")
            VStack(alignment: .leading, spacing: 2) {
                Text(TextPrivacy.cloudTitle(service)).font(.headline).lineLimit(2)
                Text(TextPrivacy.cloudDetail(service, model: model)).font(.callout).lineLimit(4)
            }
            // The line limits matter: without them the window measures this at no width, finds it
            // endlessly tall, and pushes every page out of view.
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.md)
            Button("Choose AI Model…") { SettingsWindow.shared.show(tab: .ai) }
                .help("Open Settings › AI to pick a model on this Mac or another cloud model")
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .background(.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.orange, lineWidth: 1.5) }
        .accessibilityElement(children: .contain)
    }
}
