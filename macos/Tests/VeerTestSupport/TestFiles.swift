import Foundation

/// What a test store leaves on disk: one folder in the temporary directory, holding its settings too.
public enum TestFiles {
    /// A settings suite kept as a file in `root`, so it goes when the folder goes. A suite named by a
    /// bare name lives in ~/Library/Preferences, and cfprefsd writes it back there when the test
    /// process quits, even after it was removed and its file deleted.
    public static func defaults(in root: URL, _ name: String = "defaults") -> UserDefaults {
        UserDefaults(suiteName: root.appendingPathComponent(name).path)!
    }

    /// Removes `root`. Only a `veer-` folder directly in the temporary directory qualifies, so this
    /// never reaches the app's own data.
    public static func remove(_ root: URL) {
        let temporary = FileManager.default.temporaryDirectory.standardizedFileURL.path
        guard root.deletingLastPathComponent().standardizedFileURL.path == temporary, root.lastPathComponent.hasPrefix("veer-") else { return }
        // Settings still held in memory are written when the process quits, and cfprefsd makes the
        // folder again to hold them. Writing them now lets the folder go for good.
        for name in ["defaults", "agent"] {
            CFPreferencesAppSynchronize(root.appendingPathComponent(name).path as CFString)
        }
        try? FileManager.default.removeItem(at: root)
    }
}
