//
//  ReleaseNotes.swift
//  alfy-clean
//
//  "What's new": the notes of each release live here, and the first interactive run after an upgrade shows the
//  notes of every release since the version last seen, in a panel that waits for one key. The pure pieces
//  (`pending`, `panelLines`, the version compare) are unit-tested; `showIfUpgraded` ties them to the terminal.
//

import Foundation

struct ReleaseNote {
    enum Kind {
        case new, changed, fixed

        var label: String {
            switch self {
            case .new: return "NEW"
            case .changed: return "CHANGED"
            case .fixed: return "FIXED"
            }
        }

        var color: Print.Color {
            switch self {
            case .new: return .green
            case .changed: return .yellow
            case .fixed: return .cyan
            }
        }
    }

    struct Item {
        let kind: Kind
        let title: String
        let detail: String
    }

    let version: String
    let items: [Item]
}

enum ReleaseNotes {
    /// Newest first. Add the entry for a version when it is released: a test fails if the current one is missing.
    static let all: [ReleaseNote] = [
        ReleaseNote(version: "0.3.0", items: [
            .init(kind: .new, title: "RAM column",
                  detail: "A third column beside the inspector: usage, pressure, App / Wired / Compressed / Free, swap, top 5 processes. Needs a terminal about 128 columns wide."),
            .init(kind: .new, title: "Press r to refresh sizes",
                  detail: "Sizes are measured at start-up and on r only. No timer."),
            .init(kind: .new, title: "y goes ahead without Enter",
                  detail: "At yes/no prompts, one key is enough."),
            .init(kind: .changed, title: "Wider frame with the RAM column",
                  detail: "Up to 160 columns, only while the column shows."),
        ]),
        ReleaseNote(version: "0.2.0", items: [
            .init(kind: .new, title: "Notification sounds",
                  detail: "Synthesized in code: one when the menu is ready, another when a row has finished."),
            .init(kind: .new, title: "Logo on notifications",
                  detail: "Notifications carry the alfy-clean logo."),
            .init(kind: .new, title: "AI section",
                  detail: "Claude Code session folders in /private/tmp (option 19)."),
        ]),
    ]

    /// At most this many releases in one panel, newest first, so the panel fits a screen.
    static let maxShown = 3

    // MARK: Versions

    /// `0.3.0` → [0, 3, 0]; a part that isn't a number counts as 0.
    static func components(of version: String) -> [Int] {
        version.split(separator: ".").map { Int($0) ?? 0 }
    }

    /// True when `lhs` is an older version than `rhs` (missing parts count as 0).
    static func isOlder(_ lhs: String, than rhs: String) -> Bool {
        let a = components(of: lhs), b = components(of: rhs)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0, y = index < b.count ? b[index] : 0
            if x != y { return x < y }
        }
        return false
    }

    /// The releases to show: newer than `lastSeen`, no newer than `current`, newest first, at most `maxShown`.
    /// Nothing for a fresh install (`lastSeen` nil: there is nothing to compare against) or when not upgraded.
    static func pending(lastSeen: String?, current: String, notes: [ReleaseNote] = all) -> [ReleaseNote] {
        guard let lastSeen, isOlder(lastSeen, than: current) else { return [] }
        let fresh = notes.filter { isOlder(lastSeen, than: $0.version) && !isOlder(current, than: $0.version) }
        return Array(fresh.sorted { isOlder($1.version, than: $0.version) }.prefix(maxShown))
    }

    // MARK: Panel

    /// One rounded panel per release, as the lines to print. `width` is the whole panel width (borders included).
    /// `footer` goes under the last panel's items, above its closing border.
    static func panelLines(_ note: ReleaseNote, width: Int, footer: String? = nil) -> [String] {
        let inner = max(width - 4, 20)
        let tagWidth = 9
        let textWidth = max(inner - tagWidth, 10)
        let dim = Print.Color.dim.rawValue, bold = Print.Color.bold.rawValue
        let cyan = Print.Color.cyan.rawValue, reset = Print.Color.reset.rawValue

        func row(_ visible: String, _ styled: String) -> String {
            dim + "│" + reset + " " + styled + String(repeating: " ", count: max(inner - visible.count, 0)) + " " + dim + "│" + reset
        }

        let title = " What's new in \(note.version) "
        var out = [dim + "╭─" + reset + cyan + title + reset + dim + String(repeating: "─", count: max(width - 2 - title.count - 1, 0)) + "╮" + reset]
        out.append(row("", ""))
        for item in note.items {
            let tag = item.kind.label.padding(toLength: tagWidth, withPad: " ", startingAt: 0)
            let titleLines = wrap(item.title, width: textWidth)
            for (index, line) in titleLines.enumerated() {
                let lead = index == 0 ? item.kind.color.rawValue + bold + tag + reset : String(repeating: " ", count: tagWidth)
                out.append(row(String(repeating: " ", count: tagWidth) + line, lead + bold + line + reset))
            }
            for line in wrap(item.detail, width: textWidth) {
                out.append(row(String(repeating: " ", count: tagWidth) + line, String(repeating: " ", count: tagWidth) + dim + line + reset))
            }
            out.append(row("", ""))
        }
        if let footer {
            out.append(dim + "├" + String(repeating: "─", count: inner + 2) + "┤" + reset)
            for line in wrap(footer, width: inner) { out.append(row(line, dim + line + reset)) }
        }
        out.append(dim + "╰" + String(repeating: "─", count: inner + 2) + "╯" + reset)
        return out
    }

    /// Greedy word wrap by character count; a word longer than `width` is cut.
    static func wrap(_ text: String, width: Int) -> [String] {
        var lines: [String] = []
        var current = ""
        for word in text.split(separator: " ", omittingEmptySubsequences: true).map(String.init) {
            var word = word
            while word.count > width {
                if !current.isEmpty { lines.append(current); current = "" }
                lines.append(String(word.prefix(width)))
                word = String(word.dropFirst(width))
            }
            if current.isEmpty {
                current = word
            } else if current.count + 1 + word.count <= width {
                current += " " + word
            } else {
                lines.append(current)
                current = word
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines.isEmpty ? [""] : lines
    }

    static let footerText = "press any key to continue  •  alfy-clean --whats-new shows this again"

    /// The whole screen: the panels of `notes`, the footer under the last one.
    static func screenLines(_ notes: [ReleaseNote], columns: Int, footer: String? = footerText) -> [String] {
        let width = min(max(columns - 1, 44), 78)
        var out: [String] = []
        for (index, note) in notes.enumerated() {
            out += panelLines(note, width: width, footer: index == notes.count - 1 ? footer : nil)
        }
        return out
    }

    // MARK: Last version seen

    /// `~/Library/Caches/alfy-clean/last-version`, next to the cached sounds.
    static func defaultStoreURL() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("alfy-clean", isDirectory: true)
            .appendingPathComponent("last-version")
    }

    static func lastSeen(at url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @discardableResult
    static func record(_ version: String, at url: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try version.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    // MARK: Showing

    /// The first interactive run after an upgrade: prints the notes of the releases since the version last seen,
    /// waits for a key, and records the current version. A fresh install records it silently. If the version
    /// can't be recorded the notes still show, so they come back next run rather than being lost.
    static func showIfUpgraded(
        current: String = Constant.App.version,
        storeURL: URL? = defaultStoreURL(),
        columns: Int,
        print output: ([String]) -> Void,
        waitForKey: () -> Void
    ) {
        guard let storeURL else { return }
        let notes = pending(lastSeen: lastSeen(at: storeURL), current: current)
        if !notes.isEmpty {
            output([""] + screenLines(notes, columns: columns) + [""])
            waitForKey()
        }
        record(current, at: storeURL)
    }

    /// What `--whats-new` prints: the current release's panel, with no key to wait for.
    static func currentScreenLines(columns: Int, current: String = Constant.App.version) -> [String] {
        guard let note = all.first(where: { $0.version == current }) else { return ["No release notes for \(current)."] }
        return screenLines([note], columns: columns, footer: nil)
    }
}
