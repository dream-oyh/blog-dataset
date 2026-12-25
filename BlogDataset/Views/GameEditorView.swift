import SwiftUI

struct GameEditorView: View {
    @Binding var game: GameRecord
    let statuses: [String]
    let categories: [String]
    let onChange: () -> Void
    let onDelete: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                EditorHeader(title: game.name.isEmpty ? "新游戏" : game.name, subtitle: "games.json · game.md", onDelete: onDelete)

                GroupBox("基本信息") {
                    VStack(alignment: .leading, spacing: 12) {
                        LabeledField("游戏名") {
                            TextField("例如：蔚蓝", text: Binding(
                                get: { game.name },
                                set: { game.name = $0; onChange() }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }

                        LabeledField("插槽名 (slot)") {
                            HStack(spacing: 8) {
                                TextField("可选，如 celeste（留空则用游戏名）", text: Binding(
                                    get: { game.slot ?? "" },
                                    set: { game.slot = $0.isEmpty ? nil : $0; onChange() }
                                ))
                                .textFieldStyle(.roundedBorder)

                                Button("自动") {
                                    let slug = DatasetFormatters.slugify(game.name)
                                    if !slug.isEmpty {
                                        game.slot = slug
                                        onChange()
                                    }
                                }
                                .controlSize(.small)
                            }
                        }

                        LabeledField("进程状态") {
                            Picker("", selection: Binding(
                                get: { game.status ?? (statuses.first ?? "游玩中") },
                                set: { game.status = $0; onChange() }
                            )) {
                                ForEach(statuses, id: \.self) { status in
                                    Text(status).tag(status)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        LabeledField("游戏类别") {
                            FlowWrap(spacing: 6) {
                                ForEach(categories, id: \.self) { cat in
                                    let isSelected = game.category?.contains(cat) ?? false
                                    Button {
                                        var list = game.category ?? []
                                        if let idx = list.firstIndex(of: cat) {
                                            list.remove(at: idx)
                                        } else {
                                            list.append(cat)
                                        }
                                        game.category = list
                                        onChange()
                                    } label: {
                                        Text(cat)
                                            .font(.caption.weight(isSelected ? .semibold : .regular))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(isSelected ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.12))
                                            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                                            .clipShape(Capsule())
                                            .overlay(
                                                Capsule()
                                                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(6)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("四维评分（0~10，留空显示 -）")
                                .font(.headline)
                            Spacer()
                            if let avg = game.scores?.average {
                                Text("均分 \(DatasetFormatters.formatAverage(avg))（不含难度）")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(avg < 6 ? .red : .secondary)
                            }
                        }

                        Grid(horizontalSpacing: 16, verticalSpacing: 10) {
                            GridRow {
                                ScoreInputField(label: "操作手感", value: scoreBinding(\.feel))
                                ScoreInputField(label: "美术", value: scoreBinding(\.art))
                            }
                            GridRow {
                                ScoreInputField(label: "叙事", value: scoreBinding(\.narrative))
                                ScoreInputField(label: "难度", value: scoreBinding(\.difficulty))
                            }
                        }
                    }
                    .padding(6)
                }

                NoteEditorBox(
                    title: "游戏评价（同步写入 game.md #\(game.effectiveSlotKey)）",
                    text: Binding(
                        get: { game.note },
                        set: { game.note = $0; onChange() }
                    )
                )
            }
            .padding(20)
        }
    }

    private func scoreBinding(_ keyPath: WritableKeyPath<GameScores, Double?>) -> Binding<Double?> {
        Binding(
            get: { game.scores?[keyPath: keyPath] },
            set: { newValue in
                var current = game.scores ?? GameScores()
                current[keyPath: keyPath] = newValue
                game.scores = current.isEmpty ? nil : current
                onChange()
            }
        )
    }
}
