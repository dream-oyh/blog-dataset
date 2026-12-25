import Foundation
import Observation

@MainActor
@Observable
final class DatasetStore {
    static let defaultRepoPath = "/Users/oyh/Documents/dream-oyh.github.io"
    private static let repoPathDefaultsKey = "blogDataset.repoPath"
    private static let previewPortDefaultsKey = "blogDataset.previewPort"

    var repoPath: String {
        didSet {
            UserDefaults.standard.set(repoPath, forKey: Self.repoPathDefaultsKey)
        }
    }

    var previewPort: Int {
        didSet {
            UserDefaults.standard.set(previewPort, forKey: Self.previewPortDefaultsKey)
        }
    }

    var meta: MetaConfig = .fallback
    var games: [GameRecord] = []
    var albums: [MusicRecord] = []
    var singles: [MusicRecord] = []
    var booksZh: [BookRecord] = []
    var booksEn: [BookRecord] = []

    var selectedKind: DatasetKind = .games
    var selectedItemID: UUID?
    var searchText: String = ""

    var isDirty: Bool = false
    var statusMessage: String?
    var errorMessage: String?

    /// Tracked slot keys deleted since last save so markdown cleanup stays surgical.
    private var removedSlots: [DatasetKind: Set<String>] = [:]
    private var dirtyKinds: Set<DatasetKind> = []

    var repoURL: URL {
        URL(fileURLWithPath: repoPath, isDirectory: true)
    }

    var repoExists: Bool {
        let metaURL = repoURL.appendingPathComponent("src/.vuepress/data/meta.json")
        return FileManager.default.fileExists(atPath: metaURL.path)
    }

    var knownArtists: [String] {
        let all = (albums + singles).map { $0.artist.trimmingCharacters(in: .whitespaces) }
        return Array(Set(all.filter { !$0.isEmpty })).sorted()
    }

    var knownAlbumNames: [String] {
        let names = albums.map { $0.name.trimmingCharacters(in: .whitespaces) }
        return Array(Set(names.filter { !$0.isEmpty })).sorted()
    }

    var knownMusicTags: [String] {
        let all = (albums + singles).flatMap { $0.tags ?? [] }
        return Array(Set(all.filter { !$0.isEmpty })).sorted()
    }

    var knownBookTags: [String] {
        let all = (booksZh + booksEn).flatMap { $0.tag ?? [] }
        return Array(Set(all.filter { !$0.isEmpty })).sorted()
    }

    init() {
        self.repoPath = UserDefaults.standard.string(forKey: Self.repoPathDefaultsKey) ?? Self.defaultRepoPath
        let savedPort = UserDefaults.standard.integer(forKey: Self.previewPortDefaultsKey)
        self.previewPort = savedPort > 0 ? savedPort : 8080
        reloadAll()
    }

    // MARK: - Load

    func reloadAll() {
        errorMessage = nil
        guard FileManager.default.fileExists(atPath: repoURL.path) else {
            errorMessage = "找不到博客仓库路径：\(repoPath)"
            return
        }

        do {
            meta = (try? loadJSON("src/.vuepress/data/meta.json", as: MetaConfig.self)) ?? .fallback

            let gameSlots = MarkdownSlotService.readSlots(repoURL: repoURL, target: DatasetKind.games.markdownTarget)
            games = try loadJSON(DatasetKind.games.jsonRelativePath, as: [GameRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                copy.note = gameSlots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }

            let albumSlots = MarkdownSlotService.readSlots(repoURL: repoURL, target: DatasetKind.albums.markdownTarget)
            albums = try loadJSON(DatasetKind.albums.jsonRelativePath, as: [MusicRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                copy.note = albumSlots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }

            let singleSlots = MarkdownSlotService.readSlots(repoURL: repoURL, target: DatasetKind.singles.markdownTarget)
            singles = try loadJSON(DatasetKind.singles.jsonRelativePath, as: [MusicRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                copy.note = singleSlots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }

            let zhSlots = MarkdownSlotService.readSlots(repoURL: repoURL, target: DatasetKind.booksZh.markdownTarget)
            booksZh = try loadJSON(DatasetKind.booksZh.jsonRelativePath, as: [BookRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                copy.note = zhSlots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }

            let enSlots = MarkdownSlotService.readSlots(repoURL: repoURL, target: DatasetKind.booksEn.markdownTarget)
            booksEn = try loadJSON(DatasetKind.booksEn.jsonRelativePath, as: [BookRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                copy.note = enSlots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }

            dirtyKinds.removeAll()
            removedSlots.removeAll()
            isDirty = false
            ensureValidSelection()
            statusMessage = "已加载本地数据"
        } catch {
            errorMessage = "读取数据失败：\(error.localizedDescription)"
        }
    }

    private func loadJSON<T: Decodable>(_ relativePath: String, as type: T.Type) throws -> T {
        let url = repoURL.appendingPathComponent(relativePath)
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - Save

    func saveAllDirty() {
        guard !dirtyKinds.isEmpty else {
            statusMessage = "没有需要保存的改动"
            return
        }

        errorMessage = nil
        do {
            for kind in dirtyKinds.sorted(by: { $0.rawValue < $1.rawValue }) {
                try saveKind(kind)
            }
            dirtyKinds.removeAll()
            removedSlots.removeAll()
            isDirty = false
            refreshOriginalSlotKeys()
            statusMessage = "已保存 \(formattedNow())"
        } catch {
            errorMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    func saveCurrentKind() {
        errorMessage = nil
        do {
            try saveKind(selectedKind)
            dirtyKinds.remove(selectedKind)
            removedSlots[selectedKind] = nil
            isDirty = !dirtyKinds.isEmpty
            refreshOriginalSlotKeys(for: selectedKind)
            statusMessage = "已保存「\(selectedKind.title)」\(formattedNow())"
        } catch {
            errorMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    private func saveKind(_ kind: DatasetKind) throws {
        let jsonURL = repoURL.appendingPathComponent(kind.jsonRelativePath)
        let removed = removedSlots[kind] ?? []

        switch kind {
        case .games:
            let json = CleanJSON.serialize(.array(games.map(encodeGame)))
            try json.write(to: jsonURL, atomically: true, encoding: .utf8)
            let updates = games.map {
                MarkdownSlotService.SlotUpdate(
                    oldSlotKey: $0.originalSlotKey,
                    newSlotKey: $0.effectiveSlotKey,
                    note: $0.note
                )
            }
            try MarkdownSlotService.applyUpdates(repoURL: repoURL, target: kind.markdownTarget, updates: updates, removedKeys: removed)

        case .albums:
            let json = CleanJSON.serialize(.array(albums.map { encodeMusic($0, includeAlbum: false) }))
            try json.write(to: jsonURL, atomically: true, encoding: .utf8)
            let updates = albums.map {
                MarkdownSlotService.SlotUpdate(
                    oldSlotKey: $0.originalSlotKey,
                    newSlotKey: $0.effectiveSlotKey,
                    note: $0.note
                )
            }
            try MarkdownSlotService.applyUpdates(repoURL: repoURL, target: kind.markdownTarget, updates: updates, removedKeys: removed)

        case .singles:
            let json = CleanJSON.serialize(.array(singles.map { encodeMusic($0, includeAlbum: true) }))
            try json.write(to: jsonURL, atomically: true, encoding: .utf8)
            let updates = singles.map {
                MarkdownSlotService.SlotUpdate(
                    oldSlotKey: $0.originalSlotKey,
                    newSlotKey: $0.effectiveSlotKey,
                    note: $0.note
                )
            }
            try MarkdownSlotService.applyUpdates(repoURL: repoURL, target: kind.markdownTarget, updates: updates, removedKeys: removed)

        case .booksZh:
            let json = CleanJSON.serialize(.array(booksZh.map(encodeBook)))
            try json.write(to: jsonURL, atomically: true, encoding: .utf8)
            let updates = booksZh.map {
                MarkdownSlotService.SlotUpdate(
                    oldSlotKey: $0.originalSlotKey,
                    newSlotKey: $0.effectiveSlotKey,
                    note: $0.note
                )
            }
            try MarkdownSlotService.applyUpdates(repoURL: repoURL, target: kind.markdownTarget, updates: updates, removedKeys: removed)

        case .booksEn:
            let json = CleanJSON.serialize(.array(booksEn.map(encodeBook)))
            try json.write(to: jsonURL, atomically: true, encoding: .utf8)
            let updates = booksEn.map {
                MarkdownSlotService.SlotUpdate(
                    oldSlotKey: $0.originalSlotKey,
                    newSlotKey: $0.effectiveSlotKey,
                    note: $0.note
                )
            }
            try MarkdownSlotService.applyUpdates(repoURL: repoURL, target: kind.markdownTarget, updates: updates, removedKeys: removed)
        }
    }

    // MARK: - Ordered JSON Encoding

    private func encodeGame(_ game: GameRecord) -> CleanJSON.Value {
        var pairs: [(String, CleanJSON.Value)] = [("name", .string(game.name.trimmingCharacters(in: .whitespaces)))]
        if let slot = cleanOptional(game.slot) {
            pairs.append(("slot", .string(slot)))
        }
        if let status = cleanOptional(game.status) {
            pairs.append(("status", .string(status)))
        }
        if let categories = game.category?.filter({ !$0.isEmpty }), !categories.isEmpty {
            pairs.append(("category", .array(categories.map(CleanJSON.Value.string))))
        }
        if let scores = game.scores, !scores.isEmpty {
            var sp: [(String, CleanJSON.Value)] = []
            if let v = scores.feel { sp.append(("feel", .number(v))) }
            if let v = scores.art { sp.append(("art", .number(v))) }
            if let v = scores.narrative { sp.append(("narrative", .number(v))) }
            if let v = scores.difficulty { sp.append(("difficulty", .number(v))) }
            pairs.append(("scores", .object(sp)))
        }
        return .object(pairs)
    }

    private func encodeMusic(_ record: MusicRecord, includeAlbum: Bool) -> CleanJSON.Value {
        var pairs: [(String, CleanJSON.Value)] = [("name", .string(record.name.trimmingCharacters(in: .whitespaces)))]
        if let slot = cleanOptional(record.slot) {
            pairs.append(("slot", .string(slot)))
        }
        if includeAlbum, let album = cleanOptional(record.album) {
            pairs.append(("album", .string(album)))
        }
        pairs.append(("artist", .string(record.artist.trimmingCharacters(in: .whitespaces))))
        if let scores = record.scores, !scores.isEmpty {
            var sp: [(String, CleanJSON.Value)] = []
            if let v = scores.melody { sp.append(("melody", .number(v))) }
            if let v = scores.production { sp.append(("production", .number(v))) }
            if let v = scores.narrative { sp.append(("narrative", .number(v))) }
            if let v = scores.vibe { sp.append(("vibe", .number(v))) }
            pairs.append(("scores", .object(sp)))
        }
        if let tags = record.tags?.filter({ !$0.isEmpty }), !tags.isEmpty {
            pairs.append(("tags", .array(tags.map(CleanJSON.Value.string))))
        }
        return .object(pairs)
    }

    private func encodeBook(_ book: BookRecord) -> CleanJSON.Value {
        var pairs: [(String, CleanJSON.Value)] = [
            ("name", .string(book.name.trimmingCharacters(in: .whitespaces))),
            ("stars", .integer(max(1, min(5, book.stars))))
        ]
        if let status = cleanOptional(book.status) {
            pairs.append(("status", .string(status)))
        }
        var timePairs: [(String, CleanJSON.Value)] = [("start", .string(book.time.start.trimmingCharacters(in: .whitespaces)))]
        if let end = cleanOptional(book.time.end) {
            timePairs.append(("end", .string(end)))
        }
        pairs.append(("time", .object(timePairs)))
        if let tags = book.tag?.filter({ !$0.isEmpty }), !tags.isEmpty {
            pairs.append(("tag", .array(tags.map(CleanJSON.Value.string))))
        }
        return .object(pairs)
    }

    private func cleanOptional(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    // MARK: - CRUD

    func addItem(kind: DatasetKind) {
        selectedKind = kind
        switch kind {
        case .games:
            let item = GameRecord(name: "新游戏", status: meta.gameStatuses.first ?? "游玩中", category: [])
            games.insert(item, at: 0)
            selectedItemID = item.id
        case .albums:
            let item = MusicRecord(name: "新专辑", artist: "")
            albums.insert(item, at: 0)
            selectedItemID = item.id
        case .singles:
            let item = MusicRecord(name: "新单曲", album: nil, artist: "")
            singles.insert(item, at: 0)
            selectedItemID = item.id
        case .booksZh:
            let item = BookRecord(name: "新书", stars: 4, status: "reading")
            booksZh.insert(item, at: 0)
            selectedItemID = item.id
        case .booksEn:
            let item = BookRecord(name: "New Book", stars: 4, status: "reading")
            booksEn.insert(item, at: 0)
            selectedItemID = item.id
        }
        markDirty(kind)
    }

    func deleteItem(kind: DatasetKind, id: UUID) {
        switch kind {
        case .games:
            if let idx = games.firstIndex(where: { $0.id == id }) {
                recordRemovedSlot(kind, key: games[idx].originalSlotKey)
                games.remove(at: idx)
            }
        case .albums:
            if let idx = albums.firstIndex(where: { $0.id == id }) {
                recordRemovedSlot(kind, key: albums[idx].originalSlotKey)
                albums.remove(at: idx)
            }
        case .singles:
            if let idx = singles.firstIndex(where: { $0.id == id }) {
                recordRemovedSlot(kind, key: singles[idx].originalSlotKey)
                singles.remove(at: idx)
            }
        case .booksZh:
            if let idx = booksZh.firstIndex(where: { $0.id == id }) {
                recordRemovedSlot(kind, key: booksZh[idx].originalSlotKey)
                booksZh.remove(at: idx)
            }
        case .booksEn:
            if let idx = booksEn.firstIndex(where: { $0.id == id }) {
                recordRemovedSlot(kind, key: booksEn[idx].originalSlotKey)
                booksEn.remove(at: idx)
            }
        }
        markDirty(kind)
        if selectedItemID == id {
            selectedItemID = nil
            ensureValidSelection()
        }
    }

    func moveItem(kind: DatasetKind, id: UUID, direction: Int) {
        switch kind {
        case .games: moveInArray(&games, id: id, direction: direction)
        case .albums: moveInArray(&albums, id: id, direction: direction)
        case .singles: moveInArray(&singles, id: id, direction: direction)
        case .booksZh: moveInArray(&booksZh, id: id, direction: direction)
        case .booksEn: moveInArray(&booksEn, id: id, direction: direction)
        }
        markDirty(kind)
    }

    private func moveInArray<T: Identifiable>(_ array: inout [T], id: T.ID, direction: Int) {
        guard let index = array.firstIndex(where: { $0.id == id }) else { return }
        let target = index + direction
        guard target >= 0 && target < array.count else { return }
        array.swapAt(index, target)
    }

    func markDirty(_ kind: DatasetKind) {
        dirtyKinds.insert(kind)
        isDirty = true
    }

    func isKindDirty(_ kind: DatasetKind) -> Bool {
        dirtyKinds.contains(kind)
    }

    func count(for kind: DatasetKind) -> Int {
        switch kind {
        case .games: return games.count
        case .albums: return albums.count
        case .singles: return singles.count
        case .booksZh: return booksZh.count
        case .booksEn: return booksEn.count
        }
    }

    func ensureValidSelection() {
        switch selectedKind {
        case .games:
            if selectedItemID == nil || !games.contains(where: { $0.id == selectedItemID }) {
                selectedItemID = games.first?.id
            }
        case .albums:
            if selectedItemID == nil || !albums.contains(where: { $0.id == selectedItemID }) {
                selectedItemID = albums.first?.id
            }
        case .singles:
            if selectedItemID == nil || !singles.contains(where: { $0.id == selectedItemID }) {
                selectedItemID = singles.first?.id
            }
        case .booksZh:
            if selectedItemID == nil || !booksZh.contains(where: { $0.id == selectedItemID }) {
                selectedItemID = booksZh.first?.id
            }
        case .booksEn:
            if selectedItemID == nil || !booksEn.contains(where: { $0.id == selectedItemID }) {
                selectedItemID = booksEn.first?.id
            }
        }
    }

    private func recordRemovedSlot(_ kind: DatasetKind, key: String?) {
        guard let key, !key.isEmpty else { return }
        var set = removedSlots[kind] ?? []
        set.insert(key)
        removedSlots[kind] = set
    }

    private func refreshOriginalSlotKeys(for kind: DatasetKind? = nil) {
        let targets = kind.map { [$0] } ?? DatasetKind.allCases
        for k in targets {
            switch k {
            case .games:
                for i in games.indices { games[i].originalSlotKey = games[i].effectiveSlotKey }
            case .albums:
                for i in albums.indices { albums[i].originalSlotKey = albums[i].effectiveSlotKey }
            case .singles:
                for i in singles.indices { singles[i].originalSlotKey = singles[i].effectiveSlotKey }
            case .booksZh:
                for i in booksZh.indices { booksZh[i].originalSlotKey = booksZh[i].effectiveSlotKey }
            case .booksEn:
                for i in booksEn.indices { booksEn[i].originalSlotKey = booksEn[i].effectiveSlotKey }
            }
        }
    }

    private func formattedNow() -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df.string(from: Date())
    }
}
