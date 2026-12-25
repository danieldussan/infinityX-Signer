import Foundation
import UIKit
import InfinityXCore

struct BatchRow: Identifiable {
    let job: SigningJob
    var state: RowState
    var id: Int { job.number }
}

enum BatchMode: Int {
    case range = 0
    case count = 1
}

/// Live preview of the jobs the current inputs would produce.
struct BatchPreview {
    var jobs: [SigningJob]
    var error: String?
}

/// What the main button shows and whether signing is allowed.
struct SignGate {
    let title: String
    /// Extra explanation under the button (profile expired, bundle not covered...).
    let reason: String?
    let enabled: Bool
}

@MainActor
final class BatchViewModel: ObservableObject {
    @Published var namePrefix: String = UserDefaults.standard.string(forKey: "batch.name") ?? "WAB" {
        didSet { UserDefaults.standard.set(namePrefix, forKey: "batch.name") }
    }
    @Published var bundlePrefix: String = UserDefaults.standard.string(forKey: "batch.bundle") ?? "chip" {
        didSet { UserDefaults.standard.set(bundlePrefix, forKey: "batch.bundle") }
    }
    @Published var mode: BatchMode = .range
    /// "Una app" tab: one app with its own name/bundle (defaults come from the IPA, editable).
    @Published var isSingle = false
    @Published var singleName = ""
    @Published var singleBundle = ""
    private var singleSource: String?
    @Published var numbersText = ""
    @Published var count = 3
    @Published var stripPlugins = false
    @Published var rows: [BatchRow] = []
    @Published var errorText: String?
    @Published var isRunning = false
    @Published var isInstalling = false
    @Published private(set) var installFinished = false
    @Published var showOverlay = false
    @Published private(set) var signed: [SignedApp] = []
    @Published var counterLast = UserDefaultsCounterStore().last

    private let engine = SigningEngine()

    func refreshCounter() {
        counterLast = UserDefaultsCounterStore().last
    }

    func changeCount(by delta: Int) {
        count = min(30, max(1, count + delta))
    }

    // MARK: Preview and gating

    private var trimmedNamePrefix: String { namePrefix.trimmingCharacters(in: .whitespaces) }
    private var trimmedBundlePrefix: String { bundlePrefix.trimmingCharacters(in: .whitespaces) }

    /// Fills name/bundle from the selected IPA; re-fills only when the IPA changes, so user edits survive.
    func prefillSingle(imports: ImportStore) {
        guard let ipa = imports.selectedName(.ipa), ipa != singleSource,
              let info = imports.ipaInfo[ipa] else { return }
        singleSource = ipa
        singleName = info.displayName
        singleBundle = info.bundleID
    }

    func preview() -> BatchPreview {
        if isSingle {
            let name = singleName.trimmingCharacters(in: .whitespaces)
            let bundle = singleBundle.trimmingCharacters(in: .whitespaces)
            if name.isEmpty || bundle.isEmpty { return BatchPreview(jobs: [], error: nil) }
            // ponytail: number 0 = no counter; file name from the bundle id keeps single signs apart from batch files.
            let safe = bundle.map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" ? $0 : "_" }
            return BatchPreview(jobs: [SigningJob(number: 0, displayName: name, bundleID: bundle,
                                                  outputFileName: "WA-\(String(safe))-signed.ipa")], error: nil)
        }
        let input: BatchInput
        switch mode {
        case .range:
            let text = numbersText.trimmingCharacters(in: .whitespaces)
            // Empty text would mean "next 1" in makeJobs; here it just means "nothing typed yet".
            if text.isEmpty { return BatchPreview(jobs: [], error: nil) }
            input = BatchInput(namePrefix: trimmedNamePrefix, bundlePrefix: trimmedBundlePrefix,
                               numbersText: text, count: nil, stripPlugins: stripPlugins)
        case .count:
            input = BatchInput(namePrefix: trimmedNamePrefix, bundlePrefix: trimmedBundlePrefix,
                               numbersText: nil, count: count, stripPlugins: stripPlugins)
        }
        do {
            return BatchPreview(jobs: try makeJobs(input, lastUsed: counterLast), error: nil)
        } catch let e as BatchError {
            return BatchPreview(jobs: [], error: Self.message(for: e))
        } catch {
            return BatchPreview(jobs: [], error: error.localizedDescription)
        }
    }

    func gate(imports: ImportStore) -> SignGate {
        if isRunning { return SignGate(title: "Trabajando...", reason: nil, enabled: false) }
        if imports.url(for: .certificate) == nil || imports.url(for: .profile) == nil || imports.url(for: .ipa) == nil {
            return SignGate(title: "Falta importar archivos", reason: nil, enabled: false)
        }
        guard let profile = imports.profile else {
            return SignGate(title: "Perfil ilegible",
                            reason: imports.profileError ?? "No se pudo leer el perfil.", enabled: false)
        }
        if profile.status() == .expired {
            let when = profile.expirationDate.map { " el \(Fmt.date($0))" } ?? ""
            return SignGate(title: "Perfil vencido",
                            reason: "El perfil venció\(when). Importa uno nuevo en la pestaña Certificado.", enabled: false)
        }
        if isSingle {
            if preview().jobs.isEmpty {
                return SignGate(title: "Faltan datos", reason: "Escribe el nombre y el bundle de la app.", enabled: false)
            }
            return SignGate(title: "Firmar app", reason: nil, enabled: true)
        }
        if trimmedBundlePrefix.isEmpty || trimmedNamePrefix.isEmpty {
            return SignGate(title: "Faltan prefijos", reason: "Escribe el prefijo de nombre y el de bundle.", enabled: false)
        }
        let p = preview()
        if p.error != nil {
            return SignGate(title: mode == .range ? "Revisa el rango" : "Revisa la cantidad", reason: nil, enabled: false)
        }
        if p.jobs.isEmpty {
            return SignGate(title: "Escribe un rango", reason: nil, enabled: false)
        }
        // ponytail: no App ID coverage check. Profiles with an exact App ID still install with a different
        // bundle id when re-signed with Zsign -b (verified with signer.py and Feather), so a check only blocks valid use.
        let n = p.jobs.count
        return SignGate(title: "Firmar \(n) app\(n == 1 ? "" : "s")", reason: nil, enabled: true)
    }

    // MARK: Run

    func start(imports: ImportStore, log: AppLog, library: AppLibrary) {
        guard !isRunning else { return }
        errorText = nil
        // Close the keyboard (e.g. after typing the range) before the progress overlay appears.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)

        guard let ipa = imports.url(for: .ipa),
              let p12 = imports.url(for: .certificate),
              let profile = imports.url(for: .profile),
              let certName = imports.selectedName(.certificate) else {
            errorText = "Selecciona un certificado, un perfil y un IPA."
            return
        }
        let p = preview()
        guard p.error == nil, !p.jobs.isEmpty else {
            errorText = p.error ?? "Escribe al menos un número o una cantidad."
            return
        }
        let jobs = p.jobs
        let certSnapshot = imports.profile.map { CertSnapshot(certificateFile: certName, profile: $0) }

        let request = SigningRequest(ipaURL: ipa, p12URL: p12, profileURL: profile,
                                     password: KeychainStore.password(for: certName) ?? "",
                                     stripPlugins: stripPlugins)
        rows = jobs.map { BatchRow(job: $0, state: .pending) }
        signed = []
        installFinished = false
        isRunning = true
        showOverlay = true
        KeepAlive.shared.start()

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            // Each app goes to Apps > Firmadas as soon as it is signed, even if the run is cut short.
            let result = await self.engine.run(request: request, jobs: jobs, onUpdate: { [weak self] number, state in
                self?.update(number, state, log: log)
            }, onSigned: { app in
                library.add([app], cert: certSnapshot)
            })
            self.signed = result
            self.refreshCounter()
            KeepAlive.shared.stop()
            self.isRunning = false
            if !result.isEmpty { Haptics.success() } else { Haptics.error() }
        }
    }

    /// Installs the signed apps; after a first run only the failed/cancelled ones are retried.
    func install(coordinator: InstallCoordinator, toaster: Toaster) {
        guard !isRunning, !isInstalling, !signed.isEmpty else { return }
        let apps = installFinished ? coordinator.retryable(in: signed) : signed
        guard !apps.isEmpty else { return }
        isInstalling = true
        KeepAlive.shared.start()
        Task { @MainActor [weak self] in
            await coordinator.installAll(apps)
            KeepAlive.shared.stop()
            self?.isInstalling = false
            self?.installFinished = true
            let result = coordinator.summary(for: apps)
            toaster.show(result.text, isError: result.isError)
            if result.isError { Haptics.error() } else { Haptics.success() }
        }
    }

    /// Close the overlay and reset the batch so the next run starts clean (signed IPAs stay in Documents/Signed).
    func finish() {
        showOverlay = false
        guard !isRunning, !isInstalling else { return }
        numbersText = ""
        rows = []
        signed = []
        installFinished = false
        errorText = nil
    }

    // MARK: Progress

    var finishedCount: Int {
        rows.filter {
            switch $0.state {
            case .signed, .failed: return true
            default: return false
            }
        }.count
    }

    var progress: Double {
        rows.isEmpty ? 0 : Double(finishedCount) / Double(rows.count)
    }

    private func update(_ number: Int, _ state: RowState, log: AppLog) {
        if let i = rows.firstIndex(where: { $0.job.number == number }) {
            rows[i].state = state
        }
        if case .failed(let message) = state {
            log.add("Firma #\(number): \(message)")
        }
    }

    private static func message(for error: BatchError) -> String {
        switch error {
        case .invalidNumber(let s): return "Formato inválido: \(s). Ejemplo: 21-25 o 21,23"
        case .empty: return "Escribe al menos un número o una cantidad."
        case .negative: return "No se permiten números negativos."
        case .bothRangeAndCount: return "Usa el rango o la cantidad, no ambos."
        case .countTooSmall: return "La cantidad debe ser al menos 1."
        }
    }
}
