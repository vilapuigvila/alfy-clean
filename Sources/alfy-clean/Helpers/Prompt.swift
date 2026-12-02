//
//  Prompt.swift
//  
//
//  Created by albert vila on 6/4/22.
//

// https://github.com/marcoconti83/Corazza

import Darwin
import Foundation

final class Prompt {

    /// Inputs that represent no/false
    static let noSynonyms = Set(["no", "n"])
    
    /// Inputs that represent yes/trye
    static let yesSynonyms = Set(["yes", "y"])
    
    /// Text to print when it reads an invalid answer
    static let notValidAnswer = "Not a valid answer"
    
    /// Prompt for yes/no
    static let yesOrNoPrompt = "[Y]es or [N]o?"
    
    /// Prompt for choosing an option
    static let choosePrompt = "Choose an option"
    
    /// Separator for options
    static let optionsSeparator = "------------------------------------"
    
    public init() {}
    
    /// Prints a question on standard output, then reads an aswer from standard input.
    /// It will keep asking until it reads a valid answer.
    /// - parameter defaultAnswer: if not nil and no answer is read (empty line), it will return this
    public func ask(_ question: String? = nil, defaultAnswer: String? = nil) -> String {
        func defaultText() -> String {
            guard let defaultAnswer = defaultAnswer else { return "" }
            return " (default: \(defaultAnswer))"
        }

        while true {
            
            // question
            if let question = question {
                customPrint(question)
            }
            
            // print prompt
            customPrint(defaultText(), terminator: " > ")
            
            // parse answer
            guard let answer = customReadline(true)?.trim else {
                fatalError("EOF?")
            }
            if answer == "" {
                if let defaultAnswer = defaultAnswer {
                    return defaultAnswer
                }
                continue
            }
            return answer
        }
    }
    
    /// Prints a question on standard output, then reads a Yes/No answer
    /// from standard input. It keeps reading until it reads a valid answer
    /// Waits for one key, with no Enter needed, and discards what's left of a multi-byte key (an arrow key sends
    /// three bytes) so the next screen doesn't read the rest. Without a terminal it waits for a line instead.
    func pressAnyKey() {
        if TestableReadLineFunction == nil, isatty(STDIN_FILENO) == 1, readSingleKeyInRawMode() != nil {
            tcflush(STDIN_FILENO, TCIFLUSH)
            return
        }
        _ = customReadline(true)
    }

    /// - returns: true if it read a Yes, false if it read a No
    public func yesNo(_ question: String? = nil, defaultAnswer: Bool? = nil) -> Bool {
        
        // question
        if let question = question {
            customPrint(question)
        }
        func defaultText() -> String {
            guard let defaultAnswer = defaultAnswer else { return "" }
            let mapping = [true: "Y", false: "N"]
            return " (default: \(mapping[defaultAnswer]!))"
        }
        
        // In a terminal, a single y/n key answers at once: no Enter needed.
        let singleKey = TestableReadLineFunction == nil && isatty(STDIN_FILENO) == 1
        while true {
            // print prompt
            customPrint(Prompt.yesOrNoPrompt + defaultText(), terminator: " > ")

            if singleKey, let key = readSingleKeyInRawMode() {
                switch key {
                case CharacterKey.enter, CharacterKey.carriageReturn:
                    if let defaultAnswer = defaultAnswer {
                        customPrint("")
                        return defaultAnswer
                    }
                    continue
                case CharacterKey.y, CharacterKey.capitalY:
                    customPrint("y")
                    return true
                case CharacterKey.n, CharacterKey.capitalN:
                    customPrint("n")
                    return false
                default:
                    continue
                }
            }

            // parse answer
            guard let answer = customReadline(true)?.trim.lowercased() else {
                fatalError("EOF?")
            }
            if Prompt.noSynonyms.contains(answer) {
                return false
            }
            if Prompt.yesSynonyms.contains(answer) {
                return true
            }
            if let defaultAnswer = defaultAnswer , answer == "" {
                return defaultAnswer
            }
            customPrint(Prompt.notValidAnswer)
        }
    }
    
    /// Prints a question on standard output, then prints a series of options
    /// and reads one of the option from standard input. It keeps reading until
    /// it reads a valid answer
    /// - returns: the value of the option that was chosen
    public func options<T>(_ options: [T], question: String? = nil, defaultAnswer: T? = nil) -> T? {
        
        guard !options.isEmpty else { return nil}
        guard options.count > 1 else { return options[0] }
        
        // default?
        let defaultText = { () -> String in
            guard let defaultAnswer = defaultAnswer else { return "" }
            return " (default: \(defaultAnswer))"
        }
        
        while true {
            
            // question
            if let question = question {
                customPrint(question)
            }
            
            // print options
            customPrint(Prompt.optionsSeparator)
            for index in 0...options.count-1 {
                customPrint("\(index+1)\t\(options[index])")
            }
            customPrint(Prompt.optionsSeparator)
            customPrint(Prompt.choosePrompt + defaultText(), terminator: " > ")
            
            // parse answer
            guard let answer = customReadline(true)?.trim else {
                fatalError("EOF?")
            }
            if let defaultAnswer = defaultAnswer , answer == "" {
                return defaultAnswer
            }
            if let index = Int(answer) , (index > 0 && index <= options.count) {
                return options[index - 1]
            }
            customPrint(Prompt.notValidAnswer)
            customPrint("")
        }
    }

    /// Shows an interactive checkbox list in the terminal.
    /// Use Up/Down arrows to move, Space to toggle, and Enter to confirm.
    public func checkboxOptions<T>(
        _ options: [T],
        question: String? = nil,
        label: (T) -> String = { "\($0)" },
        detail: ((T) -> String?)? = nil,
        preselected: Set<Int> = [],
        singleChoice: Bool = false
    ) -> [T] {
        guard !options.isEmpty else { return [] }
        guard isatty(STDIN_FILENO) != 0 else {
            return lineInputCheckboxOptions(options, question: question, label: label, detail: detail)
        }

        let picked = runSelectionLoop(count: options.count, preselected: preselected, singleChoice: singleChoice) { focusedIndex, selectedIndexes in
            var lines: [String] = []
            if let question = question {
                lines.append(contentsOf: question.components(separatedBy: .newlines))
            }
            lines.append("\(Print.Color.dim.rawValue)↑/↓ move  •  space select  •  enter confirm  •  q cancel\(Print.Color.reset.rawValue)")
            lines.append("")

            // A description under every row, unless that would scroll the menu off the screen
            // (the redraw moves the cursor up by line count, so it must fit).
            let size = terminalSize()
            let headerLines = lines.count
            let fitsWithDetails = detail != nil && headerLines + options.count * 2 < size.rows
            let detailIndent = "      "

            for index in options.indices {
                let isFocused = index == focusedIndex
                let isSelected = selectedIndexes.contains(index)
                let focus = isFocused ? "❯" : " "
                let checkbox = isSelected ? "☑" : "☐"
                let line = "\(focus) \(checkbox) \(label(options[index]))"

                if isFocused {
                    lines.append("\(Print.Color.boldGreen.rawValue)\(line)\(Print.Color.reset.rawValue)")
                } else if isSelected {
                    lines.append("\(Print.Color.green.rawValue)\(line)\(Print.Color.reset.rawValue)")
                } else {
                    lines.append(line)
                }

                if let text = detail?(options[index]), fitsWithDetails || isFocused {
                    let room = max(size.columns - detailIndent.count - 1, 10)
                    let shown = text.count > room ? String(text.prefix(room - 1)) + "…" : text
                    lines.append("\(Print.Color.dim.rawValue)\(detailIndent)\(shown)\(Print.Color.reset.rawValue)")
                }
            }
            return lines
        }

        guard let picked else {
            return lineInputCheckboxOptions(options, question: question, label: label, detail: detail)
        }
        return picked.map { options[$0] }
    }

    /// Interactive size-ranked table: one line per row with a size bar, a detail box for the focused row
    /// and a running total. Returns the chosen row indexes.
    func checkboxTable(_ rows: [CheckboxTableRow], question: String? = nil) -> [Int] {
        guard !rows.isEmpty else { return [] }
        guard isatty(STDIN_FILENO) != 0 else {
            return lineInputCheckboxTable(rows, question: question)
        }

        let picked = runSelectionLoop(count: rows.count) { focusedIndex, selectedIndexes in
            CheckboxTableLayout(rows: rows, question: question, size: terminalSize())
                .lines(focused: focusedIndex, selected: selectedIndexes)
        }
        return picked ?? lineInputCheckboxTable(rows, question: question)
    }

    /// The main menu: like `checkboxTable`, but it re-measures in the background on `r` and
    /// keeps ticks and focus on the same options. Returns the picked option ids.
    func checkboxTable(_ snapshot: MenuSnapshot, autoRefresh: MenuAutoRefresh?) -> [Int] {
        guard !snapshot.rows.isEmpty else { return [] }
        guard isatty(STDIN_FILENO) != 0 else {
            return lineInputCheckboxTable(snapshot.rows, question: snapshot.question).map { snapshot.ids[$0] }
        }
        guard let autoRefresh else {
            return checkboxTable(snapshot.rows, question: snapshot.question).map { snapshot.ids[$0] }
        }

        let controller = MenuRefreshController(snapshot: snapshot, config: autoRefresh)
        // RAM column: sampled once now, then every 60 s on the key loop's tick (`ps` takes ~20-50 ms), independent
        // of the disk-size refresh.
        var ram = MemoryStats.sample()
        var ramSampledAt = Date()
        let hooks = SelectionLoopHooks(
            count: { controller.snapshot.rows.count },
            onTick: { focused, selected in
                let diskChanged = controller.tick(focused: &focused, selected: &selected)
                var ramChanged = false
                if Date().timeIntervalSince(ramSampledAt) >= 60 {
                    ramSampledAt = Date()
                    if let fresh = MemoryStats.sample(), fresh != ram {
                        ram = fresh
                        ramChanged = true
                    }
                }
                return diskChanged || ramChanged
            },
            onKey: { byte in byte == CharacterKey.r && controller.startRefresh() },
            pollMilliseconds: { controller.pollMilliseconds }
        )
        let picked = runSelectionLoop(count: snapshot.rows.count, hooks: hooks) { focusedIndex, selectedIndexes in
            let current = controller.snapshot
            return CheckboxTableLayout(rows: current.rows, question: current.question, size: terminalSize(), status: controller.status, loader: controller.loaderLine, ram: ram)
                .lines(focused: focusedIndex, selected: selectedIndexes)
        }
        guard let picked else {
            return lineInputCheckboxTable(snapshot.rows, question: snapshot.question).map { snapshot.ids[$0] }
        }
        return picked.map { controller.snapshot.ids[$0] }
    }

    private func lineInputCheckboxTable(_ rows: [CheckboxTableRow], question: String?) -> [Int] {
        checkboxOptions(
            Array(rows.indices),
            question: question,
            label: { "\(rows[$0].name)  \(rows[$0].size)  \(rows[$0].risk.label)" },
            detail: { rows[$0].summary }
        )
    }

    /// Raw-mode key loop shared by the checkbox menus. `draw` returns every line to show for the current
    /// focus and selection; the previous frame is erased before each redraw, so a frame must fit the screen.
    /// Returns the selected indexes (empty when cancelled), or nil if the terminal can't enter raw mode.
    private func runSelectionLoop(
        count: Int,
        preselected: Set<Int> = [],
        singleChoice: Bool = false,
        hooks: SelectionLoopHooks? = nil,
        draw: (_ focused: Int, _ selected: Set<Int>) -> [String]
    ) -> [Int]? {
        var selectedIndexes = preselected
        var focusedIndex = 0
        var renderedLineCount = 0
        // The row count can change when a menu refreshes itself.
        func rowCount() -> Int { hooks?.count() ?? count }

        guard let rawMode = TerminalRawMode() else { return nil }
        terminalWasResized = 0
        signal(SIGWINCH) { _ in terminalWasResized = 1 }
        defer {
            signal(SIGWINCH, SIG_DFL)
            rawMode.restore()
            writeTerminal("\u{001B}[?25h")
        }

        writeTerminal("\u{001B}[?25l")

        func render() {
            let lines = draw(focusedIndex, selectedIndexes)
            // One single write, no erase-then-draw: the terminal never paints a blank frame in between (this
            // flashed when the loader redrew ten times a second). Each line is overwritten in place, the leftovers
            // of a taller previous frame are cleared afterwards, and synchronized output (mode 2026, ignored by
            // terminals that don't know it) makes the whole update appear at once.
            var out = "\u{001B}[?2026h"
            if renderedLineCount > 0 { out += "\u{001B}[\(renderedLineCount)A" }
            out += "\r" + lines.map { "\u{001B}[2K" + $0 }.joined(separator: "\n") + "\n"
            out += "\u{001B}[J\u{001B}[?2026l"
            renderedLineCount = lines.count
            writeTerminal(out)
        }

        render()

        while true {
            if let hooks, hooks.onTick(&focusedIndex, &selectedIndexes) { render() }
            // Wait for a key, but wake up when the window or font size changes so the layout is redrawn to fit.
            guard waitForInput(milliseconds: hooks?.pollMilliseconds() ?? 200) else {
                if terminalWasResized != 0 {
                    terminalWasResized = 0
                    render()
                }
                continue
            }
            switch readTerminalKey() {
            case .up:
                focusedIndex = focusedIndex == 0 ? rowCount() - 1 : focusedIndex - 1
                render()
            case .down:
                focusedIndex = focusedIndex == rowCount() - 1 ? 0 : focusedIndex + 1
                render()
            case .space:
                if selectedIndexes.contains(focusedIndex) {
                    selectedIndexes.remove(focusedIndex)
                } else {
                    if singleChoice { selectedIndexes.removeAll() }
                    selectedIndexes.insert(focusedIndex)
                }
                render()
            case .enter:
                writeTerminal("\n")
                return selectedIndexes.sorted()
            case .character(let byte) where byte == CharacterKey.q:
                writeTerminal("\n")
                return []
            case .character(let byte) where byte == CharacterKey.k:
                focusedIndex = focusedIndex == 0 ? rowCount() - 1 : focusedIndex - 1
                render()
            case .character(let byte) where byte == CharacterKey.j:
                focusedIndex = focusedIndex == rowCount() - 1 ? 0 : focusedIndex + 1
                render()
            case .character(let byte) where hooks?.onKey(byte) == true:
                render()
            case .unknown, .character:
                continue
            }
        }
    }

    private func lineInputCheckboxOptions<T>(
        _ options: [T],
        question: String?,
        label: (T) -> String,
        detail: ((T) -> String?)? = nil
    ) -> [T] {
        while true {
            if let question = question {
                customPrint(question)
            }

            for index in options.indices {
                customPrint("  [\(index)] ☐ \(label(options[index]))")
                if let text = detail?(options[index]) {
                    customPrint("\(Print.Color.dim.rawValue)        \(text)\(Print.Color.reset.rawValue)")
                }
            }
            customPrint("")
            customPrint("Choose one or more options separated by commas", terminator: " › ")

            guard let answer = customReadline(true)?.trim else {
                fatalError("EOF?")
            }

            if answer.isEmpty {
                return []
            }

            let indexes = answer
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

            let parsedIndexes = indexes.compactMap(Int.init)
            let hasOnlyValidIndexes = parsedIndexes.count == indexes.count
                && parsedIndexes.allSatisfy { options.indices.contains($0) }

            if hasOnlyValidIndexes {
                return parsedIndexes.map { options[$0] }
            }

            customPrint(Prompt.notValidAnswer)
            customPrint("")
        }
    }
}

/// Optional extras for `runSelectionLoop` (nil for every picker except the self-refreshing main menu).
private struct SelectionLoopHooks {
    let count: () -> Int
    /// Called on every wake, before waiting for a key. Returns true to redraw.
    let onTick: (_ focused: inout Int, _ selected: inout Set<Int>) -> Bool
    /// Called for a character key the loop doesn't handle itself. Returns true to redraw.
    let onKey: (UInt8) -> Bool
    /// How long to wait for a key before the next wake.
    var pollMilliseconds: () -> Int32 = { 200 }
}

private enum TerminalKey {
    case up
    case down
    case space
    case enter
    case character(UInt8)
    case unknown
}

private enum CharacterKey {
    static let escape: UInt8 = 27
    static let leftBracket: UInt8 = 91
    static let arrowUp: UInt8 = 65
    static let arrowDown: UInt8 = 66
    static let enter: UInt8 = 10
    static let carriageReturn: UInt8 = 13
    static let space: UInt8 = 32
    static let j: UInt8 = 106
    static let k: UInt8 = 107
    static let q: UInt8 = 113
    static let r: UInt8 = 114
    static let y: UInt8 = 121
    static let capitalY: UInt8 = 89
    static let n: UInt8 = 110
    static let capitalN: UInt8 = 78
}

/// Reads one key without waiting for Enter. Nil when the terminal can't be put in raw mode or the read fails.
private func readSingleKeyInRawMode() -> UInt8? {
    guard let rawMode = TerminalRawMode() else { return nil }
    defer { rawMode.restore() }
    let data = FileHandle.standardInput.readData(ofLength: 1)
    return data.first
}

private final class TerminalRawMode {
    private var original = termios()
    private var restored = false

    init?() {
        guard tcgetattr(STDIN_FILENO, &original) == 0 else { return nil }

        var raw = original
        raw.c_lflag &= ~tcflag_t(ECHO | ICANON)

        guard tcsetattr(STDIN_FILENO, TCSANOW, &raw) == 0 else { return nil }
    }

    deinit {
        restore()
    }

    func restore() {
        guard !restored else { return }
        tcsetattr(STDIN_FILENO, TCSANOW, &original)
        restored = true
    }
}

/// Set by the SIGWINCH handler when the terminal changes size.
private var terminalWasResized: sig_atomic_t = 0

/// True when a key is waiting on stdin; false after the timeout or when a signal interrupts the wait.
private func waitForInput(milliseconds: Int32) -> Bool {
    var descriptor = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
    return poll(&descriptor, 1, milliseconds) > 0
}

private func readTerminalKey() -> TerminalKey {
    let data = FileHandle.standardInput.readData(ofLength: 1)
    guard let byte = data.first else { return .unknown }

    switch byte {
    case CharacterKey.enter, CharacterKey.carriageReturn:
        return .enter
    case CharacterKey.space:
        return .space
    case CharacterKey.escape:
        let sequence = FileHandle.standardInput.readData(ofLength: 2)
        guard sequence.count == 2,
              sequence[sequence.startIndex] == CharacterKey.leftBracket else {
            return .unknown
        }

        switch sequence[sequence.index(after: sequence.startIndex)] {
        case CharacterKey.arrowUp:
            return .up
        case CharacterKey.arrowDown:
            return .down
        default:
            return .unknown
        }
    default:
        return .character(byte)
    }
}

/// Terminal size, with a safe default when it can't be read.
func terminalSize() -> (rows: Int, columns: Int) {
    var size = winsize()
    guard ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0, size.ws_row > 0, size.ws_col > 0 else {
        return (24, 80)
    }
    return (Int(size.ws_row), Int(size.ws_col))
}

private func writeTerminal(_ string: String) {
    guard let data = string.data(using: .utf8) else { return }
    FileHandle.standardOutput.write(data)
}

typealias PrintFunction = ([Any], _ separator: String, _ terminator: String) -> Void
typealias ReadLineFunction = (_ stripNewLine: Bool) -> String?

/// Overridable print function for test
var TestablePrintFunction : PrintFunction? = nil

/// Overridable read line function for tests
var TestableReadLineFunction : ReadLineFunction? = nil

/// Prints using the standard print function, or the override if set
func customPrint(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    if let override = TestablePrintFunction {
        override(items, separator, terminator)
    } else {
        let itemsString = items.map { String(describing: $0) }.joined(separator: " ")
        print(itemsString, separator: separator, terminator: terminator)
    }
}

/// Prints using the standard print function, or the override if set
func customReadline(_ stripNewLine: Bool = false) -> String? {
    let standard : ReadLineFunction = readLine(strippingNewline:)
    let override = TestableReadLineFunction != nil ? TestableReadLineFunction! : standard
    return override(stripNewLine)
}

extension String {
    /// Returns self trimmed by removing spaces and newlines at the beginning and at the end
    public var trim : String {
        return self.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
    }
}
