import XCTest
@testable import InfinityXCore

final class StorageTests: XCTestCase {
    func testRetention() {
        let now = Date()
        let hoursAgo = { (h: Double) in now.addingTimeInterval(-h * 3600) }
        XCTAssertFalse(Retention.never.isExpired(installedAt: hoursAgo(9999), now: now))
        XCTAssertTrue(Retention.onInstall.isExpired(installedAt: now, now: now))
        XCTAssertFalse(Retention.after1Day.isExpired(installedAt: hoursAgo(23), now: now))
        XCTAssertTrue(Retention.after1Day.isExpired(installedAt: hoursAgo(24), now: now))
        XCTAssertFalse(Retention.after7Days.isExpired(installedAt: hoursAgo(167), now: now))
        XCTAssertTrue(Retention.after7Days.isExpired(installedAt: hoursAgo(168), now: now))
    }

    func testOrphansOnlyUnreferencedSignedOutputs() {
        let files = ["WA1-signed.ipa", "WA2-signed.ipa", "mine.ipa", "notes.txt"]
        XCTAssertEqual(orphanedIPAs(files: files, referenced: ["WA1-signed.ipa"]), ["WA2-signed.ipa"])
    }

    func testPrecompressed() {
        XCTAssertTrue(isPrecompressed("App.app/a.PNG"))
        XCTAssertFalse(isPrecompressed("App.app/WhatsApp"))
        XCTAssertFalse(isPrecompressed("App.app/Info.plist"))
    }
}
