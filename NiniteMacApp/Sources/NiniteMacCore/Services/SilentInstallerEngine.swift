import AppKit
import CryptoKit
import Foundation

public enum InstallerEngineError: Error, LocalizedError {
    case insecureDownloadURL(String)
    case checksumMismatch(expected: String, actual: String)
    case mountFailed(String)
    case extractionFailed(String)
    case appBundleNotFound(String)
    case codeSignatureInvalid(String)
    case packageSignatureInvalid(String)
    case copyFailed(String)
    case adminBatchFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .insecureDownloadURL(let url):
            return "Blocked non-HTTPS download or redirect: \(url)"
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 mismatch (expected \(expected.prefix(12))..., got \(actual.prefix(12))...)"
        case .mountFailed(let detail):
            return "Failed to silently mount DMG: \(detail)"
        case .extractionFailed(let detail):
            return "Failed to extract archive: \(detail)"
        case .appBundleNotFound(let name):
            return "Could not locate \(name) inside downloaded installer."
        case .codeSignatureInvalid(let detail):
            return "Code signature verification failed: \(detail)"
        case .packageSignatureInvalid(let detail):
            return "Installer .pkg signature verification failed: \(detail)"
        case .copyFailed(let detail):
            return "Failed installing to /Applications: \(detail)"
        case .adminBatchFailed(let detail):
            return "Privileged installer batch failed: \(detail)"
        case .cancelled:
            return "Installation was cancelled."
        }
    }
}

public enum DetectedInstallerFormat: String, Equatable, Sendable {
    case dmg
    case zip
    case pkg
    case tar
    case unknown

    public var preferredExtension: String? {
        switch self {
        case .dmg: return "dmg"
        case .zip: return "zip"
        case .pkg: return "pkg"
        case .tar: return "tar"
        case .unknown: return nil
        }
    }
}

public struct PendingAdminPackage: Sendable {
    public let appId: String
    public let app: CatalogApp
    public let version: String
    public let wasUpdate: Bool
    public let pkgPath: URL
    public let mountedDMGPath: URL?
    public let stagingDir: URL
    public let priorLogs: [String]
}

public typealias PhaseUpdateHandler = @Sendable (_ appId: String, _ phase: InstallPhase, _ logLine: String?) -> Void

/// Core unattended macOS install engine:
/// - Zero Homebrew dependency
/// - Silent `.dmg` mounting (with automatic EULA acceptance), `.zip` / `.tar.*` extraction, and `.pkg` staging
/// - SHA-256 verification + `codesign` Team ID inspection
/// - Honest post-install verification (detects stub/online-bootstrapper apps like Discord's `updater_bootstrap`)
/// - Atomic `.app` swap with automatic rollback on failure
/// - Clean & Reinstall support (wipes broken `.app` + `~/Library` leftovers before fresh install)
/// - Batched single-prompt admin authorization for `.pkg` installers with real `/usr/sbin/installer -verboseR` logs
public actor SilentInstallerEngine {
    private let resolver: CaskResolver
    private let scanner: InstalledAppScanner
    private let logInspector: InstallLogInspector
    private let destinationDirectory: URL

    public init(
        resolver: CaskResolver = CaskResolver(),
        scanner: InstalledAppScanner = InstalledAppScanner(),
        logInspector: InstallLogInspector = InstallLogInspector(),
        destinationDirectory: URL = URL(fileURLWithPath: "/Applications")
    ) {
        self.resolver = resolver
        self.scanner = scanner
        self.logInspector = logInspector
        self.destinationDirectory = destinationDirectory
    }

    /// Runs a full Ninite-style unattended batch in smartSync, forceReinstall, or cleanReinstall mode.
    public func runBatch(
        apps: [CatalogApp],
        mode: InstallBatchMode = .smartSync,
        destination: InstallDestination? = nil,
        onUpdate: @escaping PhaseUpdateHandler
    ) async {
        let targetDirectory = destination?.resolvedURL ?? destinationDirectory
        try? FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true)

        let installed = scanner.scanInstalledApps(catalog: apps)
        let installedByCatalogId = Dictionary(
            installed.compactMap { info in info.matchedCatalogId.map { ($0, info) } },
            uniquingKeysWith: { first, _ in first }
        )

        var pendingAdminPackages: [PendingAdminPackage] = []

        await withTaskGroup(of: PendingAdminPackage?.self) { group in
            let maxConcurrency = 3
            var nextIndex = 0

            func enqueueNext() {
                guard nextIndex < apps.count else { return }
                let app = apps[nextIndex]
                nextIndex += 1
                let existing = installedByCatalogId[app.id]
                group.addTask {
                    await self.processSingleApp(
                        app: app,
                        existing: existing,
                        mode: mode,
                        targetDirectory: targetDirectory,
                        onUpdate: onUpdate
                    )
                }
            }

            for _ in 0..<min(maxConcurrency, apps.count) {
                enqueueNext()
            }

            while let maybePkg = await group.next() {
                if let pkg = maybePkg {
                    pendingAdminPackages.append(pkg)
                }
                enqueueNext()
            }
        }

        if !pendingAdminPackages.isEmpty {
            await executeAdminPackageBatch(pendingAdminPackages, onUpdate: onUpdate)
        }
    }

    /// Gracefully asks a running app (by bundle ID) to terminate and waits up to 5 seconds.
    @MainActor
    public static func requestQuitRunningApp(bundleId: String?, appName: String) async -> Bool {
        let running = NSWorkspace.shared.runningApplications.filter { app in
            if let bid = bundleId, let rbid = app.bundleIdentifier, rbid.caseInsensitiveCompare(bid) == .orderedSame {
                return true
            }
            if let localized = app.localizedName, localized.caseInsensitiveCompare(appName) == .orderedSame {
                return true
            }
            return false
        }
        guard !running.isEmpty else { return true }
        for app in running {
            app.terminate()
        }
        for _ in 0..<25 {
            try? await Task.sleep(for: .milliseconds(200))
            if running.allSatisfy(\.isTerminated) {
                return true
            }
        }
        // Force terminate if stuck (e.g., hung setup dialog)
        for app in running where !app.isTerminated {
            app.forceTerminate()
        }
        try? await Task.sleep(for: .milliseconds(400))
        return running.allSatisfy(\.isTerminated)
    }

    private func processSingleApp(
        app: CatalogApp,
        existing: InstalledAppInfo?,
        mode: InstallBatchMode,
        targetDirectory: URL,
        onUpdate: @escaping PhaseUpdateHandler
    ) async -> PendingAdminPackage? {
        var transcript: [String] = []
        func emit(_ phase: InstallPhase, _ message: String?) {
            if let message {
                let stamp = Self.logTimeFormatter.string(from: Date())
                transcript.append("[\(stamp)] \(message)")
            }
            onUpdate(app.id, phase, message)
        }

        if Task.isCancelled {
            let logURL = logInspector.persistInstallLog(appId: app.id, lines: transcript + ["Cancelled by user."])
            emit(.failed(message: "Cancelled", logFilePath: logURL), "Cancelled by user.")
            return nil
        }

        let stagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NiniteMac-\(app.id)-\(UUID().uuidString.prefix(8))", isDirectory: true)

        var mountedVolume: URL?
        var shouldCleanupStaging = true
        defer {
            if shouldCleanupStaging {
                if let mount = mountedVolume {
                    try? Self.detachDMG(at: mount)
                }
                try? FileManager.default.removeItem(at: stagingDir)
            }
        }

        do {
            try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

            // 0. If running in Clean & Reinstall mode, remove existing app + ~/Library leftovers first
            if mode == .cleanReinstall {
                emit(.cleaningPrevious, "Clean & Reinstall requested — checking for running app & leftovers...")
                if let existing = existing {
                    if existing.isRunning {
                        let quitOK = await Self.requestQuitRunningApp(bundleId: existing.bundleId, appName: existing.name)
                        emit(.cleaningPrevious, quitOK ? "Closed running \(existing.name)." : "Warning: \(existing.name) may still be closing.")
                    }
                    let plan = scanner.buildCleanUninstallPlan(for: existing)
                    try cleanUninstall(plan: plan, includeLeftovers: true)
                    emit(
                        .cleaningPrevious,
                        "Moved \(existing.path.lastPathComponent) and \(plan.leftoverPaths.count) ~/Library item(s) to Trash."
                    )
                } else {
                    // Even if app isn't in /Applications, clean up any orphaned ~/Library leftovers for this catalog app
                    let synthetic = InstalledAppInfo(
                        name: app.name,
                        bundleId: app.bundleId,
                        version: "0.0",
                        buildVersion: nil,
                        path: targetDirectory.appendingPathComponent(app.appName ?? "\(app.name).app"),
                        isRunning: false,
                        matchedCatalogId: app.id
                    )
                    let plan = scanner.buildCleanUninstallPlan(for: synthetic)
                    if !plan.leftoverPaths.isEmpty || FileManager.default.fileExists(atPath: plan.appPath.path) {
                        try cleanUninstall(plan: plan, includeLeftovers: true)
                        emit(.cleaningPrevious, "Cleaned \(plan.leftoverPaths.count) orphaned ~/Library item(s).")
                    }
                }
            }

            // 1. Resolve live metadata
            emit(.resolving, "Fetching live official vendor URL for \(app.caskToken)...")
            let metadata = try await resolver.resolve(token: app.caskToken)
            emit(
                .checkingExisting,
                "Resolved v\(metadata.version) (\(metadata.architecture)) -> \(metadata.downloadURL.host ?? metadata.downloadURL.absoluteString)"
            )

            // 2. Smart Sync / Idempotency check
            var wasUpdate = false
            if mode != .cleanReinstall, let existing = existing {
                if mode == .smartSync && !VersionComparator.isNewer(latest: metadata.version, than: existing.version) {
                    emit(
                        .skippedUpToDate(version: existing.version),
                        "Already installed at \(existing.path.path) (v\(existing.version)). Skipped — use 'Clean & Reinstall' if this install is broken."
                    )
                    _ = logInspector.persistInstallLog(appId: app.id, lines: transcript)
                    return nil
                }
                wasUpdate = true
                if existing.isRunning {
                    emit(
                        .waitingAppQuit(appName: existing.name),
                        "\(existing.name) is currently running (PID active). Quit it or click 'Quit & Retry' to replace safely."
                    )
                    _ = logInspector.persistInstallLog(appId: app.id, lines: transcript)
                    return nil
                }
            }

            // 3. Download directly from official vendor servers (respecting HTTP Content-Disposition filename)
            let fallbackFilename = metadata.downloadURL.lastPathComponent.isEmpty
                ? "\(app.id).download"
                : metadata.downloadURL.lastPathComponent
            var downloadedFile = try await downloadFile(
                from: metadata.downloadURL,
                into: stagingDir,
                fallbackFilename: fallbackFilename,
                appId: app.id,
                onUpdate: onUpdate
            )
            transcript.append("[\(Self.logTimeFormatter.string(from: Date()))] Downloaded \(downloadedFile.lastPathComponent) from \(metadata.downloadURL.absoluteString)")

            // 4. Verify SHA-256 checksum
            emit(.verifying, "Verifying SHA-256 checksum...")
            if let expectedSha = metadata.sha256 {
                let actualSha = try Self.computeSHA256(for: downloadedFile)
                guard actualSha == expectedSha else {
                    throw InstallerEngineError.checksumMismatch(expected: expectedSha, actual: actualSha)
                }
                emit(.verifying, "SHA-256 verified (\(actualSha.prefix(16))...).")
            } else {
                emit(.verifying, "Vendor uses rolling latest download (no static SHA); relying on HTTPS + Apple code signature.")
            }

            // 5. Inspect archive type via extension + magic bytes (handles extensionless vendor URLs silently)
            let detectedFormat = Self.detectInstallerFormat(for: downloadedFile)
            downloadedFile = try Self.ensureMatchingExtension(for: downloadedFile, format: detectedFormat)

            if detectedFormat == .pkg {
                emit(.verifying, "Verifying Apple Developer Installer signature on \(downloadedFile.lastPathComponent)...")
                let pkgCertSummary = try Self.verifyPackageSignature(at: downloadedFile)
                emit(.verifying, "Verified .pkg signature: \(pkgCertSummary)")
                shouldCleanupStaging = false
                emit(.queuedForAdminBatch, "Staged signed \(downloadedFile.lastPathComponent) for single-prompt admin batch.")
                return PendingAdminPackage(
                    appId: app.id,
                    app: app,
                    version: metadata.version,
                    wasUpdate: wasUpdate,
                    pkgPath: downloadedFile,
                    mountedDMGPath: nil,
                    stagingDir: stagingDir,
                    priorLogs: transcript
                )
            }

            emit(.extracting, "Extracting \(downloadedFile.lastPathComponent) (\(detectedFormat.rawValue)) silently...")
            let inspectRoot: URL
            switch detectedFormat {
            case .dmg:
                let mountPoint = try Self.mountDMGSilently(at: downloadedFile)
                mountedVolume = mountPoint
                inspectRoot = mountPoint
                emit(.extracting, "Mounted DMG silently at \(mountPoint.path).")
            case .zip:
                let unpackDir = stagingDir.appendingPathComponent("unpacked", isDirectory: true)
                try FileManager.default.createDirectory(at: unpackDir, withIntermediateDirectories: true)
                try Self.extractZip(at: downloadedFile, to: unpackDir)
                inspectRoot = unpackDir
            case .tar:
                let unpackDir = stagingDir.appendingPathComponent("unpacked", isDirectory: true)
                try FileManager.default.createDirectory(at: unpackDir, withIntermediateDirectories: true)
                try Self.extractTar(at: downloadedFile, to: unpackDir)
                inspectRoot = unpackDir
            case .pkg, .unknown:
                throw InstallerEngineError.extractionFailed("Unsupported installer format for \(downloadedFile.lastPathComponent)")
            }

            // 6. Locate .app bundle (or embedded .pkg)
            if let sourceAppURL = Self.findBundle(in: inspectRoot, extension: "app", preferredName: metadata.expectedAppName ?? app.appName) {
                emit(.verifying, "Verifying Apple code signature on \(sourceAppURL.lastPathComponent)...")
                try Self.verifyCodeSignature(at: sourceAppURL)

                emit(.installing, "Installing \(sourceAppURL.lastPathComponent) atomically to \(targetDirectory.path)...")
                let installedURL = try Self.installAppAtomically(
                    sourceApp: sourceAppURL,
                    into: targetDirectory,
                    stagingDir: stagingDir,
                    onRollback: {
                        emit(.rollingBack, "Restoring previous app version after error...")
                    }
                )

                // 7. Honest Post-Install Verification & Stub Detection
                var verification = Self.inspectInstalledBundle(
                    at: installedURL,
                    resolvedVersion: metadata.version,
                    wasUpdate: wasUpdate
                )
                emit(.verifying, "Verified bundle: \(installedURL.path) · version \(verification.bundleVersion ?? metadata.version) · size \(ByteCountFormatter.string(fromByteCount: verification.bundleSizeBytes ?? 0, countStyle: .file))\(verification.teamIdentifier.map { " · Team ID \($0)" } ?? "")")
                if verification.isStubBootstrapper, let reason = verification.stubReason {
                    emit(.verifying, "Note: \(reason)")
                }

                let logURL = logInspector.persistInstallLog(appId: app.id, lines: transcript)
                verification = PostInstallVerification(
                    installedPath: verification.installedPath,
                    bundleVersion: verification.bundleVersion,
                    bundleSizeBytes: verification.bundleSizeBytes,
                    teamIdentifier: verification.teamIdentifier,
                    isStubBootstrapper: verification.isStubBootstrapper,
                    stubReason: verification.stubReason,
                    logFilePath: logURL,
                    summaryNote: verification.summaryNote
                )

                emit(
                    .completed(version: metadata.version, wasUpdate: wasUpdate, verification: verification),
                    verification.summaryNote
                )
                return nil
            }

            if let embeddedPkg = Self.findBundle(in: inspectRoot, extension: "pkg", preferredName: metadata.expectedPkgName) {
                let copiedPkg = stagingDir.appendingPathComponent(embeddedPkg.lastPathComponent)
                try FileManager.default.copyItem(at: embeddedPkg, to: copiedPkg)
                if let mount = mountedVolume {
                    try? Self.detachDMG(at: mount)
                    mountedVolume = nil
                }
                emit(.verifying, "Verifying Apple Developer Installer signature on \(copiedPkg.lastPathComponent)...")
                let pkgCertSummary = try Self.verifyPackageSignature(at: copiedPkg)
                emit(.verifying, "Verified .pkg signature: \(pkgCertSummary)")
                shouldCleanupStaging = false
                emit(.queuedForAdminBatch, "Extracted signed \(copiedPkg.lastPathComponent); queued for single admin prompt.")
                return PendingAdminPackage(
                    appId: app.id,
                    app: app,
                    version: metadata.version,
                    wasUpdate: wasUpdate,
                    pkgPath: copiedPkg,
                    mountedDMGPath: nil,
                    stagingDir: stagingDir,
                    priorLogs: transcript
                )
            }

            throw InstallerEngineError.appBundleNotFound(metadata.expectedAppName ?? app.name)
        } catch {
            let errMsg = error.localizedDescription
            transcript.append("[\(Self.logTimeFormatter.string(from: Date()))] ERROR: \(errMsg)")
            let logURL = logInspector.persistInstallLog(appId: app.id, lines: transcript)
            onUpdate(app.id, .failed(message: errMsg, logFilePath: logURL), "Error: \(errMsg)")
            return nil
        }
    }

    // MARK: - Single-Prompt Batched Admin .pkg Execution (with Real Installer Log Capture)

    private func executeAdminPackageBatch(
        _ packages: [PendingAdminPackage],
        onUpdate: @escaping PhaseUpdateHandler
    ) async {
        defer {
            for pkg in packages {
                if let mount = pkg.mountedDMGPath {
                    try? Self.detachDMG(at: mount)
                }
                try? FileManager.default.removeItem(at: pkg.stagingDir)
            }
        }

        for pkg in packages {
            onUpdate(pkg.appId, .installing, "Running batched .pkg installer via single macOS admin prompt...")
        }

        // Capture per-pkg `/usr/sbin/installer -verboseR` output into temporary log files so we can read and show real installer logs
        var logFileByAppId: [String: URL] = [:]
        let commands = packages.map { pkg -> String in
            let pkgLog = pkg.stagingDir.appendingPathComponent("pkg-installer.log")
            logFileByAppId[pkg.appId] = pkgLog
            let escapedPkg = Self.shellSingleQuote(pkg.pkgPath.path)
            let escapedLog = Self.shellSingleQuote(pkgLog.path)
            return "/usr/sbin/installer -verboseR -pkg \(escapedPkg) -target / > \(escapedLog) 2>&1"
        }.joined(separator: " && ")

        let appleScript = "do shell script \"\(Self.escapeForAppleScriptDoubleQuotes(commands))\" with administrator privileges with prompt \"NiniteMac needs administrator permission once to install \(packages.count) package(s).\""

        do {
            _ = try Self.runProcess(executable: "/usr/bin/osascript", arguments: ["-e", appleScript])
            for pkg in packages {
                var fullLines = pkg.priorLogs
                if let pkgLogURL = logFileByAppId[pkg.appId],
                   let installerOutput = try? String(contentsOf: pkgLogURL, encoding: .utf8),
                   !installerOutput.isEmpty {
                    let parsedLines = installerOutput
                        .split(separator: "\n")
                        .map { "installer: \($0)" }
                    fullLines.append(contentsOf: parsedLines)
                    for line in parsedLines.suffix(12) {
                        onUpdate(pkg.appId, .installing, line)
                    }
                }

                // Verify if the expected app landed in /Applications
                let expectedAppURL = pkg.app.appName.map { destinationDirectory.appendingPathComponent($0) }
                let verifiedAppURL = expectedAppURL.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
                let logURL = logInspector.persistInstallLog(appId: pkg.appId, lines: fullLines)

                let note = verifiedAppURL != nil
                    ? "Package installed & verified in /Applications (v\(pkg.version))"
                    : "Package finished (v\(pkg.version)) — check installer log for details"

                let verification = PostInstallVerification(
                    installedPath: verifiedAppURL,
                    bundleVersion: pkg.version,
                    bundleSizeBytes: nil,
                    teamIdentifier: nil,
                    isStubBootstrapper: false,
                    stubReason: nil,
                    logFilePath: logURL,
                    summaryNote: note
                )
                onUpdate(pkg.appId, .completed(version: pkg.version, wasUpdate: pkg.wasUpdate, verification: verification), note)
            }
        } catch {
            let msg = error.localizedDescription
            for pkg in packages {
                var fullLines = pkg.priorLogs
                if let pkgLogURL = logFileByAppId[pkg.appId],
                   let installerOutput = try? String(contentsOf: pkgLogURL, encoding: .utf8),
                   !installerOutput.isEmpty {
                    fullLines.append(contentsOf: installerOutput.split(separator: "\n").map { "installer: \($0)" })
                }
                fullLines.append("ERROR: \(msg)")
                let logURL = logInspector.persistInstallLog(appId: pkg.appId, lines: fullLines)
                onUpdate(pkg.appId, .failed(message: msg, logFilePath: logURL), "Admin batch error: \(msg)")
            }
        }
    }

    // MARK: - Post-Install Bundle Inspector (Honest Status & Stub Detection)

    public static func inspectInstalledBundle(
        at appURL: URL,
        resolvedVersion: String,
        wasUpdate: Bool
    ) -> PostInstallVerification {
        let fm = FileManager.default
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        var actualVersion: String?
        if let data = try? Data(contentsOf: plistURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            actualVersion = (plist["CFBundleShortVersionString"] as? String) ?? (plist["CFBundleVersion"] as? String)
        }

        // Compute bundle size
        let bundleSize = directorySize(at: appURL)

        // Extract Team Identifier from codesign -dv
        let teamId = extractTeamIdentifier(at: appURL)

        // Detect two-stage online bootstrapper stubs (e.g., Discord's `Contents/Helpers/updater_bootstrap` or `launcher.conf`)
        let helperBootstrapper = appURL.appendingPathComponent("Contents/Helpers/updater_bootstrap")
        let launcherConf = appURL.appendingPathComponent("Contents/Resources/launcher.conf")
        let isStub = fm.fileExists(atPath: helperBootstrapper.path)
            || fm.fileExists(atPath: launcherConf.path)
            || appURL.lastPathComponent.lowercased().contains("installer")

        let displayVer = actualVersion ?? resolvedVersion
        let formattedSize = ByteCountFormatter.string(fromByteCount: bundleSize, countStyle: .file)

        if isStub {
            let reason = "\(appURL.lastPathComponent) (\(formattedSize)) is a vendor online stub launcher — open it to finish downloading the full app. If setup pauses or fails, use 'Clean & Reinstall'."
            return PostInstallVerification(
                installedPath: appURL,
                bundleVersion: displayVer,
                bundleSizeBytes: bundleSize,
                teamIdentifier: teamId,
                isStubBootstrapper: true,
                stubReason: reason,
                logFilePath: nil,
                summaryNote: "Launcher installed (v\(displayVer), \(formattedSize)) — open app to finish vendor setup"
            )
        }

        let verb = wasUpdate ? "Updated" : "Installed"
        return PostInstallVerification(
            installedPath: appURL,
            bundleVersion: displayVer,
            bundleSizeBytes: bundleSize,
            teamIdentifier: teamId,
            isStubBootstrapper: false,
            stubReason: nil,
            logFilePath: nil,
            summaryNote: "\(verb) & verified in /Applications (v\(displayVer), \(formattedSize))"
        )
    }

    private static func extractTeamIdentifier(at appURL: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-dv", appURL.path]
        let errPipe = Pipe()
        process.standardOutput = Pipe()
        process.standardError = errPipe
        do {
            try process.run()
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self)
            for line in text.split(separator: "\n") {
                if line.hasPrefix("TeamIdentifier=") {
                    let val = String(line.dropFirst("TeamIdentifier=".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    return val == "not set" ? nil : val
                }
            }
        } catch {}
        return nil
    }

    private static func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        var size: Int64 = 0
        if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            for case let fileURL as URL in enumerator {
                if let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey]), let fsize = vals.fileSize {
                    size += Int64(fsize)
                }
            }
        }
        return size
    }

    // MARK: - Clean Uninstaller

    public func cleanUninstall(plan: CleanUninstallPlan, includeLeftovers: Bool) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: plan.appPath.path) {
            try fm.trashItem(at: plan.appPath, resultingItemURL: nil)
        }
        if includeLeftovers {
            for path in plan.leftoverPaths where fm.fileExists(atPath: path.path) {
                try? fm.trashItem(at: path, resultingItemURL: nil)
            }
        }
    }

    // MARK: - Low-Level Helpers (Static & Unit-Testable)

    private func downloadFile(
        from url: URL,
        into stagingDir: URL,
        fallbackFilename: String,
        appId: String,
        onUpdate: @escaping PhaseUpdateHandler
    ) async throws -> URL {
        guard url.scheme?.lowercased() == "https" else {
            throw InstallerEngineError.insecureDownloadURL(url.absoluteString)
        }

        let delegate = DownloadProgressDelegate { received, total in
            let progress = total > 0 ? min(1.0, max(0.0, Double(received) / Double(total))) : 0.0
            onUpdate(appId, .downloading(progress: progress, bytesReceived: received, totalBytes: total), nil)
        }

        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        onUpdate(appId, .downloading(progress: 0, bytesReceived: 0, totalBytes: 0), "Downloading from \(url.absoluteString)...")
        let (tempURL, response) = try await session.download(from: url, delegate: delegate)

        if let finalURL = response.url, finalURL.scheme?.lowercased() != "https" {
            try? FileManager.default.removeItem(at: tempURL)
            throw InstallerEngineError.insecureDownloadURL(finalURL.absoluteString)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw InstallerEngineError.extractionFailed("Download failed with HTTP \(http.statusCode)")
        }

        // Prefer HTTP Content-Disposition / redirected suggestedFilename when safe and informative
        let rawName: String = {
            if let suggested = response.suggestedFilename, !suggested.isEmpty, suggested != "unknown" {
                return URL(fileURLWithPath: suggested).lastPathComponent
            }
            return URL(fileURLWithPath: fallbackFilename).lastPathComponent
        }()
        let sanitized = rawName.replacingOccurrences(of: "/", with: "_")
        let destination = stagingDir.appendingPathComponent(sanitized.isEmpty ? "\(appId).download" : sanitized)

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempURL, to: destination)
        return destination
    }

    /// Detects installer type via filename extension first, then binary magic bytes / UDIF `koly` trailer
    /// so extensionless vendor redirect URLs (e.g. `.../download?os=mac`) work invisibly.
    public static func detectInstallerFormat(for fileURL: URL) -> DetectedInstallerFormat {
        let lowerName = fileURL.lastPathComponent.lowercased()
        let ext = fileURL.pathExtension.lowercased()

        if ext == "dmg" { return .dmg }
        if ext == "pkg" { return .pkg }
        if ext == "zip" { return .zip }
        if lowerName.hasSuffix(".tar.gz")
            || lowerName.hasSuffix(".tgz")
            || lowerName.hasSuffix(".tar.bz2")
            || lowerName.hasSuffix(".tbz2")
            || lowerName.hasSuffix(".tar.xz")
            || ext == "tar" {
            return .tar
        }

        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return .unknown }
        defer { try? handle.close() }

        let header = (try? handle.read(upToCount: 512)) ?? Data()
        let bytes = [UInt8](header)

        // ZIP: PK\x03\x04 or empty ZIP PK\x05\x06
        if bytes.count >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && (bytes[2] == 0x03 || bytes[2] == 0x05) {
            return .zip
        }
        // macOS .pkg (XAR archive): "xar!"
        if bytes.count >= 4 && bytes[0] == 0x78 && bytes[1] == 0x61 && bytes[2] == 0x72 && bytes[3] == 0x21 {
            return .pkg
        }
        // gzip (.tar.gz / .tgz): 1F 8B
        if bytes.count >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B {
            return .tar
        }
        // bzip2 (.tar.bz2): "BZh"
        if bytes.count >= 3 && bytes[0] == 0x42 && bytes[1] == 0x5A && bytes[2] == 0x68 {
            return .tar
        }
        // xz (.tar.xz): FD 37 7A 58 5A 00
        if bytes.count >= 6 && bytes[0] == 0xFD && bytes[1] == 0x37 && bytes[2] == 0x7A && bytes[3] == 0x58 && bytes[4] == 0x5A && bytes[5] == 0x00 {
            return .tar
        }
        // Raw POSIX tar: "ustar" at byte offset 257
        if bytes.count >= 262 && Array(bytes[257..<262]) == [0x75, 0x73, 0x74, 0x61, 0x72] {
            return .tar
        }
        // Legacy zlib-compressed DMG header
        if bytes.count >= 4 && bytes[0] == 0x78 && bytes[1] == 0x01 && bytes[2] == 0x73 && bytes[3] == 0x0D {
            return .dmg
        }

        // Modern UDIF DMG trailer: last 512 bytes start with ASCII "koly"
        if let fileSize = try? handle.seekToEnd(), fileSize >= 512 {
            try? handle.seek(toOffset: fileSize - 512)
            if let trailer = try? handle.read(upToCount: 4),
               [UInt8](trailer) == [0x6B, 0x6F, 0x6C, 0x79] {
                return .dmg
            }
        }

        return .unknown
    }

    /// Ensures macOS tools like `hdiutil` and `/usr/sbin/installer` see the expected extension when
    /// a download came from an extensionless redirect URL.
    public static func ensureMatchingExtension(for fileURL: URL, format: DetectedInstallerFormat) throws -> URL {
        guard let wantedExt = format.preferredExtension else { return fileURL }
        if format == .tar { return fileURL } // `tar -xf` handles any extension automatically
        if fileURL.pathExtension.lowercased() == wantedExt {
            return fileURL
        }
        let renamed = fileURL.appendingPathExtension(wantedExt)
        if FileManager.default.fileExists(atPath: renamed.path) {
            try FileManager.default.removeItem(at: renamed)
        }
        try FileManager.default.moveItem(at: fileURL, to: renamed)
        return renamed
    }

    public static func computeSHA256(for fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1024 * 1024)
            guard !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func mountDMGSilently(at dmgURL: URL) throws -> URL {
        let outputData = try runProcess(
            executable: "/usr/bin/hdiutil",
            arguments: ["attach", dmgURL.path, "-nobrowse", "-readonly", "-plist"],
            stdinString: "Y\n"
        )

        guard let xmlStart = outputData.range(of: Data("<?xml".utf8)) else {
            throw InstallerEngineError.mountFailed("No plist output returned by hdiutil.")
        }
        let plistData = outputData.subdata(in: xmlStart.lowerBound..<outputData.endIndex)
        guard let plist = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]] else {
            throw InstallerEngineError.mountFailed("Could not parse hdiutil plist output.")
        }

        for entity in entities {
            if let mountPoint = entity["mount-point"] as? String {
                return URL(fileURLWithPath: mountPoint)
            }
        }
        throw InstallerEngineError.mountFailed("DMG mounted but exposed no mount-point.")
    }

    public static func detachDMG(at mountPoint: URL) throws {
        _ = try runProcess(
            executable: "/usr/bin/hdiutil",
            arguments: ["detach", mountPoint.path, "-force"]
        )
    }

    public static func extractZip(at zipURL: URL, to destination: URL) throws {
        _ = try runProcess(
            executable: "/usr/bin/ditto",
            arguments: ["-x", "-k", zipURL.path, destination.path]
        )
    }

    public static func extractTar(at tarURL: URL, to destination: URL) throws {
        _ = try runProcess(
            executable: "/usr/bin/tar",
            arguments: ["-xf", tarURL.path, "-C", destination.path]
        )
    }

    /// Verifies that a `.pkg` installer carries a valid trusted Apple Developer Installer signature
    /// before ever passing it to root `/usr/sbin/installer`.
    @discardableResult
    public static func verifyPackageSignature(at pkgURL: URL) throws -> String {
        do {
            let output = try runProcess(
                executable: "/usr/sbin/pkgutil",
                arguments: ["--check-signature", pkgURL.path]
            )
            let text = String(decoding: output, as: UTF8.self)
            guard text.contains("Status: signed by a developer certificate issued by Apple")
                || text.contains("Status: signed by a certificate trusted by macOS")
                || text.contains("Status: signed Apple Software") else {
                throw InstallerEngineError.packageSignatureInvalid("Package is not signed by a trusted Apple Developer certificate.")
            }
            let statusLine = text
                .split(separator: "\n")
                .first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("Status:") })
                .map { String($0).trimmingCharacters(in: .whitespaces) } ?? "Signed Apple Developer package"
            return statusLine
        } catch let err as InstallerEngineError {
            throw err
        } catch {
            throw InstallerEngineError.packageSignatureInvalid(error.localizedDescription)
        }
    }

    public static func verifyCodeSignature(at appURL: URL) throws {
        do {
            _ = try runProcess(
                executable: "/usr/bin/codesign",
                arguments: ["--verify", "--deep", "--strict", appURL.path]
            )
        } catch {
            do {
                _ = try runProcess(
                    executable: "/usr/bin/codesign",
                    arguments: ["--verify", appURL.path]
                )
            } catch {
                throw InstallerEngineError.codeSignatureInvalid(error.localizedDescription)
            }
        }
    }

    /// Installs `.app` atomically with backup & rollback if the swap fails.
    @discardableResult
    public static func installAppAtomically(
        sourceApp: URL,
        into destinationDir: URL,
        stagingDir: URL,
        onRollback: () -> Void
    ) throws -> URL {
        let fm = FileManager.default
        let targetApp = destinationDir.appendingPathComponent(sourceApp.lastPathComponent)
        let backupApp = stagingDir.appendingPathComponent("backup-\(sourceApp.lastPathComponent)")
        var didBackup = false

        do {
            if fm.fileExists(atPath: targetApp.path) {
                try fm.moveItem(at: targetApp, to: backupApp)
                didBackup = true
            }

            _ = try runProcess(
                executable: "/usr/bin/ditto",
                arguments: [sourceApp.path, targetApp.path]
            )

            // Only clear macOS quarantine xattr when the bundle carries a verified Apple Developer TeamIdentifier;
            // leave Gatekeeper intact for ad-hoc or unsigned community binaries.
            if extractTeamIdentifier(at: targetApp) != nil {
                _ = try? runProcess(
                    executable: "/usr/bin/xattr",
                    arguments: ["-dr", "com.apple.quarantine", targetApp.path]
                )
            }

            if didBackup {
                try? fm.removeItem(at: backupApp)
            }
            return targetApp
        } catch {
            if didBackup && fm.fileExists(atPath: backupApp.path) {
                onRollback()
                try? fm.removeItem(at: targetApp)
                try? fm.moveItem(at: backupApp, to: targetApp)
            }
            throw InstallerEngineError.copyFailed(error.localizedDescription)
        }
    }

    public static func findBundle(in directory: URL, extension ext: String, preferredName: String?) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        var fallbackMatch: URL?
        let wantedLower = preferredName?.lowercased()

        for case let url as URL in enumerator {
            if url.pathExtension.lowercased() == ext.lowercased() {
                enumerator.skipDescendants()
                if let wanted = wantedLower, url.lastPathComponent.lowercased() == wanted {
                    return url
                }
                if fallbackMatch == nil {
                    fallbackMatch = url
                }
            }
        }
        return fallbackMatch
    }

    @discardableResult
    public static func runProcess(
        executable: String,
        arguments: [String],
        stdinString: String? = nil
    ) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        if let stdinString = stdinString {
            let stdinPipe = Pipe()
            process.standardInput = stdinPipe
            try process.run()
            if let data = stdinString.data(using: .utf8) {
                stdinPipe.fileHandleForWriting.write(data)
            }
            try? stdinPipe.fileHandleForWriting.close()
        } else {
            try process.run()
        }

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errText = String(data: stderrData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Exit code \(process.terminationStatus)"
            throw NSError(
                domain: "NiniteMac.Process",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: errText.isEmpty ? "Exit code \(process.terminationStatus)" : errText]
            )
        }
        return stdoutData
    }

    public static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func escapeForAppleScriptDoubleQuotes(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static let logTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Int64, Int64) -> Void

    init(onProgress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {}
}
