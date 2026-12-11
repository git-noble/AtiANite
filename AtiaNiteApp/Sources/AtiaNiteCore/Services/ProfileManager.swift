import Foundation

public enum ProfileManagerError: Error, LocalizedError {
    case invalidDeepLink
    case emptySelection
    case invalidProfileFile(String)

    public var errorDescription: String? {
        switch self {
        case .invalidDeepLink:
            return "Invalid AtiaNite link."
        case .emptySelection:
            return "Profile contains no apps."
        case .invalidProfileFile(let detail):
            return "Could not read .atianite profile: \(detail)"
        }
    }
}

/// Handles `.atianite` JSON profiles (plus legacy `.ninitemac`) and `atianite://` (plus `ninitemac://`) deep links.
public struct ProfileManager: Sendable {
    public static let urlScheme = "atianite"
    public static let acceptedSchemes: Set<String> = ["atianite", "ninitemac"]
    public static let fileExtension = "atianite"

    private let profilesFileURL: URL

    public init(storageDirectory: URL? = nil) {
        let dir: URL
        if let custom = storageDirectory {
            dir = custom
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            dir = appSupport.appendingPathComponent("AtiaNite", isDirectory: true)
        }
        self.profilesFileURL = dir.appendingPathComponent("profiles.json")
    }

    // MARK: - Deep Link Parsing & Generation

    /// Parses links like `atianite://install?apps=google-chrome,raycast,vscode&autostart=1&name=Dev`
    public static func parseDeepLink(_ url: URL) throws -> DeepLinkRequest {
        guard let scheme = url.scheme?.lowercased(), acceptedSchemes.contains(scheme) else {
            throw ProfileManagerError.invalidDeepLink
        }

        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw ProfileManagerError.invalidDeepLink
        }

        let queryItems = components.queryItems ?? []
        let appsParam = queryItems.first(where: { $0.name == "apps" })?.value ?? ""
        let rawIds = appsParam
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { isSafeToken($0) }

        guard !rawIds.isEmpty else {
            throw ProfileManagerError.emptySelection
        }

        // Preserve order while deduplicating
        var uniqueIds: [String] = []
        var seen = Set<String>()
        for id in rawIds where !seen.contains(id) {
            seen.insert(id)
            uniqueIds.append(id)
        }

        let autostartVal = queryItems.first(where: { $0.name == "autostart" })?.value?.lowercased()
        let autostart = autostartVal == "1" || autostartVal == "true" || autostartVal == "yes"
        let profileName = queryItems.first(where: { $0.name == "name" })?.value

        return DeepLinkRequest(appIds: uniqueIds, autostart: autostart, profileName: profileName)
    }

    public static func buildDeepLink(appIds: [String], autostart: Bool = false, profileName: String? = nil) -> URL? {
        guard !appIds.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = "install"
        var items: [URLQueryItem] = [
            URLQueryItem(name: "apps", value: appIds.joined(separator: ","))
        ]
        if autostart {
            items.append(URLQueryItem(name: "autostart", value: "1"))
        }
        if let name = profileName, !name.isEmpty {
            items.append(URLQueryItem(name: "name", value: name))
        }
        components.queryItems = items
        return components.url
    }

    public static func isSafeToken(_ token: String) -> Bool {
        guard !token.isEmpty, token.count <= 96 else { return false }
        return token.allSatisfy { ch in
            (ch >= "a" && ch <= "z")
            || (ch >= "0" && ch <= "9")
            || ch == "-" || ch == "_" || ch == "@" || ch == "." || ch == "+"
        }
    }

    // MARK: - Profile File Import / Export

    public static func exportProfile(_ profile: AtiaNiteProfile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(profile)
    }

    public static func importProfile(from data: Data) throws -> AtiaNiteProfile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            var profile = try decoder.decode(AtiaNiteProfile.self, from: data)
            profile.appIds = profile.appIds
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { isSafeToken($0) }
            guard !profile.appIds.isEmpty else {
                throw ProfileManagerError.emptySelection
            }
            return profile
        } catch let error as ProfileManagerError {
            throw error
        } catch {
            throw ProfileManagerError.invalidProfileFile(error.localizedDescription)
        }
    }

    public static func importProfile(from url: URL) throws -> AtiaNiteProfile {
        let data = try Data(contentsOf: url)
        return try importProfile(from: data)
    }

    // MARK: - Saved User Profiles Persistence

    public func loadSavedProfiles() -> [AtiaNiteProfile] {
        guard let data = try? Data(contentsOf: profilesFileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([AtiaNiteProfile].self, from: data)) ?? []
    }

    public func saveProfiles(_ profiles: [AtiaNiteProfile]) throws {
        let dir = profilesFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(profiles)
        try data.write(to: profilesFileURL, options: .atomic)
    }
}
