import Foundation

// MARK: - Curated Catalog Models

public struct CatalogManifest: Codable, Sendable {
    public let schemaVersion: Int
    public let catalogVersion: String
    public let generatedBy: String
    public let categories: [AppCategory]
    public let presets: [MachinePreset]
    public let apps: [CatalogApp]

    public init(
        schemaVersion: Int,
        catalogVersion: String,
        generatedBy: String,
        categories: [AppCategory],
        presets: [MachinePreset],
        apps: [CatalogApp]
    ) {
        self.schemaVersion = schemaVersion
        self.catalogVersion = catalogVersion
        self.generatedBy = generatedBy
        self.categories = categories
        self.presets = presets
        self.apps = apps
    }
}

public struct AppCategory: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let icon: String
    public let accentHex: String

    public init(id: String, name: String, icon: String, accentHex: String) {
        self.id = id
        self.name = name
        self.icon = icon
        self.accentHex = accentHex
    }
}

public struct MachinePreset: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let icon: String
    public let appIds: [String]
}

public struct CatalogApp: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let category: String
    public let summary: String
    public let caskToken: String
    public let bundleId: String?
    public let appName: String?
    public let homepage: String?
    public let iconSymbol: String
    public let requiresAdmin: Bool
    public let featured: Bool

    public init(
        id: String,
        name: String,
        category: String,
        summary: String,
        caskToken: String,
        bundleId: String? = nil,
        appName: String? = nil,
        homepage: String? = nil,
        iconSymbol: String = "app.badge.fill",
        requiresAdmin: Bool = false,
        featured: Bool = false
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.summary = summary
        self.caskToken = caskToken
        self.bundleId = bundleId
        self.appName = appName
        self.homepage = homepage
        self.iconSymbol = iconSymbol
        self.requiresAdmin = requiresAdmin
        self.featured = featured
    }
}

// MARK: - Profile & Deep Link Models

public struct AtiaNiteProfile: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var description: String
    public var createdAt: Date
    public var appIds: [String]

    public init(
        id: String = UUID().uuidString,
        name: String,
        description: String = "",
        createdAt: Date = Date(),
        appIds: [String]
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.createdAt = createdAt
        self.appIds = appIds
    }
}

public struct DeepLinkRequest: Equatable, Sendable {
    public let appIds: [String]
    public let autostart: Bool
    public let profileName: String?

    public init(appIds: [String], autostart: Bool = false, profileName: String? = nil) {
        self.appIds = appIds
        self.autostart = autostart
        self.profileName = profileName
    }
}

// MARK: - Installed App & Version Status Models

public struct InstalledAppInfo: Identifiable, Hashable, Sendable {
    public var id: String { bundleId ?? path.path }
    public let name: String
    public let bundleId: String?
    public let version: String
    public let buildVersion: String?
    public let path: URL
    public let isRunning: Bool
    public let matchedCatalogId: String?

    public init(
        name: String,
        bundleId: String?,
        version: String,
        buildVersion: String?,
        path: URL,
        isRunning: Bool,
        matchedCatalogId: String? = nil
    ) {
        self.name = name
        self.bundleId = bundleId
        self.version = version
        self.buildVersion = buildVersion
        self.path = path
        self.isRunning = isRunning
        self.matchedCatalogId = matchedCatalogId
    }
}

public enum AppInstallStatus: Equatable, Sendable {
    case notInstalled
    case installed(version: String)
    case upToDate(version: String)
    case updateAvailable(installed: String, latest: String)
}

// MARK: - Homebrew Cask Metadata Models (No Homebrew Installation Required)

public enum InstallArtifactKind: String, Codable, Sendable {
    case appBundle
    case pkgInstaller
    case unknown
}

public struct ResolvedCaskMetadata: Codable, Hashable, Sendable {
    public let token: String
    public let displayName: String
    public let version: String
    public let downloadURL: URL
    public let sha256: String?
    public let artifactKind: InstallArtifactKind
    public let expectedAppName: String?
    public let expectedPkgName: String?
    public let homepage: String?
    public let descriptionText: String?
    public let architecture: String

    public init(
        token: String,
        displayName: String,
        version: String,
        downloadURL: URL,
        sha256: String?,
        artifactKind: InstallArtifactKind,
        expectedAppName: String? = nil,
        expectedPkgName: String? = nil,
        homepage: String? = nil,
        descriptionText: String? = nil,
        architecture: String = "arm64"
    ) {
        self.token = token
        self.displayName = displayName
        self.version = version
        self.downloadURL = downloadURL
        self.sha256 = sha256
        self.artifactKind = artifactKind
        self.expectedAppName = expectedAppName
        self.expectedPkgName = expectedPkgName
        self.homepage = homepage
        self.descriptionText = descriptionText
        self.architecture = architecture
    }
}

public struct CaskSearchEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: String { token }
    public let token: String
    public let name: String
    public let desc: String
    public let version: String
    public let homepage: String?

    public func toCatalogApp() -> CatalogApp {
        CatalogApp(
            id: token,
            name: name,
            category: "community",
            summary: desc.isEmpty ? "Community cask via official vendor URL" : desc,
            caskToken: token,
            bundleId: nil,
            appName: nil,
            homepage: homepage,
            iconSymbol: "shippingbox.fill",
            requiresAdmin: false,
            featured: false
        )
    }
}

// MARK: - Post-Install Verification & Log Inspection Models

public enum InstallDestination: String, CaseIterable, Identifiable, Sendable {
    case systemApplications = "/Applications"
    case userApplications = "~/Applications"

    public var id: String { rawValue }

    public var resolvedURL: URL {
        switch self {
        case .systemApplications:
            return URL(fileURLWithPath: "/Applications", isDirectory: true)
        case .userApplications:
            return FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications", isDirectory: true)
        }
    }

    public var displayName: String {
        switch self {
        case .systemApplications: return "/Applications (All Users)"
        case .userApplications: return "~/Applications (Current User)"
        }
    }

    /// Checks whether the current macOS user has write permission to `/Applications`.
    public static var canWriteSystemApplications: Bool {
        FileManager.default.isWritableFile(atPath: "/Applications")
    }
}

public enum InstallBatchMode: String, Sendable {
    case smartSync        // Skip up-to-date apps, update outdated, install missing
    case forceReinstall   // Replace .app even if same version is present
    case cleanReinstall   // Trash .app + ~/Library leftovers first, then install fresh
}

public struct PostInstallVerification: Equatable, Sendable {
    public let installedPath: URL?
    public let bundleVersion: String?
    public let bundleSizeBytes: Int64?
    public let teamIdentifier: String?
    public let isStubBootstrapper: Bool
    public let stubReason: String?
    public let logFilePath: URL?
    public let summaryNote: String

    public init(
        installedPath: URL? = nil,
        bundleVersion: String? = nil,
        bundleSizeBytes: Int64? = nil,
        teamIdentifier: String? = nil,
        isStubBootstrapper: Bool = false,
        stubReason: String? = nil,
        logFilePath: URL? = nil,
        summaryNote: String
    ) {
        self.installedPath = installedPath
        self.bundleVersion = bundleVersion
        self.bundleSizeBytes = bundleSizeBytes
        self.teamIdentifier = teamIdentifier
        self.isStubBootstrapper = isStubBootstrapper
        self.stubReason = stubReason
        self.logFilePath = logFilePath
        self.summaryNote = summaryNote
    }
}

public struct AppLogSnapshot: Identifiable, Sendable {
    public let id = UUID()
    public let title: String
    public let path: URL
    public let modifiedAt: Date?
    public let content: String

    public init(title: String, path: URL, modifiedAt: Date?, content: String) {
        self.title = title
        self.path = path
        self.modifiedAt = modifiedAt
        self.content = content
    }
}

// MARK: - Install Execution Models

public enum InstallPhase: Equatable, Sendable {
    case queued
    case cleaningPrevious
    case resolving
    case checkingExisting
    case skippedUpToDate(version: String)
    case waitingAppQuit(appName: String)
    case downloading(progress: Double, bytesReceived: Int64, totalBytes: Int64)
    case verifying
    case extracting
    case installing
    case queuedForAdminBatch
    case rollingBack
    case completed(version: String, wasUpdate: Bool, verification: PostInstallVerification)
    case failed(message: String, logFilePath: URL?)

    public var isTerminal: Bool {
        switch self {
        case .skippedUpToDate, .completed, .failed, .waitingAppQuit:
            return true
        default:
            return false
        }
    }

    public var shortLabel: String {
        switch self {
        case .queued: return "Queued"
        case .cleaningPrevious: return "Cleaning previous app & ~/Library leftovers..."
        case .resolving: return "Resolving official URL..."
        case .checkingExisting: return "Checking installed version..."
        case .skippedUpToDate(let v): return "Already installed (v\(v)) — use Clean & Reinstall if broken"
        case .waitingAppQuit(let name): return "\(name) is running — quit it or click Quit & Retry"
        case .downloading(let progress, _, _): return "Downloading \(Int(progress * 100))%"
        case .verifying: return "Verifying SHA-256 & signature..."
        case .extracting: return "Mounting / extracting silently..."
        case .installing: return "Installing to /Applications..."
        case .queuedForAdminBatch: return "Ready for single admin prompt..."
        case .rollingBack: return "Rolling back safely..."
        case .completed(_, _, let verification):
            return verification.summaryNote
        case .failed(let msg, _): return "Failed: \(msg)"
        }
    }
}

public struct InstallTaskItem: Identifiable, Sendable {
    public let id: String
    public let app: CatalogApp
    public var phase: InstallPhase
    public var logs: [String]
    public var resolvedVersion: String?
    public var downloadURL: URL?

    public init(app: CatalogApp, phase: InstallPhase = .queued) {
        self.id = app.id
        self.app = app
        self.phase = phase
        self.logs = []
    }
}

public struct CleanUninstallPlan: Sendable {
    public let appPath: URL
    public let leftoverPaths: [URL]
    public let totalBytes: Int64
}
