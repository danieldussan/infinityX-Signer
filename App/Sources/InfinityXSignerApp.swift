import SwiftUI

@main
struct InfinityXSignerApp: App {
    @StateObject private var imports = ImportStore()
    @StateObject private var coordinator = InstallCoordinator()
    @StateObject private var log = AppLog()
    @StateObject private var toaster = Toaster()
    @StateObject private var library = AppLibrary()
    @StateObject private var updater = UpdateChecker()
    @StateObject private var sources = SourceStore()
    @StateObject private var details = DetailsStore()

    init() { AppPaths.removeLeftovers() }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(imports)
                .environmentObject(coordinator)
                .environmentObject(coordinator.ssl)
                .environmentObject(log)
                .environmentObject(toaster)
                .environmentObject(library)
                .environmentObject(updater)
                .environmentObject(sources)
                .environmentObject(details)
        }
    }
}
