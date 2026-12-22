import Foundation

/// Extracts speech formants (F1–F3), fundamental frequency (F0), voiced/unvoiced state,
/// and perceptual amplitude from 16 kHz mono PCM audio every 10 ms using Linear Predictive Coding (LPC).
///
/// Based on the acoustic pipeline established by NO SPEAKER (`os6/nospeaker`), adapted into a
/// pure, testable Swift DSP module with configurable haptic tone-mapping profiles.
public struct SpeechAnalyzer: Sendable {
    public static let hopSeconds: Double = 0.010
    public static let windowSeconds: Double = 0.025
    public static let lpcOrder: Int = 18

    public init() {}

    /// Analyzes mono PCM samples and returns trimmed 10 ms `SpeechFrame`s.
    public func analyze(samples: [Float], sampleRate: Double = 16000.0) -> AnalyzedSpeech {
        let win = Int(Self.windowSeconds * sampleRate)
        let hopN = max(1, Int(Self.hopSeconds * sampleRate))
        guard win > 40, samples.count >= win else {
            return AnalyzedSpeech(frames: [], hopSeconds: Self.hopSeconds, leadingTrimSeconds: 0)
        }

        let hamming = (0..<win).map { 0.54 - 0.46 * cos(2.0 * Double.pi * Double($0) / Double(win - 1)) }
        var frames: [SpeechFrame] = []
        var rmsList: [Double] = []
        let expectedFrames = (samples.count - win) / hopN + 1
        frames.reserveCapacity(expectedFrames)
        rmsList.reserveCapacity(expectedFrames)

        var previous = SpeechFrame()
        let minLag = max(1, Int(sampleRate / 300.0))
        let maxLag = min(win - 41, Int(sampleRate / 70.0))

        var index = 0
        while index + win <= samples.count {
            var seg = [Double](repeating: 0, count: win)
            var sumSq = 0.0
            for k in 0..<win {
                let v = Double(samples[index + k])
                seg[k] = v
                sumSq += v * v
            }
            rmsList.append(sqrt(sumSq / Double(win)))

            var frame = previous

            // Zero-crossing rate helps separate voiced vowels from unvoiced fricatives.
            var zeroCrossings = 0
            for k in 1..<win where (seg[k] >= 0) != (seg[k - 1] >= 0) {
                zeroCrossings += 1
            }

            // Normalized autocorrelation for pitch (F0) detection.
            var bestLag = 0
            var bestR = 0.0
            if minLag <= maxLag {
                for lag in minLag...maxLag {
                    var s = 0.0, ea = 0.0, eb = 0.0
                    let limit = win - lag
                    for k in 0..<limit {
                        let a = seg[k]
                        let b = seg[k + lag]
                        s += a * b
                        ea += a * a
                        eb += b * b
                    }
                    let r = s / max(sqrt(ea * eb), 1e-12)
                    if r > bestR {
                        bestR = r
                        bestLag = lag
                    }
                }
            }

            frame.isVoiced = bestR > 0.35 && Double(zeroCrossings) / Double(win) < 0.22
            if frame.isVoiced, bestLag > 0 {
                frame.fundamentalHz = sampleRate / Double(bestLag)
            }

            // Pre-emphasis + Hamming window before LPC.
            var preEmph = [Double](repeating: 0, count: win)
            for k in 0..<win {
                let prevSample = k > 0 ? seg[k - 1] : 0.0
                preEmph[k] = (seg[k] - 0.97 * prevSample) * hamming[k]
            }

            let (coeffs, errorEnergy) = Self.levinsonDurbinLPC(preEmph, order: Self.lpcOrder)

            var candidates: [Double] = []
            if errorEnergy > 0 {
                for root in Self.durandKernerRoots(coeffs) where root.im > 0 {
                    let hz = atan2(root.im, root.re) * sampleRate / (2.0 * Double.pi)
                    let radius = max(1e-9, sqrt(root.re * root.re + root.im * root.im))
                    let bandwidth = -log(radius) * sampleRate / Double.pi
                    if hz > 150.0, hz < 4200.0, bandwidth < 500.0 {
                        candidates.append(hz)
                    }
                }
            }

            func pick(_ lo: Double, _ hi: Double, near target: Double) -> Double? {
                candidates
                    .filter { $0 >= lo && $0 <= hi }
                    .min { abs($0 - target) < abs($1 - target) }
            }

            if let f1 = pick(200, 1000, near: previous.formants[0]) { frame.formants[0] = f1 }
            if let f2 = pick(max(frame.formants[0] + 200, 650), 2700, near: previous.formants[1]) { frame.formants[1] = f2 }
            if let f3 = pick(max(frame.formants[1] + 300, 1700), 3900, near: previous.formants[2]) { frame.formants[2] = f3 }

            if errorEnergy > 0 {
                frame.amplitudes = frame.formants.map { hz in
                    let w = 2.0 * Double.pi * hz / sampleRate
                    var re = 0.0, im = 0.0
                    for k in 0...Self.lpcOrder {
                        let angle = w * Double(k)
                        re += coeffs[k] * cos(angle)
                        im -= coeffs[k] * sin(angle)
                    }
                    return 1.0 / max(sqrt(re * re + im * im), 1e-6)
                }
            }

            frames.append(frame)
            previous = frame
            index += hopN
        }

        // Normalize and perceptually compress RMS amplitude.
        let peak = rmsList.max() ?? 1.0
        for k in frames.indices {
            let rel = rmsList[k] / max(peak, 1e-9)
            frames[k].level = rel < 0.02 ? 0 : Float(min(1.0, pow(rel, 0.45)))
            if frames[k].level == 0 {
                frames[k].isVoiced = false
            }
        }

        // 5-frame median smoothing for formant tracks and F0 stability.
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return sorted[sorted.count / 2]
        }

        let raw = frames
        for k in frames.indices {
            let lo = max(0, k - 2)
            let hi = min(frames.count - 1, k + 2)
            for j in 0..<3 {
                frames[k].formants[j] = median((lo...hi).map { raw[$0].formants[j] })
            }
            frames[k].fundamentalHz = min(250.0, max(70.0, median((lo...hi).map { raw[$0].fundamentalHz })))
        }

        // Trim leading and trailing silence while tracking leading offset for subtitle sync.
        var trimmedLeading = 0
        while let first = frames.first, first.level == 0 {
            frames.removeFirst()
            trimmedLeading += 1
        }
        while let last = frames.last, last.level == 0 {
            frames.removeLast()
        }

        return AnalyzedSpeech(
            frames: frames,
            hopSeconds: Self.hopSeconds,
            leadingTrimSeconds: Double(trimmedLeading) * Self.hopSeconds
        )
    }

    /// Converts a voiced `SpeechFrame` into haptic motor tones according to the selected profile.
    public static func voicedTones(for frame: SpeechFrame, profile: SpeechProcessingProfile) -> [HapticTone] {
        switch profile {
        case .balanced:
            let w0 = frame.amplitudes[0]
            let w1 = frame.amplitudes[1] * 1.8
            let sum = max(w0 + w1, 1e-9)
            return [
                HapticTone(frequencyHz: frame.formants[0], amplitude: w0 / sum),
                HapticTone(frequencyHz: frame.formants[1], amplitude: w1 / sum)
            ]

        case .clarity:
            let w0 = frame.amplitudes[0] * 0.85
            let w1 = frame.amplitudes[1] * 2.4
            let sum = max(w0 + w1, 1e-9)
            return [
                HapticTone(frequencyHz: frame.formants[0], amplitude: w0 / sum),
                HapticTone(frequencyHz: frame.formants[1], amplitude: w1 / sum)
            ]

        case .warm:
            let w0 = frame.amplitudes[0] * 1.15
            let w1 = frame.amplitudes[1] * 1.65
            let w2 = frame.amplitudes[2] * 0.45
            let sum = max(w0 + w1 + w2, 1e-9)
            return [
                HapticTone(frequencyHz: frame.formants[0], amplitude: w0 / sum),
                HapticTone(frequencyHz: frame.formants[1], amplitude: w1 / sum),
                HapticTone(frequencyHz: frame.formants[2], amplitude: w2 / sum)
            ]
        }
    }

    /// Generates high-frequency consonant burst tones for unvoiced frames (s, f, t, sh, etc.).
    public static func consonantTones(profile: SpeechProcessingProfile) -> [HapticTone] {
        let range: ClosedRange<Double> = (profile == .clarity) ? 2900.0...4300.0 : 2700.0...4200.0
        return (0..<3).map { _ in
            HapticTone(frequencyHz: Double.random(in: range), amplitude: 1.0 / 3.0)
        }
    }

    // MARK: - Math Internals (Levinson-Durbin LPC & Durand-Kerner Root Finder)

    private struct Complex {
        var re: Double
        var im: Double

        static func + (l: Complex, r: Complex) -> Complex { Complex(re: l.re + r.re, im: l.im + r.im) }
        static func - (l: Complex, r: Complex) -> Complex { Complex(re: l.re - r.re, im: l.im - r.im) }
        static func * (l: Complex, r: Complex) -> Complex {
            Complex(re: l.re * r.re - l.im * r.im, im: l.re * r.im + l.im * r.re)
        }
        static func / (l: Complex, r: Complex) -> Complex {
            let d = max(1e-24, r.re * r.re + r.im * r.im)
            return Complex(re: (l.re * r.re + l.im * r.im) / d, im: (l.im * r.re - l.re * r.im) / d)
        }
    }

    private static func levinsonDurbinLPC(_ x: [Double], order p: Int) -> ([Double], Double) {
        var r = [Double](repeating: 0, count: p + 1)
        for k in 0...p {
            var s = 0.0
            for i in k..<x.count { s += x[i] * x[i - k] }
            r[k] = s
        }
        var a = [Double](repeating: 0, count: p + 1)
        a[0] = 1.0
        guard r[0] > 1e-12 else { return (a, 0.0) }
        r[0] *= 1.0001
        var e = r[0]
        for i in 1...p {
            var acc = r[i]
            for j in 1..<i { acc += a[j] * r[i - j] }
            let k = -acc / e
            var nextA = a
            for j in 1..<i { nextA[j] = a[j] + k * a[i - j] }
            nextA[i] = k
            a = nextA
            e *= 1.0 - k * k
        }
        return (a, e)
    }

    private static func durandKernerRoots(_ a: [Double]) -> [Complex] {
        let p = a.count - 1
        guard p > 0 else { return [] }
        var z = (0..<p).map { k -> Complex in
            let ang = 2.0 * Double.pi * Double(k) / Double(p) + 0.4
            return Complex(re: 0.9 * cos(ang), im: 0.9 * sin(ang))
        }
        func poly(_ x: Complex) -> Complex {
            var s = Complex(re: 1, im: 0)
            for k in 1...p { s = s * x + Complex(re: a[k], im: 0) }
            return s
        }
        for _ in 0..<300 {
            var moved = 0.0
            for i in 0..<p {
                var denom = Complex(re: 1, im: 0)
                for j in 0..<p where j != i { denom = denom * (z[i] - z[j]) }
                if denom.re == 0 && denom.im == 0 { denom = Complex(re: 1e-12, im: 0) }
                let step = poly(z[i]) / denom
                z[i] = z[i] - step
                moved = max(moved, abs(step.re) + abs(step.im))
            }
            if moved < 1e-10 { break }
        }
        return z
    }
}
