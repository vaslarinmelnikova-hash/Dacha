import Vision
import ImageIO
import UIKit

/// Vision and Core ML run serially, off the main actor. All inputs are upright.
actor Analysis {
    private let detector = ObjectDetector()

    func objects(in image: CGImage, room: Bool) throws -> [Detection] {
        try Task.checkCancellation()
        return try detector.detect(image, room: room).sorted { $0.score > $1.score }
    }

    func text(in image: CGImage, pointing: FingerRay? = nil) throws -> String {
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

    func gesture(in image: CGImage) -> GesturePose? {
        guard case .pose(let pose) = hand(in: image) else { return nil }
        return pose
    }

    func hand(in image: CGImage) -> HandSignal? {
        guard !Task.isCancelled else { return nil }
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 2
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil,
              let hands = request.results, hands.count == 1,
              let points = try? hands[0].recognizedPoints(.all) else { return nil }
        typealias Joint = VNHumanHandPoseObservation.JointName
        func pixel(_ joint: Joint) -> CGPoint? {
            guard let point = points[joint], point.confidence > 0.4 else { return nil }
            return CGPoint(x: point.location.x * CGFloat(image.width), y: point.location.y * CGFloat(image.height))
        }
        guard let wrist = pixel(.wrist) else { return nil }
        let fingers: [[Joint]] = [
            [.indexMCP, .indexPIP, .indexTip], [.middleMCP, .middlePIP, .middleTip],
            [.ringMCP, .ringPIP, .ringTip], [.littleMCP, .littlePIP, .littleTip]
        ]
        return HandSignal.classify(wrist: wrist, fingers: fingers.map { $0.compactMap(pixel) })
    }

    func clock(in image: CGImage) -> String? {
        let side = min(image.width, image.height)
        let crop = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)
        guard !Task.isCancelled, let dial = image.cropping(to: crop) else { return nil }
        var gray = [UInt8](repeating: 0, count: 320 * 320)
        gray.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 320, height: 320, bitsPerComponent: 8,
                                    bytesPerRow: 320, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
            context?.draw(dial, in: CGRect(x: 0, y: 0, width: 320, height: 320))
        }
        guard let time = Dial.read(gray: gray, size: 320, radius: 120) else { return nil }
        return String(format: "%02d:%02d", time.hours, time.minutes)
    }

    func photo(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2400
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

enum Sample: String, CaseIterable {
    case desk = "Рабочий стол"
    case room = "Гостиная"
    case sign = "Объявление"
    case dial = "Циферблат"

    @MainActor func image() -> CGImage? {
        switch self {
        case .desk, .room:
            let name = self == .desk ? "workspace" : "living-room"
            guard let path = Bundle.main.path(forResource: name, ofType: "jpg") else { return nil }
            return UIImage(contentsOfFile: path)?.cgImage
        case .sign, .dial:
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let bounds = CGRect(x: 0, y: 0, width: 1000, height: 1000)
            return UIGraphicsImageRenderer(bounds: bounds, format: format).image { renderer in
                let context = renderer.cgContext
                context.setFillColor(UIColor(white: 0.97, alpha: 1).cgColor)
                context.fill(bounds)
                if self == .sign {
                    let lines = ["Welcome!", "The museum opens", "at ten in the morning.", "Enjoy your visit!"]
                    for (index, line) in lines.enumerated() {
                        let font = index == 0 ? UIFont.boldSystemFont(ofSize: 108) : UIFont.systemFont(ofSize: 76)
                        (line as NSString).draw(at: CGPoint(x: 70, y: 170 + 165 * index),
                                                withAttributes: [.font: font, .foregroundColor: UIColor.black])
                    }
                } else {
                    context.translateBy(x: 500, y: 500)
                    context.setStrokeColor(UIColor.black.cgColor)
                    for i in 0..<60 {
                        context.setLineWidth(i % 5 == 0 ? 10 : 3)
                        context.move(to: CGPoint(x: 0, y: -375))
                        context.addLine(to: CGPoint(x: 0, y: i % 5 == 0 ? -340 : -360))
                        context.strokePath()
                        context.rotate(by: .pi / 30)
                    }
                    for (angle, length, width) in [(305.0, 220.0, 30.0), (60.0, 306.0, 18.0)] {
                        context.setLineWidth(width)
                        context.move(to: .zero)
                        context.addLine(to: CGPoint(x: sin(angle * .pi / 180) * length,
                                                    y: -cos(angle * .pi / 180) * length))
                        context.strokePath()
                    }
                }
            }.cgImage
        }
    }
}
