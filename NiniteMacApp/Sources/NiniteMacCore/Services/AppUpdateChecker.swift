import Foundation

public struct AppReleaseInfo: Equatable, Sendable {
    public let currentVersion: String
    public let latestVersion: String
    public let releaseURL: URL
    public let releaseNotes: String?
    public let isUpdateAvailable: Bool

    public init(
        currentVersion: String,
        latestVersion: String,
        releaseURL: URL,
        releaseNotes: String?,
        isUpdateAvailable: Bool
    ) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.releaseURL = releaseURL
        self.releaseNotes = releaseNotes
        self.isUpdateAvailable = isUpdateAvailable
    }
}

public enum AppUpdateCheckError: Error, LocalizedError {
    case noReleasesPublished
    case networkFailure(String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .noReleasesPublished:
            return "No GitHub releases have been published yet for git-noble/NiniteMac."
        case .networkFailure(let detail):
            return "Could not reach GitHub Releases: \(detail)"
        case .invalidResponse:
            return "Unexpected response from GitHub Releases API."
        }
    }
}

/// Checks GitHub Releases (`git-noble/NiniteMac`) for newer versions of NiniteMac itself.
public struct AppUpdateChecker: Sendable {
    public static let defaultRepo = "git-noble/NiniteMac"
    public static let defaultReleasesPage = URL(string: "https://github.com/git-noble/NiniteMac/releases")!

    private let repo: String
    private let session: URLSession

    public init(repo: String = defaultRepo, session: URLSession = .shared) {
        self.repo = repo
        self.session = session
    }

    public static var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    public func checkForUpdate(currentVersion: String = currentAppVersion) async throws -> AppReleaseInfo {
        guard let apiURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw AppUpdateCheckError.invalidResponse
        }
        var request = URLRequest(url: apiURL)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NiniteMac/\(currentVersion) (macOS)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AppUpdateCheckError.networkFailure(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse {
            if http.statusCode == 404 {
                throw AppUpdateCheckError.noReleasesPublished
            }
            guard (200...299).contains(http.statusCode) else {
                throw AppUpdateCheckError.networkFailure("HTTP \(http.statusCode)")
            }
        }

        return try Self.parseReleaseJSON(data: data, currentVersion: currentVersion)
    }

    public static func parseReleaseJSON(data: Data, currentVersion: String) throws -> AppReleaseInfo {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = obj["tag_name"] as? String,
              let htmlURLString = obj["html_url"] as? String,
              let releaseURL = URL(string: htmlURLString) else {
            throw AppUpdateCheckError.invalidResponse
        }

        let cleanLatest = VersionComparator.normalize(tagName)
        let cleanCurrent = VersionComparator.normalize(currentVersion)
        let newer = VersionComparator.isNewer(latest: cleanLatest, than: cleanCurrent)
        let notes = obj["body"] as? String

        return AppReleaseInfo(
            currentVersion: cleanCurrent,
            latestVersion: cleanLatest,
            releaseURL: releaseURL,
            releaseNotes: notes,
            isUpdateAvailable: newer
        )
    }
}
