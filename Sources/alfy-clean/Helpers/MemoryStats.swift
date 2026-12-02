//
//  MemoryStats.swift
//
//  Live RAM figures for the third column of the main menu, with the same maths as the Stats app.
//  Read-only: Mach `host_statistics64`, `sysctl` and `/bin/ps` through `runProcess`.
//

import Foundation

struct MemoryStats: Equatable {
    enum Pressure { case normal, warning, critical, unknown }

    struct Process: Equatable {
        var name: String
        var bytes: UInt64
    }

    /// All in bytes.
    var total: UInt64
    var app: UInt64
    var wired: UInt64
    var compressed: UInt64
    var swapUsed: UInt64 = 0
    var swapTotal: UInt64 = 0
    var pressure: Pressure = .unknown
    /// At most 5, biggest first.
    var topProcesses: [Process] = []

    var used: UInt64 { app + wired + compressed }
    var free: UInt64 { total > used ? total - used : 0 }
    /// Used memory as a percentage of the total, 0...100.
    var usedPercent: Int {
        guard total > 0 else { return 0 }
        return min(Int((Double(used) / Double(total) * 100).rounded()), 100)
    }

    // MARK: Pure parts (unit tested)

    /// Stats-app maths: App = internal pages - purgeable pages; Wired; Compressed (all in pages).
    static func make(
        total: UInt64,
        pageSize: UInt64,
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressorPages: UInt64,
        swapUsed: UInt64 = 0,
        swapTotal: UInt64 = 0,
        pressureLevel: Int = 0,
        topProcesses: [Process] = []
    ) -> MemoryStats {
        MemoryStats(
            total: total,
            app: (internalPages > purgeablePages ? internalPages - purgeablePages : 0) * pageSize,
            wired: wiredPages * pageSize,
            compressed: compressorPages * pageSize,
            swapUsed: swapUsed,
            swapTotal: swapTotal,
            pressure: pressure(fromLevel: pressureLevel),
            topProcesses: topProcesses
        )
    }

    /// `kern.memorystatus_vm_pressure_level`: 1 normal, 2 warning, 4 critical.
    static func pressure(fromLevel level: Int) -> Pressure {
        switch level {
        case 1: return .normal
        case 2: return .warning
        case 4: return .critical
        default: return .unknown
        }
    }

    static func swap(from usage: xsw_usage) -> (used: UInt64, total: UInt64) {
        (usage.xsu_used, usage.xsu_total)
    }

    /// Parses `ps -axo rss=,comm=` (rss in KiB, comm may hold spaces), keeps the last path component of the name
    /// and returns the `limit` biggest. Duplicate names are not merged.
    static func topProcesses(fromPS output: String, limit: Int = 5) -> [Process] {
        var parsed: [Process] = []
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.drop(while: { $0 == " " })
            guard let space = trimmed.firstIndex(of: " "), let kib = UInt64(trimmed[..<space]) else { continue }
            let command = trimmed[space...].trimmingCharacters(in: .whitespaces)
            let name = command.split(separator: "/").last.map(String.init) ?? command
            guard !name.isEmpty else { continue }
            parsed.append(Process(name: name, bytes: kib * 1024))
        }
        return Array(parsed.sorted { $0.bytes > $1.bytes }.prefix(limit))
    }

    // MARK: Live

    /// A fresh reading, or nil when Mach or sysctl fails. Takes ~20-50 ms because of `ps`.
    static func sample() -> MemoryStats? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }

        var memsize: UInt64 = 0
        var memsizeLength = MemoryLayout<UInt64>.size
        guard sysctlbyname("hw.memsize", &memsize, &memsizeLength, nil, 0) == 0, memsize > 0 else { return nil }

        var swapUsage = xsw_usage()
        var swapLength = MemoryLayout<xsw_usage>.size
        let swap = sysctlbyname("vm.swapusage", &swapUsage, &swapLength, nil, 0) == 0 ? Self.swap(from: swapUsage) : (used: 0, total: 0)

        var level: Int32 = 0
        var levelLength = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &levelLength, nil, 0) != 0 { level = 0 }

        let ps = runProcess("/bin/ps", ["-axo", "rss=,comm="], errorOutput: .discarded)
        return make(
            total: memsize,
            pageSize: UInt64(vm_kernel_page_size),
            internalPages: UInt64(info.internal_page_count),
            purgeablePages: UInt64(info.purgeable_count),
            wiredPages: UInt64(info.wire_count),
            compressorPages: UInt64(info.compressor_page_count),
            swapUsed: swap.used,
            swapTotal: swap.total,
            pressureLevel: Int(level),
            topProcesses: ps.exitCode == 0 ? topProcesses(fromPS: ps.output) : []
        )
    }
}
