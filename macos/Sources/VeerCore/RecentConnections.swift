import Foundation

extension MihomoController {
    /// One connection as the core reports it: where it goes and how the core routed it.
    public struct Connection: Sendable, Equatable, Decodable {
        public struct Metadata: Sendable, Equatable, Decodable {
            public var network: String?
            public var host: String?
            public var destinationIP: String?
            public var destinationPort: String?
            public var process: String?
            /// The executable's full path as the kernel reports it; empty or missing when the core did
            /// not look the process up (`find-process-mode: off`, Global or Direct mode, its own traffic).
            public var processPath: String?

            public init(network: String? = nil, host: String? = nil, destinationIP: String? = nil, destinationPort: String? = nil, process: String? = nil,
                        processPath: String? = nil) {
                self.network = network
                self.host = host
                self.destinationIP = destinationIP
                self.destinationPort = destinationPort
                self.process = process
                self.processPath = processPath
            }
        }

        public let id: String
        public let metadata: Metadata
        /// The node first and the rule's policy last (`["JP-01", "日本出口"]`).
        public let chains: [String]
        /// The rule type as the core spells it (`RuleSet`, `DomainSuffix`, `Match`).
        public let rule: String
        public let rulePayload: String
        /// Bytes so far in each direction.
        public var upload: Int64 = 0
        public var download: Int64 = 0
        /// When the connection opened.
        public var start: Date?

        public init(id: String, metadata: Metadata, chains: [String], rule: String, rulePayload: String,
                    upload: Int64 = 0, download: Int64 = 0, start: Date? = nil) {
            self.id = id
            self.metadata = metadata
            self.chains = chains
            self.rule = rule
            self.rulePayload = rulePayload
            self.upload = upload
            self.download = download
            self.start = start
        }

        enum CodingKeys: String, CodingKey { case id, metadata, chains, rule, rulePayload, upload, download, start }

        /// The core writes times with fractional seconds and an offset (RFC 3339).
        static func date(_ text: String) -> Date? {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: text)
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            metadata = try container.decode(Metadata.self, forKey: .metadata)
            chains = try container.decodeIfPresent([String].self, forKey: .chains) ?? []
            rule = try container.decodeIfPresent(String.self, forKey: .rule) ?? ""
            rulePayload = try container.decodeIfPresent(String.self, forKey: .rulePayload) ?? ""
            upload = try container.decodeIfPresent(Int64.self, forKey: .upload) ?? 0
            download = try container.decodeIfPresent(Int64.self, forKey: .download) ?? 0
            start = try container.decodeIfPresent(String.self, forKey: .start).flatMap(Self.date)
        }
    }
}
