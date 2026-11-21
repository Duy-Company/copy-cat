import AppKit
import NaturalLanguage
import Vision

struct OCRLine: Sendable, Identifiable {
    let id: Int
    let text: String
    let bounds: CGRect
    let words: [Word]

    struct Word: Sendable {
        let range: NSRange
        let bounds: CGRect
    }
}

struct DetectedCode: Sendable, Identifiable {
    let id: Int
    let payload: String
    let format: String
    let bounds: CGRect

    var link: URL? {
        let raw = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}

struct CaptureAnalysis: Sendable {
    let lines: [OCRLine]
    let codes: [DetectedCode]

    static func run(on image: CGImage) -> Self {
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.automaticallyDetectsLanguage = true
        text.usesLanguageCorrection = true
        if let supported = try? text.supportedRecognitionLanguages() {
            let priorities = ["en-US", "ja-JP", "vi-VT"] + Locale.preferredLanguages
            var languages: [String] = []
            for priority in priorities {
                let requested = Locale.Language(identifier: priority)
                let match = supported.first { $0 == priority } ?? supported.first {
                    Locale.Language(identifier: $0).minimalIdentifier == requested.minimalIdentifier
                }
                if let match, !languages.contains(match) { languages.append(match) }
            }
            if !languages.isEmpty { text.recognitionLanguages = languages }
        }
        let barcode = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        try? handler.perform([text])
        try? handler.perform([barcode])
        let lines = (text.results ?? []).enumerated().compactMap { index, observation -> OCRLine? in
            guard let candidate = observation.topCandidates(1).first, !candidate.string.isEmpty else { return nil }
            var words: [OCRLine.Word] = []
            candidate.string.enumerateSubstrings(in: candidate.string.startIndex..<candidate.string.endIndex, options: .byWords) {
                _, range, _, _ in
                if let match = try? candidate.boundingBox(for: range) {
                    words.append(OCRLine.Word(range: NSRange(range, in: candidate.string), bounds: match.boundingBox))
                }
            }
            return OCRLine(id: index, text: candidate.string, bounds: observation.boundingBox, words: words)
        }
        let codes = (barcode.results ?? []).enumerated().compactMap { index, item -> DetectedCode? in
            guard let payload = item.payloadStringValue, !payload.isEmpty else { return nil }
            let format = item.symbology.rawValue.replacingOccurrences(of: "VNBarcodeSymbology", with: "")
            return DetectedCode(id: index, payload: payload, format: format == "QR" ? "QR code" : format, bounds: item.boundingBox)
        }
        return Self(lines: lines.sorted { lhs, rhs in
            lhs.bounds.midY == rhs.bounds.midY ? lhs.bounds.minX < rhs.bounds.minX : lhs.bounds.midY > rhs.bounds.midY
        }, codes: codes)
    }

    static func sourceLanguage(in text: String) -> Locale.Language? {
        NLLanguageRecognizer.dominantLanguage(for: text).map { Locale.Language(identifier: $0.rawValue) }
    }
}
