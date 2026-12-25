import Foundation

/// How long the signed IPA of an installed app is kept.
public enum Retention: String, CaseIterable, Sendable {
    case never, onInstall, after1Day, after7Days

    public func isExpired(installedAt: Date, now: Date = Date()) -> Bool {
        switch self {
        case .never: return false
        case .onInstall: return true
        case .after1Day: return now.timeIntervalSince(installedAt) >= 86_400
        case .after7Days: return now.timeIntervalSince(installedAt) >= 7 * 86_400
        }
    }
}

/// Signed IPAs no record points at. Only the app's own "-signed.ipa" outputs: the folder is visible
/// in Files, so anything else there may belong to the user.
public func orphanedIPAs(files: [String], referenced: Set<String>) -> [String] {
    files.filter { $0.hasSuffix("-signed.ipa") && !referenced.contains($0) }
}

/// Deflating these costs time and saves almost nothing.
public func isPrecompressed(_ path: String) -> Bool {
    let done: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "heic", "mp3", "m4a", "aac",
                             "mp4", "m4v", "mov", "zip", "gz", "br"]
    return done.contains((path as NSString).pathExtension.lowercased())
}
