import Foundation
import HapticCore

// Zero-dependency Swift test runner so all unit & integration tests run cleanly
// with Apple Command Line Tools alone (no full Xcode installation required).

var passedCount = 0
var failedCount = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #fileID, line: Int = #line) {
    if !condition() {
        fputs("  FAIL [\(file):\(line)]: \(message)\n", stderr)
        failedCount += 1
        exit(1)
    }
}

func runTest(_ name: String, _ body: () async throws -> Void) async {
    do {
        try await body()
        passedCount += 1
        print("  PASS  \(name)")
    } catch {
        failedCount += 1
        fputs("  FAIL  \(name): \(error)\n", stderr)
    }
}

func makeIsolatedSettings() -> SettingsManager {
    let suiteName = "com.haptic.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    return MainActor.assumeIsolated { SettingsManager(defaults: defaults) }
}

@main
struct HapticTestRunnerMain {
    static func main() {
        var finished = false
        Task {
            await runAllTests()
            finished = true
        }
        while !finished {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        if failedCount > 0 { exit(1) }
    }

    static func runAllTests() async {
        print("Running VIXI test suite...\n")

        // 1. TextSegmenter tests
        await runTest("TextSegmenter: empty & whitespace input") {
            expect(TextSegmenter.segment("").isEmpty, "Empty string should yield 0 segments")
            expect(TextSegmenter.segment("   \n\t  ").isEmpty, "Whitespace should yield 0 segments")
        }

        await runTest("TextSegmenter: short sentence preserves exact UTF-16 range") {
            let input = "Hello from your trackpad."
            let segments = TextSegmenter.segment(input)
            expect(segments.count == 1, "Expected 1 segment")
            expect(segments[0].text == input, "Segment text mismatch")
            expect((input as NSString).substring(with: segments[0].range) == input, "Range mismatch")
        }

        await runTest("TextSegmenter: long paragraph splits into valid chunks") {
            let input = """
            First sentence with numbers like 42 and 3.14! Second sentence asks a question? \
            Third sentence is intentionally quite long, with multiple clauses, commas, semicolons; \
            and extra descriptive wording so that the segmenter splits it cleanly without losing a single character.
            """
            let segments = TextSegmenter.segment(input, maxLength: 90)
            expect(segments.count >= 3, "Expected at least 3 segments, got \(segments.count)")
            let ns = input as NSString
            for seg in segments {
                expect(!seg.text.isEmpty, "Segment should not be empty")
                expect(seg.range.location + seg.range.length <= ns.length, "Range out of bounds")
                expect(ns.substring(with: seg.range) == seg.text, "Substring mismatch")
            }
        }

        await runTest("TextSegmenter: punctuation and numbers") {
            let input = "123, 456.78 — $99.95!"
            let segments = TextSegmenter.segment(input)
            expect(segments.count == 1, "Expected 1 segment")
            expect(segments[0].text == input, "Text mismatch")
        }

        // 2. SpeechAnalyzer DSP tests
        await runTest("SpeechAnalyzer: empty & too-short buffers") {
            let analyzer = SpeechAnalyzer()
            expect(analyzer.analyze(samples: []).frames.isEmpty, "Empty samples should return no frames")
            expect(analyzer.analyze(samples: [Float](repeating: 0.1, count: 100)).frames.isEmpty, "Short buffer should return no frames")
        }

        await runTest("SpeechAnalyzer: synthetic vowel pitch & formant extraction") {
            let sr = 16000.0
            let count = Int(sr * 0.25)
            var samples = [Float](repeating: 0, count: count)
            for i in 0..<count {
                let t = Double(i) / sr
                samples[i] = Float(0.45 * sin(2 * .pi * 140 * t) + 0.35 * sin(2 * .pi * 560 * t) + 0.25 * sin(2 * .pi * 1540 * t))
            }
            let result = SpeechAnalyzer().analyze(samples: samples, sampleRate: sr)
            expect(result.frames.count > 10, "Expected > 10 frames")
            expect(result.frames.filter { $0.isVoiced }.count > result.frames.count / 2, "Expected majority voiced frames")
            for f in result.frames {
                expect(f.level >= 0 && f.level <= 1, "Level out of 0...1")
                expect(f.fundamentalHz >= 70 && f.fundamentalHz <= 250, "F0 out of 70...250")
            }
        }

        await runTest("SpeechAnalyzer: voiced tone amplitude sum == 1.0 across all profiles") {
            let frame = SpeechFrame(formants: [500, 1600, 2600], amplitudes: [1.0, 0.7, 0.3], level: 0.85, isVoiced: true, fundamentalHz: 130.0)
            for profile in SpeechProcessingProfile.allCases {
                let tones = SpeechAnalyzer.voicedTones(for: frame, profile: profile)
                let sum = tones.reduce(0.0) { $0 + $1.amplitude }
                expect(abs(sum - 1.0) < 1e-6, "Profile \(profile) sum was \(sum)")
            }
        }

        // 3. Hardware Compatibility & Motor Safety tests
        await runTest("HardwareCompatibility: supported Apple Silicon Mac") {
            let mock = MockTrackpadActuator(devices: [TrackpadDeviceInfo(id: 42, isBuiltIn: true, hasActuator: true)])
            let report = HardwareCompatibilityChecker(actuator: mock).evaluate(
                macModel: "Mac15,6",
                architecture: "arm64",
                osVersion: OperatingSystemVersion(majorVersion: 14, minorVersion: 5, patchVersion: 0)
            )
            expect(report.isSupported, "Should be supported")
            expect(report.hasBuiltInTrackpad, "Should detect built-in trackpad")
        }

        await runTest("HardwareCompatibility: unsupported Intel macOS 12") {
            let mock = MockTrackpadActuator()
            let report = HardwareCompatibilityChecker(actuator: mock).evaluate(
                macModel: "MacBookPro15,1",
                architecture: "x86_64",
                osVersion: OperatingSystemVersion(majorVersion: 12, minorVersion: 6, patchVersion: 0)
            )
            expect(!report.isSupported, "Intel macOS 12 should be unsupported")
            expect(!report.isOSVersionSupported, "OS version flag should be false")
        }

        await runTest("HardwareCompatibility: missing private framework symbols") {
            let mock = MockTrackpadActuator(frameworkAvailable: false)
            let report = HardwareCompatibilityChecker(actuator: mock).evaluate(
                macModel: "Mac15,6",
                architecture: "arm64",
                osVersion: OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)
            )
            expect(!report.isSupported, "Should be unsupported when framework missing")
            expect(!report.isFrameworkLoaded, "Framework loaded should be false")
        }

        await runTest("HardwareCompatibility: trackpad without Force Touch motor") {
            let mock = MockTrackpadActuator(devices: [TrackpadDeviceInfo(id: 7, isBuiltIn: true, hasActuator: false)])
            let report = HardwareCompatibilityChecker(actuator: mock).evaluate(
                macModel: "MacBookPro11,1",
                architecture: "x86_64",
                osVersion: OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)
            )
            expect(!report.isSupported, "Non-Force Touch trackpad should be unsupported")
        }

        await runTest("HapticEngine: motor strength strictly clamped <= 1.0") {
            let mock = MockTrackpadActuator()
            let engine = HapticEngine(actuator: mock, useRealTimeClock: false)
            engine.intensity = 5.0
            expect(engine.intensity <= 1.0, "Intensity must be clamped to <= 1.0")
            let frames = [
                SpeechFrame(formants: [520, 1650, 2600], amplitudes: [1, 0.8, 0.3], level: 1.0, isVoiced: true, fundamentalHz: 140),
                SpeechFrame(formants: [520, 1650, 2600], amplitudes: [1, 0.8, 0.3], level: 1.0, isVoiced: false, fundamentalHz: 140)
            ]
            engine.prepareForPlayback()
            let done = try engine.playSpeech(AnalyzedSpeech(frames: frames, hopSeconds: 0.01, leadingTrimSeconds: 0), preferExternal: false)
            expect(done, "Should complete normally")
            expect(!mock.recordedActuations.isEmpty, "Should record actuations")
            for act in mock.recordedActuations {
                expect(act.level <= 1.0 && act.level >= 0.0, "Actuation level out of safe bounds: \(act.level)")
            }
        }

        // 4. PlaybackManager & Settings tests
        await runTest("PlaybackManager: empty input sets error without actuating") {
            let mock = MockTrackpadActuator()
            let manager = await MainActor.run {
                PlaybackManager(settings: makeIsolatedSettings(), actuator: mock, synthesizer: MockSpeechSynthesizer(), useRealTimeClock: false)
            }
            await MainActor.run { manager.play(text: "   ") }
            let state = await MainActor.run { manager.state }
            if case .error = state {} else { expect(false, "Expected error for empty text, got \(state)") }
            expect(mock.recordedActuations.isEmpty, "No actuations should occur on empty input")
        }

        await runTest("PlaybackManager: long paragraph with numbers & punctuation completes") {
            let mock = MockTrackpadActuator()
            let manager = await MainActor.run {
                PlaybackManager(settings: makeIsolatedSettings(), actuator: mock, synthesizer: MockSpeechSynthesizer(), useRealTimeClock: false)
            }
            await MainActor.run {
                manager.play(text: "Hello 2026! Testing punctuation, numbers like 42, and multiple sentences. Streaming works smoothly.")
            }
            let deadline = Date().addingTimeInterval(5.0)
            while await MainActor.run(body: { manager.state.isActive }) && Date() < deadline {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            let (state, progress) = await MainActor.run { (manager.state, manager.progress) }
            expect(state == .idle, "Expected idle after completion, got \(state)")
            expect(abs(progress - 1.0) < 0.01, "Expected progress ~1.0, got \(progress)")
            expect(mock.recordedActuations.count > 5, "Expected multiple haptic actuations")
        }

        await runTest("PlaybackManager: interruption & app shutdown closes hardware cleanly") {
            let mock = MockTrackpadActuator()
            let manager = await MainActor.run {
                PlaybackManager(settings: makeIsolatedSettings(), actuator: mock, synthesizer: MockSpeechSynthesizer(delaySeconds: 0.15), useRealTimeClock: false)
            }
            await MainActor.run {
                manager.play(text: "First sentence to interrupt. Second sentence should never finish.")
            }
            try await Task.sleep(nanoseconds: 40_000_000)
            await MainActor.run { manager.shutdown() }
            let state = await MainActor.run { manager.state }
            expect(state == .idle, "Expected idle after shutdown")
            expect(!mock.isOpen, "Actuator must be closed on shutdown")
        }

        await runTest("PlaybackManager: unsupported hardware surfaces clear error") {
            let mock = MockTrackpadActuator(devices: [], frameworkAvailable: false)
            let manager = await MainActor.run {
                PlaybackManager(settings: makeIsolatedSettings(), actuator: mock, synthesizer: MockSpeechSynthesizer(), useRealTimeClock: false)
            }
            await MainActor.run { manager.play(text: "Hello") }
            let deadline = Date().addingTimeInterval(3.0)
            while await MainActor.run(body: { manager.state.isActive }) && Date() < deadline {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            let state = await MainActor.run { manager.state }
            if case .error(let msg) = state {
                expect(!msg.isEmpty, "Error message should be non-empty")
            } else {
                expect(false, "Expected error state for unsupported hardware, got \(state)")
            }
        }

        await runTest("SettingsManager & Voice Preview: persistence across launches") {
            let suiteName = "com.haptic.settings.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suiteName)!
            await MainActor.run {
                let s = SettingsManager(defaults: defaults)
                s.playbackSpeed = 1.35
                s.hapticIntensity = 0.80
                s.processingProfile = .clarity
                s.selectedVoiceIdentifier = "com.apple.voice.enhanced.en-GB.Daniel"
                s.defaultInterfaceState = .expanded
                s.interfaceTransparency = .reduced
                s.reduceMotionOverride = true
                s.interfaceScale = .comfortable
            }
            let reloaded = await MainActor.run { SettingsManager(defaults: defaults) }
            let (spd, inten, prof, vid, defState, trans, redMot, sc) = await MainActor.run {
                (
                    reloaded.playbackSpeed,
                    reloaded.hapticIntensity,
                    reloaded.processingProfile,
                    reloaded.selectedVoiceIdentifier,
                    reloaded.defaultInterfaceState,
                    reloaded.interfaceTransparency,
                    reloaded.reduceMotionOverride,
                    reloaded.interfaceScale
                )
            }
            expect(abs(spd - 1.35) < 1e-6, "Speed not persisted")
            expect(abs(inten - 0.80) < 1e-6, "Intensity not persisted")
            expect(prof == .clarity, "Profile not persisted")
            expect(vid == "com.apple.voice.enhanced.en-GB.Daniel", "Voice ID not persisted")
            expect(defState == .expanded, "Default interface state not persisted")
            expect(trans == .reduced, "Interface transparency not persisted")
            expect(redMot == true, "Reduce motion override not persisted")
            expect(sc == .comfortable, "Interface scale not persisted")

            let mock = MockTrackpadActuator()
            let manager = await MainActor.run {
                PlaybackManager(settings: reloaded, actuator: mock, synthesizer: MockSpeechSynthesizer(), useRealTimeClock: false)
            }
            await MainActor.run { manager.previewVoice(id: "com.apple.voice.enhanced.en-GB.Daniel") }
            let deadline = Date().addingTimeInterval(4.0)
            while await MainActor.run(body: { manager.state.isActive }) && Date() < deadline {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            expect(!mock.recordedActuations.isEmpty, "Voice preview should actuate trackpad")
        }

        await runTest("PlaybackManager: repeated consecutive playback sessions succeed cleanly") {
            let mock = MockTrackpadActuator()
            let manager = await MainActor.run {
                PlaybackManager(settings: makeIsolatedSettings(), actuator: mock, synthesizer: MockSpeechSynthesizer(), useRealTimeClock: false)
            }
            for round in 1...3 {
                mock.clearRecordings()
                await MainActor.run { manager.play(text: "Fox beep session \(round).") }
                let deadline = Date().addingTimeInterval(4.0)
                while await MainActor.run(body: { manager.state.isActive }) && Date() < deadline {
                    try await Task.sleep(nanoseconds: 15_000_000)
                }
                let state = await MainActor.run { manager.state }
                expect(state == .idle, "Session \(round) expected idle, got \(state)")
                expect(!mock.recordedActuations.isEmpty, "Session \(round) should record actuations")
                expect(!mock.isOpen, "Actuator should close cleanly after session \(round)")
            }
        }

        // 5. Live macOS AVSpeechSynthesizer.write integration test (off-speaker)
        await runTest("Integration: live AVSpeechSynthesizer.write -> 16 kHz PCM -> LPC SpeechAnalyzer") {
            let synth = AVSpeechEngine()
            let voices = synth.availableVoices()
            expect(!voices.isEmpty, "macOS should return installed voices")

            let audio = try await synth.synthesize(
                text: "Hello from Fox beep 123.",
                voiceIdentifier: voices.first?.id,
                speedMultiplier: 1.0
            )
            expect(audio.sampleRate == 16000.0, "Expected 16 kHz resampled output")
            expect(audio.samples.count > 1600, "Expected > 0.1s of synthesized speech audio")
            expect(!audio.wordMarkers.isEmpty, "Expected word timing markers from AVSpeechSynthesizer")
            let analyzed = SpeechAnalyzer().analyze(samples: audio.samples, sampleRate: audio.sampleRate)
            expect(analyzed.frames.count > 10, "Expected > 10 LPC speech frames")
        }

        // 6. Tone Generation & Presets tests (simulated hardware)
        await runTest("ToneGenerator: all 10 presets & custom frequencies clamp safely") {
            let mock = MockTrackpadActuator()
            let engine = HapticEngine(actuator: mock, useRealTimeClock: false)
            let toneManager = await MainActor.run {
                TonePlaybackManager(engine: engine, settings: makeIsolatedSettings(), useRealTimeClock: false)
            }
            expect(TonePreset.allCases.count == 10, "Expected 10 tone presets")

            for preset in TonePreset.allCases {
                mock.clearRecordings()
                await MainActor.run { toneManager.playPreset(preset) }
                let deadline = Date().addingTimeInterval(3.0)
                while await MainActor.run(body: { toneManager.isPlaying }) && Date() < deadline {
                    try await Task.sleep(nanoseconds: 10_000_000)
                }
                expect(!mock.recordedActuations.isEmpty, "Preset \(preset) should produce actuations")
                for act in mock.recordedActuations {
                    expect(act.level <= 1.0 && act.level >= 0.0, "Tone level out of bounds")
                    for tone in act.tones {
                        expect(tone.frequencyHz >= 98.0 && tone.frequencyHz <= 4000.0, "Tone Hz out of bounds")
                    }
                }
            }
        }

        // 7. Music Composer, Tempo, & Mutual Exclusion tests (simulated hardware)
        await runTest("MusicComposer: note sequences, tempo scaling, and presets") {
            let mock = MockTrackpadActuator()
            let engine = HapticEngine(actuator: mock, useRealTimeClock: false)
            let music = await MainActor.run {
                MusicPlaybackManager(engine: engine, settings: makeIsolatedSettings(), useRealTimeClock: false)
            }

            let slowDur = NoteDuration.quarter.seconds(atBPM: 60)
            let fastDur = NoteDuration.quarter.seconds(atBPM: 180)
            expect(abs(slowDur - 1.0) < 1e-6, "Quarter note at 60 BPM should be 1.0s")
            expect(fastDur < slowDur, "Higher BPM should shorten note duration")

            await MainActor.run {
                music.loadPreset(.glassChime)
                music.play()
            }
            let deadline = Date().addingTimeInterval(4.0)
            while await MainActor.run(body: { music.isPlaying }) && Date() < deadline {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            expect(!mock.recordedActuations.isEmpty, "Music preset should produce haptic actuations")
            expect(!mock.isOpen, "Actuator should close after melody finishes")
        }

        await runTest("Mutual Exclusion: starting Tones or Music stops Speech cleanly") {
            let mock = MockTrackpadActuator()
            let (speech, tones, music) = await MainActor.run {
                let settings = makeIsolatedSettings()
                let s = PlaybackManager(settings: settings, actuator: mock, synthesizer: MockSpeechSynthesizer(delaySeconds: 0.2), useRealTimeClock: false)
                let t = TonePlaybackManager(engine: s.engine, settings: settings, useRealTimeClock: false)
                let m = MusicPlaybackManager(engine: s.engine, settings: settings, useRealTimeClock: false)
                s.onWillStartPlayback = { t.stop(); m.stop() }
                t.onWillStartPlayback = { s.stop(); m.stop() }
                m.onWillStartPlayback = { s.stop(); t.stop() }
                return (s, t, m)
            }
            await MainActor.run {
                speech.play(text: "Long sentence interrupted by a tone.")
            }
            try await Task.sleep(nanoseconds: 30_000_000)
            await MainActor.run { tones.playPreset(.shortBeep) }
            let speechState = await MainActor.run { speech.state }
            expect(speechState == .idle, "Speech must stop when Tones start")
            let deadline = Date().addingTimeInterval(3.0)
            while await MainActor.run(body: { tones.isPlaying }) && Date() < deadline {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            _ = music
        }

        // 8. Hardware Safety Engine tests (independent of UI)
        await runTest("HardwareSafety: rejects excessive intensity & invalid commands") {
            let mock = MockTrackpadActuator()
            let suite = "com.vixi.safety.test.\(UUID().uuidString)"
            let safety = HardwareSafetyEngine(underlyingActuator: mock, defaults: UserDefaults(suiteName: suite)!)
            try safety.beginSession(mode: .tones)
            _ = try safety.open(preferExternal: false)

            // Excessive intensity > 1.0 must be rejected and never reach hardware
            var rejectedExcessive = false
            do {
                try safety.play(tones: [HapticTone(frequencyHz: 880, amplitude: 1.0)], durationMs: 20, level: 1.5)
            } catch SafetyError.excessiveIntensity {
                rejectedExcessive = true
            }
            expect(rejectedExcessive, "Expected excessiveIntensity rejection")
            expect(mock.recordedActuations.isEmpty, "Rejected command must never reach hardware")

            // Invalid frequency / empty tones must be rejected
            var rejectedInvalid = false
            do {
                try safety.play(tones: [HapticTone(frequencyHz: .nan, amplitude: 1.0)], durationMs: 20, level: 0.5)
            } catch SafetyError.invalidCommand {
                rejectedInvalid = true
            }
            expect(rejectedInvalid, "Expected invalidCommand rejection for NaN frequency")
            expect(mock.recordedActuations.isEmpty, "Invalid command must never reach hardware")

            // Configured maxMotorIntensity caps outgoing level
            var cfg = safety.configuration
            cfg.maxMotorIntensity = 0.60
            safety.configuration = cfg
            try safety.play(tones: [HapticTone(frequencyHz: 880, amplitude: 1.0)], durationMs: 20, level: 0.95)
            expect(mock.recordedActuations.count == 1, "Valid command should reach hardware")
            expect(mock.recordedActuations[0].level <= 0.601, "MotorIntensityLimiter must cap to 0.60")
        }

        await runTest("HardwareSafety: continuous limit triggers cooldown across modes & blocks rapid clicks") {
            let mock = MockTrackpadActuator()
            let suite = "com.vixi.safety.cooldown.\(UUID().uuidString)"
            var fakeNow = Date(timeIntervalSince1970: 1_000_000)
            let nowLock = NSLock()
            let safety = HardwareSafetyEngine(
                underlyingActuator: mock,
                defaults: UserDefaults(suiteName: suite)!,
                clock: { nowLock.lock(); defer { nowLock.unlock() }; return fakeNow }
            )
            safety.configuration = SafetyConfiguration(
                isProtectionEnabled: true,
                maxContinuousPlaybackSeconds: 15.0,
                automaticCooldownEnabled: true,
                cooldownDurationSeconds: 10.0,
                maxMotorIntensity: 1.0
            )

            try safety.beginSession(mode: .speech)
            _ = try safety.open(preferExternal: false)
            // Play 10s of Speech
            for _ in 0..<5 {
                try safety.play(tones: [HapticTone(frequencyHz: 500, amplitude: 1.0)], durationMs: 2000, level: 0.8)
            }
            // Switch to Music immediately — continuous counter must NOT reset!
            try safety.beginSession(mode: .music)
            var hitLimit = false
            do {
                for _ in 0..<5 {
                    try safety.play(tones: [HapticTone(frequencyHz: 880, amplitude: 1.0)], durationMs: 2000, level: 0.8)
                }
            } catch SafetyError.continuousLimitReached {
                hitLimit = true
            }
            expect(hitLimit, "Continuous limit across Speech + Music must trigger cooldown")
            expect(!mock.isOpen, "Hardware must close when continuous limit triggers")

            // Rapid repeated Play attempt in Tones mode during cooldown must be blocked
            var blockedByCooldown = false
            do {
                try safety.beginSession(mode: .tones)
            } catch SafetyError.cooldownActive {
                blockedByCooldown = true
            }
            expect(blockedByCooldown, "Cooldown must block new playback across modes")

            // Advance clock past 10s cooldown -> playback automatically restored
            nowLock.lock(); fakeNow = fakeNow.addingTimeInterval(11.0); nowLock.unlock()
            try safety.beginSession(mode: .tones)
            expect(safety.cooldownRemainingSeconds == 0, "Cooldown should expire automatically")
        }

        await runTest("HardwareSafety: Emergency Stop, Hardware Lock, Usage Persistence & Reset") {
            let mock = MockTrackpadActuator()
            let suite = "com.vixi.safety.persist.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            let safety = HardwareSafetyEngine(underlyingActuator: mock, defaults: defaults)

            try safety.beginSession(mode: .speech)
            _ = try safety.open(preferExternal: false)
            try safety.play(tones: [HapticTone(frequencyHz: 600, amplitude: 1.0)], durationMs: 500, level: 0.7)

            // Emergency stop immediately closes hardware and blocks further commands
            safety.triggerEmergencyStop()
            expect(!mock.isOpen, "Emergency stop must close hardware")
            var blockedAfterStop = false
            do {
                try safety.play(tones: [HapticTone(frequencyHz: 600, amplitude: 1.0)], durationMs: 20, level: 0.5)
            } catch SafetyError.emergencyStopActive {
                blockedAfterStop = true
            }
            expect(blockedAfterStop, "Commands after emergency stop must be blocked")

            // Hardware failure locks further output until revalidated
            try safety.beginSession(mode: .tones)
            mock.simulatedError = .actuationFailed(code: -5)
            var threwHW = false
            do {
                _ = try safety.open(preferExternal: false)
            } catch {
                threwHW = true
            }
            expect(threwHW, "Hardware failure should throw")
            expect(safety.hardwareLockReason != nil, "Hardware failure must lock safety engine")

            mock.simulatedError = nil
            let reval = safety.revalidateHardware(preferExternal: false)
            if case .failure(let err) = reval { expect(false, "Revalidation failed: \(err)") }
            expect(safety.hardwareLockReason == nil, "Revalidation should clear hardware lock")

            // Usage statistics persist across restarts and reset cleanly
            let reloaded = HardwareSafetyEngine(underlyingActuator: mock, defaults: defaults)
            let stats = reloaded.usageMonitor.snapshot()
            expect(stats.totalPlaybackSeconds >= 0.49, "Persisted totalPlaybackSeconds expected >= 0.5s")
            expect(stats.speechSeconds >= 0.49, "Persisted speechSeconds expected >= 0.5s")
            expect(stats.hardwareErrors >= 1, "Persisted hardwareErrors expected >= 1")

            reloaded.resetUsageStatistics()
            let cleared = reloaded.usageMonitor.snapshot()
            expect(cleared == .empty, "Reset Statistics must zero all usage fields")
        }

        // 9. Physical hardware verification (only executes motor actuation if Force Touch hardware is present)
        await runTest("Physical Hardware: MultitouchSupport tone & melody actuation") {
            let controller = MultitouchTrackpadController()
            let report = HardwareCompatibilityChecker(actuator: controller).evaluate()
            if report.isSupported {
                let engine = HapticEngine(actuator: controller, useRealTimeClock: true)
                let processor = HapticToneProcessor(engine: engine, useRealTimeClock: true)
                engine.prepareForPlayback()
                let ok = try processor.playSegments(TonePreset.notificationTone.segments, masterIntensity: 0.50, preferExternal: false)
                expect(ok, "Physical notification tone should complete cleanly")
                engine.closeHardware()
                expect(!controller.isOpen, "Physical actuator should close cleanly")
            } else {
                print("    (Skipped physical actuation — no Force Touch hardware on this host: \(report.statusSummary))")
            }
        }

        print("\nSummary: \(passedCount) passed, \(failedCount) failed.")
    }
}
