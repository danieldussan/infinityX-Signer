import Foundation
import InfinityXCore
import ZIPFoundation

enum IPAArchiver {
    /// Same layout as `zipItem(shouldKeepParent: true)`, but chooses the compression per file.
    static func zip(payload: URL, to destination: URL) throws {
        let archive = try Archive(url: destination, accessMode: .create)
        let base = payload.deletingLastPathComponent()
        let paths = try FileManager.default.subpathsOfDirectory(atPath: payload.path)
        for path in paths + [""] {
            try autoreleasepool {
                try archive.addEntry(with: payload.lastPathComponent + "/" + path, relativeTo: base,
                                     compressionMethod: isPrecompressed(path) ? .none : .deflate)
            }
        }
    }
}
