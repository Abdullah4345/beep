import AVFoundation
import Foundation

/// Native macOS speech synthesizer built on `AVSpeechSynthesizer.write(_:toBufferCallback:)`.
///
/// Audio is synthesized purely into memory buffers and never routed to the Mac's speakers.
/// Word timing markers are captured directly from `willSpeakRangeOfSpeechString` callbacks
/// during buffer generation so UI word highlighting tracks the actual synthesized timing.
public final class AVSpeechEngine: SpeechSynthesizerProtocol, @unchecked Sendable {
    public static let targetSampleRate: Double = 16000.0

    public init() {}

    public func availableVoices() -> [SystemVoiceInfo] {
        let preferredLang = Locale.current.language.languageCode?.identifier ?? "en"
        let raw = AVSpeechSynthesisVoice.speechVoices()
        let mapped = raw.map { voice -> SystemVoiceInfo in
            let enhanced: Bool
            if #available(macOS 13.0, *) {
                enhanced = voice.quality == .enhanced || voice.quality == .premium
            } else {
                enhanced = voice.quality == .enhanced
            }
            return SystemVoiceInfo(
                id: voice.identifier,
                name: voice.name,
                language: voice.language,
                isEnhanced: enhanced
            )
        }

        return mapped.sorted { lhs, rhs in
            let lhsLocal = lhs.language.hasPrefix(preferredLang)
            let rhsLocal = rhs.language.hasPrefix(preferredLang)
            if lhsLocal != rhsLocal { return lhsLocal }
            if lhs.isEnhanced != rhs.isEnhanced { return lhs.isEnhanced }
            if lhs.language != rhs.language { return lhs.language < rhs.language }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public func synthesize(
        text: String,
        voiceIdentifier: String?,
        speedMultiplier: Double
    ) async throws -> SynthesizedAudio {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SpeechSynthesisError.emptyText
        }

        return try await withTaskCancellationHandler {
            try await synthesizeOnMainActor(
                text: text,
                voiceIdentifier: voiceIdentifier,
                speedMultiplier: speedMultiplier
            )
        } onCancel: {
            // Cancellation is checked when resuming or completing the synthesis task.
        }
    }

    @MainActor
    private func synthesizeOnMainActor(
        text: String,
        voiceIdentifier: String?,
        speedMultiplier: Double
    ) async throws -> SynthesizedAudio {
        try Task.checkCancellation()

        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)

        if let voiceID = voiceIdentifier, let voice = AVSpeechSynthesisVoice(identifier: voiceID) {
            utterance.voice = voice
        } else if let defaultVoice = AVSpeechSynthesisVoice(language: Locale.current.identifier)
            ?? AVSpeechSynthesisVoice(language: "en-US") {
            utterance.voice = defaultVoice
        }

        // Map user speedMultiplier (0.5...1.8, 1.0 = normal) to AVSpeechUtterance rate.
        let clampedSpeed = min(1.8, max(0.5, speedMultiplier))
        let baseRate = Double(AVSpeechUtteranceDefaultSpeechRate)
        let mappedRate: Float
        if clampedSpeed >= 1.0 {
            let t = (clampedSpeed - 1.0) / 0.8
            mappedRate = Float(baseRate + t * (Double(AVSpeechUtteranceMaximumSpeechRate) - baseRate) * 0.55)
        } else {
            let t = (1.0 - clampedSpeed) / 0.5
            mappedRate = Float(baseRate - t * (baseRate - Double(AVSpeechUtteranceMinimumSpeechRate)) * 0.65)
        }
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, mappedRate))

        let session = SynthesisSession(synthesizer: synthesizer)
        synthesizer.delegate = session

        return try await withCheckedThrowingContinuation { continuation in
            session.start(utterance: utterance, continuation: continuation)
        }
    }
}

/// Manages a single `AVSpeechSynthesizer.write` call on the main RunLoop.
/// Synchronizes sample and word-marker capture under an `NSLock` so `willSpeakRangeOfSpeechString`
/// timestamps stay sample-accurate without racing against main-queue dispatch.
@MainActor
private final class SynthesisSession: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer: AVSpeechSynthesizer
    private var continuation: CheckedContinuation<SynthesizedAudio, Error>?
    private let bufferLock = NSLock()
    private nonisolated(unsafe) var rawSamples: [Float] = []
    private nonisolated(unsafe) var sourceSampleRate: Double = 22050.0
    private nonisolated(unsafe) var wordMarkers: [WordTimingMarker] = []
    private var timeoutWorkItem: DispatchWorkItem?
    private var completed = false
    /// Keeps the session and its AVSpeechSynthesizer alive until `finish(with:)` runs.
    private var selfRetention: SynthesisSession?

    init(synthesizer: AVSpeechSynthesizer) {
        self.synthesizer = synthesizer
        super.init()
    }

    func start(utterance: AVSpeechUtterance, continuation: CheckedContinuation<SynthesizedAudio, Error>) {
        self.selfRetention = self
        self.continuation = continuation

        let timeout = DispatchWorkItem { [weak self] in
            self?.finish(with: .failure(SpeechSynthesisError.synthesisTimedOut))
        }
        self.timeoutWorkItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 20.0, execute: timeout)

        synthesizer.write(utterance) { [weak self] buffer in
            guard let self else { return }
            guard let pcmBuffer = buffer as? AVAudioPCMBuffer else { return }

            if pcmBuffer.frameLength == 0 {
                DispatchQueue.main.async {
                    self.completeSuccessfully()
                }
                return
            }

            let extracted = Self.extractMonoFloatSamples(from: pcmBuffer)
            let sr = pcmBuffer.format.sampleRate
            self.bufferLock.lock()
            if sr > 0 { self.sourceSampleRate = sr }
            self.rawSamples.append(contentsOf: extracted)
            self.bufferLock.unlock()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        bufferLock.lock()
        let elapsed = sourceSampleRate > 0 ? Double(rawSamples.count) / sourceSampleRate : 0
        wordMarkers.append(WordTimingMarker(range: characterRange, timeOffset: elapsed))
        bufferLock.unlock()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            self?.completeSuccessfully()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            self?.finish(with: .failure(SpeechSynthesisError.synthesisCancelled))
        }
    }

    private func completeSuccessfully() {
        guard !completed else { return }
        bufferLock.lock()
        let samplesSnapshot = rawSamples
        let rateSnapshot = sourceSampleRate
        let markersSnapshot = wordMarkers
        bufferLock.unlock()

        guard !samplesSnapshot.isEmpty else {
            finish(with: .failure(SpeechSynthesisError.noAudioProduced))
            return
        }
        let resampled = Self.resampleLinear(
            samples: samplesSnapshot,
            fromRate: rateSnapshot,
            toRate: AVSpeechEngine.targetSampleRate
        )
        let audio = SynthesizedAudio(
            samples: resampled,
            sampleRate: AVSpeechEngine.targetSampleRate,
            wordMarkers: markersSnapshot
        )
        finish(with: .success(audio))
    }

    private func finish(with result: Result<SynthesizedAudio, Error>) {
        guard !completed else { return }
        completed = true
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        synthesizer.delegate = nil
        let cont = continuation
        continuation = nil
        selfRetention = nil
        cont?.resume(with: result)
    }

    private nonisolated static func extractMonoFloatSamples(from buffer: AVAudioPCMBuffer) -> [Float] {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return [] }
        let channels = max(1, Int(buffer.format.channelCount))

        switch buffer.format.commonFormat {
        case .pcmFormatFloat32:
            guard let data = buffer.floatChannelData else { return [] }
            if buffer.format.isInterleaved {
                let ptr = data[0]
                var out = [Float](repeating: 0, count: frames)
                for i in 0..<frames {
                    var sum: Float = 0
                    for ch in 0..<channels { sum += ptr[i * channels + ch] }
                    out[i] = sum / Float(channels)
                }
                return out
            } else {
                var out = [Float](repeating: 0, count: frames)
                for ch in 0..<channels {
                    let ptr = data[ch]
                    let scale = 1.0 / Float(channels)
                    for i in 0..<frames { out[i] += ptr[i] * scale }
                }
                return out
            }

        case .pcmFormatInt16:
            guard let data = buffer.int16ChannelData else { return [] }
            let scale: Float = 1.0 / Float(Int16.max)
            var out = [Float](repeating: 0, count: frames)
            if buffer.format.isInterleaved {
                let ptr = data[0]
                for i in 0..<frames {
                    var sum: Float = 0
                    for ch in 0..<channels { sum += Float(ptr[i * channels + ch]) * scale }
                    out[i] = sum / Float(channels)
                }
            } else {
                for ch in 0..<channels {
                    let ptr = data[ch]
                    let chScale = scale / Float(channels)
                    for i in 0..<frames { out[i] += Float(ptr[i]) * chScale }
                }
            }
            return out

        case .pcmFormatInt32:
            guard let data = buffer.int32ChannelData else { return [] }
            let scale: Float = 1.0 / Float(Int32.max)
            var out = [Float](repeating: 0, count: frames)
            if buffer.format.isInterleaved {
                let ptr = data[0]
                for i in 0..<frames {
                    var sum: Float = 0
                    for ch in 0..<channels { sum += Float(ptr[i * channels + ch]) * scale }
                    out[i] = sum / Float(channels)
                }
            } else {
                for ch in 0..<channels {
                    let ptr = data[ch]
                    let chScale = scale / Float(channels)
                    for i in 0..<frames { out[i] += Float(ptr[i]) * chScale }
                }
            }
            return out

        default:
            return []
        }
    }

    private nonisolated static func resampleLinear(samples: [Float], fromRate: Double, toRate: Double) -> [Float] {
        guard !samples.isEmpty, fromRate > 0, toRate > 0 else { return samples }
        if abs(fromRate - toRate) < 1.0 { return samples }

        let ratio = fromRate / toRate
        let outCount = max(1, Int((Double(samples.count) / ratio).rounded()))
        var out = [Float](repeating: 0, count: outCount)
        let lastIndex = samples.count - 1

        for i in 0..<outCount {
            let srcPos = Double(i) * ratio
            let idx = Int(srcPos)
            let frac = Float(srcPos - Double(idx))
            if idx >= lastIndex {
                out[i] = samples[lastIndex]
            } else {
                out[i] = samples[idx] * (1.0 - frac) + samples[idx + 1] * frac
            }
        }
        return out
    }
}
