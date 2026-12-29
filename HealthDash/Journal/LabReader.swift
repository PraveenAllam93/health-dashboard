import CoreML
import PDFKit
import UIKit
import Vision

/// A value found on a report, waiting for you to check it.
struct LabReading: Equatable {
    let test: LabTest
    var value: Double
    var unit: String
    var low: Double?
    var high: Double?
    /// Why it needs a closer look. Nil when the line was clear.
    var doubt: String?
}

/// Turns one printed line of a report into a value. Anything it can't be sure of is flagged or skipped, never guessed.
enum LabParser {
    static func parse(_ line: String) -> LabReading? {
        let text = clean(line)
        guard let (test, rest) = match(text) else { return nil }
        return read(rest, for: test)
    }

    static func clean(_ line: String) -> String {
        var s = line.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        for (a, b) in [("µ", "u"), ("μ", "u"), ("³", "^3"), ("⁶", "^6"), ("⁹", "^9"), ("²", "2"), ("–", "-"), ("—", "-"), ("−", "-"), ("≤", "<"), ("≥", ">"), ("<=", "<"), (">=", ">"), ("\u{00A0}", " ")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        return replace(s, #"\s*([/^])\s*"#, "$1")
    }

    // MARK: Name

    private static let patterns: [(test: LabTest, alias: String, regex: NSRegularExpression)] = LabTest.all.flatMap { test in
        test.aliases.map { alias in
            let words = alias.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[\s\-,.()\[\]]*"#)
            return (test, alias, try! NSRegularExpression(pattern: #"^[\s\-,.:()\[\]*]*"# + words + #"(?![a-z0-9])"#))
        }
    }.sorted { $0.1.count > $1.1.count }   // "haemoglobin a1c" before "haemoglobin"

    private static func match(_ text: String) -> (LabTest, String)? {
        let starts = [text, replace(text, #"^[^a-z]+"#, ""), replace(text, #"^[^a-z]*(serum|plasma|s)[\s.,\-]+"#, "")]
        for p in patterns {
            for start in starts {
                guard let end = end(of: p.regex, in: start) else { continue }
                var rest = String(start[end...])
                // The same test under a second name, as in "SGPT / ALT" or "HbA1c (Glycated haemoglobin)".
                for other in patterns where other.test == p.test {
                    if let lead = rest.first(where: { $0 != " " }), "/(".contains(lead), let i = rest.firstIndex(of: lead) {
                        let after = String(rest[rest.index(after: i)...])
                        if let e = Self.end(of: other.regex, in: after) { rest = String(after[e...]); break }
                    }
                }
                let trimmed = rest.trimmingCharacters(in: .whitespaces)
                let words = String(trimmed.prefix { !$0.isNumber })
                let other = ["ratio", "binding", "urine", "saturation", "index", "direct", "conjugated", "clearance", "globulin", "ionized", "ionised", "bioavailable", "random"]
                if trimmed.hasPrefix("/") || other.contains(where: words.contains) { return nil }   // a different test
                return (p.test, rest)
            }
        }
        return nil
    }

    // MARK: Value, unit and range

    private static let number = #"\d[\d,]*(?:\.\d+)?"#

    private static func read(_ rest: String, for test: LabTest) -> LabReading? {
        var text = rest
        for date in [#"(?<![\d.])\d{1,2}([/\-.])\d{1,2}\1\d{2,4}(?![\d.])"#, #"\b\d{4}-\d{2}-\d{2}\b"#, #"\b\d{1,2}[\s\-][a-z]{3,9}[\s\-,]+\d{2,4}\b"#] {
            text = replace(text, date, " ")
        }
        var unit: String?
        let spellings = test.units.flatMap { u in (LabTest.unitSpellings[u.name] ?? []).map { (u.name, $0) } }.sorted { $0.1.count > $1.1.count }
        for (name, spelling) in spellings {
            let pattern = #"(?:(?<![a-z/^*])|(?<=\bx))"# + NSRegularExpression.escapedPattern(for: spelling) + #"(?![a-z0-9/])"#
            if text.range(of: pattern, options: .regularExpression) != nil {
                unit = name
                text = replace(text, pattern, " ")   // also stops the 10 in 10^3 being read as a value
                break
            }
        }

        // Ranges come out first, so what's left is the result.
        var ranges: [(at: Int, low: Double?, high: Double?)] = []
        func take(_ pattern: String, _ make: ([Double]) -> (Double?, Double?)) {
            let regex = try! NSRegularExpression(pattern: pattern)
            for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                let values = (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: text).flatMap { value(String(text[$0])) } }
                let (low, high) = make(values)
                if low != nil || high != nil { ranges.append((m.range.location, low, high)) }
                text.replaceSubrange(Range(m.range, in: text)!, with: String(repeating: " ", count: m.range.length))
            }
        }
        take("(?<![\\d.])(\(number))\\s*(?:-|to)\\s*(\(number))(?![\\d.])") { $0.count == 2 && $0[0] < $0[1] ? ($0[0], $0[1]) : (nil, nil) }
        take("(?:<|up ?to|less than|below)\\s*(\(number))") { (nil, $0.first) }
        take("(?:>|more than|greater than|above)\\s*(\(number))") { ($0.first, nil) }

        let regex = try! NSRegularExpression(pattern: "(?<![\\w.,/^*-])(\(number))(?![\\d.^*]|-?[a-z])")
        let plain = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
            Range(m.range(at: 1), in: text).flatMap { value(String(text[$0])) }
        }
        guard let result = plain.first else { return nil }

        let range = ranges.count == 1 ? ranges[0] : nil
        var doubt: String?
        if plain.count > 1 { doubt = "There's more than one number on this line." }
        else if unit == nil { doubt = "No unit was found. Check it on the report." }
        else if !test.isPlausible(result, unit: unit!) { doubt = "This looks too high or too low to be right. Check the decimal point." }
        else if ranges.count > 1 { doubt = "There's more than one range. Fill in the one for you." }
        return LabReading(test: test, value: result, unit: unit ?? test.units[0].name, low: range?.low, high: range?.high, doubt: doubt)
    }

    /// "2,50,000" and "250,000" are thousands; "14,2" is a decimal comma.
    static func value(_ s: String) -> Double? {
        if s.range(of: #"^\d+,\d{1,2}$"#, options: .regularExpression) != nil { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return Double(s.replacingOccurrences(of: ",", with: ""))
    }

    private static func end(of regex: NSRegularExpression, in s: String) -> String.Index? {
        regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)).flatMap { Range($0.range, in: s)?.upperBound }
    }
    private static func replace(_ s: String, _ pattern: String, _ with: String) -> String {
        s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
    }
}

/// Reads the lines of a PDF on this iPhone: its own text when it has some, or Apple's text recognition for scans.
enum LabReader {
    struct Found: Identifiable {
        let id = UUID()
        var reading: LabReading
        /// The printed line, cut out of the page, to check against.
        let picture: UIImage?
    }

    enum Problem: LocalizedError {
        case locked, unreadable
        var errorDescription: String? {
            switch self {
            case .locked: "This PDF has a password, so its values can't be read. Add them yourself below."
            case .unreadable: "This document couldn't be read. Add the values yourself below."
            }
        }
    }

    /// A piece of text and where it is, from 0 to 1 with the origin at the top left.
    struct Piece { let text: String; let box: CGRect; var isClear = true }

    static let maxPages = 20

    static func read(_ data: Data) throws -> [Found] {
        guard let pdf = PDFDocument(data: data) else { throw Problem.unreadable }
        guard !pdf.isLocked else { throw Problem.locked }
        var found: [Found] = []
        for index in 0..<min(pdf.pageCount, maxPages) {
            try autoreleasepool {
                guard let page = pdf.page(at: index) else { return }
                let size = page.bounds(for: .cropBox).size
                guard size.width > 0, size.height > 0 else { return }
                let scale = 2000 / max(size.width, size.height)
                let turned = page.rotation % 180 != 0
                let image = page.thumbnail(of: CGSize(width: (turned ? size.height : size.width) * scale, height: (turned ? size.width : size.height) * scale), for: .cropBox)
                let printed = page.rotation == 0 ? pieces(in: page) : []
                let all = printed.reduce(0) { $0 + $1.text.count } >= 40 ? printed : try recognise(image)
                for row in rows(all) {
                    guard var reading = LabParser.parse(row.map(\.text).joined(separator: " ")) else { continue }
                    if reading.doubt == nil, row.contains(where: { !$0.isClear }) { reading.doubt = "The print is hard to read here." }
                    if let same = found.first(where: { $0.reading.test == reading.test }) {
                        if same.reading.value == reading.value && same.reading.unit == reading.unit { continue }
                        reading.doubt = "\(reading.test.name) appears twice with different values."
                    }
                    found.append(Found(reading: reading, picture: cut(row, from: image)))
                }
            }
        }
        return found
    }

    private static func pieces(in page: PDFPage) -> [Piece] {
        let frame = page.bounds(for: .cropBox)
        return (page.selection(for: frame)?.selectionsByLine() ?? []).compactMap { line in
            guard let text = line.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            let b = line.bounds(for: page)
            return Piece(text: text, box: CGRect(x: (b.minX - frame.minX) / frame.width, y: (frame.maxY - b.maxY) / frame.height,
                                                 width: b.width / frame.width, height: b.height / frame.height))
        }
    }

    private static func recognise(_ image: UIImage) throws -> [Piece] {
        guard let cg = image.cgImage else { throw Problem.unreadable }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false   // it would "correct" test names and numbers
        #if targetEnvironment(simulator)
        if let cpu = MLComputeDevice.allComputeDevices.first(where: { if case .cpu = $0 { true } else { false } }) {
            request.setComputeDevice(cpu, for: .main)
        }
        #endif
        try VNImageRequestHandler(cgImage: cg).perform([request])
        return (request.results ?? []).compactMap { r in
            guard let best = r.topCandidates(1).first else { return nil }
            let b = r.boundingBox
            return Piece(text: best.string, box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height), isClear: best.confidence >= 0.5)
        }
    }

    /// Pieces at the same height belong to one line of the table.
    static func rows(_ pieces: [Piece]) -> [[Piece]] {
        var out: [[Piece]] = []
        for p in pieces.sorted(by: { $0.box.midY < $1.box.midY }) {
            if let anchor = out.last?.first, abs(anchor.box.midY - p.box.midY) < min(anchor.box.height, p.box.height) * 0.5 { out[out.count - 1].append(p) }
            else { out.append([p]) }
        }
        return out.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }

    private static func cut(_ row: [Piece], from image: UIImage) -> UIImage? {
        guard let cg = image.cgImage, let first = row.first else { return nil }
        let box = row.dropFirst().reduce(first.box) { $0.union($1.box) }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let area = CGRect(x: box.minX * w, y: box.minY * h, width: box.width * w, height: box.height * h)
            .insetBy(dx: -w * 0.01, dy: -box.height * h * 0.35).intersection(CGRect(x: 0, y: 0, width: w, height: h))
        return cg.cropping(to: area).map { UIImage(cgImage: $0) }
    }
}
