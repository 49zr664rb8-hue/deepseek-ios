import Foundation
import Speech

/// 用 iOS 系统语音识别（SFSpeechRecognizer）把网页录的 wav 转成文字
final class ASRService {

    static let shared = ASRService()

    /// 同步版本，供 HTTP 处理线程调用
    func transcribe(wav: Data, timeout: TimeInterval = 30) -> String? {
        guard !wav.isEmpty else { return nil }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("asr-\(UUID().uuidString).wav")
        do {
            try wav.write(to: url)
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: url) }

        let sem = DispatchSemaphore(value: 0)
        var text: String?
        var finished = false

        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                sem.signal()
                return
            }
            guard let rec = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")) else {
                sem.signal()
                return
            }

            let req = SFSpeechURLRecognitionRequest(url: url)
            req.shouldReportPartialResults = false
            if rec.supportsOnDeviceRecognition {
                req.requiresOnDeviceRecognition = true   // 尽量离线
            }

            rec.recognitionTask(with: req) { result, error in
                if finished { return }
                if let result, result.isFinal {
                    finished = true
                    text = result.bestTranscription.formattedString
                    sem.signal()
                } else if error != nil {
                    finished = true
                    sem.signal()
                }
            }
        }

        _ = sem.wait(timeout: .now() + timeout)
        return text
    }
}
