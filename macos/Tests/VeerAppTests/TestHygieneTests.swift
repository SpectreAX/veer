import Foundation
import Testing
@testable import VeerApp
import VeerProxy
import VeerTestSupport

/// Test and snapshot stores leave nothing behind once removed.
@MainActor struct TestHygieneTests {
    @Test func anAgentThatDoesNotPersistWritesNoConversation() async throws {
        let proxy = SnapshotRunner.sample()
        defer { TestFiles.remove(proxy.paths.root) }
        let agent = AgentStore(proxy: proxy, persist: false)
        agent.newThread()
        #expect(agent.sessions.count == 1)
        // A save is queued on the main queue, then written on its own queue.
        try await Task.sleep(for: .milliseconds(600))
        #expect(!FileManager.default.fileExists(atPath: proxy.paths.threads.path))
    }

    @Test func aTestStoreKeepsItsSettingsInItsOwnFolder() throws {
        let store = SnapshotRunner.sample()
        let name = store.paths.root.lastPathComponent
        store.collapsedGroups = ["A"]
        TestFiles.defaults(in: store.paths.root, "agent").set(true, forKey: "useAI")
        // Settings written in this process are on disk only once cfprefsd flushes them.
        CFPreferencesAppSynchronize(store.paths.root.appendingPathComponent("defaults").path as CFString)
        #expect(FileManager.default.fileExists(atPath: store.paths.root.appending(path: "defaults.plist").path))
        let preferences = URL.libraryDirectory.appending(path: "Preferences")
        #expect(!FileManager.default.fileExists(atPath: preferences.appending(path: "\(name).plist").path))
        TestFiles.remove(store.paths.root)
        #expect(!FileManager.default.fileExists(atPath: store.paths.root.path))
    }

    @Test func onlyAVeerFolderDirectlyInTheTemporaryDirectoryIsRemoved() throws {
        let other = FileManager.default.temporaryDirectory.appending(path: "other-\(UUID().uuidString)")
        let nested = other.appending(path: "veer-nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: other) }
        TestFiles.remove(other)
        TestFiles.remove(nested)
        #expect(FileManager.default.fileExists(atPath: nested.path))
    }
}
