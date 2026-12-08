import Foundation
import Testing
@testable import VeerApp
import VeerCore
import VeerProxy
import VeerTestSupport

/// The Agent checks drafts with the GEO data of the core it runs: its own store's folder.
@MainActor struct AgentGeodataTests {
    @Test func theAgentsValidatorUsesItsStoresCoreFolder() throws {
        let proxy = SnapshotRunner.sample()
        defer { TestFiles.remove(proxy.paths.root) }
        let agent = AgentStore(proxy: proxy, persist: false)
        let validator = try #require(agent.engine.validator as? MihomoValidator)
        #expect(validator.geodata == proxy.paths.core)
    }
}
