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
                    LazyVStack(spacing: 22) {
                        if let s = store.current, s.messages.isEmpty {
                            welcome
                        }
                        ForEach(store.current?.messages ?? []) { msg in
                            MessageRow(message: msg)
                                .id(msg.id)
                        }
                        Color.clear.frame(height: 6).id("bottom")
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                }
                .scrollDismissesKeyboard(.interactively)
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

    // MARK: 欢迎页

    private var welcome: some View {
        VStack(spacing: 0) {
            Image("whale")
                .resizable()
                .scaledToFit()
                .frame(width: 118)
                .padding(.top, 54)

            Text("我是 DeepSeek，很高兴见到你！")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(DS.ink)
                .padding(.top, 14)

            Text(store.isReady(store.selectedSpec)
                 ? "全部在本机推理，不联网、不上传"
                 : "先去设置里下载模型（约 1.2 GB）")
                .font(.system(size: 13))
                .foregroundStyle(DS.ink3)
                .padding(.top, 6)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                      spacing: 10) {
                SuggestionCard(title: "这道题怎么做", detail: "看看它到底会不会") { input = "这道题怎么做" }
                SuggestionCard(title: "帮我写段代码", detail: "用 Swift 写个冒泡排序") { input = "用 Swift 写个冒泡排序" }
                SuggestionCard(title: "解释一下这个概念", detail: "什么是量化") { input = "解释一下模型量化是什么意思" }
                SuggestionCard(title: "翻译这段话", detail: "随便贴一段英文") { input = "把这句话翻译成英文：今天天气不错" }
            }
            .padding(.top, 26)

            if !store.isReady(store.selectedSpec) {
                Button {
                    store.download(store.selectedSpec)
                } label: {
                    Label("下载模型", systemImage: "arrow.down.circle")
                        .font(.system(size: 14, weight: .medium))
                }
                .buttonStyle(GlassButtonStyle(prominent: true))
                .padding(.top, 20)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 20)
    }

    // MARK: 输入区

    private var composer: some View {
        VStack(spacing: 0) {
            if let img = pickedImage {
                HStack(spacing: 10) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("图片会一起发给模型")
                        .font(.system(size: 12))
                        .foregroundStyle(DS.ink3)
                    Spacer()
                    Button {
                        pickedImage = nil
                        pickedItem = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DS.ink3)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 8)
            }

            VStack(alignment: .leading, spacing: 10) {
                TextField("给 DeepSeek 发送消息", text: $input, axis: .vertical)
                    .focused($focused)
                    .lineLimit(1...5)
                    .font(.system(size: 15))
                    .foregroundStyle(DS.ink)
                    .padding(.horizontal, 2)

                HStack(spacing: 8) {
                    // 深度思考开关（照原版的位置放）
                    Button {
                        store.settings.showThinking.toggle()
                        store.saveSettings()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "brain")
                                .font(.system(size: 11, weight: .medium))
                            Text("深度思考")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(store.settings.showThinking ? DS.blue : DS.ink3)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background {
                            Capsule().fill(store.settings.showThinking
                                           ? DS.blue.opacity(0.10)
                                           : Color.white.opacity(0.5))
                        }
                        .overlay {
                            Capsule().strokeBorder(
                                store.settings.showThinking ? DS.blue.opacity(0.35) : DS.line,
                                lineWidth: 1
                            )
                        }
                    }

                    Spacer()

                    PhotosPicker(selection: $pickedItem, matching: .images) {
                        Image(systemName: "photo")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(DS.ink2)
                            .frame(width: 32, height: 32)
                    }
                    .onChange(of: pickedItem) { _, item in
                        Task {
                            if let data = try? await item?.loadTransferable(type: Data.self),
                               let img = UIImage(data: data) {
                                pickedImage = img
                            }
                        }
                    }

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
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background {
                                Circle().fill(canSend ? DS.blue : DS.ink3.opacity(0.45))
                            }
                    }
                    .disabled(!canSend)
                }
            }
            .padding(14)
            .glass(radius: 20)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .padding(.top, 4)
    }

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pickedImage != nil
    }
}

// MARK: - 消息

struct MessageRow: View {
    let message: ChatMessage
    @EnvironmentObject var store: Store
    @State private var thinkingOpen = false

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 8) {
                    if let data = message.image, let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 200, maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    if !message.text.isEmpty {
                        Text(message.text)
                            .font(.system(size: 15))
                            .foregroundStyle(DS.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(DS.bubble)
                            }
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
                        .lineSpacing(6)
                        .foregroundStyle(DS.ink)
                        .textSelection(.enabled)
                }

                if message.isStreaming && message.text.isEmpty && message.thinking.isEmpty {
                    TypingDots()
                }

                if let err = message.error {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: 0xD14343))
                }

                if !message.isStreaming && !message.text.isEmpty {
                    actionRow
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 16) {
            Button {
                UIPasteboard.general.string = message.text
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 13))
                    .foregroundStyle(DS.ink3)
            }
            Button {
                store.regenerate()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13))
                    .foregroundStyle(DS.ink3)
            }
            Spacer()
        }
        .padding(.top, 2)
    }

    private var thinkingBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { thinkingOpen.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Text(message.isStreaming ? "思考中…" : "已思考")
                        .font(.system(size: 12, weight: .medium))
                    Image(systemName: thinkingOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(DS.ink3)
            }

            if thinkingOpen {
                Text(message.thinking)
                    .font(.system(size: 13))
                    .lineSpacing(5)
                    .foregroundStyle(DS.ink3)
                    .padding(.leading, 11)
                    .overlay(alignment: .leading) {
                        Capsule().fill(DS.line).frame(width: 2)
                    }
            }
        }
    }
}

struct TypingDots: View {
    @State private var on = false
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(DS.ink3)
                    .frame(width: 5, height: 5)
                    .opacity(on ? 1 : 0.3)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.18), value: on)
            }
        }
        .onAppear { on = true }
    }
}
