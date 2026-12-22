import HapticCore
import SwiftUI

/// Dedicated Haptic Music Composer & Melody Player workspace for VIXI.
struct MusicWorkspaceView: View {
    @ObservedObject var musicManager: MusicPlaybackManager
    @ObservedObject var sequence: NoteSequenceManager
    let scale: CGFloat
    let reduceMotion: Bool

    private let vixiOrange = Color(red: 0.89, green: 0.34, blue: 0.15)
    private let palettePitches: [MusicalPitch] = [
        .c5, .d5, .e5, .g5, .a5, .c6, .d6, .e6, .g6, .a6, .c7, .rest
    ]

    var body: some View {
        VStack(spacing: 12) {
            if let err = musicManager.errorMessage {
                Text(err)
                    .font(.system(size: 11 * scale))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Header: Preset Melodies + Live Note Readout + Tempo
            HStack(spacing: 10) {
                Picker("Melody", selection: Binding(
                    get: { musicManager.selectedPreset },
                    set: { musicManager.loadPreset($0) }
                )) {
                    ForEach(MelodyPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 145)

                Spacer()

                HStack(spacing: 8) {
                    Text(musicManager.isPlaying ? musicManager.currentNoteLabel : "\(sequence.notes.count) notes")
                        .font(.system(size: 12 * scale, weight: .semibold, design: .monospaced))
                        .foregroundStyle(musicManager.isPlaying ? vixiOrange : .secondary)

                    if musicManager.isPlaying && musicManager.currentFrequencyHz > 0 {
                        Text(String(format: "%.0f Hz", musicManager.currentFrequencyHz))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            // Piano-Roll Sequence Timeline
            pianoRollTimeline

            // Selected Note Editor Bar
            if let selectedID = sequence.selectedNoteID,
               let selected = sequence.notes.first(where: { $0.id == selectedID }) {
                HStack(spacing: 8) {
                    Text("Selected")
                        .font(.system(size: 10.5 * scale, weight: .medium))
                        .foregroundStyle(.secondary)

                    Picker("Pitch", selection: Binding(
                        get: { selected.pitch },
                        set: { newPitch in
                            sequence.updatePitch(id: selectedID, pitch: newPitch)
                            musicManager.previewNote(newPitch)
                        }
                    )) {
                        ForEach(MusicalPitch.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 72)

                    Picker("Duration", selection: Binding(
                        get: { selected.duration },
                        set: { sequence.updateDuration(id: selectedID, duration: $0) }
                    )) {
                        ForEach(NoteDuration.allCases) { d in
                            Text(d.shortLabel).tag(d)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                    .frame(width: 170)

                    Spacer()

                    Button {
                        sequence.remove(id: selectedID)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(VixiIconButtonStyle(diameter: 22, reduceMotion: reduceMotion))
                    .help("Remove selected note")
                }
            }

            // Quick Note Palette (Tap to append & hear preview on trackpad)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Add Note")
                        .font(.system(size: 10 * scale, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .tracking(0.6)
                    Spacer()
                    if !sequence.notes.isEmpty {
                        Button("Clear") {
                            musicManager.stop()
                            sequence.clear()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 4) {
                    ForEach(palettePitches) { pitch in
                        Button {
                            sequence.append(pitch: pitch, duration: .eighth)
                            if pitch != .rest {
                                musicManager.previewNote(pitch)
                            }
                        } label: {
                            Text(pitch == .rest ? "–" : pitch.displayName)
                                .font(.system(size: 10 * scale, weight: .medium, design: .monospaced))
                                .foregroundStyle(pitch == .rest ? .secondary : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.primary.opacity(pitch == .rest ? 0.04 : 0.075))
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(pitch == .rest ? "Add Rest" : "Add \(pitch.displayName)")
                    }
                }
            }

            // Progress, Tempo & Transport Controls
            VStack(spacing: 8) {
                ProgressView(value: musicManager.progress)
                    .progressViewStyle(.linear)
                    .tint(.primary)
                    .animation(.linear(duration: 0.06), value: musicManager.progress)

                HStack(spacing: 10) {
                    Button {
                        musicManager.togglePlay()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: musicManager.isPlaying ? "stop.fill" : "play.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(musicManager.isPlaying ? "Stop" : "Play")
                                .font(.system(size: 12.5 * scale, weight: .semibold))
                        }
                        .frame(minWidth: 88)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(VixiOrangeGlassButtonStyle(isPlaying: musicManager.isPlaying, reduceMotion: reduceMotion))
                    .disabled(sequence.notes.isEmpty)

                    Button {
                        musicManager.loopEnabled.toggle()
                    } label: {
                        Image(systemName: "repeat")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(musicManager.loopEnabled ? vixiOrange : .secondary)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(VixiPillButtonStyle(prominent: false, reduceMotion: reduceMotion))
                    .help(musicManager.loopEnabled ? "Looping enabled" : "Enable loop")

                    Spacer()

                    HStack(spacing: 6) {
                        Text("\(Int(musicManager.bpm.rounded())) BPM")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 54, alignment: .trailing)
                        Slider(value: $musicManager.bpm, in: 60...200, step: 2)
                            .controlSize(.small)
                            .tint(.primary)
                            .frame(width: 115)
                    }
                }
            }
        }
    }

    private var pianoRollTimeline: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            if sequence.notes.isEmpty {
                Text("Tap notes below to compose a trackpad melody.")
                    .font(.system(size: 12.5 * scale))
                    .foregroundStyle(.tertiary)
                    .frame(height: 102)
                    .frame(minWidth: 460)
            } else {
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(Array(sequence.notes.enumerated()), id: \.element.id) { index, note in
                        let isPlayingNote = musicManager.currentNoteIndex == index
                        let isSelected = sequence.selectedNoteID == note.id
                        let blockWidth: CGFloat = max(32, CGFloat(note.duration.beats) * 44)
                        let bottomOffset = note.pitch == .rest ? 0 : CGFloat(note.pitch.normalizedHeight) * 56

                        Button {
                            sequence.selectedNoteID = note.id
                            if note.pitch != .rest && !musicManager.isPlaying {
                                musicManager.previewNote(note.pitch)
                            }
                        } label: {
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                VStack(spacing: 2) {
                                    Text(note.pitch == .rest ? "—" : note.pitch.displayName)
                                        .font(.system(size: 10.5 * scale, weight: isPlayingNote ? .bold : .semibold, design: .monospaced))
                                    Text(note.duration.shortLabel)
                                        .font(.system(size: 8.5, design: .monospaced))
                                        .opacity(0.65)
                                }
                                .foregroundStyle(isPlayingNote ? .white : (note.pitch == .rest ? .secondary : .primary))
                                .frame(width: blockWidth, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(
                                            isPlayingNote
                                                ? vixiOrange.opacity(0.88)
                                                : (isSelected ? Color.primary.opacity(0.18) : Color.primary.opacity(note.pitch == .rest ? 0.04 : 0.09))
                                        )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? Color.primary.opacity(0.45) : Color.clear,
                                            lineWidth: 1
                                        )
                                )
                                .padding(.bottom, bottomOffset)
                            }
                            .frame(height: 98)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isPlayingNote)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            }
        }
        .frame(height: 108)
    }
}
