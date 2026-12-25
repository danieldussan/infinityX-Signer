import Foundation

enum AppPaths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    static var imports: URL { ensure(documents.appendingPathComponent("Imports")) }
    static var signed: URL { ensure(documents.appendingPathComponent("Signed")) }
    static var appSupport: URL {
        ensure(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
    }

    /// Temporary files a killed signing run or download left behind. Call only at launch.
    static func removeLeftovers() {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
        for name in (try? fm.contentsOfDirectory(atPath: tmp.path)) ?? [] where name.hasPrefix("sign-") {
            try? fm.removeItem(at: tmp.appendingPathComponent(name))
        }
        try? fm.removeItem(at: appSupport.appendingPathComponent("Downloads"))
    }

    @discardableResult
    static func ensure(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
