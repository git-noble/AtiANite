import Foundation

public enum SystemTweakCategory: String, CaseIterable, Sendable {
    case finder = "Finder Essentials"
    case dock = "Dock & System"
    case developer = "macOS Runtimes & CLI"
}

public enum SystemTweakID: String, CaseIterable, Identifiable, Sendable {
    case showAllExtensions
    case showFinderPathBar
    case showFinderStatusBar
    case showHiddenFiles
    case fasterDockAutohide
    case disableDSStoreExternal
    case installRosetta2
    case installXcodeCLI

    public var id: String { rawValue }
}

public struct SystemTweakItem: Identifiable, Hashable, Sendable {
    public let id: SystemTweakID
    public let title: String
    public let subtitle: String
    public let category: SystemTweakCategory
    public let icon: String
    public let isReversibleDefault: Bool
    public var isApplied: Bool

    public init(
        id: SystemTweakID,
        title: String,
        subtitle: String,
        category: SystemTweakCategory,
        icon: String,
        isReversibleDefault: Bool,
        isApplied: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.icon = icon
        self.isReversibleDefault = isReversibleDefault
        self.isApplied = isApplied
    }
}

/// Optional Power Pack: safe, reversible macOS fresh-setup tweaks & runtime bootstrappers.
public struct SystemTweaksService: Sendable {
    public init() {}

    public func loadAllTweaksWithStatus() -> [SystemTweakItem] {
        [
            SystemTweakItem(
                id: .showAllExtensions,
                title: "Show All File Extensions",
                subtitle: "Always display .dmg, .zip, .pdf, and other extensions in Finder",
                category: .finder,
                icon: "doc.badge.ellipsis",
                isReversibleDefault: true,
                isApplied: readDefaultsBool(domain: "NSGlobalDomain", key: "AppleShowAllExtensions")
            ),
            SystemTweakItem(
                id: .showFinderPathBar,
                title: "Show Finder Path Bar",
                subtitle: "Display the clickable folder breadcrumb bar at the bottom of Finder",
                category: .finder,
                icon: "folder.fill",
                isReversibleDefault: true,
                isApplied: readDefaultsBool(domain: "com.apple.finder", key: "ShowPathbar")
            ),
            SystemTweakItem(
                id: .showFinderStatusBar,
                title: "Show Finder Status Bar",
                subtitle: "Show item count and available disk space in Finder windows",
                category: .finder,
                icon: "internaldrive.fill",
                isReversibleDefault: true,
                isApplied: readDefaultsBool(domain: "com.apple.finder", key: "ShowStatusBar")
            ),
            SystemTweakItem(
                id: .showHiddenFiles,
                title: "Show Hidden Dotfiles in Finder",
                subtitle: "Reveal .env, .gitignore, and ~/Library folders by default",
                category: .finder,
                icon: "eye.fill",
                isReversibleDefault: true,
                isApplied: readDefaultsBool(domain: "com.apple.finder", key: "AppleShowAllFiles")
            ),
            SystemTweakItem(
                id: .fasterDockAutohide,
                title: "Faster Dock Auto-Hide",
                subtitle: "Remove the auto-hide hover delay and speed up Dock reveal animation",
                category: .dock,
                icon: "dock.rectangle",
                isReversibleDefault: true,
                isApplied: isFasterDockApplied()
            ),
            SystemTweakItem(
                id: .disableDSStoreExternal,
                title: "Skip .DS_Store on Network & USB Drives",
                subtitle: "Keep shared servers and USB flash drives free of macOS metadata files",
                category: .dock,
                icon: "externaldrive.connected.to.line.below.fill",
                isReversibleDefault: true,
                isApplied: readDefaultsBool(domain: "com.apple.desktopservices", key: "DSDontWriteNetworkStores")
                    && readDefaultsBool(domain: "com.apple.desktopservices", key: "DSDontWriteUSBStores")
            ),
            SystemTweakItem(
                id: .installRosetta2,
                title: "Rosetta 2 (Apple Silicon)",
                subtitle: "Allows running older x86_64 Intel macOS apps seamlessly on Apple Silicon",
                category: .developer,
                icon: "cpu.fill",
                isReversibleDefault: false,
                isApplied: isRosettaInstalled()
            ),
            SystemTweakItem(
                id: .installXcodeCLI,
                title: "Xcode Command Line Tools",
                subtitle: "Installs Apple's git, clang, make, and developer CLI utilities",
                category: .developer,
                icon: "terminal.fill",
                isReversibleDefault: false,
                isApplied: isXcodeCLIInstalled()
            )
        ]
    }

    public func apply(_ id: SystemTweakID) throws -> String {
        switch id {
        case .showAllExtensions:
            try writeDefaults(domain: "NSGlobalDomain", key: "AppleShowAllExtensions", type: "-bool", value: "true")
            restartProcess("Finder")
            return "Enabled file extensions in Finder."
        case .showFinderPathBar:
            try writeDefaults(domain: "com.apple.finder", key: "ShowPathbar", type: "-bool", value: "true")
            restartProcess("Finder")
            return "Enabled Finder Path Bar."
        case .showFinderStatusBar:
            try writeDefaults(domain: "com.apple.finder", key: "ShowStatusBar", type: "-bool", value: "true")
            restartProcess("Finder")
            return "Enabled Finder Status Bar."
        case .showHiddenFiles:
            try writeDefaults(domain: "com.apple.finder", key: "AppleShowAllFiles", type: "-bool", value: "true")
            restartProcess("Finder")
            return "Enabled showing hidden files in Finder."
        case .fasterDockAutohide:
            try writeDefaults(domain: "com.apple.dock", key: "autohide-delay", type: "-float", value: "0")
            try writeDefaults(domain: "com.apple.dock", key: "autohide-time-modifier", type: "-float", value: "0.25")
            restartProcess("Dock")
            return "Applied faster Dock auto-hide animation."
        case .disableDSStoreExternal:
            try writeDefaults(domain: "com.apple.desktopservices", key: "DSDontWriteNetworkStores", type: "-bool", value: "true")
            try writeDefaults(domain: "com.apple.desktopservices", key: "DSDontWriteUSBStores", type: "-bool", value: "true")
            return "Disabled .DS_Store creation on network & USB drives (takes effect on next mount/relogin)."
        case .installRosetta2:
            if isRosettaInstalled() { return "Rosetta 2 is already installed." }
            _ = try SilentInstallerEngine.runProcess(
                executable: "/usr/sbin/softwareupdate",
                arguments: ["--install-rosetta", "--agree-to-license"]
            )
            return "Installed Rosetta 2 successfully."
        case .installXcodeCLI:
            if isXcodeCLIInstalled() { return "Xcode Command Line Tools are already installed." }
            _ = try SilentInstallerEngine.runProcess(
                executable: "/usr/bin/xcode-select",
                arguments: ["--install"]
            )
            return "Launched Apple's Xcode Command Line Tools installer dialog."
        }
    }

    public func resetToAppleDefault(_ id: SystemTweakID) throws -> String {
        switch id {
        case .showAllExtensions:
            deleteDefaults(domain: "NSGlobalDomain", key: "AppleShowAllExtensions")
            restartProcess("Finder")
            return "Reset file extensions to macOS default."
        case .showFinderPathBar:
            deleteDefaults(domain: "com.apple.finder", key: "ShowPathbar")
            restartProcess("Finder")
            return "Reset Finder Path Bar to macOS default."
        case .showFinderStatusBar:
            deleteDefaults(domain: "com.apple.finder", key: "ShowStatusBar")
            restartProcess("Finder")
            return "Reset Finder Status Bar to macOS default."
        case .showHiddenFiles:
            deleteDefaults(domain: "com.apple.finder", key: "AppleShowAllFiles")
            restartProcess("Finder")
            return "Reset hidden files visibility to macOS default."
        case .fasterDockAutohide:
            deleteDefaults(domain: "com.apple.dock", key: "autohide-delay")
            deleteDefaults(domain: "com.apple.dock", key: "autohide-time-modifier")
            restartProcess("Dock")
            return "Reset Dock animation timing to macOS default."
        case .disableDSStoreExternal:
            deleteDefaults(domain: "com.apple.desktopservices", key: "DSDontWriteNetworkStores")
            deleteDefaults(domain: "com.apple.desktopservices", key: "DSDontWriteUSBStores")
            return "Reset .DS_Store behavior to macOS default."
        case .installRosetta2, .installXcodeCLI:
            return "System runtimes are managed by macOS."
        }
    }

    // MARK: - Helpers

    private func readDefaultsBool(domain: String, key: String) -> Bool {
        guard let data = try? SilentInstallerEngine.runProcess(
            executable: "/usr/bin/defaults",
            arguments: ["read", domain, key]
        ) else { return false }
        let out = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return out == "1" || out == "true" || out == "yes"
    }

    private func isFasterDockApplied() -> Bool {
        guard let data = try? SilentInstallerEngine.runProcess(
            executable: "/usr/bin/defaults",
            arguments: ["read", "com.apple.dock", "autohide-delay"]
        ) else { return false }
        let out = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(out) == 0.0
    }

    private func isRosettaInstalled() -> Bool {
        FileManager.default.fileExists(atPath: "/Library/Apple/usr/share/rosetta/rosetta")
            || FileManager.default.fileExists(atPath: "/usr/libexec/rosetta/oahd")
    }

    private func isXcodeCLIInstalled() -> Bool {
        (try? SilentInstallerEngine.runProcess(executable: "/usr/bin/xcode-select", arguments: ["-p"])) != nil
    }

    private func writeDefaults(domain: String, key: String, type: String, value: String) throws {
        _ = try SilentInstallerEngine.runProcess(
            executable: "/usr/bin/defaults",
            arguments: ["write", domain, key, type, value]
        )
    }

    private func deleteDefaults(domain: String, key: String) {
        _ = try? SilentInstallerEngine.runProcess(
            executable: "/usr/bin/defaults",
            arguments: ["delete", domain, key]
        )
    }

    private func restartProcess(_ name: String) {
        _ = try? SilentInstallerEngine.runProcess(executable: "/usr/bin/killall", arguments: [name])
    }
}
