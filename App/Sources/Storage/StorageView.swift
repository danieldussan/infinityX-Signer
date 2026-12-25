import SwiftUI
import InfinityXCore

/// Sheet from Ajustes: what takes the space, how long to keep installed IPAs, and manual cleanup.
struct StorageView: View {
    @EnvironmentObject var library: AppLibrary
    @EnvironmentObject var coordinator: InstallCoordinator
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppLibrary.retentionKey) private var retention = Retention.never.rawValue
    @State private var usage = StorageUsage()
    @State private var confirming = false

    var body: some View {
        ZStack {
            XBackground()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                    header
                    usageCard
                    retentionCard
                    Button("Borrar IPAs instaladas (\(Fmt.size(usage.installed)))") { confirming = true }
                        .buttonStyle(CTAButtonStyle(enabled: canClean))
                        .disabled(!canClean)
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.top, 18)
                .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear(perform: measure)
        .confirmationDialog("¿Borrar las IPAs instaladas?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) {
                library.purge(.onInstall)
                measure()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Las apps del iPhone siguen funcionando. Para reinstalarlas tendrás que firmarlas de nuevo.")
        }
    }

    private var canClean: Bool { usage.installed > 0 && !coordinator.isRunning }

    private func measure() {
        usage = StorageUsage(library: library)
    }

    private var header: some View {
        HStack {
            Text("Almacenamiento").font(Theme.screenTitle).foregroundColor(Theme.text)
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(width: 36, height: 36).background(Circle().fill(Theme.glass2))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cerrar")
        }
    }

    private var usageCard: some View {
        GlassCard {
            VStack(spacing: 10) {
                row("Firmadas sin instalar", usage.pending)
                row("Instaladas", usage.installed)
                row("IPAs importadas", usage.imports)
                Rectangle().fill(Theme.line).frame(height: 1)
                row("Total", usage.pending + usage.installed + usage.imports)
            }
        }
    }

    private func row(_ title: String, _ bytes: Int64) -> some View {
        HStack {
            Text(title).font(Theme.sub).foregroundColor(Theme.text)
            Spacer(minLength: 8)
            Text(Fmt.size(bytes)).font(Theme.meta).foregroundColor(Theme.text2)
        }
        .accessibilityElement(children: .combine)
    }

    private var retentionCard: some View {
        let options = Retention.allCases
        let index = Binding(get: { options.firstIndex { $0.rawValue == retention } ?? 0 },
                            set: { retention = options[$0].rawValue })
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Borrar IPA instalada")
                XSegmented(options: ["Nunca", "Al instalar", "1 día", "7 días"], selection: index)
                Text("Los plazos de 1 y 7 días también aplican a las ya instaladas. Al firmar con el mismo bundle ID, la IPA anterior siempre se reemplaza.")
                    .font(Theme.caption).foregroundColor(Theme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: retention) { _ in
            guard !coordinator.isRunning else { return }
            // "Al instalar" applies from the next install on; old ones go with the button.
            if retention != Retention.onInstall.rawValue {
                library.purgeExpired()
                measure()
            }
        }
    }
}
