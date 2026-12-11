import AppKit
import Foundation

public struct InstalledAppScanner: Sendable {
    public let searchDirectories: [URL]

    public init(searchDirectories: [URL]? = nil) {
        if let dirs = searchDirectories {
            self.searchDirectories = dirs
        } else {
            let userApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
            self.searchDirectories = [
                URL(fileURLWithPath: "/Applications"),
                userApps
            ]
        }
    }

    /// Scans `/Applications` and `~/Applications` to discover installed `.app` bundles and map them
    /// to known catalog apps ("Adopt Existing Apps").
    public func scanInstalledApps(catalog: [CatalogApp]) -> [InstalledAppInfo] {
        let runningBundleIds = Set(
            NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() }
        )

        var catalogByBundleId: [String: CatalogApp] = [:]
        var catalogByAppName: [String: CatalogApp] = [:]
        var catalogByDisplayName: [String: CatalogApp] = [:]
        for item in catalog {
            if let bid = item.bundleId?.lowercased() {
                catalogByBundleId[bid] = item
            }
            if let appName = item.appName?.lowercased() {
                catalogByAppName[appName] = item
            }
            catalogByDisplayName[Self.normalizeAppLabel(item.name)] = item
        }

        var discovered: [InstalledAppInfo] = []
        var seenBundleIds = Set<String>()

        for dir in searchDirectories {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for itemURL in contents where itemURL.pathExtension.lowercased() == "app" {
                guard let info = inspectAppBundle(
                    at: itemURL,
                    runningBundleIds: runningBundleIds,
                    catalogByBundleId: catalogByBundleId,
                    catalogByAppName: catalogByAppName,
                    catalogByDisplayName: catalogByDisplayName
                ) else { continue }

                let dedupKey = (info.bundleId ?? info.path.path).lowercased()
                if !seenBundleIds.contains(dedupKey) {
                    seenBundleIds.insert(dedupKey)
                    discovered.append(info)
                }
            }
        }

        return discovered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func inspectAppBundle(
        at appURL: URL,
        runningBundleIds: Set<String> = [],
        catalogByBundleId: [String: CatalogApp] = [:],
        catalogByAppName: [String: CatalogApp] = [:],
        catalogByDisplayName: [String: CatalogApp] = [:]
    ) -> InstalledAppInfo? {
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }

        let bundleId = plist["CFBundleIdentifier"] as? String
        let displayName = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        let shortVersion = (plist["CFBundleShortVersionString"] as? String)
            ?? (plist["CFBundleVersion"] as? String)
            ?? "0.0"
        let buildVersion = plist["CFBundleVersion"] as? String

        let isRunning = bundleId.map { runningBundleIds.contains($0.lowercased()) } ?? false

        var matchedId: String?
        if let bid = bundleId?.lowercased(), let match = catalogByBundleId[bid] {
            matchedId = match.id
        } else if let match = catalogByAppName[appURL.lastPathComponent.lowercased()] {
            matchedId = match.id
        } else if let match = catalogByDisplayName[Self.normalizeAppLabel(displayName)] {
            matchedId = match.id
        } else {
            let fileBase = Self.normalizeAppLabel(appURL.deletingPathExtension().lastPathComponent)
            if let match = catalogByDisplayName[fileBase] {
                matchedId = match.id
            }
        }

        return InstalledAppInfo(
            name: displayName,
            bundleId: bundleId,
            version: shortVersion,
            buildVersion: buildVersion,
            path: appURL,
            isRunning: isRunning,
            matchedCatalogId: matchedId
        )
    }

    /// Normalizes app display names so versioned names like `GIMP-3.0` or `Sublime Text` match resiliently.
    public static func normalizeAppLabel(_ raw: String) -> String {
        var s = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix(".app") {
            s = String(s.dropLast(4))
        }
        // Strip trailing major/minor version suffixes like "-3.0" or " 2"
        if let range = s.range(of: #"[\s\-_]+\d+(\.\d+)*$"#, options: .regularExpression) {
            s.removeSubrange(range)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Finds common leftover preference, cache, and support files in `~/Library` for Clean Uninstall.
    public func buildCleanUninstallPlan(for app: InstalledAppInfo) -> CleanUninstallPlan {
        let fm = FileManager.default
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        var candidates: [URL] = []

        var tokens = Set<String>()
        if let bid = app.bundleId, !bid.isEmpty {
            tokens.insert(bid)
            tokens.insert(bid.lowercased())
        }
        let cleanName = app.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanName.isEmpty {
            tokens.insert(cleanName)
            tokens.insert(cleanName.lowercased())
        }
        let bundleBase = app.path.deletingPathExtension().lastPathComponent
        if !bundleBase.isEmpty {
            tokens.insert(bundleBase)
            tokens.insert(bundleBase.lowercased())
        }
        if let catId = app.matchedCatalogId, !catId.isEmpty {
            tokens.insert(catId)
        }

        let searchSubdirs: [(String, Bool)] = [
            ("Application Support", false),
            ("Caches", false),
            ("Logs", false),
            ("Saved Application State", true),
            ("Preferences", false),
            ("HTTPStorages", false),
            ("WebKit", false)
        ]

        for (subdir, isSavedState) in searchSubdirs {
            let folder = library.appendingPathComponent(subdir)
            for token in tokens {
                if subdir == "Preferences" {
                    let plist = folder.appendingPathComponent("\(token).plist")
                    if fm.fileExists(atPath: plist.path) {
                        candidates.append(plist)
                    }
                } else if isSavedState {
                    let state = folder.appendingPathComponent("\(token).savedState")
                    if fm.fileExists(atPath: state.path) {
                        candidates.append(state)
                    }
                } else {
                    let target = folder.appendingPathComponent(token)
                    if fm.fileExists(atPath: target.path) {
                        candidates.append(target)
                    }
                }
            }
        }

        // Deduplicate paths safely
        var unique: [URL] = []
        var seen = Set<String>()
        for url in candidates where !seen.contains(url.path) {
            seen.insert(url.path)
            unique.append(url)
        }

        var totalBytes: Int64 = directorySize(at: app.path)
        for path in unique {
            totalBytes += directorySize(at: path)
        }

        return CleanUninstallPlan(appPath: app.path, leftoverPaths: unique, totalBytes: totalBytes)
    }

    private func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? Int64) ?? 0
        }
        var size: Int64 = 0
        if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            for case let fileURL as URL in enumerator {
                let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
                size += Int64(values?.fileSize ?? 0)
            }
        }
        return size
    }
}
