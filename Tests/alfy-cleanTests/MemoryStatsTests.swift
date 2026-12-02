import XCTest
@testable import alfy_clean

final class MemoryStatsTests: XCTestCase {
    private let gib: UInt64 = 1_073_741_824

    // MARK: Maths

    func testFiguresFromFixedCounts() {
        // 16 KiB pages, 32 GiB total.
        let stats = MemoryStats.make(total: 32 * gib, pageSize: 16_384,
                                     internalPages: 1_000_000, purgeablePages: 100_000,
                                     wiredPages: 200_000, compressorPages: 50_000)
        XCTAssertEqual(stats.app, 900_000 * 16_384)
        XCTAssertEqual(stats.wired, 200_000 * 16_384)
        XCTAssertEqual(stats.compressed, 50_000 * 16_384)
        XCTAssertEqual(stats.used, 1_150_000 * 16_384)
        XCTAssertEqual(stats.free, 32 * gib - 1_150_000 * 16_384)
        XCTAssertEqual(stats.usedPercent, Int((Double(stats.used) / Double(32 * gib) * 100).rounded()))
    }

    func testPurgeableAboveInternalAndOverfullNeverUnderflow() {
        let stats = MemoryStats.make(total: gib, pageSize: 4096, internalPages: 10, purgeablePages: 20,
                                     wiredPages: 1_000_000, compressorPages: 0)
        XCTAssertEqual(stats.app, 0)
        XCTAssertEqual(stats.free, 0)
        XCTAssertEqual(stats.usedPercent, 100)
    }

    func testPressureMapping() {
        XCTAssertEqual(MemoryStats.pressure(fromLevel: 1), .normal)
        XCTAssertEqual(MemoryStats.pressure(fromLevel: 2), .warning)
        XCTAssertEqual(MemoryStats.pressure(fromLevel: 4), .critical)
        XCTAssertEqual(MemoryStats.pressure(fromLevel: 0), .unknown)
        XCTAssertEqual(MemoryStats.pressure(fromLevel: 3), .unknown)
    }

    func testSwapParsing() {
        var usage = xsw_usage()
        usage.xsu_used = 3 * gib
        usage.xsu_total = 8 * gib
        let swap = MemoryStats.swap(from: usage)
        XCTAssertEqual(swap.used, 3 * gib)
        XCTAssertEqual(swap.total, 8 * gib)
    }

    // MARK: ps

    func testTopProcessesParsedSortedAndLimited() {
        let output = """
          1024 /sbin/launchd
        204800 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Helper
         51200 /usr/bin/small
        409600 /Applications/Xcode.app/Contents/MacOS/Xcode
        102400 /usr/libexec/a
         76800 /usr/libexec/b
        garbage line
        307200 -zsh
        """
        let top = MemoryStats.topProcesses(fromPS: output)
        XCTAssertEqual(top.count, 5)
        XCTAssertEqual(top.map { $0.name }, ["Xcode", "-zsh", "Google Chrome Helper", "a", "b"])
        XCTAssertEqual(top[0].bytes, 409_600 * 1024)
        XCTAssertEqual(MemoryStats.topProcesses(fromPS: output, limit: 2).count, 2)
        XCTAssertTrue(MemoryStats.topProcesses(fromPS: "").isEmpty)
    }

    func testLiveSampleIsSane() throws {
        let stats = try XCTUnwrap(MemoryStats.sample())
        XCTAssertGreaterThan(stats.total, 0)
        XCTAssertGreaterThan(stats.used, 0)
        XCTAssertLessThanOrEqual(stats.topProcesses.count, 5)
    }

    // MARK: Layout

    private func rows() -> [CheckboxTableRow] {
        (0..<8).map { CheckboxTableRow(name: "Row \($0)", group: "Caches", bytes: 1, size: "1 GB", risk: .safe, summary: "s",
                                       facts: [("Deletes", "d"), ("Comes back", "c"), ("Asks first", "a")]) }
    }

    private func sampleStats() -> MemoryStats {
        MemoryStats.make(total: 32 * gib, pageSize: 16_384, internalPages: 1_000_000, purgeablePages: 100_000,
                         wiredPages: 200_000, compressorPages: 50_000, swapUsed: gib, swapTotal: 2 * gib, pressureLevel: 1,
                         topProcesses: MemoryStats.topProcesses(fromPS: "409600 /x/Xcode\n204800 /x/Safari\n1024 /x/a"))
    }

    private func visibleWidth(_ text: String) -> Int {
        text.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression).count
    }

    func testWideTerminalShowsRamColumn() {
        let frame = CheckboxTableLayout(rows: rows(), question: nil, size: (rows: 50, columns: 160), ram: sampleStats())
            .lines(focused: 0, selected: [])
        let body = frame.dropFirst().dropLast()
        XCTAssertTrue(body.contains { $0.contains("MEMORY") })
        XCTAssertTrue(body.contains { $0.contains("Pressure") && $0.contains("Normal") })
        XCTAssertTrue(body.contains { $0.contains("Xcode") })
        let widths = Set(frame.map(visibleWidth))
        XCTAssertEqual(widths.count, 1, "\(widths)")
    }

    func testRamColumnNeverMakesFrameTaller() {
        let without = CheckboxTableLayout(rows: rows(), question: nil, size: (rows: 50, columns: 160)).lines(focused: 0, selected: [])
        let with = CheckboxTableLayout(rows: rows(), question: nil, size: (rows: 50, columns: 160), ram: sampleStats()).lines(focused: 0, selected: [])
        XCTAssertEqual(with.count, without.count)
    }

    func testNarrowTerminalIgnoresRamData() {
        for columns in [60, 90, 120] {
            let size = (rows: 50, columns: columns)
            XCTAssertEqual(
                CheckboxTableLayout(rows: rows(), question: "Q", size: size, ram: sampleStats()).lines(focused: 1, selected: [2]),
                CheckboxTableLayout(rows: rows(), question: "Q", size: size).lines(focused: 1, selected: [2]),
                "\(columns) columns")
        }
    }

    func testNilRamIsTheDefaultAndFramesFitWidth() {
        for columns in [100, 124, 160, 200] {
            let size = (rows: 50, columns: columns)
            let plain = CheckboxTableLayout(rows: rows(), question: nil, size: size)
            let explicit = CheckboxTableLayout(rows: rows(), question: nil, size: size, ram: nil)
            XCTAssertEqual(plain.lines(focused: 0, selected: []), explicit.lines(focused: 0, selected: []))
            let frame = CheckboxTableLayout(rows: rows(), question: nil, size: size, ram: sampleStats()).lines(focused: 0, selected: [])
            XCTAssertEqual(Set(frame.map(visibleWidth)).count, 1, "\(columns) columns")
        }
    }
}
