import SwiftUI
import AVFoundation

@main
struct DeepSeekApp: App {
    @StateObject private var store = Store.shared

    init() {
        // 服务必须在 WebView 加载之前起来，否则首屏直接连不上
        LocalServer.shared.start()

        // 让网页音频不受静音开关影响（朗读、语音提示）
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            print("audio session: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.light)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @State private var showModels = false
    @State private var loadError: String?
    @State private var reloadToken = UUID()

    var body: some View {
        ZStack {
            if store.isReady(store.activeSpec) {
                WebChatView(onModelAction: handleModelAction, loadError: $loadError)
                    .id(reloadToken)
                    .ignoresSafeArea(.keyboard)
            } else {
                SetupView()
            }

            if let loadError {
                errorCard(loadError)
            }
        }
        .onAppear {
            LocalServer.shared.start()
            if store.isReady(store.activeSpec) {
                store.loadSelectedModel()
            }
        }
        .sheet(isPresented: $showModels) {
            ModelSheet().environmentObject(store)
        }
    }

    /// 网页里点了模型之后的处理：能不能切，由原生说了算
    private func handleModelAction(_ action: String, _ id: String?) {
        switch action {
        case "select":
            guard let id, let spec = store.allSpecs.first(where: { $0.id == id }) else { return }
            if store.isReady(spec) {
                store.settings.selectedModelID = id
                store.saveSettings()
                store.loadSelectedModel()
                WebBridge.shared.syncModel(id)
            } else {
                // 没下载就不切，只开始下载；勾选状态退回真实值
                store.download(spec)
                WebBridge.shared.syncModel(store.activeSpec.id)
            }
        case "custom":
            showModels = true
        default:
            showModels = true
        }
    }

    private func errorCard(_ text: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 26))
                .foregroundStyle(Color(hex: 0xD14343))

            Text("页面加载失败")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DS.ink)

            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(DS.ink2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)

            Text(LocalServer.shared.started ? "本地服务已启动（端口 \(LocalServer.port)）" : "本地服务没起来")
                .font(.system(size: 11))
                .foregroundStyle(DS.ink3)

            Button("重试") {
                loadError = nil
                reloadToken = UUID()
            }
            .buttonStyle(GlassButtonStyle(prominent: true))
        }
        .padding(24)
        .frame(maxWidth: 300)
        .glass(radius: 20)
    }
}

/// 模型管理（从网页里的「模型」入口打开）
struct ModelSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var showCustom = false

    var body: some View {
        ZStack {
            LiquidBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("模型")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(DS.ink)
                        Spacer()
                        Button("完成") { dismiss() }
                            .buttonStyle(GlassButtonStyle())
                    }

                    ForEach(store.allSpecs) { spec in
                        card(spec)
                    }

                    // 上下文长度：老机型建议 2048
                    VStack(alignment: .leading, spacing: 8) {
                        Text("上下文长度")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.ink3)

                        Picker("", selection: $store.settings.contextLength) {
                            Text("2048").tag(2048)
                            Text("4096").tag(4096)
                            Text("8192").tag(8192)
                            Text("16384").tag(16384)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: store.settings.contextLength) { _, _ in
                            store.saveSettings()
                            store.loadSelectedModel()
                        }

                        Text("越大越能记住长对话，也越吃内存。3–4 GB 内存的机型建议 2048。")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.ink3)
                    }
                    .padding(14)
                    .glass(radius: 16)

                    Button {
                        showCustom = true
                    } label: {
                        Text("自定义模型地址")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.blue)
                    }

                    if let err = store.engineError {
                        Text(err)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: 0xD14343))
                    }

                    Text("当前占用 \(ByteCountFormatter.string(fromByteCount: store.storageUsed(), countStyle: .file))")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.ink3)
                }
                .padding(20)
            }
        }
        .sheet(isPresented: $showCustom) {
            CustomModelSheet().environmentObject(store)
        }
    }

    private func card(_ spec: ModelSpec) -> some View {
        let ready = store.isReady(spec)
        let busy = store.downloading.contains(spec.id)
        let progress = store.downloadProgress[spec.id] ?? 0
        let selected = store.activeSpec.id == spec.id

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    if ready {
                        store.settings.selectedModelID = spec.id
                        store.saveSettings()
                        store.loadSelectedModel()
                        dismiss()
                    } else {
                        // 没下好就别切过去，直接开始下载
                        store.download(spec)
                    }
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
                }
                Spacer()
            }

            if busy {
                ProgressView(value: progress).tint(DS.blue)
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.ink3)
            } else if ready {
                HStack {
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
}
