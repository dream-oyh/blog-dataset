import Foundation

/// Reads and surgically updates `<template #slot>...</template>` blocks inside VuePress markdown tables
/// without touching any markdown content outside the target container tag.
enum MarkdownSlotService {
    struct SlotUpdate {
        let oldSlotKey: String?
        let newSlotKey: String
        let note: String
    }

    static func readSlots(repoURL: URL, target: MarkdownContainerTarget) -> [String: String] {
        let fileURL = repoURL.appendingPathComponent(target.relativePath)
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8),
              let innerRange = containerInnerRange(in: content, target: target) else {
            return [:]
        }

        let inner = String(content[innerRange])
        return parseSlots(in: inner)
    }

    static func applyUpdates(
        repoURL: URL,
        target: MarkdownContainerTarget,
        updates: [SlotUpdate],
        removedKeys: Set<String> = []
    ) throws {
        guard !updates.isEmpty || !removedKeys.isEmpty else { return }

        let fileURL = repoURL.appendingPathComponent(target.relativePath)
        let original = try String(contentsOf: fileURL, encoding: .utf8)
        guard let innerRange = containerInnerRange(in: original, target: target) else {
            throw NSError(
                domain: "MarkdownSlotService",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "未在 \(target.relativePath) 中找到容器 \(target.openTag)"]
            )
        }

        var inner = String(original[innerRange])
        var didChange = false

        // Remove deleted entries' slots first
        for key in removedKeys {
            if let next = replaceOrRemoveSlot(in: inner, oldKey: key, newKey: key, note: "") {
                inner = next
                didChange = true
            }
        }

        for update in updates {
            let cleanNote = normalizeNote(update.note)
            let lookupKey = (update.oldSlotKey?.isEmpty == false) ? update.oldSlotKey! : update.newSlotKey
            let existing = parseSlots(in: inner)
            let oldNormalized = existing[lookupKey].map(normalizeNote)

            // Skip completely untouched slots (and don't insert empty templates)
            if oldNormalized == cleanNote && lookupKey == update.newSlotKey {
                continue
            }
            if oldNormalized == nil && cleanNote.isEmpty {
                continue
            }

            if let updated = replaceOrRemoveSlot(
                in: inner,
                oldKey: lookupKey,
                newKey: update.newSlotKey,
                note: cleanNote
            ) {
                inner = updated
                didChange = true
            } else if !cleanNote.isEmpty {
                let block = "\n<template #\(update.newSlotKey)>\n\n\(cleanNote)\n\n</template>\n"
                if inner.hasSuffix("\n") {
                    inner += block
                } else {
                    inner += "\n" + block
                }
                didChange = true
            }
        }

        guard didChange else { return }

        var result = original
        result.replaceSubrange(innerRange, with: inner)
        try result.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    // MARK: - Internal Parsing

    private static func containerInnerRange(
        in content: String,
        target: MarkdownContainerTarget
    ) -> Range<String.Index>? {
        guard let openRange = content.range(of: target.openTag) else { return nil }
        guard let closeRange = content.range(
            of: target.closeTag,
            range: openRange.upperBound..<content.endIndex
        ) else {
            return nil
        }
        return openRange.upperBound..<closeRange.lowerBound
    }

    private static func parseSlots(in inner: String) -> [String: String] {
        let pattern = #"<template\s+#([^>\s]+)\s*>([\s\S]*?)</template>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [:] }
        let nsRange = NSRange(inner.startIndex..<inner.endIndex, in: inner)
        var slots: [String: String] = [:]

        for match in regex.matches(in: inner, range: nsRange) {
            guard let nameRange = Range(match.range(at: 1), in: inner),
                  let bodyRange = Range(match.range(at: 2), in: inner) else {
                continue
            }
            let name = String(inner[nameRange])
            let body = normalizeNote(String(inner[bodyRange]))
            slots[name] = body
        }
        return slots
    }

    private static func replaceOrRemoveSlot(
        in inner: String,
        oldKey: String,
        newKey: String,
        note: String
    ) -> String? {
        let escapedKey = NSRegularExpression.escapedPattern(for: oldKey)
        let pattern = #"<template\s+#"# + escapedKey + #"\s*>[\s\S]*?</template>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(inner.startIndex..<inner.endIndex, in: inner)
        guard let match = regex.firstMatch(in: inner, range: nsRange),
              let matchRange = Range(match.range, in: inner) else {
            return nil
        }

        var updated = inner
        if note.isEmpty {
            // Remove block along with at most one trailing newline to keep spacing tidy
            var end = matchRange.upperBound
            if end < updated.endIndex && updated[end] == "\n" {
                end = updated.index(after: end)
            }
            updated.removeSubrange(matchRange.lowerBound..<end)
        } else {
            let replacement = "<template #\(newKey)>\n\n\(note)\n\n</template>"
            updated.replaceSubrange(matchRange, with: replacement)
        }
        return updated
    }

    private static func normalizeNote(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
