import Foundation

/// The parts of an extension's `manifest.json` that say which requests it answers (Stremio protocol).
public struct AddonManifest: Decodable, Equatable, Sendable {
    public struct Resource: Decodable, Equatable, Sendable {
        public let name: String
        public let types: [String]?
        public let idPrefixes: [String]?

        public init(name: String, types: [String]? = nil, idPrefixes: [String]? = nil) {
            self.name = name
            self.types = types
            self.idPrefixes = idPrefixes
        }

        /// A resource is either a bare name or an object with its own types and id prefixes.
        public init(from decoder: Decoder) throws {
            if let name = try? decoder.singleValueContainer().decode(String.self) {
                self.init(name: name)
                return
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(name: try container.decode(String.self, forKey: .name),
                      types: try container.decodeIfPresent([String].self, forKey: .types),
                      idPrefixes: try container.decodeIfPresent([String].self, forKey: .idPrefixes))
        }

        private enum CodingKeys: String, CodingKey { case name, types, idPrefixes }
    }

    public let resources: [Resource]
    public let types: [String]?
    public let idPrefixes: [String]?

    public init(resources: [Resource], types: [String]? = nil, idPrefixes: [String]? = nil) {
        self.resources = resources
        self.types = types
        self.idPrefixes = idPrefixes
    }

    /// Whether asking this extension for `resource` of this title can return anything. A resource's own types and
    /// prefixes override the manifest's; a missing list means any.
    public func serves(_ resource: String, type: String, id: String) -> Bool {
        guard let entry = resources.first(where: { $0.name == resource }) else { return false }
        let types = entry.types ?? self.types
        let prefixes = entry.idPrefixes ?? idPrefixes
        if let types, !types.contains(type) { return false }
        if let prefixes, !prefixes.isEmpty, !prefixes.contains(where: id.hasPrefix) { return false }
        return true
    }
}
