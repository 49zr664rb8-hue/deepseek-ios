import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            LiquidBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    title
                    modelSection
                    paramSection
                    promptSection
                    storageSection
                    footer
                }
                .padding(20)
                .padding(.bottom, 30)
            }
        }
        .presentationBackground(.clear)
    }

    private var title: some View {
        HStack {
            Text("设置")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(DS.ink)
            Spacer()
            Button("完成") { dismiss() }
                .buttonStyle(GlassButtonStyle())
        }
    }

    // MARK: 模型

    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "模型")
            VStack(spacing: 10) {
                ForEach(ModelSpec.builtins) { spec in
                    modelRow(spec)
                }
            }
        }
    }

    private func modelRow(_ spec: ModelSpec) -> some View {
        let ready = store.isReady(spec)
        let progress = store.downloadProgress[spec.id] ?? 0
        let busy = store.downloading.contains(spec.id)
        let selected = store.settings.selectedModelID == spec.id

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Button {
                    store.settings.selectedModelID = spec.id
                    store.saveSettings()
                    store.loadSelectedModel()
                } label: {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 18))
                        .foregroundStyle(selected ? DS.blue : DS.inkFaint)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(spec.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DS.ink)
                        if spec.supportsVision {
                            Text("识图")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(DS.cyan.opacity(0.25)))
                                .foregroundStyle(DS.cyan)
                        }
                    }
                    Text(spec.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(DS.inkFaint)
                    Text("约 \(ByteCountFormatter.string(fromByteCount: spec.approxBytes, countStyle: .file))")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.inkFaint.opacity(0.8))
                }
                Spacer()
            }

            if busy {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress)
                        .tint(DS.blue)
                    Text("下载中 \(Int(progress * 100))%")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.inkSoft)
                }
            } else if ready {
                HStack(spacing: 10) {
                    Label("已下载", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.green.opacity(0.85))
                    Spacer()
                    Button("删除") { store.deleteModel(spec) }
                        .font(.system(size: 12))
                        .foregroundStyle(DS.inkFaint)
                }
            } else {
                Button {
                    store.settings.selectedModelID = spec.id
                    store.saveSettings()
                    store.download(spec)
                } label: {
                    Label("下载", systemImage: "arrow.down.circle")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(GlassButtonStyle())
            }
        }
        .padding(14)
        .glass(radius: 20)
    }

    // MARK: 参数

    private var paramSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "生成参数")
            VStack(spacing: 16) {
                slider("温度", value: $store.settings.temperature, range: 0...1.5,
                       format: String(format: "%.2f", store.settings.temperature))

                slider("Top P", value: $store.settings.topP, range: 0.1...1.0,
                       format: String(format: "%.2f", store.settings.topP))

                HStack {
                    Text("上下文长度")
                        .font(.system(size: 14))
                        .foregroundStyle(DS.inkSoft)
                    Spacer()
                    Picker("", selection: $store.settings.contextLength) {
                        Text("2048").tag(2048)
                        Text("4096").tag(4096)
                        Text("8192").tag(8192)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }

                Toggle(isOn: $store.settings.showThinking) {
                    Text("显示思考过程")
                        .font(.system(size: 14))
                        .foregroundStyle(DS.inkSoft)
                }
                .tint(DS.blue)
            }
            .padding(16)
            .glass(radius: 20)
            .onChange(of: store.settings.temperature) { _, _ in store.saveSettings() }
            .onChange(of: store.settings.topP) { _, _ in store.saveSettings() }
            .onChange(of: store.settings.contextLength) { _, _ in
                store.saveSettings()
                store.loadSelectedModel()
            }
            .onChange(of: store.settings.showThinking) { _, _ in store.saveSettings() }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(DS.inkSoft)
                Spacer()
                Text(format)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(DS.ink)
            }
            Slider(value: value, in: range)
                .tint(DS.blue)
        }
    }

    // MARK: 提示词

    private var promptSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "系统提示词")
            TextEditor(text: $store.settings.systemPrompt)
                .font(.system(size: 14))
                .foregroundStyle(DS.ink)
                .scrollContentBackground(.hidden)
                .frame(height: 110)
                .padding(10)
                .glass(radius: 18)
                .onChange(of: store.settings.systemPrompt) { _, _ in store.saveSettings() }
        }
    }

    // MARK: 存储

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "存储")
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("模型占用")
                        .font(.system(size: 14))
                        .foregroundStyle(DS.inkSoft)
                    Text(ByteCountFormatter.string(fromByteCount: store.storageUsed(), countStyle: .file))
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.ink)
                }
                Spacer()
                Button("清空对话") {
                    store.sessions.removeAll()
                    store.newSession()
                }
                .buttonStyle(GlassButtonStyle())
            }
            .padding(16)
            .glass(radius: 20)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let err = store.engineError {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(red: 1, green: 0.5, blue: 0.5))
            }
            Text("所有推理都在本机完成，不联网、不上传任何内容。")
                .font(.system(size: 11))
                .foregroundStyle(DS.inkFaint)
        }
    }
}

// MARK: - 会话列表

struct SessionListView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            LiquidBackground()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("对话")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(DS.ink)
                    Spacer()
                    Button {
                        store.newSession()
                        dismiss()
                    } label: {
                        Label("新对话", systemImage: "plus")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .buttonStyle(GlassButtonStyle())
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.sessions) { s in
                            Button {
                                store.select(s)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(s.title)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(DS.ink)
                                            .lineLimit(1)
                                        Text(s.preview)
                                            .font(.system(size: 12))
                                            .foregroundStyle(DS.inkFaint)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if store.currentID == s.id {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(DS.blue)
                                    }
                                }
                                .padding(14)
                                .glass(radius: 18)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) { store.delete(s) } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
        }
        .presentationBackground(.clear)
    }
}
