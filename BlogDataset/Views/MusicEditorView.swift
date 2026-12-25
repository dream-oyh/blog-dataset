import SwiftUI

struct MusicEditorView: View {
    @Binding var record: MusicRecord
    let isSingle: Bool
    let knownArtists: [String]
    let knownAlbumNames: [String]
    let knownTags: [String]
    let onChange: () -> Void
    let onDelete: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                EditorHeader(
                    title: record.name.isEmpty ? (isSingle ? "新单曲" : "新专辑") : record.name,
                    subtitle: "\(isSingle ? "music_singles.json" : "music_albums.json") · music.md",
                    onDelete: onDelete
                )

                GroupBox("基本信息") {
                    VStack(alignment: .leading, spacing: 12) {
                        LabeledField(isSingle ? "单曲名" : "专辑名") {
                            TextField(isSingle ? "例如：Ending of August" : "例如：The Great Divide", text: Binding(
                                get: { record.name },
                                set: { record.name = $0; onChange() }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }

                        LabeledField("插槽名 (slot)") {
                            HStack(spacing: 8) {
                                TextField("可选，如 ending-of-august", text: Binding(
                                    get: { record.slot ?? "" },
                                    set: { record.slot = $0.isEmpty ? nil : $0; onChange() }
                                ))
                                .textFieldStyle(.roundedBorder)

                                Button("自动") {
                                    let slug = DatasetFormatters.slugify(record.name)
                                    if !slug.isEmpty {
                                        record.slot = slug
                                        onChange()
                                    }
                                }
                                .controlSize(.small)
                            }
                        }

                        LabeledField("歌手 / 乐队") {
                            VStack(alignment: .leading, spacing: 4) {
                                TextField("例如：Noah Kahan", text: Binding(
                                    get: { record.artist },
                                    set: { record.artist = $0; onChange() }
                                ))
                                .textFieldStyle(.roundedBorder)

                                if !knownArtists.isEmpty {
                                    SuggestionBar(items: knownArtists, current: record.artist) { picked in
                                        record.artist = picked
                                        onChange()
                                    }
                                }
                            }
                        }

                        if isSingle {
                            LabeledField("所在专辑") {
                                VStack(alignment: .leading, spacing: 4) {
                                    TextField("可选", text: Binding(
                                        get: { record.album ?? "" },
                                        set: { record.album = $0.isEmpty ? nil : $0; onChange() }
                                    ))
                                    .textFieldStyle(.roundedBorder)

                                    if !knownAlbumNames.isEmpty {
                                        SuggestionBar(items: knownAlbumNames, current: record.album ?? "") { picked in
                                            record.album = picked
                                            onChange()
                                        }
                                    }
                                }
                            }
                        }

                        LabeledField("标签") {
                            TagChipsEditor(
                                tags: Binding(
                                    get: { record.tags ?? [] },
                                    set: { record.tags = $0; onChange() }
                                ),
                                suggestions: knownTags
                            )
                        }
                    }
                    .padding(6)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("四维评分（0~10，低于 6 分网页标红）")
                                .font(.headline)
                            Spacer()
                            if let avg = record.scores?.average {
                                Text("均分 \(DatasetFormatters.formatAverage(avg))")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(avg < 6 ? .red : .secondary)
                            }
                        }

                        Grid(horizontalSpacing: 16, verticalSpacing: 10) {
                            GridRow {
                                ScoreInputField(label: "旋律", value: scoreBinding(\.melody))
                                ScoreInputField(label: "制作", value: scoreBinding(\.production))
                            }
                            GridRow {
                                ScoreInputField(label: "叙事", value: scoreBinding(\.narrative))
                                ScoreInputField(label: "听感", value: scoreBinding(\.vibe))
                            }
                        }
                    }
                    .padding(6)
                }

                NoteEditorBox(
                    title: "乐评笔记（同步写入 music.md #\(record.effectiveSlotKey)）",
                    text: Binding(
                        get: { record.note },
                        set: { record.note = $0; onChange() }
                    )
                )
            }
            .padding(20)
        }
    }

    private func scoreBinding(_ keyPath: WritableKeyPath<MusicScores, Double?>) -> Binding<Double?> {
        Binding(
            get: { record.scores?[keyPath: keyPath] },
            set: { newValue in
                var current = record.scores ?? MusicScores()
                current[keyPath: keyPath] = newValue
                record.scores = current.isEmpty ? nil : current
                onChange()
            }
        )
    }
}
