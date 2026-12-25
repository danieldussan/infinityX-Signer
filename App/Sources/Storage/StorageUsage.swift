import Foundation

/// Bytes on disk, by what the user can do about them.
struct StorageUsage {
    var pending: Int64 = 0
    var installed: Int64 = 0
    var imports: Int64 = 0

    init() {}

    @MainActor
    init(library: AppLibrary) {
        let waiting = Set(library.signed.map(\.ipaFileName))
        pending = waiting.reduce(0) { $0 + Self.size(AppPaths.signed.appendingPathComponent($1)) }
        installed = Set(library.installed.map(\.ipaFileName)).subtracting(waiting)
            .reduce(0) { $0 + Self.size(AppPaths.signed.appendingPathComponent($1)) }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: AppPaths.imports.path)) ?? []
        imports = names.reduce(0) { $0 + Self.size(AppPaths.imports.appendingPathComponent($1)) }
    }

    private static func size(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
}
