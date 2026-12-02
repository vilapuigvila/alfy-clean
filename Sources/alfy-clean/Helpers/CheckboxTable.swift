//
//  CheckboxTable.swift
//
//  Rows and layout for the cleanup menu (`Prompt.checkboxTable`): a list on the left and an inspector
//  for the focused row on the right.
//

import Foundation

struct CheckboxTableRow {
    enum Risk {
        case bulk, safe, pick, slow, final, look

        /// One glyph for the list. Shapes differ, so the risk doesn't rely on color alone.
        var dot: String {
            switch self {
            case .safe: return "●"
            case .bulk, .pick: return "◆"
            case .final, .slow: return "▲"
            case .look: return "○"
            }
        }

        var label: String {
            switch self {
            case .bulk: return "Bulk · runs several cleanups"
            case .safe: return "Safe · rebuilds itself"
            case .pick: return "Pick which · you choose items next"
            case .slow: return "Careful · signs you out"
            case .final: return "Can't undo · gone for good"
            case .look: return "Look only · deletes nothing by itself"
            }
        }

        var color: Print.Color {
            switch self {
            case .bulk, .pick: return .cyan
            case .safe: return .green
            case .slow: return .yellow
            case .final: return .red
            case .look: return .dim
            }
        }
    }

    var name: String
    /// Section heading shown above the first row of each run of rows with the same group.
    var group = ""
    /// What choosing the row frees, for the running total.
    var bytes: UInt64
    /// Text for the size column, e.g. "62.2 GB", "~0 MB" or "scan".
    var size: String
    var risk: Risk
    /// Destructive enough to show in red, so the user notices it before ticking.
    var isWarning = false
    /// The size is partly estimated: the total shows "~".
    var isApproximate = false
    /// The size is a ceiling because the user picks items next: the total shows "up to".
    var isUpperBound = false
    /// A caution shown in yellow under the risk line, e.g. what must be closed first. Not cut off in the compact layouts.
    var warning: String?
    var summary: String
    var facts: [(label: String, value: String)]
}

/// Draws one frame: question, hint, the list (left) beside the inspector for the focused row (right), and the total.
/// On a narrow terminal the inspector goes under the list. If the frame is taller than the terminal it drops the
/// storage banner, then the section headings, and shrinks the inspector, because the redraw moves the cursor up
/// by the frame's line count.
struct CheckboxTableLayout {
    let rows: [CheckboxTableRow]
    let question: String?
    let size: (rows: Int, columns: Int)
    /// Shown at the end of the hint line (and adds the `r refresh` key); nil keeps the plain hint.
    var status: String? = nil
    /// While a refresh runs: an animated loader line shown instead of the key hint (keys stay listed after it).
    var loader: String? = nil
    /// Live RAM figures for a third column on the right; nil (or too narrow a terminal) keeps today's layout exactly.
    var ram: MemoryStats? = nil

    private enum InspectorStyle { case roomy, compact, minimal }
    private typealias Level = (fullQuestion: Bool, headings: Bool, inspector: InspectorStyle)
    private static let levels: [Level] = [
        (true, true, .roomy), (false, true, .roomy), (false, true, .compact), (false, false, .compact), (false, false, .minimal)
    ]

    private typealias C = Print.Color
    private typealias Cell = (text: String, visible: Int)

    /// Frame width cap: 124 as always, 160 only while the RAM column is shown.
    private static let normalCap = 124
    private static let wideCap = 160
    private let ramWidth = 30
    private let inspectorMinimum = 43

    /// The list column fits its longest row, so names are not cut short. The inspector keeps at least 43 columns.
    private func listWidth(cap: Int) -> Int {
        let outer = max(min(size.columns, cap) - 1, 44)
        let width = outer - 4
        let sizeWidth = max(rows.map { $0.size.count }.max() ?? 0, 6)
        let longestName = rows.map { $0.name.count }.max() ?? 0
        let needed = 4 + 2 + longestName + 2 + sizeWidth + 2 + 1     // "❯ ☐ " + name + gap + size + gap + dot
        return min(max(44, needed), max(width - 44, 44))
    }

    /// Frame width and list width. The RAM column is only shown when list + inspector minimum + RAM fit at the wide
    /// cap; otherwise everything is measured with the old cap, so such terminals look exactly as before.
    private var metrics: (width: Int, listWidth: Int, showRAM: Bool) {
        if ram != nil {
            let width = max(min(size.columns, Self.wideCap) - 1, 44) - 4
            let list = listWidth(cap: Self.wideCap)
            if width >= sideBySideMinimum, width >= list + inspectorMinimum + 2 * separator.count + ramWidth {
                return (width, list, true)
            }
        }
        return (max(min(size.columns, Self.normalCap) - 1, 44) - 4, listWidth(cap: Self.normalCap), false)
    }
    private var listWidth: Int { metrics.listWidth }
    private let separator = " │ "
    /// Below this width the inspector is stacked under the list instead of beside it.
    private let sideBySideMinimum = 88

    func lines(focused: Int, selected: Set<Int>) -> [String] {
        var frame: [String] = []
        for (index, level) in Self.levels.enumerated() {
            frame = build(level, focused: focused, selected: selected)
            if frame.count < size.rows || index == Self.levels.count - 1 { break }
        }
        return frame
    }

    private var hint: String {
        if let loader { return "\(loader)\(C.dim.rawValue)  •  enter confirm  •  q cancel" }
        guard let status else { return "↑/↓ move  •  space select  •  enter confirm  •  q cancel" }
        return "↑/↓ move  •  space select  •  r refresh  •  enter confirm  •  q cancel   \(status)"
    }

    // MARK: Frame

    private func build(_ level: Level, focused: Int, selected: Set<Int>) -> [String] {
        // The frame takes 4 columns: border + one space of padding on each side.
        let (width, listWidth, showRAM) = metrics
        let sideBySide = width >= sideBySideMinimum
        var out: [String] = []
        if level.fullQuestion { out.append("") }

        if let question = question {
            let questionLines = question.components(separatedBy: .newlines)
            if level.fullQuestion {
                out += questionLines
            } else if let last = questionLines.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                out.append(last)
            }
        }
        out.append(dim(hint))
        if level.fullQuestion { out.append("") }

        let list = listCells(focused: focused, selected: selected, showHeadings: level.headings)
        let row = rows[focused]

        if sideBySide, showRAM, let ram {
            let inspectorWidth = width - listWidth - 2 * separator.count - ramWidth
            let inspector = inspectorLines(row, width: inspectorWidth, style: level.inspector)
            let height = max(list.count, inspector.count)
            let memory = ramLines(ram, width: ramWidth, maxLines: height)
            for index in 0..<height {
                let left: Cell = index < list.count ? list[index] : ("", 0)
                let padding = String(repeating: " ", count: listWidth - left.visible)
                let middle = index < inspector.count ? inspector[index] : ""
                let middlePadding = String(repeating: " ", count: max(inspectorWidth - visibleCount(middle), 0))
                let right = index < memory.count ? memory[index] : ""
                out.append(left.text + padding + dim(separator) + middle + middlePadding + dim(separator) + right)
            }
        } else if sideBySide {
            let inspectorWidth = width - listWidth - separator.count
            let inspector = inspectorLines(row, width: inspectorWidth, style: level.inspector)
            for index in 0..<max(list.count, inspector.count) {
                let left: Cell = index < list.count ? list[index] : ("", 0)
                let padding = String(repeating: " ", count: listWidth - left.visible)
                let right = index < inspector.count ? inspector[index] : ""
                out.append(left.text + padding + dim(separator) + right)
            }
        } else {
            out += list.map { $0.text }
            out.append("")
            out += inspectorLines(row, width: width - 2, style: level.inspector == .minimal ? .minimal : .compact).map { "  " + $0 }
        }

        if level.fullQuestion { out.append("") }
        out.append(dim(String(repeating: "─", count: width)))
        out.append(footer(selected, width: width))
        if level.fullQuestion { out.append("") }
        return framed(out, inner: width)
    }

    /// Wraps the content in a rounded border with a title in the top edge.
    private func framed(_ content: [String], inner: Int) -> [String] {
        let title = " alfy-clean clean "
        let top = dim("╭─") + paint(title, .cyan) + dim(String(repeating: "─", count: max(inner + 1 - title.count, 0)) + "╮")
        let bottom = dim("╰" + String(repeating: "─", count: inner + 2) + "╯")
        let body = content.map { line -> String in
            let padding = String(repeating: " ", count: max(inner - visibleCount(line), 0))
            return dim("│") + " " + line + padding + " " + dim("│")
        }
        return [top] + body + [bottom]
    }

    private func visibleCount(_ text: String) -> Int {
        text.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression).count
    }

    // MARK: List

    private func listCells(focused: Int, selected: Set<Int>, showHeadings: Bool) -> [Cell] {
        let sizeWidth = max(rows.map { $0.size.count }.max() ?? 0, 6)
        let nameWidth = listWidth - 4 - 2 - sizeWidth - 2 - 1     // "❯ ☐ " + gap + size + gap + dot
        var cells: [Cell] = []

        for index in rows.indices {
            let row = rows[index]
            if showHeadings, !row.group.isEmpty, index == 0 || row.group != rows[index - 1].group {
                cells.append(heading(row.group))
            }

            let isFocused = index == focused
            let isSelected = selected.contains(index)
            let cursor = isFocused ? paint("❯", .boldGreen) : " "
            let checkbox = isSelected ? paint("☑", .green) : "☐"
            let name = padRight(fit(row.name, nameWidth), nameWidth)
            let shownName: String
            if row.isWarning {
                shownName = paint(name, isFocused ? .boldRed : .red)
            } else {
                shownName = isFocused ? paint(name, .boldGreen) : (isSelected ? paint(name, .green) : name)
            }
            let dotColor = row.isWarning ? C.red : row.risk.color
            let text = "\(cursor) \(checkbox) \(shownName)  \(padLeft(row.size, sizeWidth))  \(paint(row.risk.dot, dotColor))"
            cells.append((text, listWidth))
        }
        return cells
    }

    private func heading(_ title: String) -> Cell {
        let rule = String(repeating: "─", count: max(listWidth - title.count - 3, 2))
        let shown = title.uppercased()
        return ("  " + paint(shown, .cyan) + " " + dim(rule), 2 + shown.count + 1 + rule.count)
    }

    // MARK: Inspector

    /// The row's risk line. A warning row adds the "can't undo" line in red under it.
    private func riskLines(_ row: CheckboxTableRow) -> [String] {
        var lines = [paint("\(row.risk.dot) \(row.risk.label)", row.risk.color)]
        if row.isWarning {
            lines.append(paint("\(CheckboxTableRow.Risk.final.dot) \(CheckboxTableRow.Risk.final.label)", .red))
        }
        return lines
    }

    /// The row's caution, in yellow, wrapped to `maxLines`.
    private func warningLines(_ row: CheckboxTableRow, width: Int, maxLines: Int) -> [String] {
        guard let warning = row.warning else { return [] }
        return wrap("! " + warning, width: width, maxLines: maxLines).map { paint($0, .yellow) }
    }

    /// The focused row: name, size, risk, what it does and the facts.
    /// `roomy` adds blank lines and small headings, `compact` puts each fact on one line,
    /// `minimal` is just name and size, the risk and one line of what it does.
    private func inspectorLines(_ row: CheckboxTableRow, width: Int, style: InspectorStyle) -> [String] {
        var out: [String] = []

        if style == .minimal {
            let size = row.size
            out.append(paint(fit(row.name, max(width - size.count - 2, 1)), .bold) + "  " + dim(size))
            out += riskLines(row)
            out += warningLines(row, width: width, maxLines: 2)
            out += wrap(row.summary, width: width, maxLines: 1)
            return out
        }

        out.append(dim(fit(row.name, width)))
        out.append(paint(fit(row.size, width), .bold))
        out += riskLines(row)

        if style == .roomy {
            if row.warning != nil { out.append("") }
            out += warningLines(row, width: width, maxLines: 4)
            out.append("")
            out.append(dim("WHAT IT DOES"))
            out += wrap(row.summary, width: width, maxLines: 3)
            for fact in row.facts {
                out.append("")
                out.append(dim(fact.label.uppercased()))
                out += wrap(fact.value, width: width, maxLines: 2)
            }
        } else {
            out += warningLines(row, width: width, maxLines: 3)
            out += wrap(row.summary, width: width, maxLines: 2)
            let labelWidth = 11
            for fact in row.facts {
                let value = fit(fact.value, max(width - labelWidth, 1))
                out.append(dim(padRight(fact.label, labelWidth)) + value)
            }
        }
        return out
    }

    // MARK: RAM column

    /// The Stats-style memory panel, cut from the bottom to `maxLines` so it never makes the frame taller.
    private func ramLines(_ ram: MemoryStats, width: Int, maxLines: Int) -> [String] {
        func gb(_ bytes: UInt64) -> String { String(format: "%.1f", Double(bytes) / 1_073_741_824) }
        func pair(_ label: String, _ value: String) -> String {
            dim(padRight(label, 11)) + padLeft(value, max(width - 11, 0))
        }
        let percent = ram.usedPercent
        let color: C = percent >= 85 ? .red : (percent >= 60 ? .yellow : .green)
        let barWidth = width
        let filled = min(percent * barWidth / 100, barWidth)
        let bar = paint(String(repeating: "█", count: filled), color) + dim(String(repeating: "░", count: barWidth - filled))
        let pressure: (String, C)
        switch ram.pressure {
        case .normal: pressure = ("Normal", .green)
        case .warning: pressure = ("Warning", .yellow)
        case .critical: pressure = ("Critical", .red)
        case .unknown: pressure = ("Unknown", .dim)
        }

        var out: [String] = [
            paint("MEMORY", .cyan),
            paint("\(percent)%", color) + "  " + fit("\(gb(ram.used)) / \(gb(ram.total)) GB", width - 6),
            bar,
        ]
        out.append(dim(padRight("Pressure", 11)) + paint(pressure.0, pressure.1))
        out.append("")
        out.append(pair("App", "\(gb(ram.app)) GB"))
        out.append(pair("Wired", "\(gb(ram.wired)) GB"))
        out.append(pair("Compressed", "\(gb(ram.compressed)) GB"))
        out.append(pair("Free", "\(gb(ram.free)) GB"))
        out.append("")
        let swap = ram.swapTotal > 0 ? "\(gb(ram.swapUsed)) / \(gb(ram.swapTotal)) GB" : "\(gb(ram.swapUsed)) GB"
        out.append(pair("Swap", swap))
        if !ram.topProcesses.isEmpty {
            out.append("")
            out.append(dim("TOP PROCESSES"))
            for process in ram.topProcesses.prefix(5) {
                let size = gb(process.bytes) + " GB"
                out.append(padRight(fit(process.name, width - size.count - 1), width - size.count) + size)
            }
        }
        return Array(out.prefix(maxLines))
    }

    // MARK: Footer

    private func footer(_ selected: Set<Int>, width: Int) -> String {
        let chosen = selected.sorted().map { rows[$0] }
        guard !chosen.isEmpty else { return dim("Nothing selected") }

        let prefix = chosen.contains { $0.isUpperBound } ? "up to " : (chosen.contains { $0.isApproximate } ? "~" : "")
        let right = "will free \(prefix)\(DiskUsage.format(chosen.reduce(0) { $0 + $1.bytes }))"
        let names = chosen.map { $0.name }.joined(separator: ", ")
        let left = fit("\(chosen.count) selected: \(names)", max(width - right.count - 2, 10))
        let gap = String(repeating: " ", count: max(width - left.count - right.count, 2))
        return left + gap + paint(right, .green)
    }

    // MARK: Text helpers (widths are in characters, so rows must not contain emoji)

    private func paint(_ text: String, _ color: C) -> String {
        "\(color.rawValue)\(text)\(C.reset.rawValue)"
    }

    private func dim(_ text: String) -> String {
        paint(text, .dim)
    }

    private func fit(_ text: String, _ width: Int) -> String {
        guard text.count > width else { return text }
        return String(text.prefix(max(width - 1, 0))) + "…"
    }

    private func padRight(_ text: String, _ width: Int) -> String {
        text + String(repeating: " ", count: max(width - text.count, 0))
    }

    private func padLeft(_ text: String, _ width: Int) -> String {
        String(repeating: " ", count: max(width - text.count, 0)) + text
    }

    private func wrap(_ text: String, width: Int, maxLines: Int) -> [String] {
        var lines: [String] = []
        var current = ""
        for word in text.split(separator: " ") {
            if current.isEmpty {
                current = String(word)
            } else if current.count + 1 + word.count <= width {
                current += " " + word
            } else {
                lines.append(current)
                current = String(word)
            }
        }
        if !current.isEmpty { lines.append(current) }

        if lines.count > maxLines {
            lines = Array(lines.prefix(maxLines))
            let last = lines[maxLines - 1]
            lines[maxLines - 1] = last.count >= width ? String(last.prefix(width - 1)) + "…" : last + "…"
        }
        return lines.map { fit($0, width) }
    }
}
