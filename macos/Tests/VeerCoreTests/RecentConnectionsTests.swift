import Foundation
import Testing
@testable import VeerCore

/// Reading the core's connections.
struct RecentConnectionsTests {
    /// `GET /connections` as Mihomo answers it (fields Veer does not read left in).
    static let body = """
    {"downloadTotal": 10, "uploadTotal": 5, "memory": 1, "connections": [
      {"id": "a", "metadata": {"network": "tcp", "type": "HTTP", "sourceIP": "127.0.0.1", "destinationIP": "198.18.0.7",
        "sourcePort": "50000", "destinationPort": "443", "host": "www.netflix.com", "dnsMode": "fake-ip",
        "process": "Safari", "processPath": "/Applications/Safari.app"},
       "upload": 1, "download": 2, "start": "2026-10-29T10:12:33.123456789+08:00",
       "chains": ["JP-01", "日本出口"], "rule": "RuleSet", "rulePayload": "netflix"},
      {"id": "b", "metadata": {"network": "udp", "type": "Tun", "destinationIP": "1.1.1.1", "destinationPort": "53", "host": ""},
       "chains": ["DIRECT"], "rule": "Match", "rulePayload": ""}
    ]}
    """

    @Test func connectionsAreReadFromTheController() async throws {
        let core = MihomoControllerTests.FakeCore()
        core.answers["GET /connections"] = (200, Self.body)
        let controller = MihomoController(base: URL(string: "http://127.0.0.1:9090")!, secret: "s", transport: core.transport)
        let connections = try await controller.connections()
        #expect(connections.count == 2)
        #expect(connections[0].metadata.host == "www.netflix.com")
        #expect(connections[0].chains == ["JP-01", "日本出口"])
        #expect(connections[1].rule == "Match")
        // A core with no open connections answers null.
        core.answers["GET /connections"] = (200, #"{"connections": null}"#)
        #expect(try await controller.connections().isEmpty)
    }
}
