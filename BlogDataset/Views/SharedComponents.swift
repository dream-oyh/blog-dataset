import SwiftUI

struct EditorHeader: View {
    let title: String
    let subtitle: String
    let onDelete: () -> Void

    @State private var confirmDelete = false

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.title2.bold())
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                Label("删除", systemImage: "trash")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .confirmationDialog("确定删除「\(title)」？", isPresented: $confirmDelete) {
                Button("删除", role: .destructive, action: onDelete)
                Button("取消", role: .cancel) {}
            } message: {
                Text("保存后将从 JSON 移除，并同步清理对应 Markdown 插槽。")
            }
        }
    }
}

struct LabeledField<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .trailing)
                .padding(.top, 4)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.16))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

struct ScoreInputField: View {
    let label: String
    @Binding var value: Double?
    @State private var draftText: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)

            TextField("-", text: $draftText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 72)
                .multilineTextAlignment(.center)
                .foregroundStyle((value ?? 10) < 6 ? Color.red : Color.primary)
                .focused($isFocused)
                .onAppear {
                    draftText = value.map { DatasetFormatters.formatScore($0) } ?? ""
                }
                .onChange(of: value) { _, newValue in
                    guard !isFocused else { return }
                    draftText = newValue.map { DatasetFormatters.formatScore($0) } ?? ""
                }
                .onChange(of: draftText) { _, raw in
                    let trimmed = raw.trimmingCharacters(in: .whitespaces)
                    if trimmed.isEmpty {
                        if value != nil { value = nil }
                    } else if let parsed = Double(trimmed), parsed >= 0, parsed <= 10 {
                        if value != parsed { value = parsed }
                    }
                }
                .onSubmit {
                    if let v = value {
                        draftText = DatasetFormatters.formatScore(v)
                    } else {
                        draftText = ""
                    }
                }

            Button {
                value = nil
                draftText = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .opacity(value == nil ? 0 : 1)
        }
    }
}

struct RatingStarsPicker: View {
    @Binding var rating: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    rating = star
                } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(star <= rating ? Color.orange : Color.secondary.opacity(0.4))
                }
                .buttonStyle(.plain)
            }
            Text("\(rating) / 5")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.leading, 6)
        }
    }
}

struct DateOrTextField: View {
    let placeholder: String
    @Binding var text: String
    @State private var showPicker = false
    @State private var pickerDate = Date()

    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)

            Button("今天") {
                text = DatasetFormatters.todayString()
            }
            .controlSize(.small)

            Button {
                pickerDate = DatasetFormatters.parseDate(text) ?? Date()
                showPicker.toggle()
            } label: {
                Image(systemName: "calendar")
            }
            .controlSize(.small)
            .popover(isPresented: $showPicker) {
                VStack(spacing: 8) {
                    DatePicker("", selection: $pickerDate, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                    Button("选用日期") {
                        text = DatasetFormatters.formatDate(pickerDate)
                        showPicker = false
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(10)
            }
        }
    }
}

struct TagChipsEditor: View {
    @Binding var tags: [String]
    let suggestions: [String]
    @State private var input: String = ""

    private var filteredSuggestions: [String] {
        let lower = input.trimmingCharacters(in: .whitespaces).lowercased()
        return suggestions.filter { candidate in
            !tags.contains(candidate) && (lower.isEmpty || candidate.lowercased().contains(lower))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !tags.isEmpty {
                FlowWrap(spacing: 6) {
                    ForEach(tags, id: \.self) { tag in
                        HStack(spacing: 4) {
                            Text("#\(tag)")
                                .font(.caption)
                            Button {
                                tags.removeAll { $0 == tag }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())
                    }
                }
            }

            HStack(spacing: 6) {
                TextField("输入标签后回车添加", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addTag)
                Button("添加", action: addTag)
                    .controlSize(.small)
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if !filteredSuggestions.isEmpty {
                FlowWrap(spacing: 4) {
                    ForEach(filteredSuggestions.prefix(12), id: \.self) { sug in
                        Button {
                            tags.append(sug)
                            input = ""
                        } label: {
                            Text("+ \(sug)")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.12))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func addTag() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !tags.contains(trimmed) else {
            input = ""
            return
        }
        tags.append(trimmed)
        input = ""
    }
}

struct SuggestionBar: View {
    let items: [String]
    let current: String
    let onPick: (String) -> Void

    var body: some View {
        let candidates = items.filter { $0 != current }.prefix(8)
        if !candidates.isEmpty {
            FlowWrap(spacing: 4) {
                ForEach(Array(candidates), id: \.self) { item in
                    Button(item) {
                        onPick(item)
                    }
                    .font(.caption2)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
    }
}

struct NoteEditorBox: View {
    let title: String
    @Binding var text: String

    var body: some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: 6) {
                TextEditor(text: $text)
                    .font(.body)
                    .frame(minHeight: 150)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                Text("留空时不写入空插槽；保存时仅在内容改动的情况下更新对应 Markdown 文件。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(6)
        }
    }
}

/// Simple wrapping horizontal layout compatible with macOS 14+.
struct FlowWrap: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxWidth, x == 0 ? 0 : maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct DeploySheetView: View {
    @Bindable var store: DatasetStore
    @Bindable var processManager: ProcessManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("部署数据集", systemImage: "arrow.up.circle.fill")
                    .font(.headline)
                Spacer()
                if processManager.deployState == .running {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if store.isDirty {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("仍有未保存改动，建议先保存再部署。")
                        .font(.subheadline)
                    Spacer()
                    Button("立即保存") {
                        store.saveAllDirty()
                    }
                    .controlSize(.small)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("当前工作区变更（git status --short）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(processManager.gitStatusSummary.isEmpty ? "（无未提交变更）" : processManager.gitStatusSummary)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(height: 90)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("执行日志（bash deploy_data.sh）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(processManager.deployLog.isEmpty ? "点击下方「确认部署」开始推送…" : processManager.deployLog)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(height: 170)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            HStack {
                Text("Commit 格式：update dataset YYYY-MM-DD HH:MM:SS")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("关闭") {
                    dismiss()
                }
                .disabled(processManager.deployState == .running)

                Button("确认部署") {
                    processManager.runDeploy(repoPath: store.repoPath)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(processManager.deployState == .running)
            }
        }
        .padding(18)
        .frame(width: 560)
    }
}

struct PreviewLogSheetView: View {
    @Bindable var processManager: ProcessManager
    let port: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("预览日志 (localhost:\(port))", systemImage: "terminal")
                    .font(.headline)
                Spacer()
                Button("打开浏览器") {
                    processManager.openPreviewInBrowser(port: port)
                }
                .controlSize(.small)
                Button("关闭") {
                    dismiss()
                }
            }

            ScrollView {
                Text(processManager.previewLog.isEmpty ? "暂无日志" : processManager.previewLog)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(height: 280)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(18)
        .frame(width: 600)
    }
}
