import HapticCore
import SwiftUI

/// Dedicated Haptic Tone Generator workspace for VIXI.
struct TonesWorkspaceView: View {
    @ObservedObject var toneManager: TonePlaybackManager
    let scale: CGFloat
    let reduceMotion: Bool

    private let presetColumns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        VStack(spacing: 13) {
            if let err = toneManager.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11))
                    Text(err)
                        .font(.system(size: 11 * scale))
                        .lineLimit(2)
                    Spacer()
                }
                .foregroundStyle(.secondary)
            }

            // Live Frequency & Waveform Visualization
            VStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(String(format: "%.0f Hz", toneManager.isPlaying && toneManager.activeFrequencyHz > 0 ? toneManager.activeFrequencyHz : toneManager.frequencyHz))
                        .font(.system(size: 24 * scale, weight: .semibold, design: .rounded))
                        .monospacedDigit()

                    Text(TonePlaybackManager.noteName(for: toneManager.isPlaying && toneManager.activeFrequencyHz > 0 ? toneManager.activeFrequencyHz : toneManager.frequencyHz))
                        .font(.system(size: 12 * scale, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(String(format: "%.2f s", toneManager.durationSeconds))
                        .font(.system(size: 12 * scale, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                ToneWaveformBar(
                    frequencyHz: toneManager.isPlaying ? toneManager.activeFrequencyHz : toneManager.frequencyHz,
                    level: toneManager.isPlaying ? toneManager.activeLevel : 0,
                    isPlaying: toneManager.isPlaying
                )
                .frame(height: 28)

                ProgressView(value: toneManager.progress)
                    .progressViewStyle(.linear)
                    .tint(.primary)
                    .animation(.linear(duration: 0.06), value: toneManager.progress)
            }
            .padding(.horizontal, 4)

            // Frequency, Duration, and Intensity Controls
            VStack(spacing: 9) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Frequency")
                            .font(.system(size: 11 * scale, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(toneManager.frequencyHz.rounded())) Hz · \(toneManager.nearestNoteLabel)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $toneManager.frequencyHz, in: 100...4000, step: 5)
                        .controlSize(.small)
                        .tint(.primary)
                }

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("Duration")
                                .font(.system(size: 11 * scale, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.2f s", toneManager.durationSeconds))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $toneManager.durationSeconds, in: 0.08...3.0, step: 0.02)
                            .controlSize(.small)
                            .tint(.primary)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("Intensity")
                                .font(.system(size: 11 * scale, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int((toneManager.intensity * 100).rounded()))%")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $toneManager.intensity, in: 0.2...1.0, step: 0.05)
                            .controlSize(.small)
                            .tint(.primary)
                    }
                }
            }

            // Transport Bar with Orange Liquid Glass Play Button
            HStack(spacing: 10) {
                Button {
                    toneManager.togglePlayCustom()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: toneManager.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(toneManager.isPlaying ? "Stop" : "Play Tone")
                            .font(.system(size: 12.5 * scale, weight: .semibold))
                    }
                    .frame(minWidth: 104)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .foregroundStyle(.white)
                }
                .buttonStyle(VixiOrangeGlassButtonStyle(isPlaying: toneManager.isPlaying, reduceMotion: reduceMotion))

                Button {
                    toneManager.previewTone()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "ear")
                            .font(.system(size: 11, weight: .medium))
                        Text("Preview")
                            .font(.system(size: 11.5 * scale, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6.5)
                }
                .buttonStyle(VixiPillButtonStyle(prominent: false, reduceMotion: reduceMotion))
                .help("Quick 160 ms trackpad preview")

                Spacer()
            }

            Divider().opacity(0.22)

            // 10 Tone Presets
            VStack(alignment: .leading, spacing: 7) {
                Text("Presets")
                    .font(.system(size: 10.5 * scale, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.6)

                LazyVGrid(columns: presetColumns, spacing: 6) {
                    ForEach(TonePreset.allCases) { preset in
                        let isSelected = toneManager.activePreset == preset
                        Button {
                            toneManager.playPreset(preset)
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: preset.symbol)
                                    .font(.system(size: 11, weight: .medium))
                                Text(preset.displayName)
                                    .font(.system(size: 9.8 * scale, weight: isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .padding(.horizontal, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.primary.opacity(isSelected ? 0.14 : 0.05))
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// Real-time frequency-responsive sine visualization for haptic tone playback.
private struct ToneWaveformBar: View {
    let frequencyHz: Double
    let level: Float
    let isPlaying: Bool

    var body: some View {
        Canvas { context, size in
            let midY = size.height / 2.0
            let amp = isPlaying ? CGFloat(min(1.0, max(0.15, level))) * (size.height * 0.40) : 1.5
            let cycles = isPlaying ? max(2.0, min(14.0, log2(max(100, frequencyHz) / 80.0) * 2.4)) : 2.0

            var path = Path()
            let steps = Int(size.width)
            guard steps > 2 else { return }
            for i in 0...steps {
                let x = CGFloat(i)
                let t = Double(x) / Double(size.width)
                let window = sin(Double.pi * t)
                let y = midY + CGFloat(sin(2.0 * Double.pi * cycles * t) * window) * amp
                if i == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(
                path,
                with: .style(isPlaying ? AnyShapeStyle(Color.primary.opacity(0.85)) : AnyShapeStyle(Color.primary.opacity(0.22))),
                style: StrokeStyle(lineWidth: isPlaying ? 1.6 : 1.0, lineCap: .round, lineJoin: .round)
            )
        }
        .animation(.easeOut(duration: 0.10), value: level)
    }
}
