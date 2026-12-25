import AppKit
import SwiftUI

/// Lightweight native `NSTextView` wrapper providing Markdown editing conveniences
/// with zero third-party dependencies and full Chinese IME / Undo support.
struct MarkdownTextEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let textView = MarkdownNSTextView()
        textView.delegate = context.coordinator
        textView.string = text
        textView.font = .systemFont(ofSize: NSFont.systemFontSize + 0.5)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .labelColor
        textView.isRichText = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.usesFindBar = true

        // Disable smart substitutions so Markdown punctuation stays literal
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false

        textView.textContainerInset = NSSize(width: 6, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: scrollView.contentSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )

        scrollView.documentView = textView
        textView.applyMarkdownHighlighting()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? MarkdownNSTextView else { return }
        if !textView.hasMarkedText() && textView.string != text {
            let previousSelection = textView.selectedRange()
            textView.string = text
            let maxLocation = (text as NSString).length
            let safeLocation = min(previousSelection.location, maxLocation)
            let safeLength = min(previousSelection.length, maxLocation - safeLocation)
            textView.setSelectedRange(NSRange(location: safeLocation, length: safeLength))
            textView.applyMarkdownHighlighting()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownTextEditor

        init(_ parent: MarkdownTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? MarkdownNSTextView else { return }
            guard !textView.hasMarkedText() else { return }
            if parent.text != textView.string {
                parent.text = textView.string
            }
            textView.applyMarkdownHighlighting()
        }
    }
}

final class MarkdownNSTextView: NSTextView {
    /// Pair mapping for wrapping selected text.
    private static let wrapPairs: [String: (prefix: String, suffix: String)] = [
        "*": ("*", "*"),
        "~": ("~", "~"),
        "`": ("`", "`"),
        "_": ("_", "_"),
        "\"": ("\"", "\""),
        "'": ("'", "'"),
        "(": ("(", ")"),
        "[": ("[", "]"),
        "{": ("{", "}"),
        "<": ("<", ">"),
        "“": ("“", "”"),
        "「": ("「", "」"),
        "《": ("《", "》"),
        "（": ("（", "）"),
        "【": ("【", "】"),
    ]

    override func keyDown(with event: NSEvent) {
        // Never intercept keys while IME composition (e.g. Pinyin) is active
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }

        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])

        // Markdown shortcuts
        if mods == .command, let key = event.charactersIgnoringModifiers?.lowercased() {
            switch key {
            case "b":
                toggleWrap(prefix: "**", suffix: "**")
                return
            case "i":
                toggleWrap(prefix: "*", suffix: "*")
                return
            case "e":
                toggleWrap(prefix: "`", suffix: "`")
                return
            case "k":
                insertLink()
                return
            default:
                break
            }
        }

        if mods == [.command, .shift], let key = event.charactersIgnoringModifiers?.lowercased(), key == "x" {
            toggleWrap(prefix: "~~", suffix: "~~")
            return
        }

        // Tab / Shift+Tab indentation (2 spaces, matching VuePress markdown lists)
        if event.keyCode == 48,
           !mods.contains(.command),
           !mods.contains(.control),
           !mods.contains(.option) {
            handleIndentation(outdent: mods.contains(.shift))
            return
        }

        // Smart list continuation on Return
        if (event.keyCode == 36 || event.keyCode == 76), mods.isEmpty, selectedRange().length == 0 {
            if handleListContinuation() {
                return
            }
        }

        // Wrap selected text when typing Markdown/pair delimiters
        if selectedRange().length > 0,
           !mods.contains(.command),
           !mods.contains(.control),
           !mods.contains(.option),
           let chars = event.characters,
           chars.count == 1,
           let pair = Self.wrapPairs[chars] {
            wrapSelection(prefix: pair.prefix, suffix: pair.suffix)
            return
        }

        super.keyDown(with: event)
    }

    // MARK: - Wrap / Toggle Helpers

    private func wrapSelection(prefix: String, suffix: String) {
        let nsText = string as NSString
        let range = selectedRange()
        guard range.length > 0, NSMaxRange(range) <= nsText.length else { return }

        let selected = nsText.substring(with: range)
        let replacement = prefix + selected + suffix
        if shouldChangeText(in: range, replacementString: replacement) {
            replaceCharacters(in: range, with: replacement)
            didChangeText()
            // Keep inner text selected so pressing `*` twice upgrades `*text*` -> `**text**`
            let prefixLength = (prefix as NSString).length
            setSelectedRange(NSRange(location: range.location + prefixLength, length: range.length))
        }
    }

    private func toggleWrap(prefix: String, suffix: String) {
        let nsText = string as NSString
        let range = selectedRange()
        let pLen = (prefix as NSString).length
        let sLen = (suffix as NSString).length

        guard range.location >= 0, NSMaxRange(range) <= nsText.length else { return }

        if range.length == 0 {
            let insertion = prefix + suffix
            if shouldChangeText(in: range, replacementString: insertion) {
                replaceCharacters(in: range, with: insertion)
                didChangeText()
                setSelectedRange(NSRange(location: range.location + pLen, length: 0))
            }
            return
        }

        let selected = nsText.substring(with: range)

        // Case 1: surrounding text already has prefix + suffix -> unwrap
        if range.location >= pLen && NSMaxRange(range) + sLen <= nsText.length {
            let beforeRange = NSRange(location: range.location - pLen, length: pLen)
            let afterRange = NSRange(location: NSMaxRange(range), length: sLen)
            if nsText.substring(with: beforeRange) == prefix && nsText.substring(with: afterRange) == suffix {
                let outerRange = NSRange(location: beforeRange.location, length: range.length + pLen + sLen)
                if shouldChangeText(in: outerRange, replacementString: selected) {
                    replaceCharacters(in: outerRange, with: selected)
                    didChangeText()
                    setSelectedRange(NSRange(location: beforeRange.location, length: range.length))
                }
                return
            }
        }

        // Case 2: selection itself starts/ends with prefix + suffix -> unwrap
        if selected.hasPrefix(prefix) && selected.hasSuffix(suffix) && (selected as NSString).length >= pLen + sLen {
            let innerRange = NSRange(location: pLen, length: (selected as NSString).length - pLen - sLen)
            let inner = (selected as NSString).substring(with: innerRange)
            if shouldChangeText(in: range, replacementString: inner) {
                replaceCharacters(in: range, with: inner)
                didChangeText()
                setSelectedRange(NSRange(location: range.location, length: innerRange.length))
            }
            return
        }

        // Case 3: wrap selection
        wrapSelection(prefix: prefix, suffix: suffix)
    }

    private func insertLink() {
        let nsText = string as NSString
        let range = selectedRange()
        guard range.location >= 0, NSMaxRange(range) <= nsText.length else { return }

        if range.length == 0 {
            let template = "[](url)"
            if shouldChangeText(in: range, replacementString: template) {
                replaceCharacters(in: range, with: template)
                didChangeText()
                setSelectedRange(NSRange(location: range.location + 1, length: 0))
            }
        } else {
            let selected = nsText.substring(with: range)
            let replacement = "[\(selected)](url)"
            if shouldChangeText(in: range, replacementString: replacement) {
                replaceCharacters(in: range, with: replacement)
                didChangeText()
                let urlStart = range.location + (selected as NSString).length + 3
                setSelectedRange(NSRange(location: urlStart, length: 3))
            }
        }
    }

    // MARK: - Smart List Continuation

    private func handleListContinuation() -> Bool {
        let nsText = string as NSString
        let cursor = selectedRange().location
        let lineRange = nsText.lineRange(for: NSRange(location: cursor, length: 0))
        let beforeCursorRange = NSRange(location: lineRange.location, length: cursor - lineRange.location)
        let lineBeforeCursor = nsText.substring(with: beforeCursorRange)

        // Unordered list: "- ", "* ", "+ "
        if let match = firstMatch(in: lineBeforeCursor, pattern: #"^(\s*)([-*+])\s+(.*)$"#) {
            let indent = substring(lineBeforeCursor, match.range(at: 1))
            let marker = substring(lineBeforeCursor, match.range(at: 2))
            let content = substring(lineBeforeCursor, match.range(at: 3))
            if content.trimmingCharacters(in: .whitespaces).isEmpty {
                // Exit empty list item
                if shouldChangeText(in: beforeCursorRange, replacementString: "") {
                    replaceCharacters(in: beforeCursorRange, with: "")
                    didChangeText()
                }
            } else {
                insertText("\n\(indent)\(marker) ", replacementRange: selectedRange())
            }
            return true
        }

        // Ordered list: "1. ", "2. ", ...
        if let match = firstMatch(in: lineBeforeCursor, pattern: #"^(\s*)(\d+)\.\s+(.*)$"#) {
            let indent = substring(lineBeforeCursor, match.range(at: 1))
            let numberString = substring(lineBeforeCursor, match.range(at: 2))
            let content = substring(lineBeforeCursor, match.range(at: 3))
            if content.trimmingCharacters(in: .whitespaces).isEmpty {
                if shouldChangeText(in: beforeCursorRange, replacementString: "") {
                    replaceCharacters(in: beforeCursorRange, with: "")
                    didChangeText()
                }
            } else if let num = Int(numberString) {
                insertText("\n\(indent)\(num + 1). ", replacementRange: selectedRange())
            } else {
                return false
            }
            return true
        }

        return false
    }

    private func firstMatch(in text: String, pattern: String) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    private func substring(_ text: String, _ range: NSRange) -> String {
        (text as NSString).substring(with: range)
    }

    // MARK: - Tab / Shift+Tab Indentation

    private func handleIndentation(outdent: Bool) {
        let indentUnit = "  "
        let nsText = string as NSString
        let selection = selectedRange()

        // Plain single-line cursor with no selection on Tab: insert spaces directly
        if !outdent && selection.length == 0 {
            let lineRange = nsText.lineRange(for: selection)
            let line = nsText.substring(with: lineRange)
            let isListLine = firstMatch(in: line, pattern: #"^\s*([-*+]|\d+\.)\s"#) != nil
            if !isListLine {
                insertText(indentUnit, replacementRange: selection)
                return
            }
        }

        // Indent or outdent every line touched by the selection
        let blockRange = nsText.lineRange(for: selection)
        let blockText = nsText.substring(with: blockRange)
        let lines = blockText.components(separatedBy: "\n")

        var newLines: [String] = []
        var firstLineDelta = 0
        var totalDelta = 0

        for (index, line) in lines.enumerated() {
            // Avoid indenting the trailing empty segment created by a terminating "\n"
            if index == lines.count - 1 && line.isEmpty && lines.count > 1 {
                newLines.append(line)
                continue
            }

            if outdent {
                if line.hasPrefix(indentUnit) {
                    newLines.append(String(line.dropFirst(indentUnit.count)))
                    if index == 0 { firstLineDelta = -indentUnit.count }
                    totalDelta -= indentUnit.count
                } else if line.hasPrefix("\t") || line.hasPrefix(" ") {
                    newLines.append(String(line.dropFirst(1)))
                    if index == 0 { firstLineDelta = -1 }
                    totalDelta -= 1
                } else {
                    newLines.append(line)
                }
            } else {
                newLines.append(indentUnit + line)
                if index == 0 { firstLineDelta = indentUnit.count }
                totalDelta += indentUnit.count
            }
        }

        let replacement = newLines.joined(separator: "\n")
        guard replacement != blockText else { return }

        if shouldChangeText(in: blockRange, replacementString: replacement) {
            replaceCharacters(in: blockRange, with: replacement)
            didChangeText()

            let newLocation = max(blockRange.location, selection.location + firstLineDelta)
            let newLength = selection.length == 0
                ? 0
                : max(0, selection.length + (totalDelta - firstLineDelta))
            let maxLen = (string as NSString).length
            let clampedLoc = min(newLocation, maxLen)
            let clampedLen = min(newLength, maxLen - clampedLoc)
            setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
        }
    }

    // MARK: - Lightweight Markdown Syntax Highlighting

    func applyMarkdownHighlighting() {
        guard let storage = textStorage, !hasMarkedText() else { return }

        let baseSize = NSFont.systemFontSize + 0.5
        let baseFont = NSFont.systemFont(ofSize: baseSize)
        let boldFont = NSFont.boldSystemFont(ofSize: baseSize)
        let italicFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
        let codeFont = NSFont.monospacedSystemFont(ofSize: baseSize - 0.5, weight: .regular)
        let listMarkerFont = NSFont.monospacedSystemFont(ofSize: baseSize, weight: .semibold)

        let fullRange = NSRange(location: 0, length: storage.length)
        let savedSelection = selectedRange()

        let baseAttributes: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: NSColor.labelColor,
        ]
        typingAttributes = baseAttributes

        guard fullRange.length > 0 else { return }

        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: fullRange)

        let text = storage.string

        // Headings (# ...)
        applyRegex(#"^(#{1,6})(\s+.*)$"#, options: [.anchorsMatchLines], in: text, to: storage) { match in
            let full = match.range
            let hashes = match.range(at: 1)
            storage.addAttributes([.font: boldFont, .foregroundColor: NSColor.systemBlue], range: full)
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: hashes)
        }

        // Blockquotes (> ...)
        applyRegex(#"^(>)(\s?.*)$"#, options: [.anchorsMatchLines], in: text, to: storage) { match in
            storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: match.range)
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: match.range(at: 1))
        }

        // List markers (-, *, +, 1.)
        applyRegex(#"^\s*([-*+]|\d+\.)(?=\s)"#, options: [.anchorsMatchLines], in: text, to: storage) { match in
            let markerRange = match.range(at: 1)
            storage.addAttributes([.font: listMarkerFont, .foregroundColor: NSColor.systemOrange], range: markerRange)
        }

        // Bold (**text** or __text__)
        applyRegex(#"(\*\*|__)([^\n]+?)\1"#, options: [], in: text, to: storage) { match in
            let full = match.range
            let delimLen = match.range(at: 1).length
            storage.addAttribute(.font, value: boldFont, range: full)
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: NSRange(location: full.location, length: delimLen))
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: NSRange(location: NSMaxRange(full) - delimLen, length: delimLen))
        }

        // Italic (*text*)
        applyRegex(#"(?<!\*)\*(?!\*)([^*\n]+)(?<!\*)\*(?!\*)"#, options: [], in: text, to: storage) { match in
            let full = match.range
            storage.addAttribute(.font, value: italicFont, range: full)
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: NSRange(location: full.location, length: 1))
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: NSRange(location: NSMaxRange(full) - 1, length: 1))
        }

        // Strikethrough (~~text~~)
        applyRegex(#"(~~)([^~\n]+)(~~)"#, options: [], in: text, to: storage) { match in
            let full = match.range
            storage.addAttributes([
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .foregroundColor: NSColor.secondaryLabelColor,
            ], range: full)
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: match.range(at: 1))
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: match.range(at: 3))
        }

        // Links ([text](url))
        applyRegex(#"(\[)([^\]\n]+)(\]\()([^)\n]+)(\))"#, options: [], in: text, to: storage) { match in
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: match.range(at: 1))
            storage.addAttributes([
                .foregroundColor: NSColor.systemBlue,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ], range: match.range(at: 2))
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: match.range(at: 3))
            storage.addAttribute(.foregroundColor, value: NSColor.systemTeal, range: match.range(at: 4))
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: match.range(at: 5))
        }

        // Inline code (`code`) applied last so markers inside code stay literal
        applyRegex(#"`[^`\n]+`"#, options: [], in: text, to: storage) { match in
            storage.addAttributes([
                .font: codeFont,
                .foregroundColor: NSColor.systemIndigo,
                .backgroundColor: NSColor.quaternaryLabelColor,
            ], range: match.range)
        }

        storage.endEditing()

        if selectedRange() != savedSelection {
            setSelectedRange(savedSelection)
        }
    }

    private func applyRegex(
        _ pattern: String,
        options: NSRegularExpression.Options,
        in text: String,
        to storage: NSTextStorage,
        handler: (NSTextCheckingResult) -> Void
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
        let fullRange = NSRange(location: 0, length: storage.length)
        for match in regex.matches(in: text, range: fullRange) {
            handler(match)
        }
    }
}
