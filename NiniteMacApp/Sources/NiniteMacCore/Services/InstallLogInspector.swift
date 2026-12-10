import Foundation

/// Persists NiniteMac install transcripts to `~/Library/Logs/NiniteMac/` and reads both
/// NiniteMac install logs and vendor app setup/crash logs (e.g. `~/Library/Application Support/discord/*.log`,
/// `~/Library/Logs/<AppName>/`, and `/var/log/install.log` tail for `.pkg` installs).
public struct InstallLogInspector: Sendable {
    public let logsDirectory: URL

    public init(logsDirectory: URL? = nil) {
        if let dir = logsDirectory {
            self.logsDirectory = dir
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            self.logsDirectory = home.appendingPathComponent("Library/Logs/NiniteMac", isDirectory: true)
        }
    }

    /// Writes a timestamped install transcript for a given app and returns the saved log file URL.
    @discardableResult
    public func persistInstallLog(appId: String, lines: [String]) -> URL? {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: logsDirectory, withIntermediateDirectories: true)
            let stamp = Self.filenameFormatter.string(from: Date())
            let fileURL = logsDirectory.appendingPathComponent("\(appId)-\(stamp).log")
            let latestURL = logsDirectory.appendingPathComponent("\(appId)-latest.log")
            let body = lines.joined(separator: "\n") + "\n"
            try body.write(to: fileURL, atomically: true, encoding: .utf8)
            try body.write(to: latestURL, atomically: true, encoding: .utf8)
            return fileURL
        } catch {
            return nil
        }
    }

    /// Collects readable log files for an app:
    /// 1. NiniteMac's latest persisted install transcript
    /// 2. Vendor logs inside `~/Library/Logs/<AppName>` and `~/Library/Application Support/<AppName>`
    /// 3. macOS Crash Reports (`~/Library/Logs/DiagnosticReports/<AppName>*`)
    /// 4. Optional `/var/log/install.log` lines matching `.pkg` installs
    public func collectLogs(for app: CatalogApp, installedInfo: InstalledAppInfo? = nil, maxBytesPerFile: Int = 24_000) -> [AppLogSnapshot] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var snapshots: [AppLogSnapshot] = []
        var seenPaths = Set<String>()

        func appendSnapshot(title: String, url: URL) {
            guard !seenPaths.contains(url.path), fm.fileExists(atPath: url.path) else { return }
            seenPaths.insert(url.path)
            let content = readTail(of: url, maxBytes: maxBytesPerFile)
            guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            let modDate = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
            snapshots.append(AppLogSnapshot(title: title, path: url, modifiedAt: modDate, content: content))
        }

        // 1. NiniteMac's own install transcript
        let latestInstallLog = logsDirectory.appendingPathComponent("\(app.id)-latest.log")
        appendSnapshot(title: "NiniteMac Install Log (\(app.name))", url: latestInstallLog)

        // Build candidate vendor folder names
        var folderTokens = Set<String>([
            app.name,
            app.name.lowercased(),
            app.id,
            app.caskToken
        ])
        if let bid = app.bundleId ?? installedInfo?.bundleId {
            folderTokens.insert(bid)
        }
        if let appName = app.appName {
            let stripped = appName.replacingOccurrences(of: ".app", with: "")
            folderTokens.insert(stripped)
            folderTokens.insert(stripped.lowercased())
        }

        // 2. Vendor logs in ~/Library/Logs/<token> and ~/Library/Application Support/<token>
        let searchRoots: [(String, URL)] = [
            ("Vendor Logs", home.appendingPathComponent("Library/Logs")),
            ("App Support Logs", home.appendingPathComponent("Library/Application Support"))
        ]

        for (labelPrefix, root) in searchRoots {
            for token in folderTokens {
                let candidateDir = root.appendingPathComponent(token)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: candidateDir.path, isDirectory: &isDir), isDir.boolValue else { continue }

                let logFiles = findRecentLogFiles(in: candidateDir, limit: 4)
                for file in logFiles {
                    appendSnapshot(
                        title: "\(labelPrefix): \(file.lastPathComponent)",
                        url: file
                    )
                }
            }
        }

        // 3. Recent crash / diagnostic reports matching app name
        let diagDir = home.appendingPathComponent("Library/Logs/DiagnosticReports")
        if let entries = try? fm.contentsOfDirectory(at: diagDir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
            let lowerName = app.name.lowercased()
            let lowerToken = app.caskToken.lowercased()
            let matches = entries
                .filter { url in
                    let n = url.lastPathComponent.lowercased()
                    return (n.contains(lowerName) || n.contains(lowerToken))
                        && (n.hasSuffix(".ips") || n.hasSuffix(".crash") || n.hasSuffix(".log"))
                }
                .sorted { lhs, rhs in
                    let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return lDate > rDate
                }
                .prefix(2)
            for file in matches {
                appendSnapshot(title: "macOS Crash Report: \(file.lastPathComponent)", url: file)
            }
        }

        // 4. Filtered /var/log/install.log entries if .pkg app
        if app.requiresAdmin {
            let systemInstallLog = URL(fileURLWithPath: "/var/log/install.log")
            if fm.isReadableFile(atPath: systemInstallLog.path) {
                let tail = readTail(of: systemInstallLog, maxBytes: 80_000)
                let keywords = [app.name.lowercased(), app.caskToken.lowercased(), (app.bundleId ?? "").lowercased()].filter { !$0.isEmpty }
                let filtered = tail
                    .split(separator: "\n")
                    .filter { line in
                        let lower = line.lowercased()
                        return keywords.contains(where: { lower.contains($0) })
                    }
                    .suffix(60)
                    .joined(separator: "\n")
                if !filtered.isEmpty {
                    snapshots.append(
                        AppLogSnapshot(
                            title: "macOS System Installer Log (/var/log/install.log)",
                            path: systemInstallLog,
                            modifiedAt: Date(),
                            content: filtered
                        )
                    )
                }
            }
        }

        return snapshots
    }

    private func findRecentLogFiles(in directory: URL, limit: Int) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var matches: [(URL, Date)] = []
        var inspectedCount = 0
        for case let url as URL in enumerator {
            inspectedCount += 1
            if inspectedCount > 400 { break }
            let ext = url.pathExtension.lowercased()
            let lowerName = url.lastPathComponent.lowercased()
            guard ext == "log" || ext == "txt" || lowerName.contains("updater") || lowerName.contains("install") else {
                continue
            }
            guard let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
                  vals.isRegularFile == true else { continue }
            matches.append((url, vals.contentModificationDate ?? .distantPast))
        }

        return matches
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    private func readTail(of fileURL: URL, maxBytes: Int) -> String {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return "" }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        if fileSize == 0 { return "" }
        let offset = fileSize > UInt64(maxBytes) ? fileSize - UInt64(maxBytes) : 0
        try? handle.seek(toOffset: offset)
        let data = handle.readDataToEndOfFile()
        var text = String(decoding: data, as: UTF8.self)
        if offset > 0 {
            text = "... (truncated earlier lines) ...\n" + text
        }
        return text
    }

    private static let filenameFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        return df
    }()
}
