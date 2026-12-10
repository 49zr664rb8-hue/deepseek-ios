import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var showCustom = false

    var body: some View {
        ZStack {
            LiquidBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    title
                    modelSection
                    customLink
                    paramSection
                    promptSection
                    storageSection
                    footer
                }
                .padding(20)
                .padding(.bottom, 30)
            }
        }
        .sheet(isPresented: $showCustom) {
            CustomProviderSheet().environmentObject(store)
        }
    }

    private var title: some View {
        HStack {
            Text("设置")
                .font(.system(size: 24, weight: .bold))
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
                ForEach(store.allSpecs) { spec in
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
                        .foregroundStyle(selected ? DS.blue : DS.ink3)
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
                                .background(Capsule().fill(DS.blue.opacity(0.12)))
                                .foregroundStyle(DS.blue)
                        }
                    }
                    Text(spec.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(DS.ink3)
                    if spec.approxBytes > 0 {
                        Text("约 \(ByteCountFormatter.string(fromByteCount: spec.approxBytes, countStyle: .file))")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.ink3.opacity(0.8))
                    }
                }
                Spacer()
            }

            if busy {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress).tint(DS.blue)
                    Text("下载中 \(Int(progress * 100))%")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.ink3)
                }
            } else if ready {
                HStack(spacing: 10) {
                    Label("已下载", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: 0x2E9E5B))
                    Spacer()
                    Button("删除") { store.deleteModel(spec) }
                        .font(.system(size: 12))
                        .foregroundStyle(DS.ink3)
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
        .glass(radius: 16)
    }

    // 小字入口：仍然可以用自己的服务商
    private var customLink: some View {
        Button {
            showCustom = true
        } label: {
            HStack(spacing: 4) {
                Text("想用自己的模型或供应商？")
                    .font(.system(size: 12))
                    .foregroundStyle(DS.ink3)
                Text("点这里")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.blue)
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 4)
    }

    // MARK: 参数

    private var paramSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "生成参数")
            VStack(spacing: 16) {
                slider("温度", value: $store.settings.temperature, range: 0...1.5,
                       text: String(format: "%.2f", store.settings.temperature))

                slider("Top P", value: $store.settings.topP, range: 0.1...1.0,
                       text: String(format: "%.2f", store.settings.topP))

                HStack {
                    Text("上下文长度")
                        .font(.system(size: 14))
                        .foregroundStyle(DS.ink2)
                    Spacer()
                    Picker("", selection: $store.settings.contextLength) {
                        Text("2048").tag(2048)
                        Text("4096").tag(4096)
                        Text("8192").tag(8192)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                }

                Toggle(isOn: $store.settings.showThinking) {
                    Text("显示思考过程")
                        .font(.system(size: 14))
                        .foregroundStyle(DS.ink2)
                }
                .tint(DS.blue)
            }
            .padding(16)
            .glass(radius: 16)
            .onChange(of: store.settings.temperature) { _, _ in store.saveSettings() }
            .onChange(of: store.settings.topP) { _, _ in store.saveSettings() }
            .onChange(of: store.settings.contextLength) { _, _ in
                store.saveSettings()
                store.loadSelectedModel()
            }
            .onChange(of: store.settings.showThinking) { _, _ in store.saveSettings() }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(DS.ink2)
                Spacer()
                Text(text)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(DS.ink)
            }
            Slider(value: value, in: range).tint(DS.blue)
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
                .frame(height: 100)
                .padding(10)
                .glass(radius: 16)
                .onChange(of: store.settings.systemPrompt) { _, _ in store.saveSettings() }
        }
    }

    // MARK: 存储

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "存储")
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("模型占用")
                        .font(.system(size: 13))
                        .foregroundStyle(DS.ink3)
                    Text(ByteCountFormatter.string(fromByteCount: store.storageUsed(), countStyle: .file))
                        .font(.system(size: 17, weight: .semibold))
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
            .glass(radius: 16)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let err = store.engineError {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: 0xD14343))
            }
            Text("所有推理都在本机完成，不联网、不上传任何内容。")
                .font(.system(size: 11))
                .foregroundStyle(DS.ink3)
        }
    }
}

// MARK: - 自定义供应商

struct CustomProviderSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var gguf = ""
    @State private var mmproj = ""

    var body: some View {
        ZStack {
            LiquidBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("自定义供应商")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(DS.ink)
                        Spacer()
                        Button("关闭") { dismiss() }
                            .buttonStyle(GlassButtonStyle())
                    }

                    Text("填 GGUF 直链就能用。带识图的模型再填一个 mmproj 地址。")
                        .font(.system(size: 12))
                        .foregroundStyle(DS.ink3)

                    field("模型 GGUF 地址", text: $gguf, placeholder: "https://.../model.gguf")
                    field("视觉投影 mmproj（可选）", text: $mmproj, placeholder: "https://.../mmproj.gguf")

                    HStack(spacing: 10) {
                        Button("保存并下载") {
                            store.settings.customGGUF = gguf.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.settings.customMMProj = mmproj.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.settings.selectedModelID = "custom"
                            store.saveSettings()
                            if let spec = store.allSpecs.first(where: { $0.id == "custom" }) {
                                store.download(spec)
                            }
                            dismiss()
                        }
                        .buttonStyle(GlassButtonStyle(prominent: true))
                        .disabled(gguf.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if !store.settings.customGGUF.isEmpty {
                            Button("移除自定义") {
                                store.settings.customGGUF = ""
                                store.settings.customMMProj = ""
                                store.settings.selectedModelID = ModelSpec.builtins[0].id
                                store.saveSettings()
                                dismiss()
                            }
                            .buttonStyle(GlassButtonStyle())
                        }
                        Spacer()
                    }
                }
                .padding(20)
            }
        }
        .onAppear {
            gguf = store.settings.customGGUF
            mmproj = store.settings.customMMProj
        }
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DS.ink2)
            TextField(placeholder, text: text)
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .glass(radius: 12)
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
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("对话")
                        .font(.system(size: 24, weight: .bold))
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
                .padding(.top, 18)

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.sessions) { s in
                            Button {
                                store.select(s)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(s.title)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(DS.ink)
                                            .lineLimit(1)
                                        Text(s.preview)
                                            .font(.system(size: 12))
                                            .foregroundStyle(DS.ink3)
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
                                .glass(radius: 16)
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
    }
}
