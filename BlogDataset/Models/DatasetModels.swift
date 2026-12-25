import Foundation

// MARK: - Dataset Kind

enum DatasetKind: String, CaseIterable, Identifiable, Hashable {
    case games
    case singles
    case albums
    case booksZh
    case booksEn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .games: return "游戏"
        case .singles: return "单曲"
        case .albums: return "专辑"
        case .booksZh: return "中文书单"
        case .booksEn: return "英文书单"
        }
    }

    var singularTitle: String {
        switch self {
        case .games: return "游戏"
        case .singles: return "单曲"
        case .albums: return "专辑"
        case .booksZh: return "中文书"
        case .booksEn: return "英文书"
        }
    }

    var symbolName: String {
        switch self {
        case .games: return "gamecontroller.fill"
        case .singles: return "music.note"
        case .albums: return "opticaldisc.fill"
        case .booksZh: return "book.fill"
        case .booksEn: return "text.book.closed.fill"
        }
    }

    var jsonRelativePath: String {
        switch self {
        case .games: return "src/.vuepress/data/games.json"
        case .singles: return "src/.vuepress/data/music_singles.json"
        case .albums: return "src/.vuepress/data/music_albums.json"
        case .booksZh: return "src/.vuepress/data/readBooks_zh.json"
        case .booksEn: return "src/.vuepress/data/readBooks_en.json"
        }
    }

    var markdownTarget: MarkdownContainerTarget {
        switch self {
        case .games:
            return .init(
                relativePath: "src/articles/game.md",
                openTag: "<gameTable>",
                closeTag: "</gameTable>"
            )
        case .singles:
            return .init(
                relativePath: "src/articles/music.md",
                openTag: "<singleTable>",
                closeTag: "</singleTable>"
            )
        case .albums:
            return .init(
                relativePath: "src/articles/music.md",
                openTag: "<albumTable>",
                closeTag: "</albumTable>"
            )
        case .booksZh:
            return .init(
                relativePath: "src/articles/read.md",
                openTag: "<bookList database='zh'>",
                closeTag: "</bookList>"
            )
        case .booksEn:
            return .init(
                relativePath: "src/articles/read.md",
                openTag: "<bookList database='en'>",
                closeTag: "</bookList>"
            )
        }
    }
}

struct MarkdownContainerTarget: Hashable {
    let relativePath: String
    let openTag: String
    let closeTag: String
}

// MARK: - Shared Meta Config

struct MetaConfig: Codable, Equatable {
    var gameStatuses: [String]
    var gameCategories: [String]
    var bookStatuses: [String]

    static let fallback = MetaConfig(
        gameStatuses: ["游玩中", "已完成", "已放弃"],
        gameCategories: ["类银", "跳跃", "魂类", "休闲", "肉鸽", "双人", "知识锁"],
        bookStatuses: ["read", "reading", "dropped"]
    )
}

// MARK: - Game

struct GameScores: Codable, Equatable {
    var feel: Double?
    var art: Double?
    var narrative: Double?
    var difficulty: Double?

    var isEmpty: Bool {
        feel == nil && art == nil && narrative == nil && difficulty == nil
    }

    /// Average matches `gameTable.vue`: mean of feel, art, narrative (excludes difficulty).
    var average: Double? {
        let values = [feel, art, narrative].compactMap { $0 }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}

struct GameRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var slot: String?
    var status: String?
    var category: [String]?
    var scores: GameScores?

    /// Not persisted to JSON; synced with `src/articles/game.md`.
    var note: String = ""
    var originalSlotKey: String? = nil

    var effectiveSlotKey: String {
        let trimmedSlot = slot?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmedSlot.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines) : trimmedSlot
    }

    enum CodingKeys: String, CodingKey {
        case name, slot, status, category, scores
    }

    init(
        id: UUID = UUID(),
        name: String = "",
        slot: String? = nil,
        status: String? = "游玩中",
        category: [String]? = [],
        scores: GameScores? = nil,
        note: String = "",
        originalSlotKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.slot = slot
        self.status = status
        self.category = category
        self.scores = scores
        self.note = note
        self.originalSlotKey = originalSlotKey
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = UUID()
        self.name = try container.decode(String.self, forKey: .name)
        self.slot = try container.decodeIfPresent(String.self, forKey: .slot)
        self.status = try container.decodeIfPresent(String.self, forKey: .status)
        if let list = try? container.decodeIfPresent([String].self, forKey: .category) {
            self.category = list
        } else if let single = try? container.decodeIfPresent(String.self, forKey: .category) {
            self.category = [single]
        } else {
            self.category = nil
        }
        self.scores = try container.decodeIfPresent(GameScores.self, forKey: .scores)
        self.note = ""
        self.originalSlotKey = nil
    }
}

// MARK: - Music

struct MusicScores: Codable, Equatable {
    var melody: Double?
    var production: Double?
    var narrative: Double?
    var vibe: Double?

    var isEmpty: Bool {
        melody == nil && production == nil && narrative == nil && vibe == nil
    }

    var average: Double? {
        let values = [melody, production, narrative, vibe].compactMap { $0 }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}

struct MusicRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var slot: String?
    var album: String?
    var artist: String
    var scores: MusicScores?
    var tags: [String]?

    /// Not persisted to JSON; synced with `src/articles/music.md`.
    var note: String = ""
    var originalSlotKey: String? = nil

    var effectiveSlotKey: String {
        let trimmedSlot = slot?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmedSlot.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines) : trimmedSlot
    }

    enum CodingKeys: String, CodingKey {
        case name, slot, album, artist, scores, tags
    }

    init(
        id: UUID = UUID(),
        name: String = "",
        slot: String? = nil,
        album: String? = nil,
        artist: String = "",
        scores: MusicScores? = nil,
        tags: [String]? = [],
        note: String = "",
        originalSlotKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.slot = slot
        self.album = album
        self.artist = artist
        self.scores = scores
        self.tags = tags
        self.note = note
        self.originalSlotKey = originalSlotKey
    }
}

// MARK: - Book

struct BookTime: Codable, Equatable {
    var start: String
    var end: String?
}

struct BookRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var stars: Int
    var status: String?
    var time: BookTime
    var tag: [String]?

    /// Not persisted to JSON; synced with `src/articles/read.md`.
    var note: String = ""
    var originalSlotKey: String? = nil

    var effectiveSlotKey: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    enum CodingKeys: String, CodingKey {
        case name, stars, status, time, tag
    }

    init(
        id: UUID = UUID(),
        name: String = "",
        stars: Int = 4,
        status: String? = "read",
        time: BookTime = BookTime(start: DatasetFormatters.todayString(), end: nil),
        tag: [String]? = [],
        note: String = "",
        originalSlotKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.stars = stars
        self.status = status
        self.time = time
        self.tag = tag
        self.note = note
        self.originalSlotKey = originalSlotKey
    }
}

// MARK: - Helpers

enum DatasetFormatters {
    static func todayString() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    static func parseDate(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 10 else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: trimmed)
    }

    static func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func formatScore(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "-" }
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%g", value)
    }

    static func formatAverage(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "-" }
        return String(format: "%.1f", value)
    }

    static func slugify(_ input: String) -> String {
        let lowered = input.lowercased()
        let allowed = lowered.map { ch -> Character in
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                return ch
            }
            return "-"
        }
        let collapsed = String(allowed)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        return collapsed
    }

    static func bookStatusLabel(_ status: String?) -> String {
        switch status {
        case "read": return "已读"
        case "reading": return "在读"
        case "dropped": return "弃读"
        case .some(let other): return other
        case .none: return "未设置"
        }
    }
}
