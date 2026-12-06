import AppKit

extension SelfTest {
    /// Settings scrolls AND drags bigger or smaller (user's rule): a new size must stick.
    @MainActor
    static func settingsWindowResizes() async {
        let saved = UserDefaults.standard.string(forKey: "settings.contentSize")
        defer { UserDefaults.standard.set(saved, forKey: "settings.contentSize") }
        for tab in [SettingsTab.voices, .general] {
            SettingsWindow.shared.show(tab: tab)
            try? await Task.sleep(for: .milliseconds(400))
            guard let window = SettingsWindow.shared.window else { check("Settings window opens", false); return }
            let before = window.frame
            var target = before
            target.size = NSSize(width: before.width + 120, height: max(400, before.height - 200))
            target.origin.y = before.maxY - target.height
            window.setFrame(target, display: true)
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(300))
            let after = window.frame
            check("Settings \(tab.title) pane resizes", abs(after.width - target.width) < 2 && abs(after.height - target.height) < 2,
                  "asked \(target.size), got \(after.size), was \(before.size), mask \(window.styleMask.contains(.resizable)), min \(window.minSize) max \(window.maxSize)")
            window.setFrame(before, display: false)
        }
        SettingsWindow.shared.window?.close()
    }
}
