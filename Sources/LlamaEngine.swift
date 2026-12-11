import Foundation
import UIKit

/// llama.cpp 的 Swift 封装：加载模型、文本生成、带图生成（mtmd）
final class LlamaEngine {

    static let shared = LlamaEngine()

    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var mtmd: OpaquePointer?
    private var vocab: OpaquePointer?
    private var sampler: UnsafeMutablePointer<llama_sampler>?

    private var loadedKey: String = ""
    private var nCtx: Int32 = 4096
    private(set) var actualNCtx: Int32 = 0
    private(set) var vocabSize: Int32 = 0
    private(set) var lastDecodeRC: Int32 = 0
    private(set) var lastPromptTokens: Int = 0

    /// 当前加载的模型文件名和体积（用于诊断文件是否下完整）
    var loadedModelName: String {
        guard let first = loadedKey.split(separator: "|").first else { return "-" }
        return (String(first) as NSString).lastPathComponent
    }

    var loadedModelSize: Int64 {
        guard let first = loadedKey.split(separator: "|").first else { return 0 }
        let attrs = try? FileManager.default.attributesOfItem(atPath: String(first))
        return (attrs?[.size] as? Int64) ?? 0
    }
    private var nBatch: Int32 = 512
    private var isVisionReady = false

    private let queue = DispatchQueue(label: "deepseek.llama", qos: .userInitiated)
    private var cancelled = false

    private init() {
        llama_backend_init()
    }

    var isLoaded: Bool { ctx != nil }

    // MARK: - 加载

    func load(modelPath: String, mmprojPath: String?, contextLength: Int) throws {
        let key = "\(modelPath)|\(mmprojPath ?? "-")|\(contextLength)"
        if key == loadedKey, ctx != nil { return }

        unload()

        var mparams = llama_model_default_params()
        mparams.load_mode = LLAMA_LOAD_MODE_MMAP

        guard let m = llama_model_load_from_file(modelPath, mparams) else {
            throw EngineError.loadModel
        }
        model = m
        vocab = llama_model_get_vocab(m)

        var cparams = llama_context_default_params()
        nCtx = Int32(max(1024, contextLength))
        cparams.n_ctx = UInt32(nCtx)
        nBatch = min(512, nCtx)
        cparams.n_batch = UInt32(nBatch)
        cparams.n_threads = Int32(max(2, ProcessInfo.processInfo.activeProcessorCount - 2))
        cparams.n_threads_batch = cparams.n_threads
        cparams.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO

        guard let c = llama_init_from_model(m, cparams) else {
            llama_model_free(m)
            model = nil
            throw EngineError.loadContext
        }
        ctx = c
        actualNCtx = Int32(llama_n_ctx(c))
        if let v = vocab { vocabSize = llama_vocab_n_tokens(v) }

        // 视觉投影
        if let mm = mmprojPath, FileManager.default.fileExists(atPath: mm) {
            var tparams = mtmd_context_params_default()
            tparams.use_gpu = true
            tparams.print_timings = false
            tparams.n_threads = cparams.n_threads
            if let mctx = mtmd_init_from_file(mm, m, tparams) {
                mtmd = mctx
                isVisionReady = mtmd_support_vision(mctx)
            }
        }

        sampler = makeSampler(temperature: 0.7, topP: 0.95, topK: 40)
        loadedKey = key
    }

    func unload() {
        if let s = sampler { llama_sampler_free(s); sampler = nil }
        if let m = mtmd { mtmd_free(m); mtmd = nil }
        if let c = ctx { llama_free(c); ctx = nil }
        if let m = model { llama_model_free(m); model = nil }
        vocab = nil
        isVisionReady = false
        loadedKey = ""
    }

    private func makeSampler(temperature: Double, topP: Double, topK: Int) -> UnsafeMutablePointer<llama_sampler>? {
        let chain = llama_sampler_chain_init(llama_sampler_chain_default_params())
        guard let chain else { return nil }
        llama_sampler_chain_add(chain, llama_sampler_init_top_k(Int32(max(1, topK))))
        llama_sampler_chain_add(chain, llama_sampler_init_top_p(Float(topP), 1))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(Float(max(0.01, temperature))))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(UInt32.random(in: 0...UInt32.max)))
        return chain
    }

    // MARK: - 生成

    struct GenOptions {
        var temperature: Double = 0.7
        var topP: Double = 0.95
        var topK: Int = 40
        var maxTokens: Int = 512
        var systemPrompt: String = ""
    }

    /// 同步生成；回调都在后台线程，UI 层自行切主线程
    func generate(history: [(role: String, content: String)],
                  image: UIImage?,
                  options: GenOptions,
                  onDelta: @escaping (String) -> Void,
                  onDone: @escaping (Result<Void, Error>) -> Void) {

        cancelled = false
        queue.async { [weak self] in
            guard let self, let ctx = self.ctx, let model = self.model, let vocab = self.vocab else {
                onDone(.failure(EngineError.notLoaded))
                return
            }

            // 采样器按当前参数重建
            if let old = self.sampler { llama_sampler_free(old) }
            self.sampler = self.makeSampler(temperature: options.temperature,
                                            topP: options.topP,
                                            topK: options.topK)

            // 每轮都要清掉上一轮的 KV，否则几轮之后上下文就满了
            if let mem = llama_get_memory(ctx) {
                llama_memory_clear(mem, true)
            }

            let prompt = self.buildPrompt(history: history, system: options.systemPrompt,
                                          withImage: image != nil)

            var nPast: llama_pos = 0

            if image != nil && (self.mtmd == nil || !self.isVisionReady) {
                onDone(.failure(EngineError.detail("当前模型不支持识图\n请到 设置 → 模型 切换到 Qwen3-VL 2B")))
                return
            }

            if let img = image, let mctx = self.mtmd, self.isVisionReady {
                do {
                    nPast = try self.evalVision(mctx: mctx, ctx: ctx, prompt: prompt, image: img)
                } catch {
                    onDone(.failure(error))
                    return
                }
            } else {
                let realCtx = Int(self.actualNCtx > 0 ? self.actualNCtx : self.nCtx)
                // 给回复留空间，别让 prompt 把上下文吃光
                let reserve = max(512, min(options.maxTokens, realCtx / 2))
                let budget = max(64, realCtx - reserve - 8)

                // 超长就整条丢弃最早的消息，保证模板结构完整
                var trimmed = history
                var input = self.tokenize(prompt, addSpecial: true)
                while input.count > budget && trimmed.count > 1 {
                    trimmed.removeFirst()
                    let p2 = self.buildPrompt(history: trimmed, system: options.systemPrompt, withImage: false)
                    input = self.tokenize(p2, addSpecial: true)
                }
                if input.count > budget {
                    input = Array(input.suffix(budget))   // 单条就超了，只能硬切
                }
                guard !input.isEmpty else {
                    onDone(.failure(EngineError.tokenize))
                    return
                }

                self.lastPromptTokens = input.count
                if !self.decode(tokens: input, ctx: ctx, startPos: &nPast) {
                    // 兜底：只带最后一句再试一次，排除历史太长的可能
                    if let mem = llama_get_memory(ctx) { llama_memory_clear(mem, true) }
                    nPast = 0
                    let minimal = self.buildPrompt(history: Array(history.suffix(1)),
                                                   system: "", withImage: false)
                    let retry = Array(self.tokenize(minimal, addSpecial: true).suffix(max(64, budget / 2)))
                    if !retry.isEmpty, self.decode(tokens: retry, ctx: ctx, startPos: &nPast) {
                        self.lastPromptTokens = retry.count
                    } else {
                        let mb = Double(self.loadedModelSize) / 1024 / 1024
                        let msg = "推理出错\nrc=\(self.lastDecodeRC)\ntokens=\(input.count)\nn_ctx=\(self.actualNCtx)\nn_batch=\(self.nBatch)\nmodel=\(self.loadedModelName)\nsize=\(String(format: "%.0f", mb)) MB"
                        onDone(.failure(EngineError.detail(msg)))
                        return
                    }
                }
            }

            var produced = 0
            let roomLeft = max(64, Int(self.actualNCtx > 0 ? self.actualNCtx : self.nCtx) - self.lastPromptTokens - 8)
            let maxNew = min(options.maxTokens, roomLeft)
            var pieceBuf = [CChar](repeating: 0, count: 256)
            var utf8 = UTF8Stream()

            while produced < maxNew && !self.cancelled {
                guard let smp = self.sampler else { break }
                let tok = llama_sampler_sample(smp, ctx, -1)
                if llama_vocab_is_eog(vocab, tok) { break }

                let n = llama_token_to_piece(vocab, tok, &pieceBuf, Int32(pieceBuf.count), 0, true)
                if n > 0 {
                    let bytes = pieceBuf[0..<Int(n)].map { UInt8(bitPattern: $0) }
                    if let s = utf8.push(bytes) { onDelta(s) }
                }

                var next = tok
                if !self.decode(tokens: [next], ctx: ctx, startPos: &nPast) { break }
                _ = next
                produced += 1
            }

            if let tail = utf8.flush() { onDelta(tail) }
            onDone(.success(()))
        }
    }

    func cancel() { cancelled = true }

    // MARK: - 内部

    private func tokenize(_ text: String, addSpecial: Bool) -> [llama_token] {
        guard let vocab else { return [] }
        let utf8 = Array(text.utf8)
        var cap = Int32(utf8.count + 64)
        var tokens = [llama_token](repeating: 0, count: Int(cap))
        let n = llama_tokenize(vocab, utf8.map { CChar(bitPattern: $0) }, Int32(utf8.count),
                               &tokens, cap, addSpecial, true)
        if n < 0 {
            cap = -n
            tokens = [llama_token](repeating: 0, count: Int(cap))
            let n2 = llama_tokenize(vocab, utf8.map { CChar(bitPattern: $0) }, Int32(utf8.count),
                                    &tokens, cap, addSpecial, true)
            if n2 < 0 { return [] }
            return Array(tokens[0..<Int(n2)])
        }
        return Array(tokens[0..<Int(n)])
    }

    /// 用 v1.1.1 的新接口：显式位置 + llama_process
    @discardableResult
    private func decode(tokens: [llama_token], ctx: OpaquePointer, startPos: inout llama_pos) -> Bool {
        guard !tokens.isEmpty else { return true }
        let step = max(1, Int(nBatch))
        var i = 0

        while i < tokens.count {
            let end = min(i + step, tokens.count)
            guard let batch = llama_batch_ext_init(ctx) else {
                lastDecodeRC = -99
                return false
            }
            defer { llama_batch_ext_free(batch) }

            for (offset, tok) in tokens[i..<end].enumerated() {
                let idx = llama_batch_ext_add_token(batch, 0, tok)
                if idx < 0 {
                    lastDecodeRC = idx
                    return false
                }
                var pos = startPos + llama_pos(offset)
                _ = llama_batch_ext_set_pos(batch, idx, &pos)
            }

            // 只需要最后一个 token 的 logits
            _ = llama_batch_ext_set_output_logits(batch, Int32(end - i - 1), true)

            let rc = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch)
            lastDecodeRC = rc
            if rc != 0 { return false }

            startPos += llama_pos(end - i)
            i = end
        }
        return true
    }

    /// 用模型自带的 chat template 拼 prompt
    private func buildPrompt(history: [(role: String, content: String)], system: String, withImage: Bool) -> String {
        guard let model else { return "" }

        var msgs: [(String, String)] = []
        if !system.isEmpty { msgs.append(("system", system)) }
        msgs.append(contentsOf: history.map { ($0.role, $0.content) })

        var allocated: [UnsafeMutablePointer<CChar>?] = []
        var chat: [llama_chat_message] = []
        for (r, c) in msgs {
            let rp = strdup(r)
            let cp = strdup(c)
            allocated.append(rp)
            allocated.append(cp)
            chat.append(llama_chat_message(role: rp, content: cp))
        }
        defer { allocated.forEach { free($0) } }

        if let tmplPtr = llama_model_chat_template(model, nil) {
            let tmpl = String(cString: tmplPtr)
            var buf = [CChar](repeating: 0, count: 1 << 17)
            let n = llama_chat_apply_template(tmpl, &chat, chat.count, true, &buf, Int32(buf.count))
            if n > 0 && Int(n) <= buf.count {
                return String(decoding: buf[0..<Int(n)].map { UInt8(bitPattern: $0) }, as: UTF8.self)
            }
        }

        // 没有模板就退回 ChatML
        var out = ""
        for (r, c) in msgs {
            out += "<|im_start|>\(r)\n\(c)<|im_end|>\n"
        }
        out += "<|im_start|>assistant\n"
        return out
    }

    /// 走 mtmd：把图片编码进上下文，返回新的 n_past
    private func evalVision(mctx: OpaquePointer, ctx: OpaquePointer, prompt: String, image: UIImage) throws -> llama_pos {
        guard let (w, h, rgb) = Self.rgbBytes(from: image) else {
            throw EngineError.detail("图片解码失败：尺寸 \(Int(image.size.width))×\(Int(image.size.height))")
        }

        let marker = String(cString: mtmd_default_marker())
        var text = prompt
        if !text.contains(marker) {
            if let r = text.range(of: "<|im_start|>assistant", options: .backwards) {
                text.insert(contentsOf: marker + "\n", at: r.lowerBound)
            } else {
                text = marker + "\n" + text
            }
        }

        guard let bitmap = mtmd_bitmap_init(UInt32(w), UInt32(h), rgb) else {
            throw EngineError.detail("位图创建失败：\(w)×\(h)")
        }
        defer { mtmd_bitmap_free(bitmap) }

        guard let chunks = mtmd_input_chunks_init() else { throw EngineError.image }
        defer { mtmd_input_chunks_free(chunks) }

        var cText = Array(text.utf8).map { CChar(bitPattern: $0) }
        var inputText = mtmd_input_text(text: nil, text_len: 0, add_special: true, parse_special: true)

        let rc: Int32 = cText.withUnsafeMutableBufferPointer { buf -> Int32 in
            inputText.text = UnsafePointer(buf.baseAddress)
            inputText.text_len = buf.count
            var bitmaps: [OpaquePointer?] = [bitmap]
            return withUnsafePointer(to: &inputText) { tp in
                mtmd_tokenize(mctx, chunks, tp, &bitmaps, 1)
            }
        }
        if rc != 0 { throw EngineError.tokenize }

        var newNPast: llama_pos = 0
        let ev = mtmd_helper_eval_chunks(mctx, ctx, chunks, 0, 0, nBatch, true, &newNPast)
        if ev != 0 { throw EngineError.decode }
        return llama_pos(newNPast)
    }

    /// UIImage → RGB24（先用 RGBA 画，再剥掉 alpha，兼容性最好）
    static func rgbBytes(from image: UIImage, maxSide: CGFloat = 896) -> (Int, Int, [UInt8])? {
        var cg = image.cgImage
        if cg == nil, let ci = image.ciImage {
            cg = CIContext().createCGImage(ci, from: ci.extent)
        }
        guard let src = cg, src.width > 0, src.height > 0 else { return nil }

        let longSide = CGFloat(max(src.width, src.height))
        let scale = min(1, maxSide / longSide)
        let w = max(1, Int(CGFloat(src.width) * scale))
        let h = max(1, Int(CGFloat(src.height) * scale))

        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))

        var rgb = [UInt8](repeating: 0, count: w * h * 3)
        for i in 0..<(w * h) {
            rgb[i * 3]     = rgba[i * 4]
            rgb[i * 3 + 1] = rgba[i * 4 + 1]
            rgb[i * 3 + 2] = rgba[i * 4 + 2]
        }
        return (w, h, rgb)
    }

    /// 增量 UTF-8 解码：一个汉字可能跨 token，半个字先缓存住
    struct UTF8Stream {
        private var pending: [UInt8] = []

        mutating func push(_ bytes: [UInt8]) -> String? {
            pending.append(contentsOf: bytes)
            var cut = pending.count
            var i = pending.count - 1
            var back = 0
            while i >= 0 && back < 4 {
                let b = pending[i]
                if b & 0xC0 == 0x80 {          // 续字节
                    i -= 1
                    back += 1
                    continue
                }
                let need: Int
                if b & 0x80 == 0 { need = 1 }
                else if b & 0xE0 == 0xC0 { need = 2 }
                else if b & 0xF0 == 0xE0 { need = 3 }
                else if b & 0xF8 == 0xF0 { need = 4 }
                else { need = 1 }
                if pending.count - i < need { cut = i }   // 这个字还没收全
                break
            }
            guard cut > 0 else { return nil }
            let slice = Array(pending[0..<cut])
            pending.removeFirst(cut)
            return String(bytes: slice, encoding: .utf8)
        }

        mutating func flush() -> String? {
            guard !pending.isEmpty else { return nil }
            let s = String(bytes: pending, encoding: .utf8)
            pending.removeAll()
            return s
        }
    }

    enum EngineError: LocalizedError {
        case loadModel, loadContext, notLoaded, tokenize, decode, image
        case detail(String)

        var errorDescription: String? {
            switch self {
            case .loadModel: return "模型加载失败，文件可能损坏"
            case .loadContext: return "创建推理上下文失败，试试调小上下文长度"
            case .notLoaded: return "还没有加载模型"
            case .tokenize: return "文本分词失败"
            case .decode: return "推理出错"
            case .image: return "图片处理失败"
            case .detail(let m): return m
            }
        }
    }
}
