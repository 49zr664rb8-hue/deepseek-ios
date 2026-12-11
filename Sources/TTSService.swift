import Foundation
import AVFoundation

/// 用 iOS 系统语音合成（AVSpeechSynthesizer）生成 PCM，喂给网页播放
final class TTSService {

    static let shared = TTSService()

    private let sampleRate: Double = 24000

    /// 返回 24kHz / 单声道 / 16 位小端 PCM
    func pcm(_ text: String, voiceID: String? = nil) -> Data {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return Data() }

        let utterance = AVSpeechUtterance(string: clean)
        utterance.voice = pickVoice(for: clean, hint: voiceID)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.pitchMultiplier = 1.0

        let synth = AVSpeechSynthesizer()
        let sem = DispatchSemaphore(value: 0)

        var result = Data()
        var converter: AVAudioConverter?
        let target = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                   sampleRate: sampleRate,
                                   channels: 1,
                                   interleaved: true)!

        synth.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            if pcm.frameLength == 0 {
                sem.signal()
                return
            }
            if converter == nil {
                converter = AVAudioConverter(from: pcm.format, to: target)
            }
            guard let converter else { return }

            let ratio = target.sampleRate / pcm.format.sampleRate
            let cap = AVAudioFrameCount(Double(pcm.frameLength) * ratio) + 128
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }

            var err: NSError?
            var fed = false
            converter.convert(to: out, error: &err) { _, status in
                if fed {
                    status.pointee = .noDataNow
                    return nil
                }
                fed = true
                status.pointee = .haveData
                return pcm
            }
            if err == nil, let ch = out.int16ChannelData, out.frameLength > 0 {
                result.append(Data(bytes: ch[0], count: Int(out.frameLength) * 2))
            }
        }

        _ = withExtendedLifetime(synth) {
            sem.wait(timeout: .now() + 60)
        }
        return result
    }

    private func pickVoice(for text: String, hint: String?) -> AVSpeechSynthesisVoice? {
        let hasCJK = text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        let lang = hasCJK ? "zh-CN" : "en-US"
        if let v = AVSpeechSynthesisVoice(language: lang) { return v }
        if let v = AVSpeechSynthesisVoice(language: "zh-CN") { return v }
        if let v = AVSpeechSynthesisVoice(language: "en-US") { return v }
        // 最后兜底：系统当前语言
        return AVSpeechSynthesisVoice(language: Locale.current.identifier)
    }
}
