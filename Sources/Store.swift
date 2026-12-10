import Foundation
import SwiftUI
import UIKit
import Combine

@MainActor
final class Store: ObservableObject {

    @Published var sessions: [ChatSession] = []
    @Published var currentID: UUID?
    @Published var settings = AppSettings.default
    @Published var downloadProgress: [String: Double] = [:]
    @Published var downloading: Set<String> = []
    @Published var loadedModelID: String?
    @Published var engineError: String?

    private let engine = LlamaEngine.shared
    private let fm = FileManager.default
    private var bag = Set<AnyCancellable>()
    private var currentRaw = ""
    private var streamTaskID: UUID?

    // MARK: - 路径

    var supportDir: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("deepsleep", isDirectory: true)
        if !fm.fileExists(atPath: base.path) {
            try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        }
        return base
    }

    var modelsDir: URL {
        let d = supportDir.appendingPathComponent("models", isDirectory: true)
        if !fm.fileExists(atPath: d.path) {
            try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    private var sessionsFile: URL { supportDir.appendingPathComponent("sessions.json") }
    private var settingsFile: URL { supportDir.appendingPathComponent("settings.json") }

    init() {
        loadSettings()
        loadSessions()
        if sessions.isEmpty { newSession() }
        currentID = sessions.first?.id
    }

    // MARK: - 会话

    var current: ChatSession? {
        guard let id = currentID else { return nil }
        return sessions.first { $0.id == id }
    }

    var currentIndex: Int? {
        guard let id = currentID else { return nil }
        return sessions.firstIndex { $0.id == id }
    }

    func newSession() {
        let s = ChatSession()
        sessions.insert(s, at: 0)
        currentID = s.id
        saveSessions()
    }

    func select(_ s: ChatSession) {
        currentID = s.id
    }

    func delete(_ s: ChatSession) {
        sessions.removeAll { $0.id == s.id }
        if currentID == s.id { currentID = sessions.first?.id }
        if sessions.isEmpty { newSession() }
        saveSessions()
    }

    func clearCurrent() {
        guard let i = currentIndex else { return }
        sessions[i].messages.removeAll()
        sessions[i].title = "新对话"
        saveSessions()
    }

    // MARK: - 发送

    func send(_ text: String, image: UIImage?) {
        guard let idx = currentIndex else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || image != nil else { return }

        let userMsg = ChatMessage(role: .user, text: trimmed,
                                  image: image?.jpegData(compressionQuality: 0.75))
        sessions[idx].messages.append(userMsg)

        var assistant = ChatMessage(role: .assistant, isStreaming: true)
        let assistantID = assistant.id
        sessions[idx].messages.append(assistant)

        if sessions[idx].title == "新对话" {
            sessions[idx].title = String(trimmed.prefix(16))
        }
        sessions[idx].updatedAt = Date()
        currentRaw = ""
        saveSessions()

        let spec = selectedSpec
        guard let modelURL = modelURL(for: spec) else {
            updateMessage(assistantID) { m in
                m.isStreaming = false
                m.error = "模型还没下载好，先去设置里下载"
            }
            return
        }
        if !tryLoadIfNeeded(spec: spec, modelURL: modelURL) {
            updateMessage(assistantID) { m in
                m.isStreaming = false
                m.error = engineError ?? "模型加载失败"
            }
            return
        }

        // 组装历史（不含刚插入的占位助手消息）
        var history: [(String, String)] = []
        for m in sessions[idx].messages.dropLast() {
            if m.role == .user {
                history.append(("user", m.text.isEmpty ? "（图片）" : m.text))
            } else if !m.text.isEmpty {
                history.append(("assistant", m.text))
            }
        }

        var opts = LlamaEngine.GenOptions()
        opts.temperature = settings.temperature
        opts.topP = settings.topP
        opts.topK = settings.topK
        opts.maxTokens = 768
        opts.systemPrompt = settings.systemPrompt

        streamTaskID = assistantID

        engine.generate(history: history, image: image, options: opts) { [weak self] delta in
            Task { @MainActor in
                self?.applyDelta(delta, to: assistantID)
            }
        } onDone: { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.finishMessage(assistantID, error: result.failureMessage)
            }
        }
    }

    func stop() {
        engine.cancel()
    }

    private func applyDelta(_ delta: String, to id: UUID) {
        currentRaw += delta
        let parsed = Self.parseThinking(currentRaw)
        updateMessage(id) { m in
            m.thinking = self.settings.showThinking ? parsed.thinking : ""
            m.text = parsed.text
        }
    }

    private func finishMessage(_ id: UUID, error: String?) {
        updateMessage(id) { m in
            m.isStreaming = false
            m.error = error
        }
        if let i = currentIndex {
            sessions[i].updatedAt = Date()
        }
        saveSessions()
    }

    private func updateMessage(_ id: UUID, _ body: (inout ChatMessage) -> Void) {
        guard let si = currentIndex,
              let mi = sessions[si].messages.firstIndex(where: { $0.id == id }) else { return }
        body(&sessions[si].messages[mi])
    }

    /// 把  thinking...<｜end▁of▁thinking｜> 拆出来
    static func parseThinking(_ raw: String) -> (thinking: String, text: String) {
        guard let start = raw.range(of: " thinking") else {
            return ("", raw)
        }
        let afterStart = raw[start.upperBound...]
        if let end = afterStart.range(of: "<｜end▁of▁thinking｜>") {
            let think = String(afterStart[..<end.lowerBound])
            let rest = String(afterStart[end.upperBound...])
            return (think.trimmingCharacters(in: .whitespacesAndNewlines), rest)
        }
        return (String(afterStart), "")
    }

    // MARK: - 模型

    /// 内置两个 + 用户自定义（填了地址才出现）
    var allSpecs: [ModelSpec] {
        var list = ModelSpec.builtins
        if !settings.customGGUF.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            list.append(ModelSpec(
                id: "custom",
                name: "自定义模型",
                subtitle: "你自己填的 GGUF 地址",
                ggufURL: settings.customGGUF,
                mmprojURL: settings.customMMProj.isEmpty ? nil : settings.customMMProj,
                approxBytes: 0,
                reasoning: true
            ))
        }
        return list
    }

    var selectedSpec: ModelSpec {
        allSpecs.first(where: { $0.id == settings.selectedModelID }) ?? ModelSpec.builtins[0]
    }

    /// 重新生成最后一条回复
    func regenerate() {
        guard let idx = currentIndex else { return }
        guard let lastUser = sessions[idx].messages.lastIndex(where: { $0.role == .user }) else { return }
        let msg = sessions[idx].messages[lastUser]
        let img = msg.image.flatMap { UIImage(data: $0) }
        sessions[idx].messages.removeSubrange(lastUser...)
        send(msg.text, image: img)
    }

    func modelURL(for spec: ModelSpec) -> URL? {
        let url = modelsDir.appendingPathComponent(spec.fileName)
        return fm.fileExists(atPath: url.path) ? url : nil
    }

    func mmprojURL(for spec: ModelSpec) -> URL? {
        guard let name = spec.mmprojFileName else { return nil }
        let url = modelsDir.appendingPathComponent(name)
        return fm.fileExists(atPath: url.path) ? url : nil
    }

    func isReady(_ spec: ModelSpec) -> Bool {
        guard modelURL(for: spec) != nil else { return false }
        if spec.supportsVision { return mmprojURL(for: spec) != nil }
        return true
    }

    /// 确保当前模型已经加载进内存
    @discardableResult
    func tryLoadIfNeeded(spec: ModelSpec, modelURL: URL) -> Bool {
        if engine.isLoaded && loadedModelID == spec.id { return true }
        engineError = nil
        do {
            try engine.load(modelPath: modelURL.path,
                            mmprojPath: mmprojURL(for: spec)?.path,
                            contextLength: settings.contextLength)
            loadedModelID = spec.id
            return true
        } catch {
            engineError = error.localizedDescription
            loadedModelID = nil
            return false
        }
    }

    func loadSelectedModel() {
        let spec = selectedSpec
        guard let url = modelURL(for: spec) else { return }
        Task.detached(priority: .userInitiated) {
            let ok = await MainActor.run { self.tryLoadIfNeeded(spec: spec, modelURL: url) }
            if ok { await MainActor.run { self.engineError = nil } }
        }
    }

    // MARK: - 下载

    func download(_ spec: ModelSpec) {
        guard !downloading.contains(spec.id) else { return }
        downloading.insert(spec.id)
        downloadProgress[spec.id] = 0

        let urls = [spec.ggufURL] + (spec.mmprojURL.map { [$0] } ?? [])
        downloadSequential(urls: urls, index: 0, specID: spec.id, total: urls.count)
    }

    private func downloadSequential(urls: [String], index: Int, specID: String, total: Int) {
        guard index < urls.count else {
            downloading.remove(specID)
            downloadProgress[specID] = 1
            loadSelectedModel()
            return
        }
        guard let url = URL(string: urls[index]) else {
            downloading.remove(specID)
            engineError = "下载地址无效"
            return
        }
        let name = ModelSpec.fileName(from: urls[index])
        let dest = modelsDir.appendingPathComponent(name)

        if fm.fileExists(atPath: dest.path) {
            downloadSequential(urls: urls, index: index + 1, specID: specID, total: total)
            return
        }

        let task = URLSession.shared.downloadTask(with: url) { [weak self] tmp, _, err in
            guard let self else { return }
            Task { @MainActor in
                if let tmp, err == nil {
                    try? self.fm.moveItem(at: tmp, to: dest)
                    self.downloadSequential(urls: urls, index: index + 1, specID: specID, total: total)
                } else {
                    self.downloading.remove(specID)
                    self.engineError = "下载失败：\(err?.localizedDescription ?? "网络错误")"
                }
            }
        }

        // 进度
        let observation = task.progress.observe(\.fractionCompleted) { [weak self] p, _ in
            Task { @MainActor in
                guard let self else { return }
                let part = (Double(index) + p.fractionCompleted) / Double(total)
                self.downloadProgress[specID] = part
            }
        }
        bag.insert(AnyCancellable { observation.invalidate() })
        task.resume()
    }

    func deleteModel(_ spec: ModelSpec) {
        if let u = modelURL(for: spec) { try? fm.removeItem(at: u) }
        if let u = mmprojURL(for: spec) { try? fm.removeItem(at: u) }
        if loadedModelID == spec.id {
            engine.unload()
            loadedModelID = nil
        }
    }

    func storageUsed() -> Int64 {
        let files = (try? fm.contentsOfDirectory(at: modelsDir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { acc, u in
            let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return acc + Int64(size)
        }
    }

    // MARK: - 持久化

    private func saveSessions() {
        if let data = try? JSONEncoder().encode(sessions) {
            try? data.write(to: sessionsFile)
        }
    }

    private func loadSessions() {
        guard let data = try? Data(contentsOf: sessionsFile),
              let list = try? JSONDecoder().decode([ChatSession].self, from: data) else { return }
        sessions = list
    }

    func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            try? data.write(to: settingsFile)
        }
    }

    private func loadSettings() {
        guard let data = try? Data(contentsOf: settingsFile),
              let s = try? JSONDecoder().decode(AppSettings.self, from: data) else { return }
        settings = s
    }
}

extension Result where Success == Void {
    var failureMessage: String? {
        if case .failure(let e) = self { return e.localizedDescription }
        return nil
    }
}
