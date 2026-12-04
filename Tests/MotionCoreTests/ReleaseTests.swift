import XCTest
@testable import MotionCore

final class ReleaseTests: XCTestCase {
    func testNewerVersionsAreRecognised() {
        XCTAssertTrue(Release.isNewer("v0.3", than: "0.2"))
        XCTAssertTrue(Release.isNewer("v0.10", than: "0.9"))
        XCTAssertTrue(Release.isNewer("1.0", than: "0.9.9"))
        XCTAssertTrue(Release.isNewer("0.3.1", than: "0.3"))
    }

    func testSameOrOlderVersionsAreNot() {
        XCTAssertFalse(Release.isNewer("v0.3", than: "0.3"))
        XCTAssertFalse(Release.isNewer("v0.3.0", than: "0.3"))
        XCTAssertFalse(Release.isNewer("v0.2", than: "0.3"))
    }

    func testUnreadableVersionsAreIgnored() {
        XCTAssertFalse(Release.isNewer("nightly", than: "0.3"))
        XCTAssertFalse(Release.isNewer("v0.4-beta", than: "0.3"))
        XCTAssertFalse(Release.isNewer("v0.4", than: "dev"))
        XCTAssertFalse(Release.isNewer("", than: "0.3"))
    }
}
