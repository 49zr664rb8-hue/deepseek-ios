import Foundation
import Network
import UIKit

/// App 内的小型 HTTP 服务：托管 chat demo 静态文件，并把 /anthropic/v1/* 接到 llama.cpp
final class LocalServer {

    static let shared = LocalServer()
    static let port: UInt16 = 8788

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "deepseek.server", qos: .userInitiated)
    private(set) var started = false

    /// 上传的文件先放内存（识图用）
    private var files: [String: (name: String, mime: String, data: Data)] = [:]
    private let filesLock = NSLock()

    private init() {}

    // MARK: - 启停

    func start() {
        guard !started else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            guard let nwPort = NWEndpoint.Port(rawValue: Self.port) else { return }
            let l = try NWListener(using: params, on: nwPort)
            l.newConnectionHandler = { [weak self] conn in
                self?.accept(conn)
            }
            l.start(queue: queue)
            listener = l
            started = true
        } catch {
            print("[server] start failed: \(error)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        started = false
    }

    // MARK: - 连接

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        readMore(conn, buffer: Data())
    }

    private func readMore(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isDone, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }

            if let req = Self.parse(buf) {
                self.route(req, conn: conn)
                return
            }
            if isDone || error != nil || buf.count > 16 * 1024 * 1024 {
                conn.cancel()
                return
            }
            self.readMore(conn, buffer: buf)
        }
    }

    // MARK: - 解析

    struct Request {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data
    }

    static func parse(_ buf: Data) -> Request? {
        guard let sep = buf.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = buf.subdata(in: 0..<sep.lowerBound)
        guard let headStr = String(data: head, encoding: .utf8) else { return nil }

        var lines = headStr.components(separatedBy: "\r\n")
        guard !lines.isEmpty else { return nil }
        let first = lines.removeFirst().components(separatedBy: " ")
        guard first.count >= 2 else { return nil }

        var headers: [String: String] = [:]
        for line in lines {
            guard let idx = line.firstIndex(of: ":") else { continue }
            let k = line[..<idx].trimmingCharacters(in: .whitespaces).lowercased()
            let v = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
            headers[k] = v
        }

        let len = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = sep.upperBound
        guard buf.count - bodyStart >= len else { return nil }
        let body = buf.subdata(in: bodyStart..<(bodyStart + len))

        var path = first[1]
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }

        return Request(method: first[0], path: path, headers: headers, body: body)
    }

    // MARK: - 路由

    private func route(_ req: Request, conn: NWConnection) {
        if req.path.hasSuffix("/asr") {
            handleASR(req, conn: conn)
            return
        }
        if req.path.hasSuffix("/tts") {
            handleTTS(req, conn: conn)
            return
        }
        if req.path.hasPrefix("/anthropic/v1/messages") {
            handleMessages(req, conn: conn)
        } else if req.path.hasPrefix("/anthropic/v1/models") {
            let models = Store.shared.allSpecs.map { spec in
                ["id": spec.id, "display_name": spec.name, "type": "model"]
            }
            respondJSON(conn, ["data": models, "has_more": false])
        } else if req.path.hasPrefix("/anthropic/v1/files") {
            handleFileUpload(req, conn: conn)
        } else {
            serveStatic(req.path, conn: conn)
        }
    }

    // MARK: - 静态文件

    private func serveStatic(_ path: String, conn: NWConnection) {
        var rel = path.isEmpty ? "/index.html" : path
        if rel == "/" { rel = "/index.html" }
        if rel.contains("..") {
            respondText(conn, 404, "not found")
            return
        }

        guard let webRoot = Bundle.main.url(forResource: "Web", withExtension: nil) else {
            respondText(conn, 500, "Web assets missing")
            return
        }
        let fileURL = webRoot.appendingPathComponent(String(rel.dropFirst()))

        guard let data = try? Data(contentsOf: fileURL) else {
            respondText(conn, 404, "not found")
            return
        }

        var head = "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: \(Self.mimeType(for: fileURL.pathExtension))\r\n"
        head += "Content-Length: \(data.count)\r\n"
        head += "Cache-Control: no-cache\r\n"
        head += "Connection: close\r\n\r\n"

        conn.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg": return "image/svg+xml"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        default: return "application/octet-stream"
        }
    }

    // MARK: - 基础响应

    private func respondJSON(_ conn: NWConnection, _ obj: Any) {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        var head = "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: application/json; charset=utf-8\r\n"
        head += "Content-Length: \(data.count)\r\n"
        head += "Connection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func respondText(_ conn: NWConnection, _ code: Int, _ text: String) {
        let data = Data(text.utf8)
        var head = "HTTP/1.1 \(code) \(code == 404 ? "Not Found" : "Error")\r\n"
        head += "Content-Type: text/plain; charset=utf-8\r\n"
        head += "Content-Length: \(data.count)\r\n"
        head += "Connection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    // MARK: - 语音合成（系统 TTS）

    private func handleTTS(_ req: Request, conn: NWConnection) {
        guard let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any],
              let text = obj["text"] as? String, !text.isEmpty else {
            respondJSON(conn, ["error": "bad request"])
            return
        }
        let pcm = TTSService.shared.pcm(text, voiceID: obj["voice_id"] as? String)
        guard !pcm.isEmpty else {
            respondJSON(conn, ["error": "tts failed"])
            return
        }

        var head = "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: application/octet-stream\r\n"
        head += "Content-Length: \(pcm.count)\r\n"
        head += "Connection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + pcm, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    // MARK: - 语音识别（系统 ASR）

    private func handleASR(_ req: Request, conn: NWConnection) {
        let ct = req.headers["content-type"] ?? ""
        var wav = Data()

        if let boundary = Self.boundary(from: ct),
           let part = Self.multipartFile(req.body, boundary: boundary) {
            wav = part.data
        } else {
            wav = req.body
        }

        let text = ASRService.shared.transcribe(wav: wav) ?? ""
        respondJSON(conn, ["text": text])
    }

    // MARK: - 上传文件

    private func handleFileUpload(_ req: Request, conn: NWConnection) {
        let ct = req.headers["content-type"] ?? ""
        guard let boundary = Self.boundary(from: ct),
              let part = Self.multipartFile(req.body, boundary: boundary) else {
            respondJSON(conn, ["error": "bad upload"])
            return
        }

        let id = "file_" + UUID().uuidString.prefix(8)
        filesLock.lock()
        files[String(id)] = (part.name, part.mime, part.data)
        filesLock.unlock()

        respondJSON(conn, [
            "id": id,
            "type": "file",
            "filename": part.name,
            "mime_type": part.mime,
            "size": part.data.count,
            "created_at": Int(Date().timeIntervalSince1970)
        ])
    }

    static func boundary(from contentType: String) -> String? {
        guard let r = contentType.range(of: "boundary=") else { return nil }
        var b = String(contentType[r.upperBound...])
        if b.hasPrefix("\"") {
            b = b.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return b.components(separatedBy: ";").first
    }

    static func multipartFile(_ body: Data, boundary: String) -> (name: String, mime: String, data: Data)? {
        let delimiter = Data("--\(boundary)".utf8)
        guard let start = body.range(of: delimiter) else { return nil }
        var rest = body.subdata(in: start.upperBound..<body.count)

        while true {
            guard let headerEnd = rest.range(of: Data("\r\n\r\n".utf8)) else { return nil }
            let headerData = rest.subdata(in: 0..<headerEnd.lowerBound)
            guard let headerStr = String(data: headerData, encoding: .utf8) else { return nil }

            let contentStart = headerEnd.upperBound
            guard let nextDelim = rest.range(of: delimiter, in: contentStart..<rest.count) else { return nil }
            var contentEnd = nextDelim.lowerBound
            if contentEnd >= contentStart + 2 {
                contentEnd -= 2  // 去掉结尾的 \r\n
            }
            let content = rest.subdata(in: contentStart..<contentEnd)

            if headerStr.contains("name=\"file\"") {
                let name = Self.headerValue(headerStr, key: "filename") ?? "file"
                let mime = Self.headerValue(headerStr, key: "Content-Type") ?? "application/octet-stream"
                return (name, mime, content)
            }

            rest = rest.subdata(in: nextDelim.upperBound..<rest.count)
        }
    }

    static func headerValue(_ headers: String, key: String) -> String? {
        for line in headers.components(separatedBy: "\r\n") {
            guard let idx = line.firstIndex(of: ":") else { continue }
            if line[..<idx].trimmingCharacters(in: .whitespaces).lowercased() == key.lowercased() {
                return line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    // MARK: - 对话（SSE）

    private func handleMessages(_ req: Request, conn: NWConnection) {
        guard let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any] else {
            respondJSON(conn, ["error": "bad json"])
            return
        }

        var system = ""
        if let s = obj["system"] as? String {
            system = s
        } else if let arr = obj["system"] as? [[String: Any]] {
            system = arr.compactMap { $0["text"] as? String }.joined(separator: "\n")
        }

        var withThinking = false
        if let th = obj["thinking"] as? [String: Any], let t = th["type"] as? String {
            withThinking = (t == "enabled")
        }

        var history: [(String, String)] = []
        var image: UIImage?

        if let msgs = obj["messages"] as? [[String: Any]] {
            for m in msgs {
                let role = (m["role"] as? String) ?? "user"
                if let text = m["content"] as? String {
                    history.append((role, text))
                } else if let blocks = m["content"] as? [[String: Any]] {
                    var textParts: [String] = []
                    for b in blocks {
                        let type = b["type"] as? String ?? ""
                        if type == "text", let t = b["text"] as? String {
                            textParts.append(t)
                        } else if type == "image" || type == "document" || type == "file" {
                            guard let src = b["source"] as? [String: Any] else { continue }

                            var blob: Data?
                            var mime = (src["media_type"] as? String) ?? ""
                            var name = "附件"

                            if let fid = src["file_id"] as? String {
                                self.filesLock.lock()
                                let f = self.files[fid]
                                self.filesLock.unlock()
                                if let f {
                                    blob = f.data
                                    mime = f.mime
                                    name = f.name
                                }
                            } else if let b64 = src["data"] as? String {
                                blob = Data(base64Encoded: b64)
                            }

                            if let blob {
                                if mime.hasPrefix("image/") {
                                    image = UIImage(data: blob)
                                } else if let text = String(data: blob, encoding: .utf8) {
                                    // 文本/代码文件直接塞进上下文
                                    let clipped = String(text.prefix(12000))
                                    textParts.append("\n\n【附件 \(name)】\n```\n\(clipped)\n```")
                                }
                            }
                        }
                    }
                    history.append((role, textParts.joined(separator: "\n")))
                }
            }
        }

        guard !history.isEmpty else {
            respondJSON(conn, ["error": "empty"])
            return
        }

        let spec = Store.shared.activeSpec
        guard let modelURL = Store.shared.modelURL(for: spec),
              Store.shared.tryLoadIfNeeded(spec: spec, modelURL: modelURL) else {
            sendSSEError(conn, Store.shared.engineError ?? "模型还没准备好")
            return
        }

        var opts = LlamaEngine.GenOptions()
        opts.temperature = Store.shared.settings.temperature
        opts.topP = Store.shared.settings.topP
        opts.topK = Store.shared.settings.topK
        opts.maxTokens = 1024
        opts.systemPrompt = system.isEmpty ? Store.shared.settings.systemPrompt : system

        sendSSEHead(conn)

        let msgID = "msg_" + UUID().uuidString.prefix(8).lowercased()
        sse(conn, [
            "type": "message_start",
            "message": [
                "id": msgID, "type": "message", "role": "assistant",
                "model": spec.id, "content": [],
                "stop_reason": NSNull(), "stop_sequence": NSNull(),
                "usage": ["input_tokens": 16, "output_tokens": 1]
            ]
        ])

        // 流式状态机：先判断有没有  thinking，再决定开哪个 block
        let state = StreamState(conn: conn, withThinking: withThinking)
        state.begin()

        LlamaEngine.shared.generate(history: history, image: image, options: opts) { delta in
            state.feed(delta)
        } onDone: { result in
            state.finish(error: result.failureMessage)
        }
    }

    private func sendSSEHead(_ conn: NWConnection) {
        var head = "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: text/event-stream; charset=utf-8\r\n"
        head += "Cache-Control: no-cache\r\n"
        head += "Connection: keep-alive\r\n"
        head += "X-Accel-Buffering: no\r\n\r\n"
        conn.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
    }

    private func sse(_ conn: NWConnection, _ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        var packet = Data("data: ".utf8)
        packet.append(data)
        packet.append(Data("\n\n".utf8))
        conn.send(content: packet, completion: .contentProcessed { _ in })
    }

    private func sendSSEError(_ conn: NWConnection, _ message: String) {
        sendSSEHead(conn)
        sse(conn, ["type": "error", "error": ["type": "api_error", "message": message]])
        conn.cancel()
    }

    /// 把模型输出拆成 thinking / text 两种 block
    private final class StreamState {
        let conn: NWConnection
        private var buffer = ""
        private var state = 0          // 0 未定 / 1 thinking / 2 text
        private var idx = 0
        private let withThinking: Bool
        private var thinkingOpen = false
        private var textOpen = false
        private var total = 0

        init(conn: NWConnection, withThinking: Bool = true) {
            self.conn = conn
            self.withThinking = withThinking
        }

        func begin() {}

        private func send(_ obj: [String: Any]) {
            guard let d = try? JSONSerialization.data(withJSONObject: obj) else { return }
            var p = Data("data: ".utf8)
            p.append(d)
            p.append(Data("\n\n".utf8))
            conn.send(content: p, completion: .contentProcessed { _ in })
        }

        private func openThinking() {
            send(["type": "content_block_start", "index": idx,
                  "content_block": ["type": "thinking", "thinking": "", "signature": ""]])
            thinkingOpen = true
        }

        private func closeThinking() {
            guard thinkingOpen else { return }
            send(["type": "content_block_stop", "index": idx])
            thinkingOpen = false
            idx += 1
        }

        private func openText() {
            send(["type": "content_block_start", "index": idx,
                  "content_block": ["type": "text", "text": ""]])
            textOpen = true
        }

        private func closeText() {
            guard textOpen else { return }
            send(["type": "content_block_stop", "index": idx])
            textOpen = false
            idx += 1
        }

        private func emitThinking(_ s: String) {
            guard !s.isEmpty else { return }
            total += s.count
            send(["type": "content_block_delta", "index": idx,
                  "delta": ["type": "thinking_delta", "thinking": s]])
        }

        private func emitText(_ s: String) {
            guard !s.isEmpty else { return }
            total += s.count
            send(["type": "content_block_delta", "index": idx,
                  "delta": ["type": "text_delta", "text": s]])
        }

        func feed(_ delta: String) {
            buffer += delta

            if state == 0 {
                if buffer.hasPrefix(" thinking") {
                    buffer.removeFirst(7)
                    if withThinking {
                        state = 1
                        openThinking()
                    } else {
                        state = 3   // 关掉思考：整段丢掉
                    }
                } else if " thinking".hasPrefix(buffer) && buffer.count < 7 {
                    return   // 可能还是标签的前半截，再等等
                } else {
                    state = 2
                    openText()
                }
            }

            if state == 3 {
                if let r = buffer.range(of: "<｜end▁of▁thinking｜>") {
                    buffer = String(buffer[r.upperBound...])
                    state = 2
                    openText()
                    emitText(buffer)
                    buffer = ""
                } else {
                    buffer = ""
                }
                return
            }

            if state == 1 {
                if let r = buffer.range(of: "<｜end▁of▁thinking｜>") {
                    emitThinking(String(buffer[..<r.lowerBound]))
                    buffer = String(buffer[r.upperBound...])
                    closeThinking()
                    openText()
                    state = 2
                    emitText(buffer)
                    buffer = ""
                } else {
                    emitThinking(buffer)
                    buffer = ""
                }
            } else if state == 2 {
                emitText(buffer)
                buffer = ""
            }
        }

        func finish(error: String?) {
            if state == 0 {
                state = 2
                openText()
            }
            if state == 3 {
                buffer = ""
                state = 2
                openText()
            } else if state == 1 {
                emitThinking(buffer)
                buffer = ""
                closeThinking()
                openText()
            } else if state == 2 {
                emitText(buffer)
                buffer = ""
            }
            closeText()

            if let error {
                send(["type": "content_block_start", "index": idx,
                      "content_block": ["type": "text", "text": ""]])
                send(["type": "content_block_delta", "index": idx,
                      "delta": ["type": "text_delta", "text": "\n\n[\(error)]"]])
                send(["type": "content_block_stop", "index": idx])
            }

            send(["type": "message_delta",
                  "delta": ["stop_reason": "end_turn", "stop_sequence": NSNull()],
                  "usage": ["output_tokens": total]])
            send(["type": "message_stop"])

            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
                self.conn.cancel()
            }
        }
    }
}

extension Result where Success == Void {
    var failureMessage: String? {
        if case .failure(let e) = self { return e.localizedDescription }
        return nil
    }
}
