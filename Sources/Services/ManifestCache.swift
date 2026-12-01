import Foundation

/// Each extension's manifest, read once per launch so stream lookups only ask the extensions that can answer.
actor ManifestCache {
    static let shared = ManifestCache()

    private var manifests: [String: AddonManifest] = [:]
    private var pending: [String: Task<AddonManifest?, Never>] = [:]

    /// Nil when it cannot be read: the caller then asks the extension anyway rather than lose its sources.
    func manifest(for base: String, session: URLSession) async -> AddonManifest? {
        if let known = manifests[base] { return known }
        if let task = pending[base] { return await task.value }
        let task = Task { () -> AddonManifest? in
            guard let url = URL(string: "\(base)/manifest.json") else { return nil }
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else { return nil }
            return try? JSONDecoder().decode(AddonManifest.self, from: data)
        }
        pending[base] = task
        let manifest = await task.value
        pending[base] = nil
        // Failures are not kept: the next lookup tries again.
        if let manifest { manifests[base] = manifest }
        return manifest
    }
}
