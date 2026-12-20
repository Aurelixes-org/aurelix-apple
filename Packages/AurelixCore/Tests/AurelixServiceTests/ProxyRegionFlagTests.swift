import XCTest
@testable import AurelixShared

final class ProxyRegionFlagTests: XCTestCase {
    func testDetectsChineseRegionAndCityKeywords() {
        XCTAssertEqual(ProxyRegionFlag.flag(for: "澳大利亚-AU-01-VL-倍率:1"), "🇦🇺")
        XCTAssertEqual(ProxyRegionFlag.flag(for: "东京-JP-01-VL-倍率:1"), "🇯🇵")
        XCTAssertEqual(ProxyRegionFlag.flag(for: "中国香港-HK-02-VL-倍率:1"), "🇭🇰")
        XCTAssertEqual(ProxyRegionFlag.flag(for: "新加坡-SG-01-VL-倍率:1.5"), "🇸🇬")
        XCTAssertEqual(ProxyRegionFlag.flag(for: "中国台湾-TW-01"), "🇹🇼")
        XCTAssertEqual(ProxyRegionFlag.flag(for: "洛杉矶-01"), "🇺🇸")
    }

    func testDetectsISOCodesOnBoundaries() {
        XCTAssertEqual(ProxyRegionFlag.flag(for: "Node-UK-01"), "🇬🇧")
        XCTAssertEqual(ProxyRegionFlag.flag(for: "Edge_DE_02"), "🇩🇪")
        XCTAssertEqual(ProxyRegionFlag.flag(for: "KR-03"), "🇰🇷")
    }

    func testIgnoresUtilityAndAlreadyFlaggedNames() {
        XCTAssertNil(ProxyRegionFlag.flag(for: "Auto"))
        XCTAssertNil(ProxyRegionFlag.flag(for: "DIRECT"))
        XCTAssertNil(ProxyRegionFlag.flag(for: "REJECT"))
        XCTAssertEqual(ProxyRegionFlag.displayName(for: "🇭🇰 香港-01"), "🇭🇰 香港-01")
        XCTAssertEqual(ProxyRegionFlag.displayName(for: "东京-JP-01"), "🇯🇵 东京-JP-01")
    }
}
