import SwiftUI

struct ItemListView: View {
    @Bindable var store: DatasetStore

    var body: some View {
        List(selection: $store.selectedItemID) {
            switch store.selectedKind {
            case .games:
                ForEach(filteredGames) { game in
                    gameRow(game)
                        .tag(game.id)
                        .contextMenu { rowContextMenu(id: game.id) }
                }
            case .albums:
                ForEach(filteredAlbums) { album in
                    musicRow(album, subtitle: album.artist)
                        .tag(album.id)
                        .contextMenu { rowContextMenu(id: album.id) }
                }
            case .singles:
                ForEach(filteredSingles) { single in
                    let sub = [single.artist, single.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                    musicRow(single, subtitle: sub)
                        .tag(single.id)
                        .contextMenu { rowContextMenu(id: single.id) }
                }
            case .booksZh:
                ForEach(filteredBooks(store.booksZh)) { book in
                    bookRow(book)
                        .tag(book.id)
                        .contextMenu { rowContextMenu(id: book.id) }
                }
            case .booksEn:
                ForEach(filteredBooks(store.booksEn)) { book in
                    bookRow(book)
                        .tag(book.id)
                        .contextMenu { rowContextMenu(id: book.id) }
                }
            }
        }
        .searchable(text: $store.searchText, prompt: "搜索\(store.selectedKind.title)")
        .overlay {
            if isFilteredEmpty {
                ContentUnavailableView.search(text: store.searchText)
            }
        }
    }

    private func gameRow(_ game: GameRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(game.name.isEmpty ? "未命名游戏" : game.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if !game.note.isEmpty {
                    Image(systemName: "text.bubble")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let avg = game.scores?.average {
                    Text(DatasetFormatters.formatAverage(avg))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(avg < 6 ? .red : .secondary)
                }
            }
            HStack(spacing: 6) {
                if let status = game.status, !status.isEmpty {
                    StatusBadge(text: status, color: gameStatusColor(status))
                }
                if let cats = game.category, !cats.isEmpty {
                    Text(cats.joined(separator: " / "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if (game.status ?? "").isEmpty {
                    Text(" ")
                        .font(.caption)
                }
            }
        }
        .padding(.vertical, 3)
        .frame(minHeight: 38, alignment: .center)
    }

    private func musicRow(_ record: MusicRecord, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(record.name.isEmpty ? "未命名" : record.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if !record.note.isEmpty {
                    Image(systemName: "text.bubble")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let avg = record.scores?.average {
                    Text(DatasetFormatters.formatAverage(avg))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(avg < 6 ? .red : .secondary)
                }
            }
            Text(subtitle.isEmpty ? "未填写歌手" : subtitle)
                .font(.caption)
                .foregroundStyle(subtitle.isEmpty ? .tertiary : .secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 3)
        .frame(minHeight: 38, alignment: .center)
    }

    private func bookRow(_ book: BookRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(book.name.isEmpty ? "未命名书目" : book.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if !book.note.isEmpty {
                    Image(systemName: "text.bubble")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 6) {
                if let status = book.status {
                    StatusBadge(
                        text: DatasetFormatters.bookStatusLabel(status),
                        color: bookStatusColor(status)
                    )
                }
                Text(String(repeating: "★", count: max(0, min(5, book.stars))))
                    .font(.caption2)
                    .foregroundStyle(.orange)
                Spacer()
                Text(book.time.start)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .frame(minHeight: 38, alignment: .center)
    }

    @ViewBuilder
    private func rowContextMenu(id: UUID) -> some View {
        Button("上移") {
            store.moveItem(kind: store.selectedKind, id: id, direction: -1)
        }
        Button("下移") {
            store.moveItem(kind: store.selectedKind, id: id, direction: 1)
        }
        Divider()
        Button("删除", role: .destructive) {
            store.deleteItem(kind: store.selectedKind, id: id)
        }
    }

    // MARK: - Filtering

    private var query: String {
        store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredGames: [GameRecord] {
        guard !query.isEmpty else { return store.games }
        return store.games.filter {
            $0.name.lowercased().contains(query)
                || ($0.slot?.lowercased().contains(query) ?? false)
                || ($0.status?.lowercased().contains(query) ?? false)
                || ($0.category?.joined(separator: " ").lowercased().contains(query) ?? false)
        }
    }

    private var filteredAlbums: [MusicRecord] {
        guard !query.isEmpty else { return store.albums }
        return store.albums.filter {
            $0.name.lowercased().contains(query)
                || $0.artist.lowercased().contains(query)
                || ($0.tags?.joined(separator: " ").lowercased().contains(query) ?? false)
        }
    }

    private var filteredSingles: [MusicRecord] {
        guard !query.isEmpty else { return store.singles }
        return store.singles.filter {
            $0.name.lowercased().contains(query)
                || $0.artist.lowercased().contains(query)
                || ($0.album?.lowercased().contains(query) ?? false)
                || ($0.tags?.joined(separator: " ").lowercased().contains(query) ?? false)
        }
    }

    private func filteredBooks(_ list: [BookRecord]) -> [BookRecord] {
        guard !query.isEmpty else { return list }
        return list.filter {
            $0.name.lowercased().contains(query)
                || ($0.status?.lowercased().contains(query) ?? false)
                || ($0.tag?.joined(separator: " ").lowercased().contains(query) ?? false)
        }
    }

    private var isFilteredEmpty: Bool {
        guard !query.isEmpty else { return false }
        switch store.selectedKind {
        case .games: return filteredGames.isEmpty
        case .albums: return filteredAlbums.isEmpty
        case .singles: return filteredSingles.isEmpty
        case .booksZh: return filteredBooks(store.booksZh).isEmpty
        case .booksEn: return filteredBooks(store.booksEn).isEmpty
        }
    }

    private func gameStatusColor(_ status: String) -> Color {
        switch status {
        case "游玩中": return .green
        case "已放弃": return .red
        default: return .accentColor
        }
    }

    private func bookStatusColor(_ status: String) -> Color {
        switch status {
        case "read": return .green
        case "reading": return .blue
        default: return .red
        }
    }
}
