@testable import AppState
import AurelixShared
import Foundation
import XCTest

@MainActor
final class RuleStoreTests: XCTestCase {
    func testUpsertPersistToggleUpdateDeleteAndClear() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurelix-rulestore-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let paths = AppPaths(applicationSupportDirectory: tempDir)
        let store = RuleStore(paths: paths)
        XCTAssertTrue(store.rules.isEmpty)

        // Add first rule
        let r1 = store.upsert(matchType: .domainSuffix, value: "example.com", action: .direct)
        let r2 = store.upsert(matchType: .ipCIDR, value: "1.1.1.1/32", action: .proxy)
        XCTAssertEqual(store.rules.map(\.value), ["1.1.1.1/32", "example.com"])

        // Upsert existing (case-insensitive) updates action, re-enables, and moves to top
        store.toggleEnabled(id: r1.id)
        XCTAssertEqual(store.enabledRules.count, 1)

        let updated = store.upsert(matchType: .domainSuffix, value: "EXAMPLE.COM", action: .reject)
        XCTAssertEqual(updated.id, r1.id)
        XCTAssertEqual(updated.action, .reject)
        XCTAssertTrue(updated.isEnabled)
        XCTAssertEqual(store.rules.count, 2)
        XCTAssertEqual(store.rules.first?.id, r1.id)

        // Reload from disk in a fresh store instance
        let reloaded = RuleStore(paths: paths)
        XCTAssertEqual(reloaded.rules.count, 2)
        XCTAssertEqual(reloaded.rules[0].action, .reject)
        XCTAssertEqual(reloaded.rules[1].id, r2.id)

        // Update action, delete, clear
        reloaded.updateAction(id: r2.id, action: .direct)
        XCTAssertEqual(reloaded.rules.first(where: { $0.id == r2.id })?.action, .direct)

        reloaded.delete(id: r1.id)
        XCTAssertEqual(reloaded.rules.count, 1)

        reloaded.clearAll()
        XCTAssertTrue(reloaded.rules.isEmpty)
    }
}
