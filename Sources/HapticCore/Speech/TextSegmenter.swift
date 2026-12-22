import Foundation

/// A single sentence or clause segment extracted from user input, retaining its exact
/// UTF-16 range inside the original text for synchronized sentence and word highlighting.
public struct TextSegment: Equatable, Identifiable, Sendable {
    public let id: Int
    public let text: String
    /// UTF-16 range in the original full string.
    public let range: NSRange

    public init(id: Int, text: String, range: NSRange) {
        self.id = id
        self.text = text
        self.range = range
    }
}

/// Splits arbitrary user text into manageable speech segments so long paragraphs begin
/// speaking quickly and stream seamlessly without long pre-processing delays.
public enum TextSegmenter {
    /// Maximum characters per segment before splitting at a natural clause or word boundary.
    public static let defaultMaxSegmentLength = 160

    public static func segment(_ input: String, maxLength: Int = defaultMaxSegmentLength) -> [TextSegment] {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let nsInput = input as NSString
        var rawRanges: [NSRange] = []

        nsInput.enumerateSubstrings(
            in: NSRange(location: 0, length: nsInput.length),
            options: [.bySentences, .substringNotRequired]
        ) { _, substringRange, _, _ in
            if substringRange.length > 0 {
                rawRanges.append(substringRange)
            }
        }

        if rawRanges.isEmpty {
            rawRanges = [NSRange(location: 0, length: nsInput.length)]
        }

        var segments: [TextSegment] = []
        var nextID = 0

        for range in rawRanges {
            let subRanges = splitIfTooLong(nsInput: nsInput, range: range, maxLength: max(20, maxLength))
            for sub in subRanges {
                let piece = nsInput.substring(with: sub)
                let trimmedRange = trimmedNSRange(in: nsInput, range: sub)
                guard trimmedRange.length > 0 else { continue }
                let cleanText = nsInput.substring(with: trimmedRange)
                if !cleanText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    _ = piece
                    segments.append(TextSegment(id: nextID, text: cleanText, range: trimmedRange))
                    nextID += 1
                }
            }
        }

        return segments
    }

    private static func splitIfTooLong(nsInput: NSString, range: NSRange, maxLength: Int) -> [NSRange] {
        guard range.length > maxLength else { return [range] }

        var result: [NSRange] = []
        var cursor = range.location
        let end = range.location + range.length

        while cursor < end {
            let remaining = end - cursor
            if remaining <= maxLength {
                result.append(NSRange(location: cursor, length: remaining))
                break
            }

            let window = NSRange(location: cursor, length: maxLength)
            // Prefer splitting at a comma/semicolon/colon/dash in the second half of the window.
            let clauseChars = CharacterSet(charactersIn: ",;:—–")
            let secondHalf = NSRange(location: cursor + maxLength / 2, length: maxLength - maxLength / 2)
            let clauseHit = nsInput.rangeOfCharacter(from: clauseChars, options: .backwards, range: secondHalf)

            let splitEnd: Int
            if clauseHit.location != NSNotFound {
                splitEnd = clauseHit.location + clauseHit.length
            } else {
                let spaceHit = nsInput.rangeOfCharacter(from: .whitespacesAndNewlines, options: .backwards, range: window)
                if spaceHit.location != NSNotFound && spaceHit.location > cursor {
                    splitEnd = spaceHit.location
                } else {
                    splitEnd = cursor + maxLength
                }
            }

            result.append(NSRange(location: cursor, length: max(1, splitEnd - cursor)))
            cursor = splitEnd
            while cursor < end {
                let ch = nsInput.character(at: cursor)
                if let scalar = UnicodeScalar(ch), CharacterSet.whitespacesAndNewlines.contains(scalar) {
                    cursor += 1
                } else {
                    break
                }
            }
        }

        return result
    }

    private static func trimmedNSRange(in nsInput: NSString, range: NSRange) -> NSRange {
        var start = range.location
        var end = range.location + range.length
        while start < end,
              let scalar = UnicodeScalar(nsInput.character(at: start)),
              CharacterSet.whitespacesAndNewlines.contains(scalar) {
            start += 1
        }
        while end > start,
              let scalar = UnicodeScalar(nsInput.character(at: end - 1)),
              CharacterSet.whitespacesAndNewlines.contains(scalar) {
            end -= 1
        }
        return NSRange(location: start, length: max(0, end - start))
    }
}
