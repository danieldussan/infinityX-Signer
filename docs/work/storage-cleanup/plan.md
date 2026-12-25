# Storage cleanup
Goal: cut app storage (user reports 50 GB, batch signing).
- [x] Core rules + tests: `Packages/InfinityXCore/Sources/InfinityXCore/Storage.swift`
- [x] Deflate + staged zip, overlapped with next sign: `Signing/SigningEngine.swift`, `Signing/IPAArchiver.swift`
- [x] Register each app as signed (no orphans): `Batch/BatchViewModel.swift`
- [x] Retention (default never), orphan/temp cleanup: `Library/AppLibrary.swift`
- [x] Storage sheet in Ajustes: `Storage/StorageView.swift`
Test: `swift test` in Packages/InfinityXCore (docker); app build only in CI (macOS).

## Log
- Core tests: 41 pass (docker swift:6.0). App target NOT compiled yet (needs macOS CI).
- History keeps icon after IPA deleted (`DetailsStore.prune(keeping:)`).
