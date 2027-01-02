import CoreGraphics
import Vision

enum TextReader {
    static func read(_ image: CGImage, pointing: FingerRay? = nil) throws -> String {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ru-RU", "en-US"]
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let lines = (request.results ?? []).compactMap { observation -> TextLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            if pointing != nil && candidate.confidence < 0.4 { return nil }
            let rect = VNImageRectForNormalizedRect(observation.boundingBox, image.width, image.height)
            return TextLine(text: candidate.string, rect: rect)
        }
        if let pointing {
            return pointing.select(lines, in: CGSize(width: image.width, height: image.height)) ?? ""
        }
        return lines.map(\.text).joined(separator: "\n")
    }
}
