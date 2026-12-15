import Foundation

/// Plain-text story helpers shared by the generator (length check, parsing) and `StoryValidator`.
public enum StoryText {
    /// ±20% of the requested range, because the model cannot count words exactly.
    public static func toleratedWords(for request: StoryRequest) -> ClosedRange<Int> {
        Int(Double(request.wordRange.lowerBound) * 0.8)...Int(Double(request.wordRange.upperBound) * 1.2)
    }

    public static func wordCount(_ paragraphs: [String]) -> Int {
        paragraphs.reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count }
    }

    /// One paragraph per non-empty line. Drops Markdown marks, separators and a leading title line.
    public static func paragraphs(from raw: String) -> [String] {
        var lines = raw.split(whereSeparator: \.isNewline)
            .map { String($0).trimmed }
            .filter { $0.contains(where: \.isLetter) && !$0.hasPrefix("#") }
            .map { $0.replacingOccurrences(of: "*", with: "").trimmed }
        if lines.count > 1, let first = lines.first,
           first.lowercased().hasPrefix("title:") || !first.contains(where: { ".!?…".contains($0) }) {
            lines.removeFirst()
        }
        return lines
    }
}
