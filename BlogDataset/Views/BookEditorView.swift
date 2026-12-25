import SwiftUI

struct BookEditorView: View {
    @Binding var book: BookRecord
    let statuses: [String]
    let knownTags: [String]
    let onChange: () -> Void
    let onDelete: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                EditorHeader(title: book.name.isEmpty ? "新书" : book.name, subtitle: "read.md", onDelete: onDelete)

                GroupBox("基本信息") {
                    VStack(alignment: .leading, spacing: 12) {
                        LabeledField("书名") {
                            TextField("输入书名（同时作为 read.md 插槽名）", text: Binding(
                                get: { book.name },
                                set: { book.name = $0; onChange() }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }

                        LabeledField("阅读状态") {
                            Picker("", selection: Binding(
                                get: { book.status ?? "read" },
                                set: { book.status = $0; onChange() }
                            )) {
                                ForEach(statuses, id: \.self) { status in
                                    Text(DatasetFormatters.bookStatusLabel(status)).tag(status)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        LabeledField("星级评分") {
                            RatingStarsPicker(rating: Binding(
                                get: { book.stars },
                                set: { book.stars = $0; onChange() }
                            ))
                        }

                        LabeledField("开始时间") {
                            DateOrTextField(
                                placeholder: "YYYY-MM-DD 或自由文本",
                                text: Binding(
                                    get: { book.time.start },
                                    set: { book.time.start = $0; onChange() }
                                )
                            )
                        }

                        LabeledField("结束时间") {
                            DateOrTextField(
                                placeholder: "可选，支持 '-' 或 '2025-04-20, 二刷'",
                                text: Binding(
                                    get: { book.time.end ?? "" },
                                    set: { book.time.end = $0.isEmpty ? nil : $0; onChange() }
                                )
                            )
                        }

                        LabeledField("标签") {
                            TagChipsEditor(
                                tags: Binding(
                                    get: { book.tag ?? [] },
                                    set: { book.tag = $0; onChange() }
                                ),
                                suggestions: knownTags
                            )
                        }
                    }
                    .padding(6)
                }

                NoteEditorBox(
                    title: "书评（同步写入 read.md #\(book.effectiveSlotKey)）",
                    text: Binding(
                        get: { book.note },
                        set: { book.note = $0; onChange() }
                    )
                )
            }
            .padding(20)
        }
    }
}
