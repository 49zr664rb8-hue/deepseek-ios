import Foundation
import SwiftUI
import UIKit
import Combine

final class Store: ObservableObject {

    static let shared = Store()

    @Published var settings = AppSettings.default
    @Published var downloadProgress: [String: Double] = [:]
    @Published var downloading: Set<String> = []
    @Published var loadedModelID: String?
    @Published var engineError: String?

    private let engine = LlamaEngine.shared
    private let fm = FileManager.default
    private var bag = Set<AnyCancellable>()

    // MARK: - 目录

    var supportDir: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("deepseek", isDirectory: true)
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

    private var settingsFile: URL { supportDir.appendingPathComponent("settings.json") }

    init() {
        loadSettings()
    }

    // MARK: - 模型列表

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

    /// 第一个已经下载好的模型
    var readySpec: ModelSpec? {
        allSpecs.first { isReady($0) }
    }

    /// 实际在用的模型：选中的没下好，就退回到已经下好的那个
    var activeSpec: ModelSpec {
        if isReady(selectedSpec) { return selectedSpec }
        return readySpec ?? selectedSpec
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
        guard let main = modelURL(for: spec), isValidModelFile(main) else { return false }
        if spec.supportsVision {
            guard let mm = mmprojURL(for: spec), isValidModelFile(mm) else { return false }
        }
        return true
    }

    // MARK: - 加载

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
        let spec = activeSpec
        guard let url = modelURL(for: spec) else { return }
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await MainActor.run {
                _ = self.tryLoadIfNeeded(spec: spec, modelURL: url)
            }
        }
    }

    // MARK: - 下载

    func download(_ spec: ModelSpec) {
        guard !downloading.contains(spec.id) else { return }
        downloading.insert(spec.id)
        downloadProgress[spec.id] = 0
        engineError = nil

        let urls = [spec.ggufURL] + (spec.mmprojURL.map { [$0] } ?? [])
        downloadSequential(urls: urls, index: 0, specID: spec.id, total: urls.count)
    }

    /// 同一个文件先试国内镜像，再试官方地址
    static func candidates(for urlString: String) -> [String] {
        guard var comps = URLComponents(string: urlString), let host = comps.host else {
            return [urlString]
        }
        var list: [String] = []
        if host != "hf-mirror.com" {
            comps.host = "hf-mirror.com"
            if let m = comps.url?.absoluteString { list.append(m) }
        }
        list.append(urlString)
        return list
    }

    private func downloadSequential(urls: [String], index: Int, specID: String, total: Int) {
        guard index < urls.count else {
            downloading.remove(specID)
            downloadProgress[specID] = 1
            loadSelectedModel()
            return
        }
        let name = ModelSpec.fileName(from: urls[index])
        let dest = modelsDir.appendingPathComponent(name)

        if fm.fileExists(atPath: dest.path) {
            if isValidModelFile(dest) {
                downloadSequential(urls: urls, index: index + 1, specID: specID, total: total)
                return
            }
            try? fm.removeItem(at: dest)   // 之前下坏了，删掉重来
        }

        downloadFrom(candidates: Self.candidates(for: urls[index]),
                     attempt: 0, dest: dest, specID: specID,
                     index: index, total: total, urls: urls)
    }

    private func downloadFrom(candidates: [String], attempt: Int, dest: URL,
                              specID: String, index: Int, total: Int, urls: [String]) {
        guard attempt < candidates.count else {
            downloading.remove(specID)
            engineError = "下载失败：镜像和官方地址都连不上。检查网络，或换 WiFi 再试。"
            return
        }
        guard let url = URL(string: candidates[attempt]) else {
            downloadFrom(candidates: candidates, attempt: attempt + 1, dest: dest,
                         specID: specID, index: index, total: total, urls: urls)
            return
        }

        let task = URLSession.shared.downloadTask(with: url) { [weak self] tmp, _, err in
            guard let self else { return }

            var ok = false
            var reason = "网络错误"

            if let tmp, err == nil {
                try? self.fm.moveItem(at: tmp, to: dest)
                ok = self.isValidModelFile(dest)
                if !ok {
                    try? self.fm.removeItem(at: dest)
                    reason = "文件不完整或不是 GGUF"
                }
            } else if let ns = err as NSError? {
                reason = "错误码 \(ns.code)"
            }

            if ok {
                Task { @MainActor in
                    self.downloadSequential(urls: urls, index: index + 1, specID: specID, total: total)
                }
            } else {
                Task { @MainActor in
                    self.engineError = "地址 \(attempt + 1) 失败（\(reason)），换下一个"
                }
                self.downloadFrom(candidates: candidates, attempt: attempt + 1, dest: dest,
                                  specID: specID, index: index, total: total, urls: urls)
            }
        }

        let observation = task.progress.observe(\.fractionCompleted) { [weak self] p, _ in
            Task { @MainActor in
                guard let self else { return }
                self.downloadProgress[specID] = (Double(index) + p.fractionCompleted) / Double(total)
            }
        }
        bag.insert(AnyCancellable { observation.invalidate() })
        task.resume()
    }

    /// 下完先验一下：文件头必须是 GGUF，体积也得像样
    func isValidModelFile(_ url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        let head = fh.readData(ofLength: 4)
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? Int64) ?? 0
        return head.count == 4
            && String(data: head, encoding: .ascii) == "GGUF"
            && size > 1_000_000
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
