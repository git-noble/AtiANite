import Foundation

public enum CaskResolverError: Error, LocalizedError {
    case invalidToken(String)
    case networkFailure(String)
    case missingDownloadURL(String)
    case insecureDownloadURL(String)
    case decodingFailure(String)

    public var errorDescription: String? {
        switch self {
        case .invalidToken(let token):
            return "Invalid cask token: \(token)"
        case .networkFailure(let message):
            return "Failed to fetch live app metadata: \(message)"
        case .missingDownloadURL(let token):
            return "No direct macOS download URL found for \(token)."
        case .insecureDownloadURL(let url):
            return "Blocked non-HTTPS download URL for security: \(url)"
        case .decodingFailure(let detail):
            return "Could not parse cask metadata: \(detail)"
        }
    }
}

/// Resolves live official vendor download URLs, SHA-256 hashes, and version info directly from
/// Homebrew's public static JSON API (`formulae.brew.sh/api/cask`) — without requiring Homebrew
/// to be installed on the user's Mac.
public actor CaskResolver {
    public static let apiBaseURL = URL(string: "https://formulae.brew.sh/api/cask")!
    public static let fullIndexURL = URL(string: "https://formulae.brew.sh/api/cask.json")!

    private let session: URLSession
    private var metadataCache: [String: ResolvedCaskMetadata] = [:]
    private var searchIndexCache: [CaskSearchEntry]?
    private let cacheDirectory: URL

    public init(session: URLSession = .shared, cacheDirectory: URL? = nil) {
        self.session = session
        if let dir = cacheDirectory {
            self.cacheDirectory = dir
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.cacheDirectory = caches.appendingPathComponent("NiniteMac", isDirectory: true)
        }
    }

    public static var currentArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    /// Resolves live metadata for a single cask token (e.g., `google-chrome`, `raycast`).
    public func resolve(token: String, forceRefresh: Bool = false) async throws -> ResolvedCaskMetadata {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanToken.isEmpty, cleanToken.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "@" }) else {
            throw CaskResolverError.invalidToken(token)
        }

        if !forceRefresh, let cached = metadataCache[cleanToken] {
            return cached
        }

        let endpoint = Self.apiBaseURL.appendingPathComponent("\(cleanToken).json")
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 20
        request.setValue("NiniteMac/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw CaskResolverError.networkFailure(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw CaskResolverError.networkFailure("HTTP \(http.statusCode) for \(cleanToken)")
        }

        let resolved = try Self.parseCaskJSON(data: data, preferredArch: Self.currentArchitecture)
        metadataCache[cleanToken] = resolved
        return resolved
    }

    /// Fetches and caches the full 7,000+ macOS app catalog index for the "Search All Apps" tab.
    public func loadFullSearchIndex(forceRefresh: Bool = false) async throws -> [CaskSearchEntry] {
        if !forceRefresh, let cached = searchIndexCache {
            return cached
        }

        let diskCache = cacheDirectory.appendingPathComponent("cask_index.json")
        if !forceRefresh,
           let attrs = try? FileManager.default.attributesOfItem(atPath: diskCache.path),
           let modDate = attrs[.modificationDate] as? Date,
           Date().timeIntervalSince(modDate) < 60 * 60 * 12,
           let data = try? Data(contentsOf: diskCache),
           let decoded = try? JSONDecoder().decode([CaskSearchEntry].self, from: data) {
            searchIndexCache = decoded
            return decoded
        }

        var request = URLRequest(url: Self.fullIndexURL)
        request.timeoutInterval = 30
        request.setValue("NiniteMac/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw CaskResolverError.networkFailure("HTTP \(http.statusCode) fetching full cask index")
        }

        let entries = try Self.parseSearchIndexJSON(data: data)
        searchIndexCache = entries

        // Best-effort disk cache
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        if let encoded = try? JSONEncoder().encode(entries) {
            try? encoded.write(to: diskCache, options: .atomic)
        }

        return entries
    }

    // MARK: - Pure JSON Parsers (Unit-Testable Offline)

    public static func parseCaskJSON(data: Data, preferredArch: String = currentArchitecture) throws -> ResolvedCaskMetadata {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CaskResolverError.decodingFailure("Root JSON object is malformed")
        }

        guard let token = root["token"] as? String else {
            throw CaskResolverError.decodingFailure("Missing 'token' field")
        }

        let names = root["name"] as? [String] ?? []
        let displayName = names.first ?? token
        let homepage = root["homepage"] as? String
        let desc = root["desc"] as? String

        var version = (root["version"] as? String) ?? "latest"
        var urlString = root["url"] as? String
        var sha256 = root["sha256"] as? String
        var artifacts = root["artifacts"] as? [[String: Any]] ?? []

        // Apply architecture-specific overrides from Homebrew's `variations` dictionary
        // (e.g. `arm64_sequoia`, `arm64_sonoma`, `arm64_tahoe`, vs `sequoia`, `sonoma`)
        if let variations = root["variations"] as? [String: [String: Any]] {
            if let override = selectBestVariation(variations: variations, preferredArch: preferredArch) {
                if let v = override["version"] as? String { version = v }
                if let u = override["url"] as? String { urlString = u }
                if let s = override["sha256"] as? String { sha256 = s }
                if let a = override["artifacts"] as? [[String: Any]] { artifacts = a }
            }
        }

        guard let finalURLString = urlString, let downloadURL = URL(string: finalURLString) else {
            throw CaskResolverError.missingDownloadURL(token)
        }
        guard downloadURL.scheme?.lowercased() == "https" else {
            throw CaskResolverError.insecureDownloadURL(finalURLString)
        }

        let normalizedSha: String? = {
            guard let s = sha256?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !s.isEmpty,
                  s.lowercased() != "no_check" else {
                return nil
            }
            return s.lowercased()
        }()

        let (kind, appName, pkgName) = extractArtifactInfo(from: artifacts, url: downloadURL)

        return ResolvedCaskMetadata(
            token: token,
            displayName: displayName,
            version: version,
            downloadURL: downloadURL,
            sha256: normalizedSha,
            artifactKind: kind,
            expectedAppName: appName,
            expectedPkgName: pkgName,
            homepage: homepage,
            descriptionText: desc,
            architecture: preferredArch
        )
    }

    public static func parseSearchIndexJSON(data: Data) throws -> [CaskSearchEntry] {
        guard let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw CaskResolverError.decodingFailure("Expected JSON array for full cask index")
        }

        var results: [CaskSearchEntry] = []
        results.reserveCapacity(items.count)

        for item in items {
            guard let token = item["token"] as? String else { continue }
            let names = item["name"] as? [String] ?? []
            let name = names.first ?? token
            let desc = (item["desc"] as? String) ?? ""
            let version = (item["version"] as? String) ?? "latest"
            let homepage = item["homepage"] as? String
            results.append(CaskSearchEntry(token: token, name: name, desc: desc, version: version, homepage: homepage))
        }

        return results
    }

    private static func selectBestVariation(
        variations: [String: [String: Any]],
        preferredArch: String
    ) -> [String: Any]? {
        let isArm = preferredArch == "arm64"
        // Ordered from newest macOS releases down to older ones
        let armCandidates = [
            "arm64_tahoe", "arm64_sequoia", "arm64_sonoma", "arm64_ventura", "arm64_monterey"
        ]
        let intelCandidates = [
            "tahoe", "sequoia", "sonoma", "ventura", "monterey"
        ]
        let ordered = isArm ? armCandidates : intelCandidates

        for key in ordered {
            if let match = variations[key] {
                return match
            }
        }
        // Fallback: any variation matching our architecture prefix
        for (key, value) in variations {
            if isArm && key.hasPrefix("arm64_") {
                return value
            }
            if !isArm && !key.hasPrefix("arm64_") && !key.contains("linux") {
                return value
            }
        }
        return nil
    }

    private static func extractArtifactInfo(
        from artifacts: [[String: Any]],
        url: URL
    ) -> (InstallArtifactKind, String?, String?) {
        var foundApp: String?
        var foundPkg: String?

        for artifact in artifacts {
            if let appList = artifact["app"] as? [Any] {
                for entry in appList {
                    if let appString = entry as? String {
                        foundApp = appString
                        break
                    } else if let nested = entry as? [Any], let appString = nested.first as? String {
                        foundApp = appString
                        break
                    }
                }
            }
            if let pkgList = artifact["pkg"] as? [Any] {
                for entry in pkgList {
                    if let pkgString = entry as? String {
                        foundPkg = pkgString
                        break
                    }
                }
            }
        }

        if let app = foundApp {
            return (.appBundle, app, foundPkg)
        }
        if let pkg = foundPkg {
            return (.pkgInstaller, nil, pkg)
        }
        if url.pathExtension.lowercased() == "pkg" {
            return (.pkgInstaller, nil, url.lastPathComponent)
        }
        return (.appBundle, nil, nil)
    }
}
