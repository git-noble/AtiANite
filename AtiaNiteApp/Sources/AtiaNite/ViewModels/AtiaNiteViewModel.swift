import AppKit
import Foundation
import AtiaNiteCore
import SwiftUI
import UniformTypeIdentifiers

public enum SidebarSection: String, CaseIterable, Identifiable {
    case picker = "App Picker"
    case exploreAll = "Search 7,000+ Apps"
    case installed = "Installed & Updates"
    case profiles = "Machine Profiles"
    case tweaks = "Fresh-Mac Tweaks"
    case activity = "Activity Queue"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .picker: return "square.grid.2x2.fill"
        case .exploreAll: return "magnifyingglass"
        case .installed: return "arrow.down.app.fill"
        case .profiles: return "doc.badge.gearshape.fill"
        case .tweaks: return "slider.horizontal.3"
        case .activity: return "bolt.horizontal.circle.fill"
        }
    }
}

@MainActor
@Observable
public final class AtiaNiteViewModel {
    // Catalog & selection
    public var manifest: CatalogManifest
    public var customAddedApps: [CatalogApp] = []
    public var selectedAppIds: Set<String> = []
    public var searchQuery: String = ""
    public var selectedSection: SidebarSection = .picker

    // Installed apps & update discovery
    public var installedApps: [InstalledAppInfo] = []
    public var installedByCatalogId: [String: InstalledAppInfo] = [:]
    public var latestVersionsByCatalogId: [String: String] = [:]
    public var latestHomepagesByCatalogId: [String: URL] = [:]
    public var isCheckingUpdates: Bool = false

    // Full Cask search index (7,000+ apps)
    public var allCaskEntries: [CaskSearchEntry] = []
    public var caskSearchQuery: String = ""
    public var isLoadingCaskIndex: Bool = false
    public var caskIndexError: String?

    // Profiles
    public var savedProfiles: [AtiaNiteProfile] = []

    // Activity & execution queue
    public var tasks: [InstallTaskItem] = []
    public var isRunningBatch: Bool = false
    public var statusBanner: String?
    public var uninstallPlanTarget: (app: InstalledAppInfo, plan: CleanUninstallPlan)?
    public var uninstallIncludeLeftovers: Bool = true
    public var showOnlyAdoptedApps: Bool = false
    public var expandedLogTaskIds: Set<String> = []
    public var draftProfileName: String = ""
    public var draftProfileDescription: String = ""

    // Real Log File Inspector Sheet state
    public var logViewerApp: CatalogApp?
    public var logViewerSnapshots: [AppLogSnapshot] = []
    public var selectedLogSnapshotId: UUID?

    // Security confirmation guard for external atianite:// deep links
    public var pendingExternalInstallRequest: DeepLinkRequest?

    // Install destination (auto-detects admin /Applications writability with ~/Applications fallback)
    public let canWriteSystemApplications: Bool
    public var installDestination: InstallDestination

    // Self-update check (GitHub Releases: git-noble/AtiaNite)
    public var isCheckingAppUpdate: Bool = false
    public var availableAppRelease: AppReleaseInfo?

    // Optional Power Pack: Fresh-Mac System Tweaks
    public var systemTweaks: [SystemTweakItem] = []
    public var runningTweakId: SystemTweakID?

    // Native macOS app icon cache (NSWorkspace.shared.icon(forFile:))
    private var appIconCache: [String: NSImage] = [:]

    // Services
    private let resolver = CaskResolver()
    private let scanner = InstalledAppScanner()
    private let logInspector = InstallLogInspector()
    private let appUpdateChecker = AppUpdateChecker()
    private let tweaksService = SystemTweaksService()
    private let engine: SilentInstallerEngine
    private let profileManager = ProfileManager()
    private var currentBatchTask: Task<Void, Never>?

    public init() {
        let canWriteSys = InstallDestination.canWriteSystemApplications
        self.canWriteSystemApplications = canWriteSys
        self.installDestination = canWriteSys ? .systemApplications : .userApplications
        self.engine = SilentInstallerEngine(resolver: resolver, scanner: scanner, logInspector: logInspector)
        do {
            self.manifest = try CatalogLoader.loadBundledCatalog()
        } catch {
            self.manifest = CatalogManifest(
                schemaVersion: 1,
                catalogVersion: "fallback",
                generatedBy: "AtiaNite",
                categories: [],
                presets: [],
                apps: []
            )
            self.statusBanner = error.localizedDescription
        }
        self.savedProfiles = profileManager.loadSavedProfiles()
        refreshInstalledApps()
    }

    public var allKnownApps: [CatalogApp] {
        var map: [String: CatalogApp] = [:]
        var ordered: [CatalogApp] = []
        for app in manifest.apps + customAddedApps where map[app.id] == nil {
            map[app.id] = app
            ordered.append(app)
        }
        return ordered
    }

    public var selectedApps: [CatalogApp] {
        allKnownApps.filter { selectedAppIds.contains($0.id) }
    }

    public var outdatedInstalledCatalogApps: [CatalogApp] {
        allKnownApps.filter { app in
            guard let installed = installedByCatalogId[app.id],
                  let latest = latestVersionsByCatalogId[app.id] else { return false }
            return VersionComparator.isNewer(latest: latest, than: installed.version)
        }
    }

    public var filteredCaskEntries: [CaskSearchEntry] {
        let q = caskSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else {
            return Array(allCaskEntries.prefix(120))
        }
        return Array(
            allCaskEntries.filter {
                $0.name.lowercased().contains(q)
                || $0.token.lowercased().contains(q)
                || $0.desc.lowercased().contains(q)
            }.prefix(120)
        )
    }

    // MARK: - Selection & Presets

    public func toggleSelection(for appId: String) {
        if selectedAppIds.contains(appId) {
            selectedAppIds.remove(appId)
        } else {
            selectedAppIds.insert(appId)
        }
    }

    public func applyPreset(_ preset: MachinePreset) {
        selectedAppIds = Set(preset.appIds)
        statusBanner = "Selected preset \"\(preset.name)\" (\(preset.appIds.count) apps)."
    }

    public func applyProfile(_ profile: AtiaNiteProfile) {
        for id in profile.appIds where !allKnownApps.contains(where: { $0.id == id }) {
            customAddedApps.append(
                CatalogApp(
                    id: id,
                    name: id.replacingOccurrences(of: "-", with: " ").capitalized,
                    category: "community",
                    summary: "Added from profile",
                    caskToken: id
                )
            )
        }
        selectedAppIds = Set(profile.appIds)
        selectedSection = .picker
        statusBanner = "Loaded profile \"\(profile.name)\" (\(profile.appIds.count) apps)."
    }

    public func clearSelection() {
        selectedAppIds.removeAll()
    }

    public func addCommunityCask(_ entry: CaskSearchEntry) {
        if !allKnownApps.contains(where: { $0.id == entry.token }) {
            customAddedApps.append(entry.toCatalogApp())
        }
        selectedAppIds.insert(entry.token)
        statusBanner = "Added \(entry.name) to your install batch."
    }

    // MARK: - Scanning & Update Checks ("Adopt Existing Apps")

    public func refreshInstalledApps() {
        let found = scanner.scanInstalledApps(catalog: allKnownApps)
        installedApps = found
        var mapped: [String: InstalledAppInfo] = [:]
        for app in found {
            if let catalogId = app.matchedCatalogId {
                mapped[catalogId] = app
            }
        }
        installedByCatalogId = mapped
    }

    public func status(for app: CatalogApp) -> AppInstallStatus {
        guard let installed = installedByCatalogId[app.id] else {
            return .notInstalled
        }
        if let latest = latestVersionsByCatalogId[app.id] {
            if VersionComparator.isNewer(latest: latest, than: installed.version) {
                return .updateAvailable(installed: installed.version, latest: latest)
            }
            return .upToDate(version: installed.version)
        }
        return .installed(version: installed.version)
    }

    public func checkUpdatesForInstalledApps() async {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        defer { isCheckingUpdates = false }

        refreshInstalledApps()
        let adoptedApps = allKnownApps.filter { installedByCatalogId[$0.id] != nil }
        guard !adoptedApps.isEmpty else {
            statusBanner = "No catalog apps found in /Applications yet."
            return
        }

        statusBanner = "Checking latest versions for \(adoptedApps.count) adopted apps..."

        await withTaskGroup(of: (String, String?, URL?).self) { group in
            for app in adoptedApps {
                group.addTask {
                    let meta = try? await self.resolver.resolve(token: app.caskToken)
                    let hp = meta?.homepage.flatMap(URL.init(string:))
                    return (app.id, meta?.version, hp)
                }
            }
            for await (id, version, homepage) in group {
                if let version = version {
                    latestVersionsByCatalogId[id] = version
                }
                if let homepage = homepage {
                    latestHomepagesByCatalogId[id] = homepage
                }
            }
        }

        let outdatedCount = outdatedInstalledCatalogApps.count
        statusBanner = outdatedCount == 0
            ? "All \(adoptedApps.count) adopted apps are up to date."
            : "\(outdatedCount) update\(outdatedCount == 1 ? "" : "s") available across \(adoptedApps.count) adopted apps."
    }

    public func vendorWebsiteURL(for catalogApp: CatalogApp) -> URL? {
        if let resolved = latestHomepagesByCatalogId[catalogApp.id] {
            return resolved
        }
        if let raw = catalogApp.homepage, let url = URL(string: raw) {
            return url
        }
        return nil
    }

    // MARK: - Full 7,000+ Cask Search Index

    public func loadFullCaskIndexIfNeeded(force: Bool = false) async {
        if !force && !allCaskEntries.isEmpty { return }
        isLoadingCaskIndex = true
        caskIndexError = nil
        defer { isLoadingCaskIndex = false }

        do {
            allCaskEntries = try await resolver.loadFullSearchIndex(forceRefresh: force)
        } catch {
            caskIndexError = error.localizedDescription
        }
    }

    // MARK: - Unattended Batch Install, Clean & Reinstall, Quit & Retry

    public func startInstallBatch(
        apps overrideApps: [CatalogApp]? = nil,
        mode: InstallBatchMode = .smartSync
    ) {
        let targets = overrideApps ?? selectedApps
        guard !targets.isEmpty else {
            statusBanner = "Select at least one app first."
            return
        }
        guard !isRunningBatch else { return }

        tasks = targets.map { InstallTaskItem(app: $0, phase: .queued) }
        // Auto-expand logs when repairing or single-app running so users see real output right away
        if targets.count == 1 || mode != .smartSync {
            expandedLogTaskIds = Set(targets.map(\.id))
        }
        selectedSection = .activity
        isRunningBatch = true

        let modeLabel: String = switch mode {
        case .smartSync: "Running unattended batch"
        case .forceReinstall: "Force reinstalling"
        case .cleanReinstall: "Cleaning leftovers & reinstalling"
        }
        statusBanner = "\(modeLabel) for \(targets.count) app\(targets.count == 1 ? "" : "s")..."

        currentBatchTask = Task { [weak self] in
            guard let self else { return }
            let destination = self.installDestination
            await self.engine.runBatch(apps: targets, mode: mode, destination: destination) { [weak self] appId, phase, logLine in
                Task { @MainActor in
                    guard let self else { return }
                    if let idx = self.tasks.firstIndex(where: { $0.id == appId }) {
                        self.tasks[idx].phase = phase
                        if let line = logLine {
                            let stamp = Self.timeFormatter.string(from: Date())
                            self.tasks[idx].logs.append("[\(stamp)] \(line)")
                        }
                    }
                }
            }

            isRunningBatch = false
            refreshInstalledApps()

            var verifiedFull = 0
            var stubsNeedingSetup = 0
            var skipped = 0
            var failed = 0
            var waiting = 0

            for task in tasks {
                switch task.phase {
                case .completed(_, _, let verification):
                    if verification.isStubBootstrapper {
                        stubsNeedingSetup += 1
                    } else {
                        verifiedFull += 1
                    }
                case .skippedUpToDate:
                    skipped += 1
                case .waitingAppQuit:
                    waiting += 1
                case .failed:
                    failed += 1
                default:
                    break
                }
            }

            var parts: [String] = []
            if verifiedFull > 0 { parts.append("\(verifiedFull) verified") }
            if stubsNeedingSetup > 0 { parts.append("\(stubsNeedingSetup) launcher stub(s) need first-run setup") }
            if skipped > 0 { parts.append("\(skipped) already installed") }
            if waiting > 0 { parts.append("\(waiting) waiting for app quit") }
            if failed > 0 { parts.append("\(failed) failed") }
            statusBanner = "Batch finished: " + (parts.isEmpty ? "done." : parts.joined(separator: ", ") + ".")
        }
    }

    public func quitAndCleanReinstall(app: CatalogApp) {
        guard !isRunningBatch else { return }
        Task {
            statusBanner = "Closing \(app.name) before Clean & Reinstall..."
            _ = await SilentInstallerEngine.requestQuitRunningApp(bundleId: app.bundleId, appName: app.name)
            refreshInstalledApps()
            startInstallBatch(apps: [app], mode: .cleanReinstall)
        }
    }

    public func openInstalledApp(for app: CatalogApp) {
        refreshInstalledApps()
        if let installed = installedByCatalogId[app.id] {
            NSWorkspace.shared.open(installed.path)
            return
        }
        if let appName = app.appName {
            let candidate = URL(fileURLWithPath: "/Applications").appendingPathComponent(appName)
            if FileManager.default.fileExists(atPath: candidate.path) {
                NSWorkspace.shared.open(candidate)
            }
        }
    }

    public func updateAllOutdated() {
        let targets = outdatedInstalledCatalogApps
        if targets.isEmpty {
            Task {
                await checkUpdatesForInstalledApps()
                let freshTargets = outdatedInstalledCatalogApps
                if !freshTargets.isEmpty {
                    startInstallBatch(apps: freshTargets, mode: .smartSync)
                }
            }
        } else {
            startInstallBatch(apps: targets, mode: .smartSync)
        }
    }

    public func cancelBatch() {
        currentBatchTask?.cancel()
        isRunningBatch = false
        statusBanner = "Batch cancellation requested."
    }

    // MARK: - AtiaNite App Self-Update Check (GitHub Releases)

    public func checkForAtiaNiteUpdate() async {
        guard !isCheckingAppUpdate else { return }
        isCheckingAppUpdate = true
        defer { isCheckingAppUpdate = false }

        do {
            let info = try await appUpdateChecker.checkForUpdate()
            availableAppRelease = info.isUpdateAvailable ? info : nil
            if info.isUpdateAvailable {
                statusBanner = "AtiaNite v\(info.latestVersion) is available on GitHub (current: v\(info.currentVersion))."
            } else {
                statusBanner = "You're running the latest AtiaNite (v\(info.currentVersion))."
            }
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    public func openLatestAppReleasePage() {
        let url = availableAppRelease?.releaseURL ?? AppUpdateChecker.defaultReleasesPage
        NSWorkspace.shared.open(url)
    }

    // MARK: - Native macOS App Icons (NSWorkspace)

    public func appIcon(forPath path: URL) -> NSImage {
        if let cached = appIconCache[path.path] {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: path.path)
        icon.size = NSSize(width: 64, height: 64)
        appIconCache[path.path] = icon
        return icon
    }

    // MARK: - Snapshot My Mac (1-Click Clone Profile)

    public func buildMacSnapshotProfile() -> AtiaNiteProfile? {
        refreshInstalledApps()
        let adoptedIds = Array(Set(installedByCatalogId.keys)).sorted()
        guard !adoptedIds.isEmpty else { return nil }
        let host = Host.current().localizedName ?? "My Mac"
        return AtiaNiteProfile(
            name: "\(host) Snapshot",
            description: "Captured \(adoptedIds.count) installed Mac apps via AtiaNite",
            appIds: adoptedIds
        )
    }

    public func exportMacSnapshotPanel() {
        guard let snapshot = buildMacSnapshotProfile() else {
            statusBanner = "No adopted apps found in /Applications to snapshot yet."
            return
        }
        let safeHost = snapshot.name
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let panel = NSSavePanel()
        panel.title = "Export Snapshot of This Mac"
        panel.nameFieldStringValue = "\(safeHost.isEmpty ? "mac-snapshot" : safeHost).atianite"
        panel.allowedContentTypes = [UTType(filenameExtension: "atianite") ?? .json]

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try ProfileManager.exportProfile(snapshot)
                try data.write(to: url, options: .atomic)
                statusBanner = "Exported snapshot (\(snapshot.appIds.count) apps) to \(url.lastPathComponent)."
            } catch {
                statusBanner = "Snapshot export failed: \(error.localizedDescription)"
            }
        }
    }

    public func copyMacSnapshotDeepLink() {
        guard let snapshot = buildMacSnapshotProfile(),
              let url = ProfileManager.buildDeepLink(appIds: snapshot.appIds, autostart: true, profileName: snapshot.name) else {
            statusBanner = "No adopted apps found to create a clone link."
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        statusBanner = "Copied 1-click clone link for \(snapshot.appIds.count) installed apps!"
    }

    public func saveMacSnapshotAsProfile() {
        guard let snapshot = buildMacSnapshotProfile() else {
            statusBanner = "No adopted apps found to snapshot."
            return
        }
        savedProfiles.insert(snapshot, at: 0)
        try? profileManager.saveProfiles(savedProfiles)
        statusBanner = "Saved \"\(snapshot.name)\" (\(snapshot.appIds.count) apps) to Machine Profiles."
    }

    // MARK: - Optional Power Pack: Fresh-Mac System Tweaks

    public func refreshSystemTweaks() {
        systemTweaks = tweaksService.loadAllTweaksWithStatus()
    }

    public func applySystemTweak(_ id: SystemTweakID) {
        guard runningTweakId == nil else { return }
        runningTweakId = id
        let service = tweaksService
        Task {
            let outcome: String
            do {
                outcome = try await Task.detached(priority: .userInitiated) {
                    try service.apply(id)
                }.value
            } catch {
                outcome = "Tweak failed: \(error.localizedDescription)"
            }
            runningTweakId = nil
            refreshSystemTweaks()
            statusBanner = outcome
        }
    }

    public func resetSystemTweak(_ id: SystemTweakID) {
        guard runningTweakId == nil else { return }
        runningTweakId = id
        let service = tweaksService
        Task {
            let outcome: String
            do {
                outcome = try await Task.detached(priority: .userInitiated) {
                    try service.resetToAppleDefault(id)
                }.value
            } catch {
                outcome = "Reset failed: \(error.localizedDescription)"
            }
            runningTweakId = nil
            refreshSystemTweaks()
            statusBanner = outcome
        }
    }

    // MARK: - Log File Inspector

    public func openLogInspector(for app: CatalogApp) {
        refreshInstalledApps()
        let installed = installedByCatalogId[app.id]
        let snapshots = logInspector.collectLogs(for: app, installedInfo: installed)
        logViewerApp = app
        logViewerSnapshots = snapshots
        selectedLogSnapshotId = snapshots.first?.id
    }

    public func refreshLogInspector() {
        guard let app = logViewerApp else { return }
        let installed = installedByCatalogId[app.id]
        let snapshots = logInspector.collectLogs(for: app, installedInfo: installed)
        logViewerSnapshots = snapshots
        if selectedLogSnapshotId == nil || !snapshots.contains(where: { $0.id == selectedLogSnapshotId }) {
            selectedLogSnapshotId = snapshots.first?.id
        }
    }

    // MARK: - Clean Uninstall (works even if app is partially installed or broken)

    public func prepareCleanUninstall(for app: InstalledAppInfo) {
        let plan = scanner.buildCleanUninstallPlan(for: app)
        uninstallIncludeLeftovers = true
        uninstallPlanTarget = (app, plan)
    }

    public func prepareCleanUninstall(forCatalogApp app: CatalogApp) {
        refreshInstalledApps()
        if let existing = installedByCatalogId[app.id] {
            prepareCleanUninstall(for: existing)
            return
        }
        let fallbackPath = URL(fileURLWithPath: "/Applications").appendingPathComponent(app.appName ?? "\(app.name).app")
        let synthetic = InstalledAppInfo(
            name: app.name,
            bundleId: app.bundleId,
            version: "unknown",
            buildVersion: nil,
            path: fallbackPath,
            isRunning: false,
            matchedCatalogId: app.id
        )
        prepareCleanUninstall(for: synthetic)
    }

    public func executeCleanUninstall(includeLeftovers: Bool) {
        guard let target = uninstallPlanTarget else { return }
        uninstallPlanTarget = nil
        Task {
            do {
                if target.app.isRunning {
                    _ = await SilentInstallerEngine.requestQuitRunningApp(bundleId: target.app.bundleId, appName: target.app.name)
                }
                try await engine.cleanUninstall(plan: target.plan, includeLeftovers: includeLeftovers)
                refreshInstalledApps()
                statusBanner = "Cleaned \(target.app.name)\(includeLeftovers ? " and \(target.plan.leftoverPaths.count) ~/Library item(s)" : "") to Trash."
            } catch {
                statusBanner = "Uninstall failed: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Deep Links & Profiles

    public func handleIncomingURL(_ url: URL) {
        if url.isFileURL {
            do {
                let profile = try ProfileManager.importProfile(from: url)
                applyProfile(profile)
            } catch {
                statusBanner = error.localizedDescription
            }
            return
        }

        do {
            let request = try ProfileManager.parseDeepLink(url)
            if request.autostart {
                // Security: Never auto-execute installs directly from an external URL without user confirmation.
                pendingExternalInstallRequest = request
                statusBanner = "Review and confirm the external atianite:// install request before proceeding."
            } else {
                let profile = AtiaNiteProfile(
                    name: request.profileName ?? "Web Picker Selection",
                    description: "Opened via atianite:// deep link",
                    appIds: request.appIds
                )
                applyProfile(profile)
            }
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    public func confirmPendingExternalInstall(startImmediately: Bool) {
        guard let request = pendingExternalInstallRequest else { return }
        pendingExternalInstallRequest = nil
        let profile = AtiaNiteProfile(
            name: request.profileName ?? "Confirmed External Link",
            description: "Approved by user from atianite:// link",
            appIds: request.appIds
        )
        applyProfile(profile)
        if startImmediately {
            startInstallBatch(mode: .smartSync)
        }
    }

    public func dismissPendingExternalInstall() {
        pendingExternalInstallRequest = nil
        statusBanner = "Cancelled external atianite:// install request."
    }

    public func saveCurrentSelectionAsProfile(name: String, description: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !selectedAppIds.isEmpty else { return }
        let profile = AtiaNiteProfile(
            name: cleanName,
            description: description,
            appIds: Array(selectedAppIds).sorted()
        )
        savedProfiles.insert(profile, at: 0)
        try? profileManager.saveProfiles(savedProfiles)
        statusBanner = "Saved profile \"\(cleanName)\"."
    }

    public func deleteProfile(_ profile: AtiaNiteProfile) {
        savedProfiles.removeAll { $0.id == profile.id }
        try? profileManager.saveProfiles(savedProfiles)
    }

    public func exportSelectedProfilePanel() {
        guard !selectedAppIds.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = "Export AtiaNite Profile"
        panel.nameFieldStringValue = "my-mac-setup.atianite"
        panel.allowedContentTypes = [UTType(filenameExtension: "atianite") ?? .json]

        if panel.runModal() == .OK, let url = panel.url {
            let profile = AtiaNiteProfile(
                name: url.deletingPathExtension().lastPathComponent,
                description: "Exported from AtiaNite",
                appIds: Array(selectedAppIds).sorted()
            )
            do {
                let data = try ProfileManager.exportProfile(profile)
                try data.write(to: url, options: .atomic)
                statusBanner = "Exported profile to \(url.lastPathComponent)."
            } catch {
                statusBanner = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    public func importProfilePanel() {
        let panel = NSOpenPanel()
        panel.title = "Open .atianite Profile"
        panel.allowedContentTypes = [
            UTType(filenameExtension: "atianite") ?? .json,
            UTType(filenameExtension: "ninitemac") ?? .json,
            .json
        ]
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            handleIncomingURL(url)
        }
    }

    public func copyDeepLinkToClipboard(autostart: Bool = true) {
        guard let url = ProfileManager.buildDeepLink(appIds: Array(selectedAppIds).sorted(), autostart: autostart) else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        statusBanner = "Copied deep link (\(selectedAppIds.count) apps) to clipboard."
    }

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()
}
