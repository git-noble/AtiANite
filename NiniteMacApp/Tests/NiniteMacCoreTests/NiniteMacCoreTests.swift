import Foundation
import Testing
@testable import NiniteMacCore

@Suite("NiniteMacCore Engine Tests")
struct NiniteMacCoreTests {

    @Test("Bundled catalog has valid categories, apps, and presets")
    func bundledCatalogIntegrity() throws {
        let catalog = try CatalogLoader.loadBundledCatalog()
        #expect(catalog.apps.count >= 50)
        #expect(catalog.categories.count == 7)
        #expect(catalog.presets.count >= 4)

        let appIds = Set(catalog.apps.map(\.id))
        let categoryIds = Set(catalog.categories.map(\.id))

        for app in catalog.apps {
            #expect(categoryIds.contains(app.category), "Unknown category '\(app.category)' on \(app.id)")
            #expect(!app.caskToken.isEmpty)
        }
        for preset in catalog.presets {
            for id in preset.appIds {
                #expect(appIds.contains(id), "Preset '\(preset.id)' references missing app '\(id)'")
            }
        }
    }

    @Test("VersionComparator handles semver, build suffixes, and latest")
    func versionComparator() {
        #expect(VersionComparator.isNewer(latest: "131.0.6778.86", than: "130.0.6723.117"))
        #expect(VersionComparator.isNewer(latest: "2.0.0", than: "1.9.9"))
        #expect(VersionComparator.isNewer(latest: "v3.1.2,4500", than: "3.1.1"))
        #expect(!VersionComparator.isNewer(latest: "1.4.0", than: "1.4.0"))
        #expect(!VersionComparator.isNewer(latest: "1.4.0", than: "1.5.0"))
        #expect(!VersionComparator.isNewer(latest: "latest", than: "2.3.1"))
    }

    @Test("CaskResolver picks arm64 vs x86_64 variations properly")
    func caskJSONParsingWithArchitectureVariations() throws {
        let sampleJSON = """
        {
          "token": "raycast",
          "name": ["Raycast"],
          "desc": "Control your tools with a few keystrokes",
          "homepage": "https://raycast.com/",
          "url": "https://releases.raycast.com/raycast-intel.dmg",
          "version": "1.88.0",
          "sha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
          "artifacts": [
            { "app": ["Raycast.app"] }
          ],
          "variations": {
            "arm64_sequoia": {
              "url": "https://releases.raycast.com/raycast-arm64.dmg",
              "sha256": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
            }
          }
        }
        """.data(using: .utf8)!

        let armMeta = try CaskResolver.parseCaskJSON(data: sampleJSON, preferredArch: "arm64")
        #expect(armMeta.token == "raycast")
        #expect(armMeta.downloadURL.absoluteString == "https://releases.raycast.com/raycast-arm64.dmg")
        #expect(armMeta.sha256 == String(repeating: "b", count: 64))
        #expect(armMeta.artifactKind == .appBundle)
        #expect(armMeta.expectedAppName == "Raycast.app")

        let intelMeta = try CaskResolver.parseCaskJSON(data: sampleJSON, preferredArch: "x86_64")
        #expect(intelMeta.downloadURL.absoluteString == "https://releases.raycast.com/raycast-intel.dmg")
        #expect(intelMeta.sha256 == String(repeating: "a", count: 64))
    }

    @Test("CaskResolver parses .pkg installers and no_check SHA")
    func caskJSONParsingPkgAndNoCheckSha() throws {
        let sampleJSON = """
        {
          "token": "zoom",
          "name": ["Zoom Workplace"],
          "url": "https://zoom.us/client/latest/zoomusInstallerFull.pkg",
          "version": "6.2.5",
          "sha256": "no_check",
          "artifacts": [
            { "pkg": ["zoomusInstallerFull.pkg"] }
          ]
        }
        """.data(using: .utf8)!

        let meta = try CaskResolver.parseCaskJSON(data: sampleJSON, preferredArch: "arm64")
        #expect(meta.sha256 == nil)
        #expect(meta.artifactKind == .pkgInstaller)
        #expect(meta.expectedPkgName == "zoomusInstallerFull.pkg")
    }

    @Test("Deep link and .ninitemac profile round-trip")
    func deepLinkAndProfileRoundTrip() throws {
        let built = try #require(
            ProfileManager.buildDeepLink(appIds: ["google-chrome", "raycast", "vscode"], autostart: true, profileName: "Dev")
        )
        let parsed = try ProfileManager.parseDeepLink(built)
        #expect(parsed.appIds == ["google-chrome", "raycast", "vscode"])
        #expect(parsed.autostart == true)
        #expect(parsed.profileName == "Dev")

        let profile = NiniteProfile(name: "Test Mac", description: "Unit test", appIds: ["firefox", "iina"])
        let data = try ProfileManager.exportProfile(profile)
        let decoded = try ProfileManager.importProfile(from: data)
        #expect(decoded.name == "Test Mac")
        #expect(decoded.appIds == ["firefox", "iina"])
    }

    @Test("SHA-256, atomic install, upgrade, and scanner detection")
    func sha256AndAtomicInstallAndScanner() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("NiniteMacTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let sampleFile = tmp.appendingPathComponent("hello.txt")
        try Data("hello ninitemac".utf8).write(to: sampleFile)
        let digest = try SilentInstallerEngine.computeSHA256(for: sampleFile)
        #expect(digest.count == 64)

        let appsDir = tmp.appendingPathComponent("Applications", isDirectory: true)
        let stagingDir = tmp.appendingPathComponent("Staging", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        func makeFakeApp(at url: URL, version: String) throws {
            let contents = url.appendingPathComponent("Contents", isDirectory: true)
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "CFBundleIdentifier": "com.example.FakeApp",
                "CFBundleName": "FakeApp",
                "CFBundleShortVersionString": version,
                "CFBundleVersion": version
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
        }

        let v1Source = tmp.appendingPathComponent("v1/FakeApp.app")
        let v2Source = tmp.appendingPathComponent("v2/FakeApp.app")
        try makeFakeApp(at: v1Source, version: "1.0.0")
        try makeFakeApp(at: v2Source, version: "2.0.0")

        var rolledBack = false
        try SilentInstallerEngine.installAppAtomically(
            sourceApp: v1Source,
            into: appsDir,
            stagingDir: stagingDir,
            onRollback: { rolledBack = true }
        )
        #expect(!rolledBack)

        let scanner = InstalledAppScanner(searchDirectories: [appsDir])
        let catalogApp = CatalogApp(
            id: "fake-app",
            name: "FakeApp",
            category: "utilities",
            summary: "Test app",
            caskToken: "fake-app",
            bundleId: "com.example.FakeApp",
            appName: "FakeApp.app"
        )
        var scanned = scanner.scanInstalledApps(catalog: [catalogApp])
        #expect(scanned.count == 1)
        #expect(scanned.first?.version == "1.0.0")
        #expect(scanned.first?.matchedCatalogId == "fake-app")

        // Atomic upgrade to v2.0.0
        try SilentInstallerEngine.installAppAtomically(
            sourceApp: v2Source,
            into: appsDir,
            stagingDir: stagingDir,
            onRollback: { rolledBack = true }
        )
        #expect(!rolledBack)
        scanned = scanner.scanInstalledApps(catalog: [catalogApp])
        #expect(scanned.first?.version == "2.0.0")
    }

    @Test("Post-install verification distinguishes standalone apps from stub launchers")
    func postInstallStubDetection() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("NiniteMacStubTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // 1. Standalone app
        let standalone = tmp.appendingPathComponent("Standalone.app")
        let sContents = standalone.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: sContents, withIntermediateDirectories: true)
        let sPlist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleShortVersionString": "3.4.5"],
            format: .xml,
            options: 0
        )
        try sPlist.write(to: sContents.appendingPathComponent("Info.plist"))

        let standaloneReport = SilentInstallerEngine.inspectInstalledBundle(
            at: standalone,
            resolvedVersion: "3.4.5",
            wasUpdate: false
        )
        #expect(!standaloneReport.isStubBootstrapper)
        #expect(standaloneReport.summaryNote.contains("Installed & verified"))
        #expect(standaloneReport.bundleVersion == "3.4.5")

        // 2. Stub bootstrapper app (like Discord with Contents/Helpers/updater_bootstrap)
        let stub = tmp.appendingPathComponent("Discord.app")
        let helpers = stub.appendingPathComponent("Contents/Helpers", isDirectory: true)
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        try Data("stub".utf8).write(to: helpers.appendingPathComponent("updater_bootstrap"))
        let stubPlist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleShortVersionString": "0.0.427"],
            format: .xml,
            options: 0
        )
        try stubPlist.write(to: stub.appendingPathComponent("Contents/Info.plist"))

        let stubReport = SilentInstallerEngine.inspectInstalledBundle(
            at: stub,
            resolvedVersion: "0.0.427",
            wasUpdate: false
        )
        #expect(stubReport.isStubBootstrapper)
        #expect(stubReport.summaryNote.contains("Launcher installed"))
        #expect(stubReport.stubReason != nil)
    }

    @Test("InstallLogInspector persists and reads back install logs")
    func installLogPersistenceAndCollection() throws {
        let tmpLogs = FileManager.default.temporaryDirectory.appendingPathComponent("NiniteMacLogTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpLogs) }

        let inspector = InstallLogInspector(logsDirectory: tmpLogs)
        let saved = try #require(
            inspector.persistInstallLog(appId: "discord", lines: ["[10:00:00] Line 1", "[10:00:01] Verified bundle"])
        )
        #expect(FileManager.default.fileExists(atPath: saved.path))

        let app = CatalogApp(
            id: "discord",
            name: "Discord",
            category: "messaging",
            summary: "Chat",
            caskToken: "discord",
            bundleId: "com.hnc.Discord",
            appName: "Discord.app"
        )
        let snapshots = inspector.collectLogs(for: app)
        let niniteLog = try #require(snapshots.first(where: { $0.title.contains("NiniteMac Install Log") }))
        #expect(niniteLog.content.contains("Verified bundle"))
    }

    @Test("AppUpdateChecker parses GitHub release tags and detects newer versions")
    func appUpdateCheckerParsing() throws {
        let releaseJSON = """
        {
          "tag_name": "v1.2.0",
          "html_url": "https://github.com/git-noble/NiniteMac/releases/tag/v1.2.0",
          "body": "Added new features"
        }
        """.data(using: .utf8)!

        let newer = try AppUpdateChecker.parseReleaseJSON(data: releaseJSON, currentVersion: "1.0.0")
        #expect(newer.isUpdateAvailable)
        #expect(newer.latestVersion == "1.2.0")
        #expect(newer.releaseURL.absoluteString == "https://github.com/git-noble/NiniteMac/releases/tag/v1.2.0")

        let upToDate = try AppUpdateChecker.parseReleaseJSON(data: releaseJSON, currentVersion: "1.2.0")
        #expect(!upToDate.isUpdateAvailable)
    }

    @Test("InstallDestination resolves system and user Applications paths")
    func installDestinationPaths() {
        #expect(InstallDestination.systemApplications.resolvedURL.path == "/Applications")
        #expect(InstallDestination.userApplications.resolvedURL.path.hasSuffix("/Applications"))
        #expect(InstallDestination.userApplications.resolvedURL.path != "/Applications")
    }

    @Test("SilentInstallerEngine detects extensionless ZIP, PKG, DMG, and tar.gz via magic bytes")
    func magicByteInstallerDetection() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("NiniteMacMagic-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Extensionless ZIP (PK\x03\x04)
        let zipFile = tmp.appendingPathComponent("download-zip")
        try Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00]).write(to: zipFile)
        #expect(SilentInstallerEngine.detectInstallerFormat(for: zipFile) == .zip)

        // Extensionless PKG (xar!)
        let pkgFile = tmp.appendingPathComponent("download-pkg")
        try Data([0x78, 0x61, 0x72, 0x21, 0x00, 0x1C]).write(to: pkgFile)
        #expect(SilentInstallerEngine.detectInstallerFormat(for: pkgFile) == .pkg)
        let renamedPkg = try SilentInstallerEngine.ensureMatchingExtension(for: pkgFile, format: .pkg)
        #expect(renamedPkg.pathExtension == "pkg")

        // Extensionless UDIF DMG (512-byte trailer starting with "koly")
        let dmgFile = tmp.appendingPathComponent("download-dmg")
        var dmgBytes = Data(repeating: 0x00, count: 1024)
        dmgBytes.replaceSubrange(512..<516, with: Data("koly".utf8))
        try dmgBytes.write(to: dmgFile)
        #expect(SilentInstallerEngine.detectInstallerFormat(for: dmgFile) == .dmg)

        // Extensionless gzip tar (\x1F\x8B)
        let tarFile = tmp.appendingPathComponent("download-tgz")
        try Data([0x1F, 0x8B, 0x08, 0x00]).write(to: tarFile)
        #expect(SilentInstallerEngine.detectInstallerFormat(for: tarFile) == .tar)
    }

    @Test("InstalledAppScanner normalizes versioned app labels resiliently")
    func scannerNormalizesVersionedAppNames() {
        #expect(InstalledAppScanner.normalizeAppLabel("GIMP-3.0.app") == "gimp")
        #expect(InstalledAppScanner.normalizeAppLabel("Sublime Text 4") == "sublime text")
        #expect(InstalledAppScanner.normalizeAppLabel("Visual Studio Code.app") == "visual studio code")
    }

    @Test("SystemTweaksService enumerates all 8 Fresh-Mac tweaks")
    func systemTweaksEnumeration() {
        let tweaks = SystemTweaksService().loadAllTweaksWithStatus()
        #expect(tweaks.count == SystemTweakID.allCases.count)
        let reversibleCount = tweaks.filter(\.isReversibleDefault).count
        #expect(reversibleCount == 6)
    }

    @Test("Security: CaskResolver rejects non-HTTPS download URLs")
    func rejectsInsecureDownloadURLs() {
        let httpJSON = """
        {
          "token": "insecure-app",
          "name": ["InsecureApp"],
          "url": "http://example.com/InsecureApp.dmg",
          "version": "1.0.0",
          "sha256": "no_check"
        }
        """.data(using: .utf8)!

        #expect(throws: CaskResolverError.self) {
            _ = try CaskResolver.parseCaskJSON(data: httpJSON, preferredArch: "arm64")
        }

        let fileJSON = """
        {
          "token": "local-file",
          "name": ["LocalFile"],
          "url": "file:///etc/passwd",
          "version": "1.0.0",
          "sha256": "no_check"
        }
        """.data(using: .utf8)!

        #expect(throws: CaskResolverError.self) {
            _ = try CaskResolver.parseCaskJSON(data: fileJSON, preferredArch: "arm64")
        }
    }

    @Test("Security: ProfileManager strips injection tokens from deep links")
    func stripsUnsafeTokensFromDeepLinks() throws {
        let maliciousURL = try #require(
            URL(string: "ninitemac://install?apps=raycast,bad;rm%20-rf%20/,$(whoami),../evil,firefox&autostart=1")
        )
        let parsed = try ProfileManager.parseDeepLink(maliciousURL)
        #expect(parsed.appIds == ["raycast", "firefox"])
        #expect(parsed.autostart == true)
    }

    @Test("Security: verifyPackageSignature rejects unsigned dummy .pkg files")
    func rejectsUnsignedPkg() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("NiniteMacUnsignedPkg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let fakePkg = tmp.appendingPathComponent("unsigned.pkg")
        try Data("not a signed apple pkg".utf8).write(to: fakePkg)

        #expect(throws: InstallerEngineError.self) {
            _ = try SilentInstallerEngine.verifyPackageSignature(at: fakePkg)
        }
    }
}
