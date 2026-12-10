import SwiftUI
import PhotosUI
import UIKit

struct ChatView: View {
    @EnvironmentObject var store: Store
    @State private var input = ""
    @State private var pickedItem: PhotosPickerItem?
    @State private var pickedImage: UIImage?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 18) {
                        if let s = store.current, s.messages.isEmpty {
                            emptyState
                        }
                        ForEach(store.current?.messages ?? []) { msg in
                            MessageRow(message: msg)
                                .id(msg.id)
                        }
                        Color.clear.frame(height: 8).id("bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
                .onChange(of: store.current?.messages.count ?? 0) { _, _ in
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: store.current?.messages.last?.text ?? "") { _, _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }

            composer
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image("whale")
                .resizable()
                .scaledToFit()
                .frame(width: 96)
                .opacity(0.9)
                .padding(.top, 60)

            Text("在手机上跑的小模型")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.ink)

            Text(store.isReady(store.selectedSpec)
                 ? "全部在本机推理，不联网、不上传"
                 : "先去设置里下载模型（约 1.2 GB）")
                .font(.system(size: 13))
                .foregroundStyle(DS.inkSoft)
                .multilineTextAlignment(.center)

            if !store.isReady(store.selectedSpec) {
                Button("去下载模型") {
                    store.download(store.selectedSpec)
                }
                .buttonStyle(GlassButtonStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var composer: some View {
        VStack(spacing: 10) {
            if let img = pickedImage {
                HStack(spacing: 10) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Text("图片会一起发给模型")
                        .font(.system(size: 12))
                        .foregroundStyle(DS.inkSoft)
                    Spacer()
                    Button {
                        pickedImage = nil
                        pickedItem = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DS.inkFaint)
                    }
                }
                .padding(.horizontal, 18)
            }

            HStack(alignment: .bottom, spacing: 10) {
                PhotosPicker(selection: $pickedItem, matching: .images) {
                    Image(systemName: "photo")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 40, height: 40)
                        .glass(radius: 20)
                }
                .onChange(of: pickedItem) { _, item in
                    Task {
                        if let data = try? await item?.loadTransferable(type: Data.self),
                           let img = UIImage(data: data) {
                            pickedImage = img
                        }
                    }
                }

                TextField("给 deepsleep 发消息", text: $input, axis: .vertical)
                    .focused($focused)
                    .lineLimit(1...5)
                    .font(.system(size: 15))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .glass(radius: 22)

                Button {
                    let text = input
                    let img = pickedImage
                    input = ""
                    pickedImage = nil
                    pickedItem = nil
                    focused = false
                    store.send(text, image: img)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 40, height: 40)
                        .background {
                            Circle().fill(canSend ? DS.blue : Color.white.opacity(0.12))
                        }
                        .foregroundStyle(canSend ? .white : DS.inkFaint)
                        .shadow(color: canSend ? DS.blue.opacity(0.5) : .clear, radius: 12, y: 4)
                }
                .disabled(!canSend)
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea(edges: .bottom).opacity(0.65)
        }
    }

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pickedImage != nil
    }
}

// MARK: - 消息

struct MessageRow: View {
    let message: ChatMessage
    @State private var thinkingOpen = true
    @EnvironmentObject var store: Store

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 40)
                VStack(alignment: .trailing, spacing: 8) {
                    if let data = message.image, let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 220, maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    if !message.text.isEmpty {
                        Text(message.text)
                            .font(.system(size: 15))
                            .foregroundStyle(DS.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .glass(radius: 20, strong: true)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if !message.thinking.isEmpty && store.settings.showThinking {
                    thinkingBlock
                }

                if !message.text.isEmpty {
                    Text(message.text)
                        .font(.system(size: 15))
                        .lineSpacing(5)
                        .foregroundStyle(DS.ink)
                        .textSelection(.enabled)
                }

                if message.isStreaming && message.text.isEmpty && message.thinking.isEmpty {
                    TypingDots()
                }

                if let err = message.error {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(red: 1, green: 0.45, blue: 0.45))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .glass(radius: 12)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var thinkingBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { thinkingOpen.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                    Text(message.isStreaming ? "正在思考…" : "已思考")
                        .font(.system(size: 12, weight: .medium))
                    Image(systemName: thinkingOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(DS.inkSoft)
            }

            if thinkingOpen {
                Text(message.thinking)
                    .font(.system(size: 13))
                    .lineSpacing(4)
                    .foregroundStyle(DS.inkFaint)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) {
                        Capsule().fill(DS.inkFaint.opacity(0.35)).frame(width: 2)
                    }
            }
        }
        .padding(12)
        .glass(radius: 16)
    }
}

struct TypingDots: View {
    @State private var on = false
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(DS.inkSoft)
                    .frame(width: 6, height: 6)
                    .opacity(on ? 1 : 0.3)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.18), value: on)
            }
        }
        .onAppear { on = true }
    }
}
