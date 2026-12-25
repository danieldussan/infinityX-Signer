import Foundation
import InfinityXCore
import Zsign
import ZIPFoundation

enum RowState: Equatable {
    case pending
    case signing
    case signed(URL)
    case failed(String)
}

struct SignedApp {
    let job: SigningJob
    let ipaURL: URL
    let version: String
}

struct SigningRequest {
    let ipaURL: URL
    let p12URL: URL
    let profileURL: URL
    let password: String
    let stripPlugins: Bool
    var iconPNG: Data? = nil
    var removeAlternateIcons = false
}

enum SigningError: LocalizedError {
    case noApp
    case zsignFailed

    var errorDescription: String? {
        switch self {
        case .noApp: return "El IPA no contiene Payload/*.app"
        case .zsignFailed: return "Zsign falló (revisa certificado, contraseña y perfil)"
        }
    }
}

private final class Flag {
    var ok = true
}

/// Unzips the IPA once, then signs one fresh copy of the .app per job.
final class SigningEngine {
    /// `onSigned` fires as soon as each IPA is on disk, so a batch cut short leaves no untracked files.
    func run(request: SigningRequest,
             jobs: [SigningJob],
             onUpdate: @escaping @MainActor (Int, RowState) -> Void,
             onSigned: (@MainActor (SignedApp) -> Void)? = nil) async -> [SignedApp] {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("sign-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }

        let base = work.appendingPathComponent("base")
        let baseApp: URL
        do {
            try fm.createDirectory(at: base, withIntermediateDirectories: true)
            try fm.unzipItem(at: request.ipaURL, to: base)
            guard let found = Self.findApp(in: base.appendingPathComponent("Payload")) else {
                throw SigningError.noApp
            }
            baseApp = found
        } catch {
            for job in jobs { await onUpdate(job.number, .failed(error.localizedDescription)) }
            return []
        }

        var results: [SignedApp] = []
        // Signing stays serial; packing the previous app overlaps with signing the next one.
        var packing: (job: SigningJob, task: Task<SignedApp, Error>)?

        func finishPacking() async {
            guard let current = packing else { return }
            packing = nil
            do {
                let app = try await current.task.value
                // The counter only advances after a successful sign.
                var counter = UserDefaultsCounterStore()
                advance(&counter, afterSuccess: current.job.number)
                results.append(app)
                await onSigned?(app)
                await onUpdate(current.job.number, .signed(app.ipaURL))
            } catch {
                await onUpdate(current.job.number, .failed(error.localizedDescription))
            }
        }

        for job in jobs {
            await onUpdate(job.number, .signing)
            let jobDir = work.appendingPathComponent("job-\(job.number)")
            do {
                let version = try signOne(job: job, baseApp: baseApp, request: request, jobDir: jobDir)
                await finishPacking()
                packing = (job, Task.detached(priority: .userInitiated) {
                    try Self.pack(job: job, jobDir: jobDir, version: version)
                })
            } catch {
                try? fm.removeItem(at: jobDir)
                await finishPacking()
                await onUpdate(job.number, .failed(error.localizedDescription))
            }
        }
        await finishPacking()
        return results
    }

    /// Zips inside the work folder and moves the result, so Signed never holds a partial IPA.
    private static func pack(job: SigningJob, jobDir: URL, version: String) throws -> SignedApp {
        let fm = FileManager.default
        defer { try? fm.removeItem(at: jobDir) }
        let staged = jobDir.appendingPathComponent(job.outputFileName)
        try IPAArchiver.zip(payload: jobDir.appendingPathComponent("Payload"), to: staged)
        let out = AppPaths.signed.appendingPathComponent(job.outputFileName)
        if fm.fileExists(atPath: out.path) { try fm.removeItem(at: out) }
        try fm.moveItem(at: staged, to: out)
        return SignedApp(job: job, ipaURL: out, version: version)
    }

    /// Returns the signed app's version; the signed bundle stays in `jobDir/Payload`.
    private func signOne(job: SigningJob, baseApp: URL, request: SigningRequest, jobDir: URL) throws -> String {
        let fm = FileManager.default
        let payload = jobDir.appendingPathComponent("Payload")
        try fm.createDirectory(at: payload, withIntermediateDirectories: true)
        let appCopy = payload.appendingPathComponent(baseApp.lastPathComponent)
        try fm.copyItem(at: baseApp, to: appCopy)

        // ponytail: we sign a fresh copy per job, so localized strings are cleaned every time (cost: one copy per job).
        try PlistEditor.setName(appDir: appCopy, name: job.displayName, cleanLocalized: true)
        try AppPlist.setBundleID(appDir: appCopy, bundleID: job.bundleID)
        if request.stripPlugins { try PlistEditor.stripPlugins(appDir: appCopy) }
        if request.iconPNG != nil || request.removeAlternateIcons {
            try AppIcons.apply(appDir: appCopy, png: request.iconPNG, removeAlternates: request.removeAlternateIcons)
        }

        let flag = Flag()
        let returned = Zsign.sign(
            appPath: appCopy.path,
            provisionPath: request.profileURL.path,
            p12Path: request.p12URL.path,
            p12Password: request.password,
            entitlementsPath: "",
            removeProvision: false,
            completion: { success in
                if !success { flag.ok = false }
            }
        )
        guard returned && flag.ok else { throw SigningError.zsignFailed }

        return AppPlist.version(appDir: appCopy)
    }

    private static func findApp(in payload: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil)) ?? []
        return items.first { $0.pathExtension == "app" }
    }
}
