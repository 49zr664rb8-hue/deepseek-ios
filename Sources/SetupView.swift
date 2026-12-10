import SwiftUI

/// 第一次打开、模型还没下载时的引导页（原生）
struct SetupView: View {
    @EnvironmentObject var store: Store
    @State private var showCustom = false

    var body: some View {
        ZStack {
            LiquidBackground()

            ScrollView {
                VStack(spacing: 22) {
                    Image("whale")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 96)
                        .padding(.top, 48)

                    VStack(spacing: 6) {
                        Text("先下载一个模型")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(DS.ink)
                        Text("模型会存到 App 沙盒里，之后完全离线")
                            .font(.system(size: 13))
                            .foregroundStyle(DS.ink3)
                    }

                    VStack(spacing: 10) {
                        ForEach(store.allSpecs) { spec in
                            row(spec)
                        }
                    }

                    Button {
                        showCustom = true
                    } label: {
                        Text("用自己的模型地址")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.blue)
                    }

                    if let err = store.engineError {
                        Text(err)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: 0xD14343))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 30)
                    }

                    Text("DeepSeek 本地版 · 所有推理都在本机")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.ink3)
                        .padding(.top, 10)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
        }
        .sheet(isPresented: $showCustom) {
            CustomModelSheet().environmentObject(store)
        }
    }

    private func row(_ spec: ModelSpec) -> some View {
        let ready = store.isReady(spec)
        let busy = store.downloading.contains(spec.id)
        let progress = store.downloadProgress[spec.id] ?? 0

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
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
                if ready {
                    Button {
                        store.settings.selectedModelID = spec.id
                        store.saveSettings()
                        store.loadSelectedModel()
                    } label: {
                        Text("进入")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(DS.blue.opacity(0.12)))
                            .foregroundStyle(DS.blue)
                    }
                    .buttonStyle(.plain)
                }
            }

            if busy {
                ProgressView(value: progress).tint(DS.blue)
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.ink3)
            } else if !ready {
                Button {
                    store.settings.selectedModelID = spec.id
                    store.saveSettings()
                    store.download(spec)
                } label: {
                    Label("下载 · 约 \(ByteCountFormatter.string(fromByteCount: spec.approxBytes, countStyle: .file))",
                          systemImage: "arrow.down.circle")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(GlassButtonStyle(prominent: true))
            }
        }
        .padding(14)
        .glass(radius: 16)
    }
}

/// 自定义模型地址
struct CustomModelSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var gguf = ""
    @State private var mmproj = ""

    var body: some View {
        ZStack {
            LiquidBackground()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("自定义模型")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(DS.ink)
                    Spacer()
                    Button("关闭") { dismiss() }
                        .buttonStyle(GlassButtonStyle())
                }

                Text("填 GGUF 直链。带识图的模型再填一个 mmproj。")
                    .font(.system(size: 12))
                    .foregroundStyle(DS.ink3)

                field("模型 GGUF", text: $gguf, placeholder: "https://.../model.gguf")
                field("mmproj（可选）", text: $mmproj, placeholder: "https://.../mmproj.gguf")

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

                Spacer()
            }
            .padding(20)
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
