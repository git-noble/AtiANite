import Foundation

/// Compares macOS / Homebrew Cask version strings reliably across common vendor conventions
/// such as `130.0.6723.117`, `1.2.3,456`, `v2.4.1-beta.2`, or `2026.12`.
public enum VersionComparator {
    /// Returns true if `latest` is strictly newer than `installed`.
    public static func isNewer(latest: String, than installed: String) -> Bool {
        let normLatest = normalize(latest)
        let normInstalled = normalize(installed)

        if normLatest.isEmpty || normInstalled.isEmpty { return false }
        if normLatest == normInstalled { return false }

        // Special handling for Cask versions like "1.2.3,4567" or "latest"
        if normLatest == "latest" { return false }

        let latestParts = numericTokens(from: normLatest)
        let installedParts = numericTokens(from: normInstalled)

        if !latestParts.isEmpty && !installedParts.isEmpty {
            let maxCount = max(latestParts.count, installedParts.count)
            for idx in 0..<maxCount {
                let l = idx < latestParts.count ? latestParts[idx] : 0
                let r = idx < installedParts.count ? installedParts[idx] : 0
                if l != r {
                    return l > r
                }
            }
            return false
        }

        return normLatest.compare(normInstalled, options: [.numeric, .caseInsensitive]) == .orderedDescending
    }

    public static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("v") && s.count > 1 {
            let second = s[s.index(after: s.startIndex)]
            if second.isNumber {
                s.removeFirst()
            }
        }
        // Homebrew casks often encode "marketingVersion,buildNumber" or "version:build"
        if let comma = s.firstIndex(of: ",") {
            s = String(s[..<comma])
        }
        if let colon = s.firstIndex(of: ":") {
            s = String(s[..<colon])
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func numericTokens(from version: String) -> [Int] {
        // Take the main numeric prefix before any "-beta" / "+meta" suffix
        let core = version.split(whereSeparator: { $0 == "-" || $0 == "+" || $0 == " " }).first.map(String.init) ?? version
        let components = core.split(separator: ".")
        var result: [Int] = []
        for comp in components {
            let digits = comp.prefix(while: { $0.isNumber })
            if let num = Int(digits) {
                result.append(num)
            } else {
                return []
            }
        }
        return result
    }
}
