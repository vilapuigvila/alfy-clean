import XCTest
@testable import alfy_clean

final class ReleaseNotesTests: XCTestCase {
    private func note(_ version: String, _ kind: ReleaseNote.Kind = .new) -> ReleaseNote {
        ReleaseNote(version: version, items: [.init(kind: kind, title: "Title \(version)", detail: "Detail for \(version).")])
    }

    private func visible(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
    }

    private func temporaryStore() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("alfy-clean-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("last-version")
    }

    // MARK: Entries

    func testTheCurrentVersionHasNotesAndEntriesAreNewestFirst() {
        XCTAssertTrue(ReleaseNotes.all.contains { $0.version == Constant.App.version }, "add release notes for \(Constant.App.version)")
        let versions = ReleaseNotes.all.map(\.version)
        for (newer, older) in zip(versions, versions.dropFirst()) {
            XCTAssertTrue(ReleaseNotes.isOlder(older, than: newer), "\(newer) must come before \(older)")
        }
        XCTAssertTrue(ReleaseNotes.all.allSatisfy { !$0.items.isEmpty && $0.items.allSatisfy { !$0.title.isEmpty && !$0.detail.isEmpty } })
    }

    // MARK: Versions

    func testVersionCompareIsNumeric() {
        XCTAssertTrue(ReleaseNotes.isOlder("0.2.0", than: "0.3.0"))
        XCTAssertTrue(ReleaseNotes.isOlder("0.9.0", than: "0.10.0"))
        XCTAssertTrue(ReleaseNotes.isOlder("0.3", than: "0.3.1"))
        XCTAssertFalse(ReleaseNotes.isOlder("0.3.0", than: "0.3.0"))
        XCTAssertFalse(ReleaseNotes.isOlder("1.0.0", than: "0.9.9"))
    }

    // MARK: pending

    func testFreshInstallShowsNothing() {
        XCTAssertTrue(ReleaseNotes.pending(lastSeen: nil, current: "0.3.0", notes: [note("0.3.0")]).isEmpty)
    }

    func testSameOrNewerLastSeenShowsNothing() {
        XCTAssertTrue(ReleaseNotes.pending(lastSeen: "0.3.0", current: "0.3.0", notes: [note("0.3.0")]).isEmpty)
        XCTAssertTrue(ReleaseNotes.pending(lastSeen: "0.4.0", current: "0.3.0", notes: [note("0.3.0")]).isEmpty)
    }

    func testUpgradeShowsEveryReleaseInBetweenNewestFirstAndNoFutureOnes() {
        let notes = [note("0.4.0"), note("0.3.0"), note("0.2.0"), note("0.1.0")]
        let shown = ReleaseNotes.pending(lastSeen: "0.1.0", current: "0.3.0", notes: notes).map(\.version)
        XCTAssertEqual(shown, ["0.3.0", "0.2.0"])
    }

    func testAtMostMaxShownReleases() {
        let notes = (1...6).reversed().map { note("0.\($0).0") }
        XCTAssertEqual(ReleaseNotes.pending(lastSeen: "0.0.1", current: "0.6.0", notes: notes).count, ReleaseNotes.maxShown)
    }

    // MARK: Panel

    func testPanelShowsTagsForNewChangedAndFixed() {
        let release = ReleaseNote(version: "1.0.0", items: [
            .init(kind: .new, title: "A", detail: "a"), .init(kind: .changed, title: "B", detail: "b"), .init(kind: .fixed, title: "C", detail: "c"),
        ])
        let text = ReleaseNotes.panelLines(release, width: 60).map(visible).joined(separator: "\n")
        XCTAssertTrue(text.contains("What's new in 1.0.0"))
        XCTAssertTrue(text.contains("NEW"))
        XCTAssertTrue(text.contains("CHANGED"))
        XCTAssertTrue(text.contains("FIXED"))
        XCTAssertEqual(ReleaseNote.Kind.fixed.color, .cyan)
    }

    func testEveryPanelLineHasTheSameVisibleWidth() {
        for width in [44, 60, 78] {
            let lines = ReleaseNotes.screenLines(ReleaseNotes.all, columns: width + 1).map(visible)
            let expected = min(max(width, 44), 78)
            XCTAssertTrue(lines.allSatisfy { $0.count == expected }, "width \(width): \(lines.map(\.count))")
        }
    }

    func testFooterIsOnlyUnderTheLastPanel() {
        let lines = ReleaseNotes.screenLines([note("0.3.0"), note("0.2.0")], columns: 100).map(visible)
        XCTAssertEqual(lines.filter { $0.contains("press any key") }.count, 1)
        XCTAssertTrue((lines.firstIndex { $0.contains("press any key") } ?? 0) > (lines.firstIndex { $0.contains("What's new in 0.2.0") } ?? .max))
    }

    func testLongTextWrapsInsteadOfOverflowing() {
        XCTAssertEqual(ReleaseNotes.wrap("one two three four", width: 9), ["one two", "three", "four"])
        XCTAssertEqual(ReleaseNotes.wrap("abcdefghij", width: 4), ["abcd", "efgh", "ij"])
        XCTAssertEqual(ReleaseNotes.wrap("", width: 5), [""])
    }

    func testWhatsNewFlagTextHasNoFooterAndNamesTheVersion() {
        let text = ReleaseNotes.currentScreenLines(columns: 100).map(visible).joined(separator: "\n")
        XCTAssertTrue(text.contains("What's new in \(Constant.App.version)"))
        XCTAssertFalse(text.contains("press any key"))
    }

    // MARK: showIfUpgraded

    func testUpgradeShowsOnceWaitsForAKeyAndRecordsTheVersion() {
        let store = temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.deletingLastPathComponent()) }
        ReleaseNotes.record("0.2.0", at: store)

        var printed: [[String]] = []
        var keyPresses = 0
        ReleaseNotes.showIfUpgraded(current: "0.3.0", storeURL: store, columns: 100, print: { printed.append($0) }, waitForKey: { keyPresses += 1 })
        XCTAssertEqual(printed.count, 1)
        XCTAssertEqual(keyPresses, 1)
        XCTAssertTrue(printed[0].map(visible).joined().contains("What's new in 0.3.0"))
        XCTAssertEqual(ReleaseNotes.lastSeen(at: store), "0.3.0")

        ReleaseNotes.showIfUpgraded(current: "0.3.0", storeURL: store, columns: 100, print: { printed.append($0) }, waitForKey: { keyPresses += 1 })
        XCTAssertEqual(printed.count, 1, "the second run shows nothing")
        XCTAssertEqual(keyPresses, 1)
    }

    func testFreshInstallRecordsTheVersionWithoutShowing() {
        let store = temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.deletingLastPathComponent()) }
        var shown = false
        ReleaseNotes.showIfUpgraded(current: "0.3.0", storeURL: store, columns: 100, print: { _ in shown = true }, waitForKey: { shown = true })
        XCTAssertFalse(shown)
        XCTAssertEqual(ReleaseNotes.lastSeen(at: store), "0.3.0")
    }
}
