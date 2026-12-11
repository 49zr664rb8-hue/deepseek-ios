import Foundation
import SwiftUI

// MARK: - 模型

struct ModelSpec: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var subtitle: String
    /// 主模型 GGUF
    var ggufURL: String
    /// 视觉投影文件（只有带识图的模型才有）
    var mmprojURL: String?
    /// 大致体积，仅用于展示
    var approxBytes: Int64
    /// 是否是「思考型」模型（会吐  thinking）
    var reasoning: Bool

    var supportsVision: Bool { mmprojURL != nil }

    var fileName: String { Self.fileName(from: ggufURL) }
    var mmprojFileName: String? { mmprojURL.map { Self.fileName(from: $0) } }

    static func fileName(from url: String) -> String {
        let clean = url.split(separator: "?").first.map(String.init) ?? url
        return String(clean.split(separator: "/").last ?? "model.gguf")
    }

    static let builtins: [ModelSpec] = [
        ModelSpec(
            id: "r1-1.5b",
            name: "DeepSeek R1 1.5B",
            subtitle: "Q4_K_M · 纯文本 · 会思考",
            ggufURL: "https://huggingface.co/unsloth/DeepSeek-R1-Distill-Qwen-1.5B-GGUF/resolve/main/DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf",
            mmprojURL: nil,
            approxBytes: 1_120_000_000,
            reasoning: true
        ),
        ModelSpec(
            id: "qwen2.5-0.5b",
            name: "Qwen2.5 0.5B",
            subtitle: "Q4_K_M · 轻量 · 老机型推荐",
            ggufURL: "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf",
            mmprojURL: nil,
            approxBytes: 400_000_000,
            reasoning: false
        ),
        ModelSpec(
            id: "qwen3vl-2b",
            name: "Qwen3-VL 2B",
            subtitle: "Q4_K_M · 带识图 · 会思考",
            ggufURL: "https://huggingface.co/unsloth/Qwen3-VL-2B-Instruct-GGUF/resolve/main/Qwen3-VL-2B-Instruct-Q4_K_M.gguf",
            mmprojURL: "https://huggingface.co/ggml-org/Qwen3-VL-2B-Instruct-GGUF/resolve/main/mmproj-Qwen3-VL-2B-Instruct-Q8_0.gguf",
            approxBytes: 1_300_000_000,
            reasoning: true
        )
    ]
}

// MARK: - 消息

enum Role: String, Codable {
    case user, assistant
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    var role: Role
    var text: String = ""
    var thinking: String = ""
    /// 用户发的图片（JPEG）
    var image: Data?
    var isStreaming: Bool = false
    var error: String?

    var hasBody: Bool { !text.isEmpty || !thinking.isEmpty }
}

// MARK: - 会话

struct ChatSession: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String = "新对话"
    var messages: [ChatMessage] = []
    var updatedAt: Date = Date()

    var preview: String {
        messages.last(where: { $0.role == .user })?.text
            ?? messages.last?.text
            ?? "还没有消息"
    }
}

// MARK: - 设置

struct AppSettings: Codable, Equatable {
    var selectedModelID: String = ModelSpec.builtins[0].id
    var temperature: Double = 0.7
    var topP: Double = 0.95
    var topK: Int = 40
    var contextLength: Int = 4096
    var systemPrompt: String = "你是一个运行在手机本地的 AI 助手。回答简洁、直接，不要啰嗦。"
    /// 自定义模型地址（留空用内置）
    var customGGUF: String = ""
    var customMMProj: String = ""
    /// 是否展示思考过程
    var showThinking: Bool = true

    static let `default` = AppSettings()
}
