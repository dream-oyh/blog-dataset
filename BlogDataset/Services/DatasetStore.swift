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
            startWatching()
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
    var externalConflicts: Set<DatasetKind> = []
    var statusMessage: String?
    var errorMessage: String?

    /// Tracked slot keys deleted since last save so markdown cleanup stays surgical.
    private var removedSlots: [DatasetKind: Set<String>] = [:]
    private var dirtyKinds: Set<DatasetKind> = []
    private var fileSnapshots: [String: Data] = [:]
    private var watcher: DirectoryWatcher?

    private static let metaRelativePath = "src/.vuepress/data/meta.json"
    private static let watchedRelativePaths: [String] = [
        "src/.vuepress/data/meta.json",
        "src/.vuepress/data/games.json",
        "src/.vuepress/data/music_albums.json",
        "src/.vuepress/data/music_singles.json",
        "src/.vuepress/data/readBooks_zh.json",
        "src/.vuepress/data/readBooks_en.json",
        "src/articles/game.md",
        "src/articles/music.md",
        "src/articles/read.md",
    ]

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
        let fromAlbums = albums.map { $0.name.trimmingCharacters(in: .whitespaces) }
        let fromSingles = singles.compactMap { $0.album?.trimmingCharacters(in: .whitespaces) }
        var seenLower: Set<String> = []
        var result: [String] = []
        for name in fromAlbums + fromSingles where !name.isEmpty && name != "-" {
            let key = name.lowercased()
            if seenLower.insert(key).inserted {
                result.append(name)
            }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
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
        startWatching()
    }

    // MARK: - File Watching & Auto-Sync

    private func startWatching() {
        if watcher == nil {
            watcher = DirectoryWatcher(debounceInterval: 0.3) { [weak self] in
                self?.checkForExternalChanges()
            }
        }
        let dirs = [
            repoURL.appendingPathComponent("src/.vuepress/data", isDirectory: true),
            repoURL.appendingPathComponent("src/articles", isDirectory: true),
        ]
        watcher?.watch(directories: dirs)
    }

    func checkForExternalChanges() {
        guard FileManager.default.fileExists(atPath: repoURL.path) else { return }

        var changedPaths: Set<String> = []
        var latestData: [String: Data] = [:]

        for relPath in Self.watchedRelativePaths {
            let url = repoURL.appendingPathComponent(relPath)
            guard let data = try? Data(contentsOf: url) else { continue }
            latestData[relPath] = data
            if fileSnapshots[relPath] != data {
                changedPaths.insert(relPath)
            }
        }

        guard !changedPaths.isEmpty else { return }

        if changedPaths.contains(Self.metaRelativePath) {
            if let decoded = try? loadJSON(Self.metaRelativePath, as: MetaConfig.self) {
                meta = decoded
            }
            fileSnapshots[Self.metaRelativePath] = latestData[Self.metaRelativePath]
        }

        var affectedKinds: Set<DatasetKind> = []
        if changedPaths.contains(DatasetKind.games.jsonRelativePath) || changedPaths.contains("src/articles/game.md") {
            affectedKinds.insert(.games)
        }
        if changedPaths.contains(DatasetKind.albums.jsonRelativePath) {
            affectedKinds.insert(.albums)
        }
        if changedPaths.contains(DatasetKind.singles.jsonRelativePath) {
            affectedKinds.insert(.singles)
        }
        if changedPaths.contains("src/articles/music.md") {
            if notesChanged(for: .albums) { affectedKinds.insert(.albums) }
            if notesChanged(for: .singles) { affectedKinds.insert(.singles) }
        }
        if changedPaths.contains(DatasetKind.booksZh.jsonRelativePath) {
            affectedKinds.insert(.booksZh)
        }
        if changedPaths.contains(DatasetKind.booksEn.jsonRelativePath) {
            affectedKinds.insert(.booksEn)
        }
        if changedPaths.contains("src/articles/read.md") {
            if notesChanged(for: .booksZh) { affectedKinds.insert(.booksZh) }
            if notesChanged(for: .booksEn) { affectedKinds.insert(.booksEn) }
        }

        var reloadedKinds: [DatasetKind] = []
        for kind in DatasetKind.allCases where affectedKinds.contains(kind) {
            if dirtyKinds.contains(kind) {
                externalConflicts.insert(kind)
            } else {
                if (try? reloadKind(kind, preserveUUIDs: true)) != nil {
                    reloadedKinds.append(kind)
                }
            }
        }

        // Only advance snapshots for files whose affected kinds didn't conflict
        for relPath in changedPaths {
            if !isPathInConflict(relPath) {
                fileSnapshots[relPath] = latestData[relPath]
            }
        }

        if !reloadedKinds.isEmpty {
            let names = reloadedKinds.map(\.title).joined(separator: "、")
            statusMessage = "已自动同步：\(names) \(formattedNow())"
        }
    }

    func resolveConflictLoadExternal(kind: DatasetKind) {
        errorMessage = nil
        do {
            try reloadKind(kind, preserveUUIDs: true)
            dirtyKinds.remove(kind)
            removedSlots[kind] = nil
            externalConflicts.remove(kind)
            isDirty = !dirtyKinds.isEmpty
            captureSnapshot(for: kind)
            statusMessage = "已加载外部「\(kind.title)」\(formattedNow())"
        } catch {
            errorMessage = "加载外部版本失败：\(error.localizedDescription)"
        }
    }

    func dismissConflict(kind: DatasetKind) {
        externalConflicts.remove(kind)
        captureSnapshot(for: kind)
        statusMessage = "已保留本地「\(kind.title)」改动"
    }

    private func notesChanged(for kind: DatasetKind) -> Bool {
        let diskSlots = MarkdownSlotService.readSlots(repoURL: repoURL, target: kind.markdownTarget)
        switch kind {
        case .games:
            return games.contains { (diskSlots[$0.effectiveSlotKey] ?? "") != $0.note.trimmingCharacters(in: .whitespacesAndNewlines) }
        case .albums:
            return albums.contains { (diskSlots[$0.effectiveSlotKey] ?? "") != $0.note.trimmingCharacters(in: .whitespacesAndNewlines) }
        case .singles:
            return singles.contains { (diskSlots[$0.effectiveSlotKey] ?? "") != $0.note.trimmingCharacters(in: .whitespacesAndNewlines) }
        case .booksZh:
            return booksZh.contains { (diskSlots[$0.effectiveSlotKey] ?? "") != $0.note.trimmingCharacters(in: .whitespacesAndNewlines) }
        case .booksEn:
            return booksEn.contains { (diskSlots[$0.effectiveSlotKey] ?? "") != $0.note.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }

    private func isPathInConflict(_ relPath: String) -> Bool {
        if relPath == DatasetKind.games.jsonRelativePath || relPath == "src/articles/game.md" {
            return externalConflicts.contains(.games)
        }
        if relPath == DatasetKind.albums.jsonRelativePath {
            return externalConflicts.contains(.albums)
        }
        if relPath == DatasetKind.singles.jsonRelativePath {
            return externalConflicts.contains(.singles)
        }
        if relPath == "src/articles/music.md" {
            return externalConflicts.contains(.albums) || externalConflicts.contains(.singles)
        }
        if relPath == DatasetKind.booksZh.jsonRelativePath {
            return externalConflicts.contains(.booksZh)
        }
        if relPath == DatasetKind.booksEn.jsonRelativePath {
            return externalConflicts.contains(.booksEn)
        }
        if relPath == "src/articles/read.md" {
            return externalConflicts.contains(.booksZh) || externalConflicts.contains(.booksEn)
        }
        return false
    }

    private func captureAllSnapshots() {
        var next: [String: Data] = [:]
        for relPath in Self.watchedRelativePaths {
            let url = repoURL.appendingPathComponent(relPath)
            if let data = try? Data(contentsOf: url) {
                next[relPath] = data
            }
        }
        fileSnapshots = next
    }

    private func captureSnapshot(for kind: DatasetKind) {
        for relPath in [kind.jsonRelativePath, kind.markdownTarget.relativePath] {
            let url = repoURL.appendingPathComponent(relPath)
            if let data = try? Data(contentsOf: url) {
                fileSnapshots[relPath] = data
            }
        }
    }

    // MARK: - Load

    func reloadAll() {
        errorMessage = nil
        guard FileManager.default.fileExists(atPath: repoURL.path) else {
            errorMessage = "找不到博客仓库路径：\(repoPath)"
            return
        }

        do {
            meta = (try? loadJSON(Self.metaRelativePath, as: MetaConfig.self)) ?? .fallback
            for kind in DatasetKind.allCases {
                try reloadKind(kind, preserveUUIDs: true)
            }
            dirtyKinds.removeAll()
            removedSlots.removeAll()
            externalConflicts.removeAll()
            isDirty = false
            captureAllSnapshots()
            ensureValidSelection()
            statusMessage = "已加载本地数据"
        } catch {
            errorMessage = "读取数据失败：\(error.localizedDescription)"
        }
    }

    private func reloadKind(_ kind: DatasetKind, preserveUUIDs: Bool) throws {
        let slots = MarkdownSlotService.readSlots(repoURL: repoURL, target: kind.markdownTarget)

        switch kind {
        case .games:
            let existingIDs = preserveUUIDs ? Dictionary(games.map { ($0.effectiveSlotKey, $0.id) }, uniquingKeysWith: { first, _ in first }) : [:]
            games = try loadJSON(kind.jsonRelativePath, as: [GameRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                if let reused = existingIDs[key] { copy.id = reused }
                copy.note = slots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }
        case .albums:
            let existingIDs = preserveUUIDs ? Dictionary(albums.map { ($0.effectiveSlotKey, $0.id) }, uniquingKeysWith: { first, _ in first }) : [:]
            albums = try loadJSON(kind.jsonRelativePath, as: [MusicRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                if let reused = existingIDs[key] { copy.id = reused }
                copy.note = slots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }
        case .singles:
            let existingIDs = preserveUUIDs ? Dictionary(singles.map { ($0.effectiveSlotKey, $0.id) }, uniquingKeysWith: { first, _ in first }) : [:]
            singles = try loadJSON(kind.jsonRelativePath, as: [MusicRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                if let reused = existingIDs[key] { copy.id = reused }
                copy.note = slots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }
        case .booksZh:
            let existingIDs = preserveUUIDs ? Dictionary(booksZh.map { ($0.effectiveSlotKey, $0.id) }, uniquingKeysWith: { first, _ in first }) : [:]
            booksZh = try loadJSON(kind.jsonRelativePath, as: [BookRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                if let reused = existingIDs[key] { copy.id = reused }
                copy.note = slots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }
        case .booksEn:
            let existingIDs = preserveUUIDs ? Dictionary(booksEn.map { ($0.effectiveSlotKey, $0.id) }, uniquingKeysWith: { first, _ in first }) : [:]
            booksEn = try loadJSON(kind.jsonRelativePath, as: [BookRecord].self).map { item in
                var copy = item
                let key = copy.effectiveSlotKey
                if let reused = existingIDs[key] { copy.id = reused }
                copy.note = slots[key] ?? ""
                copy.originalSlotKey = key
                return copy
            }
        }

        if selectedKind == kind {
            ensureValidSelection()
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
            externalConflicts.removeAll()
            isDirty = false
            refreshOriginalSlotKeys()
            captureAllSnapshots()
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
            externalConflicts.remove(selectedKind)
            isDirty = !dirtyKinds.isEmpty
            refreshOriginalSlotKeys(for: selectedKind)
            captureSnapshot(for: selectedKind)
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
