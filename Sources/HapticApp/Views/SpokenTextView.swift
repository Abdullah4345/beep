import HapticCore
import SwiftUI

/// Displays spoken text with monochrome progressive reveal and crisp active sentence/word highlighting.
struct SpokenTextView: View {
    let text: String
    let activeSegmentRange: NSRange
    let activeWordRange: NSRange
    let revealedCharacterCount: Int
    let isPlaying: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                Text(attributedTranscript)
                    .font(.system(size: 13.5, weight: .regular, design: .rounded))
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)
                    .id("transcript-content")
            }
            .onChange(of: activeWordRange) { _ in
                withAnimation(.easeOut(duration: 0.14)) {
                    proxy.scrollTo("transcript-content", anchor: .bottom)
                }
            }
        }
    }

    private var attributedTranscript: AttributedString {
        guard !text.isEmpty else { return AttributedString("") }
        var result = AttributedString(text)
        let nsText = text as NSString
        let totalLength = nsText.length

        result.foregroundColor = Color.primary.opacity(0.30)

        let safeRevealed = min(totalLength, max(0, revealedCharacterCount))
        if safeRevealed > 0, let range = attributedRange(for: NSRange(location: 0, length: safeRevealed), in: result) {
            result[range].foregroundColor = Color.primary.opacity(0.84)
        }

        if activeSegmentRange.length > 0,
           activeSegmentRange.location + activeSegmentRange.length <= totalLength,
           let segRange = attributedRange(for: activeSegmentRange, in: result) {
            result[segRange].backgroundColor = Color.primary.opacity(0.06)
        }

        if isPlaying,
           activeWordRange.length > 0,
           activeWordRange.location + activeWordRange.length <= totalLength,
           let wordRange = attributedRange(for: activeWordRange, in: result) {
            result[wordRange].foregroundColor = Color.primary
            result[wordRange].font = .system(size: 13.5, weight: .semibold, design: .rounded)
            result[wordRange].backgroundColor = Color.primary.opacity(0.15)
        }

        return result
    }

    private func attributedRange(for nsRange: NSRange, in attributed: AttributedString) -> Range<AttributedString.Index>? {
        guard let swiftRange = Range(nsRange, in: text) else { return nil }
        return Range(swiftRange, in: attributed)
    }
}
